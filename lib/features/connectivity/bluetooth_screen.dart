import 'dart:async';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import '../../core/widgets/app_toast.dart';
import '../../core/widgets/nexora_app_bar.dart';

class _ClassicDevice {
  final String name;
  final String address;
  final int rssi;
  final bool bonded;

  const _ClassicDevice({
    required this.name,
    required this.address,
    required this.rssi,
    required this.bonded,
  });
}

class BluetoothScreen extends StatefulWidget {
  const BluetoothScreen({super.key});

  @override
  State<BluetoothScreen> createState() => _BluetoothScreenState();
}

class _BluetoothScreenState extends State<BluetoothScreen> {
  static const _btChannel = MethodChannel('com.mostafanazar.nexora/bluetooth');
  static const _btEventChannel = EventChannel('com.mostafanazar.nexora/bluetooth_events');

  bool _isSupported = true;
  String? _unsupportedReason;
  BluetoothAdapterState _adapterState = BluetoothAdapterState.unknown;
  List<ScanResult> _scanResults = [];
  List<_ClassicDevice> _classicDevices = [];
  List<BluetoothDevice> _systemDevices = [];
  bool _isScanning = false;
  bool _isClassicScanning = false;
  BluetoothDevice? _connectedDevice;
  String? _systemConnectedAddress;
  List<BluetoothService> _discoveredServices = [];
  String? _connectingDeviceId;

  StreamSubscription<BluetoothAdapterState>? _adapterSubscription;
  StreamSubscription<List<ScanResult>>? _scanSubscription;
  StreamSubscription<bool>? _isScanningSubscription;
  StreamSubscription<dynamic>? _classicEventSubscription;

  @override
  void initState() {
    super.initState();
    _checkSupportAndInit();
  }

