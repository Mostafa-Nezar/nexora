import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import '../models/transfer_models.dart';

class DeviceSharingService extends ChangeNotifier {
  static final DeviceSharingService _instance =
      DeviceSharingService._internal();
  factory DeviceSharingService() => _instance;
  DeviceSharingService._internal();

  static const int broadcastPort = 52141;
  static const int tcpTransferPort = 52140;
  static const String protocolMagic = 'TOOLS_SHARE_V1';

  // ── Identity ──────────────────────────────────────────────
  String deviceId = '';
  String deviceName = 'My Device';
  DevicePlatformType devicePlatform = DevicePlatformType.unknown;
  String currentPin = '1234';
  String currentLocalIp = '127.0.0.1';

  // ── Network ───────────────────────────────────────────────
  RawDatagramSocket? _discoverySocket;
  ServerSocket? _serverSocket;
  Timer? _beaconTimer;
  Timer? _cleanupTimer;
  Timer? _scanTimer; // one-shot scan timer

  // ── State ─────────────────────────────────────────────────
  bool isBroadcasting = false;
  bool isServerRunning = false;

  /// True while an active UDP scan sweep is in progress (UI shows animation)
  bool isScanning = false;

  String _networkError = '';
  String get networkError => _networkError;

  final Map<String, DiscoveredDevice> _discoveredDevices = {};
  List<DiscoveredDevice> get nearbyDevices => _discoveredDevices.values.toList();

  final List<TransferItem> _transfers = [];
  List<TransferItem> get transfers => List.unmodifiable(_transfers);

  // ── Streams ───────────────────────────────────────────────
  final StreamController<IncomingTransferPrompt> _incomingTransferController =
      StreamController<IncomingTransferPrompt>.broadcast();
  Stream<IncomingTransferPrompt> get incomingTransfers =>
      _incomingTransferController.stream;

  final StreamController<String> _errorController =
      StreamController<String>.broadcast();
  Stream<String> get errors => _errorController.stream;

  void _reportError(String action, Object error) {
    final message = '$action: $error';
    debugPrint('[DeviceSharing] $message');
    _errorController.add(message);
  }

  // Active sockets for pause/cancel
  final Map<String, Socket> _activeTransferSockets = {};
  final Set<String> _pausedTransferIds = {};

  // ─────────────────────────────────────────────────────────
  // Initialise
  // ─────────────────────────────────────────────────────────
  Future<void> initialize() async {
    _generateRandomPin();
    await _resolveDeviceInfo();
    await _detectLocalIp();
    await startReceiverServer();
    await startDiscovery();
  }

  void _generateRandomPin() {
    final rand = Random();
    currentPin = (1000 + rand.nextInt(9000)).toString();
  }

  Future<void> _resolveDeviceInfo() async {
    try {
      final deviceInfo = DeviceInfoPlugin();
      if (Platform.isAndroid) {
        devicePlatform = DevicePlatformType.android;
        final info = await deviceInfo.androidInfo;
        deviceName = '${info.brand.toUpperCase()} ${info.model}';
        deviceId = info.id.isNotEmpty
            ? info.id
            : 'android_${info.fingerprint.hashCode}';
      } else if (Platform.isIOS) {
        devicePlatform = DevicePlatformType.ios;
        final info = await deviceInfo.iosInfo;
        deviceName = info.name.isNotEmpty ? info.name : 'iPhone';
        deviceId = info.identifierForVendor ??
            'ios_${DateTime.now().millisecondsSinceEpoch}';
      } else if (Platform.isWindows) {
        devicePlatform = DevicePlatformType.windows;
        final info = await deviceInfo.windowsInfo;
        deviceName = info.computerName.isNotEmpty
            ? info.computerName
            : 'Windows PC';
        deviceId = info.deviceId;
      } else if (Platform.isMacOS) {
        devicePlatform = DevicePlatformType.macos;
        final info = await deviceInfo.macOsInfo;
        deviceName = info.computerName;
        deviceId = info.systemGUID ??
            'mac_${DateTime.now().millisecondsSinceEpoch}';
      } else {
        devicePlatform = DevicePlatformType.unknown;
        deviceName = 'Tools Device';
        deviceId = 'device_${DateTime.now().millisecondsSinceEpoch}';
      }
    } catch (e) {
      _reportError('Could not read device details', e);
      deviceName = 'Tools Device';
      deviceId = 'tools_${DateTime.now().millisecondsSinceEpoch}';
    }
  }