  Future<void> _checkSupportAndInit() async {
    // FlutterBluePlus supports Android, iOS, macOS, Linux, Web.
    // It does not support native Windows desktop out of the box.
    if (!kIsWeb && Platform.isWindows) {
      if (mounted) {
        setState(() {
          _isSupported = false;
          _unsupportedReason =
              'Bluetooth hardware scanning via flutter_blue_plus is designed for Mobile (Android & iOS), macOS, Linux, and Web.\n\nOn Windows Desktop, native BLE requires WinRT plugins or running the app on an Android device / emulator.';
        });
      }
      return;
    }

    try {
      final supported = await FlutterBluePlus.isSupported;
      if (!supported) {
        if (mounted) {
          setState(() {
            _isSupported = false;
            _unsupportedReason = 'Bluetooth is not supported on this device/hardware.';
          });
        }
        return;
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isSupported = false;
          _unsupportedReason = 'Bluetooth plugin error: $e\n\nIf you recently added the plugin, please do a full Restart (Stop & Run) instead of Hot Reload so native code is compiled.';
        });
      }
      return;
    }

    _initBluetooth();
  }

  void _initBluetooth() {
    try {
      // Monitor adapter state
      _adapterSubscription = FlutterBluePlus.adapterState.listen((state) {
        if (mounted) {
          setState(() => _adapterState = state);
        }
      }, onError: (e) {
        if (mounted) {
          setState(() {
            _isSupported = false;
            _unsupportedReason = 'Bluetooth initialization error: $e';
          });
        }
      });

      // Monitor scan results
      _scanSubscription = FlutterBluePlus.scanResults.listen((results) {
        if (mounted) {
          setState(() => _scanResults = results);
        }
      }, onError: (Object e) {
        if (mounted) {
          AppToast.error(context, 'Scan error: $e');
        }
      });

      // Monitor scanning state
      _isScanningSubscription = FlutterBluePlus.isScanning.listen((scanning) {
        if (mounted) {
          setState(() => _isScanning = scanning);
        }
      });

      // Monitor Bluetooth Classic discovery & bonding events on Android
      if (!kIsWeb && Platform.isAndroid) {
        _classicEventSubscription = _btEventChannel.receiveBroadcastStream().listen((event) {
          if (!mounted || event is! Map) return;
          final eventType = event['event'];
          if (eventType == 'device_found') {
            final address = (event['address'] as String?) ?? '';
            if (address.isEmpty) return;
            final name = (event['name'] as String?) ?? '';
            final rssi = (event['rssi'] as int?) ?? -100;
            final bonded = (event['bonded'] as bool?) ?? false;
            setState(() {
              final idx = _classicDevices.indexWhere((d) => d.address == address);
              if (idx >= 0) {
                final existing = _classicDevices[idx];
                _classicDevices[idx] = _ClassicDevice(
                  name: name.isNotEmpty ? name : existing.name,
                  address: address,
                  rssi: rssi == -100 ? existing.rssi : rssi,
                  bonded: bonded || existing.bonded,
                );
              } else {
                _classicDevices.add(
                  _ClassicDevice(name: name, address: address, rssi: rssi, bonded: bonded),
                );
              }
            });
          } else if (eventType == 'discovery_finished') {
            setState(() => _isClassicScanning = false);
          } else if (eventType == 'bond_state_changed') {
            final address = (event['address'] as String?) ?? '';
            final bondState = event['bondState'] as int?;
            if (bondState == 12) {
              // BluetoothDevice.BOND_BONDED == 12
              _markSystemConnected(address);
              _loadSystemDevices();
              AppToast.success(context, 'Device paired successfully');
            } else if (bondState == 10 &&
                _sameAddress(_connectingDeviceId, address)) {
              setState(() => _connectingDeviceId = null);
              AppToast.error(context, 'Pairing was cancelled or not accepted.');
            }
          } else if (eventType == 'acl_connected') {
            _markSystemConnected((event['address'] as String?) ?? '');
          } else if (eventType == 'acl_disconnected') {
            final address = (event['address'] as String?) ?? '';
            if (_sameAddress(_systemConnectedAddress, address)) {
              setState(() {
                _systemConnectedAddress = null;
                _connectedDevice = null;
                _discoveredServices = [];
              });
            }
          }
        });
      }

      _loadSystemDevices();
    } catch (e) {
      if (mounted) {
        setState(() {
          _isSupported = false;
          _unsupportedReason = 'Failed to initialize Bluetooth: $e';
        });
      }
    }
  }

  Future<void> _loadSystemDevices() async {
    try {
      final bonded = await FlutterBluePlus.bondedDevices;
      if (mounted) {
        setState(() => _systemDevices = bonded);
      }
    } catch (_) {}
  }

  Future<void> _startScan() async {
    if (_adapterState != BluetoothAdapterState.on) {
      AppToast.error(context, 'Please turn on Bluetooth first');
      return;
    }

    if (!kIsWeb && Platform.isAndroid) {
      try {
        final granted = await _btChannel.invokeMethod<bool>('requestPermissions') ?? false;
        if (!granted) {
          if (mounted) {
            AppToast.error(context, 'Bluetooth & Location permissions are required to scan for nearby devices');
          }
          return;
        }
      } catch (_) {}
    }

    try {
      setState(() {
        _classicDevices.clear();
      });
      _loadSystemDevices();

      if (!kIsWeb && Platform.isAndroid) {
        _btChannel.invokeMethod('startClassicDiscovery').then((started) {
          if (mounted && started == true) {
            setState(() => _isClassicScanning = true);
          }
        }).catchError((_) {});
      }

      await FlutterBluePlus.startScan(
        timeout: const Duration(seconds: 15),
        androidUsesFineLocation: true,
      );
    } catch (e) {
      if (mounted) {
        AppToast.error(context, 'Failed to start scan: $e');
      }
    }
  }

  Future<void> _stopScan() async {
    try {
      await FlutterBluePlus.stopScan();
      if (!kIsWeb && Platform.isAndroid) {
        await _btChannel.invokeMethod('stopClassicDiscovery');
        if (mounted) setState(() => _isClassicScanning = false);
      }
    } catch (e) {
      if (mounted) {
        AppToast.error(context, 'Failed to stop scan: $e');
      }
    }
  }

  Future<void> _pairClassicDevice(_ClassicDevice device) async {
    try {
      if (_isScanning || _isClassicScanning) {
        await _stopScan();
      }
      final res = await _btChannel.invokeMethod<String>('pairDevice', {'address': device.address});
      if (!mounted) return;
      if (res == 'already_bonded') {
        _markSystemConnected(device.address);
        AppToast.success(context, '${device.name.isNotEmpty ? device.name : device.address} is already paired');
        _loadSystemDevices();
      } else if (res == 'pairing_started') {
        AppToast.success(context, 'Pairing request sent to ${device.name.isNotEmpty ? device.name : device.address}');
      } else {
        AppToast.error(context, 'Could not initiate pairing');
      }
    } catch (e) {
      if (mounted) {
        AppToast.error(context, 'Pairing failed: $e');
      }
    }
  }

  Future<void> _turnOnBluetooth() async {
    try {
      await FlutterBluePlus.turnOn();
      if (mounted) {
        AppToast.success(context, 'Bluetooth requested to turn on');
      }
    } catch (e) {
      if (mounted) {
        AppToast.error(context, 'Could not turn on Bluetooth: $e');
      }
    }
  }

  Future<void> _connectToDevice(BluetoothDevice device) async {
    setState(() => _connectingDeviceId = device.remoteId.str);
    try {
      if (_isScanning) {
        await _stopScan();
      }

      // On Android this screen's Connect button is an OS-level Bluetooth
      // pairing request.  BLE/GATT is a separate, device-specific protocol
      // and must not be required just to pair with a nearby phone/device.
      if (!kIsWeb && Platform.isAndroid) {
        final result = await _btChannel.invokeMethod<String>('pairDevice', {
          'address': device.remoteId.str,
        });
        if (!mounted) return;
        if (result == 'already_bonded') {
          _markSystemConnected(device.remoteId.str);
          AppToast.success(context, 'Connected to ${_deviceName(device)}');
          return;
        }
        if (result == 'pairing_started') {
          // The system pairing dialog is now visible.  Completion is handled
          // by ACTION_BOND_STATE_CHANGED from the native event channel.
          return;
        }
        throw PlatformException(
          code: 'PAIR_FAILED',
          message: 'Could not initiate pairing.',
        );
      }

      await device.connect(timeout: const Duration(seconds: 15));
      final services = await device.discoverServices();

      if (mounted) {
        setState(() {
          _connectedDevice = device;
          _discoveredServices = services;
          _connectingDeviceId = null;
        });
        AppToast.success(context, 'Connected to ${device.platformName.isNotEmpty ? device.platformName : "Device"}');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _connectingDeviceId = null);
        final msg = e.toString().toLowerCase();
        if (msg.contains('timed out') || msg.contains('fbp-code: 1')) {
          AppToast.error(
            context,
            'Connection timed out. Make sure the device is nearby and ready to pair.',
          );
        } else {
          AppToast.error(context, 'Could not connect to this device.');
        }
      }
    }
  }

  bool _sameAddress(String? first, String? second) =>
      first != null && second != null && first.toUpperCase() == second.toUpperCase();

  String _deviceName(BluetoothDevice device) =>
      device.platformName.isNotEmpty ? device.platformName : 'Device';

  void _markSystemConnected(String address) {
    if (address.isEmpty || !mounted) return;
    final scanMatch = _scanResults.where(
      (result) => _sameAddress(result.device.remoteId.str, address),
    );
    setState(() {
      _systemConnectedAddress = address;
      _connectedDevice = scanMatch.isNotEmpty ? scanMatch.first.device : null;
      // Pairing is not a BLE/GATT session, so there are no GATT services to inspect.
      _discoveredServices = [];
      _connectingDeviceId = null;

      final classicIndex = _classicDevices.indexWhere(
        (device) => _sameAddress(device.address, address),
      );
      if (classicIndex >= 0) {
        final device = _classicDevices[classicIndex];
        _classicDevices[classicIndex] = _ClassicDevice(
          name: device.name,
          address: device.address,
          rssi: device.rssi,
          bonded: true,
        );
      }
    });
  }

  Future<void> _disconnectDevice(BluetoothDevice device) async {
    try {
      await device.disconnect();
      if (mounted) {
        setState(() {
          _connectedDevice = null;
          _discoveredServices = [];
        });
        AppToast.success(context, 'Disconnected');
      }
    } catch (e) {
      if (mounted) {
        AppToast.error(context, 'Disconnect failed: $e');
      }
    }
  }

  @override
  void dispose() {
    _adapterSubscription?.cancel();
    _scanSubscription?.cancel();
    _isScanningSubscription?.cancel();
    _classicEventSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isBtOn = _adapterState == BluetoothAdapterState.on;
    final scanning = _isScanning || _isClassicScanning;
    final bleIds = _scanResults.map((r) => r.device.remoteId.str.toUpperCase()).toSet();
    final uniqueClassic = _classicDevices
        .where((d) => !bleIds.contains(d.address.toUpperCase()))
        .toList();
    final sortedScanResults = List<ScanResult>.from(_scanResults)
      ..sort((a, b) {
        final aInfo = _resolveBleInfo(a);
        final bInfo = _resolveBleInfo(b);
        final tierCmp = aInfo.sortTier.compareTo(bInfo.sortTier);
        if (tierCmp != 0) return tierCmp;
        return b.rssi.compareTo(a.rssi);
      });
    final sortedClassic = List<_ClassicDevice>.from(uniqueClassic)
      ..sort((a, b) {
        final aNamed = a.name.isNotEmpty ? 0 : 1;
        final bNamed = b.name.isNotEmpty ? 0 : 1;
        if (aNamed != bNamed) return aNamed.compareTo(bNamed);
        return b.rssi.compareTo(a.rssi);
      });
    final totalDiscovered = sortedScanResults.length + sortedClassic.length;

    return Scaffold(
      backgroundColor: const Color(0xFF030712),
      appBar: NexoraAppBar(
        title: const Text(
          'Bluetooth & Specs',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        backgroundColor: const Color(0xFF0A192F),
        actions: [
          if (isBtOn)
            IconButton(
              icon: Icon(scanning ? Icons.stop_circle : Icons.refresh),
              tooltip: scanning ? 'Stop Scan' : 'Scan Devices',
              color: scanning ? Colors.redAccent : Colors.cyanAccent,
              onPressed: scanning ? _stopScan : _startScan,
            ),
        ],
      ),
      body: !_isSupported
          ? _buildUnsupportedView()
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
          // Bluetooth Status & Adapter Overview
          _buildAdapterStatusCard(isBtOn),
          const SizedBox(height: 16),

          // Connected Device Inspector (If connected)
          if (_connectedDevice != null) ...[
            _buildConnectedDeviceCard(_connectedDevice!),
            const SizedBox(height: 16),
          ],

          // Paired / Bonded Devices
          if (_systemDevices.isNotEmpty) ...[
            _buildSectionHeader('Paired / Bonded Devices (${_systemDevices.length})', Icons.link),
            const SizedBox(height: 8),
            ..._systemDevices.map((device) => _buildPairedDeviceTile(device)),
            const SizedBox(height: 16),
          ],

          // Scanned BLE & Classic Devices
          _buildSectionHeader(
            scanning
                ? 'Scanning for Nearby Devices...'
                : 'Discovered Nearby Devices ($totalDiscovered)',
            Icons.bluetooth_searching,
          ),
          const SizedBox(height: 8),

          if (!isBtOn)
            _buildWarningBox('Please enable Bluetooth above to scan for and connect to nearby devices.')
          else if (totalDiscovered == 0)
            _buildEmptyState()
          else ...[
            ...sortedClassic.where((d) => d.name.isNotEmpty).map((device) => _buildClassicDeviceCard(device)),
            ...sortedScanResults.map((result) => _buildScanResultCard(result)),
            ...sortedClassic.where((d) => d.name.isEmpty).map((device) => _buildClassicDeviceCard(device)),
          ],
        ],
      ),
    );
  }

  Widget _buildAdapterStatusCard(bool isBtOn) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF0D1B2A),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isBtOn ? Colors.blueAccent.withValues(alpha: 0.4) : Colors.redAccent.withValues(alpha: 0.4),
          width: 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: isBtOn ? Colors.blue.withValues(alpha: 0.2) : Colors.red.withValues(alpha: 0.2),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  isBtOn ? Icons.bluetooth : Icons.bluetooth_disabled,
                  color: isBtOn ? Colors.blueAccent : Colors.redAccent,
                  size: 28,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Bluetooth Controller State',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Status: ${_adapterState.name.toUpperCase()}',
                      style: TextStyle(
                        color: isBtOn ? Colors.greenAccent : Colors.orangeAccent,
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              if (!isBtOn)
                ElevatedButton(
                  onPressed: _turnOnBluetooth,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.blueAccent,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  ),
                  child: const Text('Turn ON', style: TextStyle(color: Colors.white)),
                ),
            ],
          ),
          const Divider(color: Colors.white12, height: 24),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _buildMetricItem('Scanner', _isScanning ? 'ACTIVE' : 'IDLE', _isScanning ? Colors.cyanAccent : Colors.white60),
              _buildMetricItem('Paired Count', '${_systemDevices.length}', Colors.purpleAccent),
              _buildMetricItem('Nearby Found', '${_scanResults.length}', Colors.greenAccent),
            ],
          ),
          const SizedBox(height: 12),
          if (isBtOn)
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _isScanning ? _stopScan : _startScan,
                icon: Icon(_isScanning ? Icons.stop : Icons.search),
                label: Text(_isScanning ? 'Stop Scanning' : 'Scan for Nearby BLE Devices'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _isScanning ? Colors.redAccent.withValues(alpha: 0.8) : const Color(0xFF1E3A8A),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildMetricItem(String label, String value, Color color) {
    return Column(
      children: [
        Text(value, style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 16)),
        const SizedBox(height: 2),
        Text(label, style: const TextStyle(color: Colors.white60, fontSize: 11)),
      ],
    );
  }

  Widget _buildSectionHeader(String title, IconData icon) {
    return Row(
      children: [
        Icon(icon, color: Colors.cyanAccent, size: 20),
        const SizedBox(width: 8),
        Text(
          title,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
            fontSize: 15,
          ),
        ),
      ],
    );
  }

  Widget _buildPairedDeviceTile(BluetoothDevice device) {
    final name = device.platformName.isNotEmpty ? device.platformName : 'Unknown / Hidden Device';
    final isConnected = _sameAddress(_systemConnectedAddress, device.remoteId.str);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white10),
      ),
      child: Row(
        children: [
          const Icon(Icons.devices, color: Colors.purpleAccent, size: 24),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 14),
                ),
                Text(
                  'ID: ${device.remoteId}',
                  style: const TextStyle(color: Colors.white38, fontSize: 11, fontFamily: 'monospace'),
                ),
              ],
            ),
          ),
          ElevatedButton(
            onPressed: _connectingDeviceId == device.remoteId.str
                ? null
                : () => isConnected ? _disconnectDevice(device) : _connectToDevice(device),
            style: ElevatedButton.styleFrom(
              backgroundColor: isConnected ? Colors.redAccent.withValues(alpha: 0.8) : Colors.purple,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            ),
            child: Text(
              _connectingDeviceId == device.remoteId.str
                  ? 'Connecting...'
                  : (isConnected ? 'Disconnect' : 'Connect'),
              style: const TextStyle(color: Colors.white, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  ({String name, int sortTier}) _resolveBleInfo(ScanResult r) {
    final classicMatch = _classicDevices.where(
      (device) => _sameAddress(device.address, r.device.remoteId.str),
    );
    final classicName = classicMatch.isNotEmpty ? classicMatch.first.name : '';
    if (r.device.platformName.isNotEmpty) {
      return (name: r.device.platformName, sortTier: 0);
    }
    if (r.advertisementData.advName.isNotEmpty) {
      return (name: r.advertisementData.advName, sortTier: 0);
    }
    if (classicName.isNotEmpty) {
      return (name: classicName, sortTier: 0);
    }

    final mfg = r.advertisementData.manufacturerData;
    if (mfg.isNotEmpty) {
      if (mfg.containsKey(0x004C)) {
        return (name: _describeAppleContinuity(mfg[0x004C]!), sortTier: 1);
      }
      const knownVendors = <int, String>{
        0x0075: 'Samsung BLE Device',
        0x00E0: 'Google BLE Device',
        0x0006: 'Microsoft BLE Device',
        0x038F: 'Xiaomi BLE Device',
        0x0157: 'Huawei BLE Device',
        0x0059: 'Nordic BLE Device',
        0x0046: 'MediaTek BLE Device',
        0x0057: 'Harman / JBL BLE Device',
        0x000A: 'Qualcomm BLE Device',
        0x000D: 'Texas Instruments BLE',
        0x000F: 'Broadcom BLE Device',
        0x0087: 'Garmin BLE Device',
        0x0131: 'Cypress BLE Device',
        0x02E5: 'Espressif BLE Device',
      };
      for (final companyId in mfg.keys) {
        final vendorName = knownVendors[companyId];
        if (vendorName != null) {
          return (name: vendorName, sortTier: 1);
        }
      }
      final firstId = mfg.keys.first.toRadixString(16).toUpperCase().padLeft(4, '0');
      return (name: 'BLE Device (0x$firstId)', sortTier: 1);
    }

    for (final uuid in r.advertisementData.serviceUuids) {
      final short = uuid.str.toLowerCase();
      if (short == 'fe2c') return (name: 'Google Fast Pair Device', sortTier: 1);
      if (short == 'fe9f') return (name: 'Google Nearby Device', sortTier: 1);
      if (short == 'fd6f') return (name: 'Exposure Notification Beacon', sortTier: 1);
      if (short == '1812') return (name: 'BLE HID (Keyboard / Mouse)', sortTier: 1);
      if (short == '180d') return (name: 'BLE Heart Rate Sensor', sortTier: 1);
    }

    return (name: 'Unnamed BLE Device', sortTier: 2);
  }

  String _describeAppleContinuity(List<int> payload) {
    if (payload.isEmpty) return 'Apple BLE Device';
    switch (payload[0]) {
      case 0x10:
        return 'Apple Device (iPhone / iPad / Mac)';
      case 0x07:
        return 'Apple Audio (AirPods / Beats)';
      case 0x09:
      case 0x0A:
        return 'Apple AirPlay Device';
      case 0x12:
        return 'Apple Find My / AirTag';
      case 0x05:
        return 'Apple AirDrop';
      case 0x0C:
        return 'Apple Handoff';
      case 0x02:
        return 'Apple iBeacon';
      case 0x0F:
        return 'Apple Nearby Action';
      default:
        return 'Apple BLE Device';
    }
  }

  Widget _buildScanResultCard(ScanResult r) {
    final resolved = _resolveBleInfo(r);
    final name = resolved.name;
    final rssi = r.rssi;
    final isConnected = _sameAddress(_systemConnectedAddress, r.device.remoteId.str);

    Color signalColor = Colors.greenAccent;
    if (rssi < -80) {
      signalColor = Colors.redAccent;
    } else if (rssi < -65) {
      signalColor = Colors.amberAccent;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF0B132B),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.cyanAccent.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.bluetooth, color: signalColor, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  name,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: signalColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '$rssi dBm',
                  style: TextStyle(color: signalColor, fontWeight: FontWeight.bold, fontSize: 11),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Address: ${r.device.remoteId}',
            style: const TextStyle(color: Colors.white54, fontSize: 12, fontFamily: 'monospace'),
          ),
          if (r.advertisementData.serviceUuids.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Services: ${r.advertisementData.serviceUuids.map((u) {
                final s = u.toString();
                return s.length > 8 ? s.substring(0, 8) : s;
              }).join(", ")}',
              style: const TextStyle(color: Colors.cyanAccent, fontSize: 11),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                r.advertisementData.connectable ? 'Connectable: YES' : 'Connectable: NO',
                style: TextStyle(
                  color: r.advertisementData.connectable ? Colors.greenAccent : Colors.white38,
                  fontSize: 12,
                ),
              ),
              if (r.advertisementData.connectable)
                ElevatedButton(
                  onPressed: _connectingDeviceId == r.device.remoteId.str
                      ? null
                      : () => isConnected ? _disconnectDevice(r.device) : _connectToDevice(r.device),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isConnected ? Colors.redAccent : const Color(0xFF0284C7),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  ),
                  child: Text(
                    _connectingDeviceId == r.device.remoteId.str
                        ? 'Connecting...'
                        : (isConnected ? 'Disconnect' : 'Connect'),
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildConnectedDeviceCard(BluetoothDevice device) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF042F2E),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.tealAccent, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.bluetooth_connected, color: Colors.tealAccent, size: 28),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Connected Hardware Device',
                      style: TextStyle(color: Colors.tealAccent, fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    Text(
                      device.platformName.isNotEmpty ? device.platformName : device.remoteId.toString(),
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close, color: Colors.redAccent),
                onPressed: () => _disconnectDevice(device),
                tooltip: 'Disconnect',
              ),
            ],
          ),
          const Divider(color: Colors.white12, height: 20),
          Text(
            'Discovered GATT Services (${_discoveredServices.length}):',
            style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.bold, fontSize: 13),
          ),
          const SizedBox(height: 6),
          if (_discoveredServices.isEmpty)
            const Text('No services discovered or still reading...', style: TextStyle(color: Colors.white38, fontSize: 12))
          else
            ..._discoveredServices.take(5).map(
                  (s) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2.0),
                    child: Text(
                      '• UUID: ${s.uuid.toString()} (${s.characteristics.length} chars)',
                      style: const TextStyle(color: Colors.tealAccent, fontFamily: 'monospace', fontSize: 11),
                    ),
                  ),
                ),
          const SizedBox(height: 14),
          ElevatedButton.icon(
            onPressed: () async {
              final result = await FilePicker.platform.pickFiles();
              final path = result?.files.single.path;
              if (path == null) return;
              try {
                await _btChannel.invokeMethod('sendFileToDevice', {
                  'address': device.remoteId.str,
                  'path': path,
                });
                if (mounted) {
                  AppToast.success(context, 'Sending ${result!.files.single.name}...');
                }
              } catch (e) {
                if (mounted) {
                  AppToast.error(context, 'Send failed: $e');
                }
              }
            },
            icon: const Icon(Icons.upload_file_rounded, color: Colors.black),
            label: const Text(
              'Send File via Bluetooth',
              style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.tealAccent,
              minimumSize: const Size.fromHeight(42),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUnsupportedView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: const Color(0xFF0F172A),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.amberAccent.withValues(alpha: 0.4)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.info_outline, color: Colors.amberAccent, size: 48),
              const SizedBox(height: 16),
              const Text(
                'Hardware Platform Notice',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                _unsupportedReason ?? 'Bluetooth plugin is not available on this platform.',
                style: const TextStyle(color: Colors.white70, fontSize: 14, height: 1.4),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              const Text(
                'Tip: If running on Android, please do a full app rebuild / restart (stop flutter and run again) so the new native plugin compiles.',
                style: TextStyle(color: Colors.cyanAccent, fontSize: 12),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Container(
      padding: const EdgeInsets.all(24),
      alignment: Alignment.center,
      child: Column(
        children: [
          Icon(
            _isScanning ? Icons.radar : Icons.bluetooth_searching,
            color: Colors.white24,
            size: 48,
          ),
          const SizedBox(height: 12),
          Text(
            _isScanning ? 'Scanning for nearby Bluetooth devices...' : 'No devices found yet. Tap "Scan" to discover.',
            style: const TextStyle(color: Colors.white54, fontSize: 14),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildWarningBox(String text) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.orange.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.orangeAccent.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          const Icon(Icons.warning_amber_rounded, color: Colors.orangeAccent),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(color: Colors.orangeAccent, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildClassicDeviceCard(_ClassicDevice device) {
    final name = device.name.isNotEmpty ? device.name : 'Unknown Classic Device';
    final isConnected = _sameAddress(_systemConnectedAddress, device.address);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF0D1B2A),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.cyanAccent.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.cyanAccent.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.bluetooth, color: Colors.cyanAccent, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        name,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.cyanAccent.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Text(
                        'Classic',
                        style: TextStyle(color: Colors.cyanAccent, fontSize: 10, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  '${device.address}  •  RSSI: ${device.rssi} dBm',
                  style: const TextStyle(color: Colors.white54, fontSize: 12),
                ),
              ],
            ),
          ),
          ElevatedButton(
            onPressed: isConnected ? null : () => _pairClassicDevice(device),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.cyanAccent.withValues(alpha: 0.2),
              foregroundColor: Colors.cyanAccent,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: Text(isConnected ? 'Connected' : (device.bonded ? 'Paired' : 'Pair')),
          ),
        ],
      ),
    );
  }
}