  Future<void> _detectLocalIp() async {
    try {
      final interfaces = await NetworkInterface.list(
        includeLoopback: false,
        type: InternetAddressType.IPv4,
      );
      for (final interface in interfaces) {
        for (final addr in interface.addresses) {
          if (!addr.isLoopback && !addr.address.startsWith('169.254')) {
            currentLocalIp = addr.address;
            notifyListeners();
            return;
          }
        }
      }
      _networkError = 'No active Wi-Fi / LAN found. Connect to a network first.';
      notifyListeners();
    } catch (e) {
      _reportError('Could not detect the local IP address', e);
    }
  }

  // ─────────────────────────────────────────────────────────
  // Discovery – UDP broadcast
  // ─────────────────────────────────────────────────────────
  Future<void> startDiscovery() async {
    if (isBroadcasting) return;
    _networkError = '';
    try {
      _discoverySocket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        broadcastPort,
        reuseAddress: true,
        reusePort: false,
      );
      _discoverySocket?.broadcastEnabled = true;
      _discoverySocket?.multicastLoopback = false;

      _discoverySocket?.listen((RawSocketEvent event) {
        if (event == RawSocketEvent.read) {
          final datagram = _discoverySocket?.receive();
          if (datagram != null) _handleDiscoveryPacket(datagram);
        }
      }, onError: (e) {
        _reportError('Discovery socket error', e);
      });

      isBroadcasting = true;

      // Periodic beacon every 1.5 s
      _beaconTimer?.cancel();
      _beaconTimer =
          Timer.periodic(const Duration(milliseconds: 1500), (_) {
        broadcastBeacon();
      });

      // Stale-device cleanup every 3 s (remove after 7 s silence)
      _cleanupTimer?.cancel();
      _cleanupTimer = Timer.periodic(const Duration(seconds: 3), (_) {
        final now = DateTime.now();
        final before = _discoveredDevices.length;
        _discoveredDevices.removeWhere(
          (_, dev) => now.difference(dev.lastSeen).inSeconds > 7,
        );
        if (_discoveredDevices.length != before) notifyListeners();
      });

      // Fire an immediate active scan sweep
      triggerScan();
      notifyListeners();
    } catch (e) {
      _networkError =
          'Could not open discovery socket. Check network permissions.';
      _reportError('Device discovery failed', e);
      notifyListeners();
    }
  }

  /// Sends a burst of beacons and sets [isScanning] for 3 seconds so the UI
  /// can show an animation.
  void triggerScan() {
    isScanning = true;
    notifyListeners();

    // Send 3 beacons in quick succession (burst)
    for (int i = 0; i < 3; i++) {
      Future.delayed(Duration(milliseconds: i * 300), broadcastBeacon);
    }

    _scanTimer?.cancel();
    _scanTimer = Timer(const Duration(seconds: 3), () {
      isScanning = false;
      notifyListeners();
    });
  }

  void broadcastBeacon() {
    if (_discoverySocket == null) return;
    try {
      final payload = jsonEncode({
        'magic': protocolMagic,
        'type': 'BEACON',
        'id': deviceId,
        'name': deviceName,
        'platform': devicePlatform.name,
        'ip': currentLocalIp,
        'port': tcpTransferPort,
        'pin': currentPin,
      });
      final bytes = utf8.encode(payload);
      _discoverySocket?.send(
        bytes,
        InternetAddress('255.255.255.255'),
        broadcastPort,
      );
    } catch (e) {
      _reportError('Could not search for nearby devices', e);
    }
  }

  void _handleDiscoveryPacket(Datagram datagram) {
    try {
      final text = utf8.decode(datagram.data);
      final json = jsonDecode(text) as Map<String, dynamic>;
      if (json['magic'] != protocolMagic) return;

      final senderId = json['id'] as String?;
      if (senderId == null || senderId == deviceId) return;

      final remoteDevice = DiscoveredDevice.fromJson(
        json,
        datagram.address.address,
      );
      _discoveredDevices[remoteDevice.id] = remoteDevice;
      notifyListeners();
    } catch (_) {}
  }

  void stopDiscovery() {
    _beaconTimer?.cancel();
    _cleanupTimer?.cancel();
    _scanTimer?.cancel();
    _discoverySocket?.close();
    _discoverySocket = null;
    isBroadcasting = false;
    isScanning = false;
    _discoveredDevices.clear();
    notifyListeners();
  }

  // ─────────────────────────────────────────────────────────
  // TCP server – file reception
  // ─────────────────────────────────────────────────────────
  Future<void> startReceiverServer() async {
    if (isServerRunning) return;
    try {
      _serverSocket = await ServerSocket.bind(
        InternetAddress.anyIPv4,
        tcpTransferPort,
      );
      isServerRunning = true;
      _serverSocket?.listen(
        _handleIncomingConnection,
        onError: (e) => _reportError('File receiver socket error', e),
      );
      notifyListeners();
    } catch (e) {
      _reportError('Could not start the file receiver', e);
    }
  }

  void _handleIncomingConnection(Socket socket) {
    List<int> buffer = [];
    bool headerReceived = false;
    Map<String, dynamic>? metadata;
    IOSink? fileSink;
    int expectedFileSize = 0;
    int receivedBytes = 0;
    TransferItem? transferItem;
    DateTime lastSpeedCheck = DateTime.now();
    int lastCheckBytes = 0;

    // Build SHA-256 incrementally
    Digest? calculatedDigest;
    final shaSink = sha256.startChunkedConversion(
      ChunkedConversionSink<Digest>.withCallback((accumulated) {
        if (accumulated.isNotEmpty) calculatedDigest = accumulated.single;
      }),
    );

    bool approved = false; // tracks whether user accepted

    socket.listen(
      (chunk) async {
        // ── Phase 1: accumulate until we have the JSON header ──
        if (!headerReceived) {
          buffer.addAll(chunk);
          final nullIdx = buffer.indexOf(0);
          if (nullIdx == -1) return; // header not complete yet

          headerReceived = true;
          final headerBytes = buffer.sublist(0, nullIdx);
          final leftover = buffer.sublist(nullIdx + 1);
          buffer.clear();

          try {
            metadata =
                jsonDecode(utf8.decode(headerBytes)) as Map<String, dynamic>;

            final transferId = metadata!['transferId'] as String;
            final fileName = metadata!['fileName'] as String;
            expectedFileSize = (metadata!['fileSize'] as num).toInt();
            final remoteDevName =
                metadata!['senderName'] as String? ?? 'Remote Device';
            final providedPin = metadata!['pin'] as String? ?? '';
            final expectedSha = metadata!['checksum'] as String? ?? '';

            transferItem = TransferItem(
              id: transferId,
              fileName: fileName,
              fileSize: expectedFileSize,
              direction: TransferDirection.receive,
              remoteDeviceName: remoteDevName,
              status: TransferStatus.connecting,
              checksumSha256: expectedSha,
            );
            _transfers.insert(0, transferItem!);
            _activeTransferSockets[transferId] = socket;
            notifyListeners();

            // Ask user (or auto-accept if PIN matches)
            final prompt = IncomingTransferPrompt(
              transferId: transferId,
              senderName: remoteDevName,
              fileName: fileName,
              fileSize: expectedFileSize,
              pin: providedPin,
              pinMatches: providedPin == currentPin,
            );

            final accepted = await _askForApproval(prompt);
            approved = accepted;

            if (!accepted) {
              socket.write(jsonEncode({'status': 'REJECTED'}) + '\n');
              await socket.flush();
              transferItem!.status = TransferStatus.rejected;
              transferItem!.errorMessage = 'Rejected by recipient';
              notifyListeners();
              await socket.close();
              return;
            }

            // Prepare destination file
            final saveDir = await _getDownloadDirectory();
            final safeFileName = _getUniqueFileName(saveDir.path, fileName);
            final destFile = File(p.join(saveDir.path, safeFileName));
            fileSink = destFile.openWrite();
            transferItem!.savedPath = destFile.path;

            socket.write(jsonEncode({'status': 'ACCEPTED'}) + '\n');
            await socket.flush();
            transferItem!.status = TransferStatus.transferring;
            notifyListeners();

            // Feed leftover bytes already in buffer
            if (leftover.isNotEmpty) {
              receivedBytes += leftover.length;
              shaSink.add(leftover);
              fileSink!.add(leftover);
              transferItem!.transferredBytes = receivedBytes;
              notifyListeners();
            }
          } catch (err) {
            if (transferItem != null) {
              transferItem!.status = TransferStatus.failed;
              transferItem!.errorMessage = err.toString();
              notifyListeners();
            } else {
              _reportError('Incoming transfer failed', err);
            }
            socket.write(
              jsonEncode({'status': 'ERROR', 'msg': err.toString()}) + '\n',
            );
            await socket.flush();
            await socket.close();
          }
          return;
        }

        // ── Phase 2: stream file payload ──────────────────────
        if (!approved) return; // shouldn't happen but guard anyway

        if (_pausedTransferIds.contains(transferItem?.id)) return;

        receivedBytes += chunk.length;
        shaSink.add(chunk);
        fileSink?.add(chunk);

        if (transferItem != null) {
          transferItem!.transferredBytes = receivedBytes;

          final now = DateTime.now();
          final elapsedMs = now.difference(lastSpeedCheck).inMilliseconds;
          if (elapsedMs >= 400) {
            final bytesInInterval = receivedBytes - lastCheckBytes;
            transferItem!.speedBytesPerSec =
                (bytesInInterval / elapsedMs) * 1000;
            lastSpeedCheck = now;
            lastCheckBytes = receivedBytes;
            notifyListeners();
          }

          if (receivedBytes >= expectedFileSize) {
            await fileSink?.flush();
            await fileSink?.close();
            shaSink.close();

            final calculatedSha = calculatedDigest?.toString() ?? '';
            final expectedSha =
                metadata?['checksum'] as String? ?? '';

            final integrityOk = expectedSha.isEmpty ||
                calculatedSha == expectedSha;

            transferItem!.status = integrityOk
                ? TransferStatus.completed
                : TransferStatus.failed;
            if (!integrityOk) {
              transferItem!.errorMessage =
                  'Checksum verification failed — file may be corrupted.';
            }
            transferItem!.speedBytesPerSec = 0;
            notifyListeners();

            socket.write(
              jsonEncode({
                    'status': integrityOk ? 'SUCCESS' : 'FAILED',
                    'checksum': calculatedSha,
                  }) +
                  '\n',
            );
            await socket.flush();
            await socket.close();
          }
        }
      },
      onDone: () async {
        await fileSink?.close();
        if (transferItem != null &&
            transferItem!.status == TransferStatus.transferring) {
          transferItem!.status = TransferStatus.failed;
          transferItem!.errorMessage =
              'Connection closed before transfer completed.';
          notifyListeners();
        }
      },
      onError: (err) async {
        await fileSink?.close();
        if (transferItem != null) {
          transferItem!.status = TransferStatus.failed;
          transferItem!.errorMessage = err.toString();
          notifyListeners();
        }
      },
      cancelOnError: true,
    );
  }

  Future<bool> _askForApproval(IncomingTransferPrompt prompt) {
    final completer = Completer<bool>();
    prompt.completer = completer;
    _incomingTransferController.add(prompt);
    // Auto-reject after 30 s
    Timer(const Duration(seconds: 30), () {
      if (!completer.isCompleted) completer.complete(false);
    });
    return completer.future;
  }

  // ─────────────────────────────────────────────────────────
  // Sender – high-speed TCP streaming
  // ─────────────────────────────────────────────────────────
  Future<void> sendFiles({
    required DiscoveredDevice targetDevice,
    required List<File> files,
    String? pin,
  }) async {
    for (final file in files) {
      await _sendFile(targetDevice: targetDevice, file: file, pin: pin);
    }
  }

  Future<void> _sendFile({
    required DiscoveredDevice targetDevice,
    required File file,
    String? pin,
  }) async {
    if (!await file.exists()) {
      throw FileSystemException('File does not exist', file.path);
    }

    final fileName = p.basename(file.path);
    final fileSize = await file.length();
    final transferId =
        'tx_${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(9999)}';

    // Compute SHA-256 upfront for integrity verification
    final sha = await sha256.bind(file.openRead()).first;
    final checksum = sha.toString();

    final item = TransferItem(
      id: transferId,
      fileName: fileName,
      fileSize: fileSize,
      filePath: file.path,
      direction: TransferDirection.send,
      remoteDeviceName: targetDevice.name,
      status: TransferStatus.connecting,
      checksumSha256: checksum,
    );

    _transfers.insert(0, item);
    notifyListeners();

    Socket? socket;
    try {
      socket = await Socket.connect(
        targetDevice.ip,
        targetDevice.port,
        timeout: const Duration(seconds: 8),
      );
      _activeTransferSockets[transferId] = socket;

      // ── Send JSON header + null-byte delimiter ──
      final header = {
        'magic': protocolMagic,
        'transferId': transferId,
        'fileName': fileName,
        'fileSize': fileSize,
        'senderName': deviceName,
        'checksum': checksum,
        'pin': pin ?? targetDevice.pin,
      };
      socket.add(utf8.encode(jsonEncode(header)));
      socket.add([0]);
      await socket.flush();

      // ── Wait for receiver acceptance ──────────────────────
      item.status = TransferStatus.connecting;
      notifyListeners();

      final responseCompleter = Completer<bool>();
      final lineBuffer = StringBuffer();

      late StreamSubscription<List<int>> responseSub;
      responseSub = socket.listen(
        (data) {
          lineBuffer.write(utf8.decode(data, allowMalformed: true));
          final raw = lineBuffer.toString();
          if (raw.contains('\n')) {
            final line = raw.split('\n').first.trim();
            try {
              final resp = jsonDecode(line) as Map<String, dynamic>;
              if (!responseCompleter.isCompleted) {
                if (resp['status'] == 'ACCEPTED') {
                  responseCompleter.complete(true);
                } else {
                  item.errorMessage =
                      resp['msg'] ?? 'Recipient rejected the transfer';
                  responseCompleter.complete(false);
                }
              }
            } catch (_) {
              if (!responseCompleter.isCompleted) {
                item.errorMessage = 'Invalid response from recipient';
                responseCompleter.complete(false);
              }
            }
          }
        },
        onError: (Object err) {
          item.errorMessage = 'Connection error: $err';
          if (!responseCompleter.isCompleted) responseCompleter.complete(false);
        },
        cancelOnError: true,
      );

      final accepted = await responseCompleter.future.timeout(
        const Duration(seconds: 35),
        onTimeout: () {
          item.errorMessage = 'Timed out waiting for recipient approval.';
          return false;
        },
      );

      // Cancel the response listener so it doesn't interfere with sending
      await responseSub.cancel();

      if (!accepted) {
        item.status = item.errorMessage != null
            ? TransferStatus.rejected
            : TransferStatus.cancelled;
        notifyListeners();
        await socket.close();
        return;
      }

      // ── Stream the file ───────────────────────────────────
      item.status = TransferStatus.transferring;
      notifyListeners();

      int bytesSent = 0;
      DateTime lastSpeedCheck = DateTime.now();
      int lastCheckBytes = 0;

      await for (final chunk in file.openRead()) {
        // Handle pause
        while (_pausedTransferIds.contains(transferId)) {
          await Future.delayed(const Duration(milliseconds: 200));
          if (item.status == TransferStatus.cancelled) break;
        }
        if (item.status == TransferStatus.cancelled) {
          socket.destroy();
          _activeTransferSockets.remove(transferId);
          return;
        }

        socket.add(chunk);
        bytesSent += chunk.length;
        item.transferredBytes = bytesSent;

        final now = DateTime.now();
        final elapsed = now.difference(lastSpeedCheck).inMilliseconds;
        if (elapsed >= 350) {
          item.speedBytesPerSec =
              ((bytesSent - lastCheckBytes) / elapsed) * 1000;
          lastSpeedCheck = now;
          lastCheckBytes = bytesSent;
          notifyListeners();
        }
      }

      await socket.flush();
      item.transferredBytes = fileSize;
      item.status = TransferStatus.completed;
      item.speedBytesPerSec = 0;
      notifyListeners();
      await socket.close();
    } catch (e) {
      item.status = TransferStatus.failed;
      item.errorMessage = e.toString();
      item.speedBytesPerSec = 0;
      notifyListeners();
      socket?.destroy();
    } finally {
      _activeTransferSockets.remove(transferId);
    }
  }

  // ─────────────────────────────────────────────────────────
  // Transfer controls
  // ─────────────────────────────────────────────────────────
  void pauseTransfer(String id) {
    _pausedTransferIds.add(id);
    final item = _transfers.firstWhereOrNull((e) => e.id == id);
    if (item != null) {
      item.status = TransferStatus.paused;
      item.speedBytesPerSec = 0;
      notifyListeners();
    }
  }

  void resumeTransfer(String id) {
    _pausedTransferIds.remove(id);
    final item = _transfers.firstWhereOrNull((e) => e.id == id);
    if (item != null) {
      item.status = TransferStatus.transferring;
      notifyListeners();
    }
  }

  void cancelTransfer(String id) {
    _pausedTransferIds.remove(id);
    final item = _transfers.firstWhereOrNull((e) => e.id == id);
    if (item != null) {
      item.status = TransferStatus.cancelled;
    }
    _activeTransferSockets[id]?.destroy();
    _activeTransferSockets.remove(id);
    notifyListeners();
  }

  void clearHistory() {
    _transfers.removeWhere(
      (t) =>
          t.status == TransferStatus.completed ||
          t.status == TransferStatus.failed ||
          t.status == TransferStatus.cancelled ||
          t.status == TransferStatus.rejected,
    );
    notifyListeners();
  }

  // ─────────────────────────────────────────────────────────
  // Helpers
  // ─────────────────────────────────────────────────────────
  Future<Directory> _getDownloadDirectory() async {
    Directory? dir;
    if (Platform.isAndroid) {
      dir = Directory('/storage/emulated/0/Download/Tools');
      if (!await dir.exists()) {
        try {
          await dir.create(recursive: true);
        } catch (_) {
          dir = await getExternalStorageDirectory();
        }
      }
    } else {
      dir = await getApplicationDocumentsDirectory();
      final toolsDir = Directory(p.join(dir.path, 'ReceivedFiles'));
      if (!await toolsDir.exists()) await toolsDir.create(recursive: true);
      dir = toolsDir;
    }
    return dir!;
  }

  String _getUniqueFileName(String folderPath, String fileName) {
    final baseName = p.basenameWithoutExtension(fileName);
    final ext = p.extension(fileName);
    String finalPath = p.join(folderPath, fileName);
    int counter = 1;
    while (File(finalPath).existsSync()) {
      finalPath = p.join(folderPath, '$baseName($counter)$ext');
      counter++;
    }
    return p.basename(finalPath);
  }

  @override
  void dispose() {
    stopDiscovery();
    _serverSocket?.close();
    _incomingTransferController.close();
    _errorController.close();
    super.dispose();
  }
}

// ── Extension helpers ─────────────────────────────────────
extension _ListExt<T> on List<T> {
  T? firstWhereOrNull(bool Function(T) test) {
    for (final element in this) {
      if (test(element)) return element;
    }
    return null;
  }
}

// ─────────────────────────────────────────────────────────
// IncomingTransferPrompt
// ─────────────────────────────────────────────────────────
class IncomingTransferPrompt {
  final String transferId;
  final String senderName;
  final String fileName;
  final int fileSize;
  final String pin;
  final bool pinMatches;
  Completer<bool>? completer;

  IncomingTransferPrompt({
    required this.transferId,
    required this.senderName,
    required this.fileName,
    required this.fileSize,
    required this.pin,
    this.pinMatches = false,
  });

  String get formattedSize {
    if (fileSize < 1024) return '$fileSize B';
    if (fileSize < 1024 * 1024)
      return '${(fileSize / 1024).toStringAsFixed(1)} KB';
    if (fileSize < 1024 * 1024 * 1024)
      return '${(fileSize / (1024 * 1024)).toStringAsFixed(2)} MB';
    return '${(fileSize / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }
}
