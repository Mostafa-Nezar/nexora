import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_toast.dart';
import '../../core/widgets/nexora_app_bar.dart';
import 'models/transfer_models.dart';
import 'services/device_sharing_service.dart';

class DeviceSharingScreen extends StatefulWidget {
  const DeviceSharingScreen({super.key});

  @override
  State<DeviceSharingScreen> createState() => _DeviceSharingScreenState();
}

class _DeviceSharingScreenState extends State<DeviceSharingScreen>
    with TickerProviderStateMixin {
  late TabController _tabController;
  final DeviceSharingService _service = DeviceSharingService();
  final List<File> _selectedFiles = [];
  final Map<String, TransferStatus> _observedStatuses = {};
  StreamSubscription<String>? _errorSub;

  // Radar animation controllers
  late AnimationController _radarPulseController;
  late AnimationController _radarRotateController;
  late AnimationController _scanRingController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _service.addListener(_onServiceUpdate);
    _errorSub = _service.errors.listen((msg) {
      if (mounted) AppToast.error(context, msg);
    });
    _service.initialize();
    _service.incomingTransfers.listen(_handleIncomingTransfer);

    // Radar animations
    _radarPulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat();

    _radarRotateController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    )..repeat();

    _scanRingController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat();
  }

  void _onServiceUpdate() {
    if (!mounted) return;
    for (final transfer in _service.transfers) {
      final prev = _observedStatuses[transfer.id];
      if (prev == transfer.status) continue;
      _observedStatuses[transfer.id] = transfer.status;

      if (transfer.status == TransferStatus.completed) {
        AppToast.success(context, '✓ ${transfer.fileName} transfer complete.');
      } else if (transfer.status == TransferStatus.failed ||
          transfer.status == TransferStatus.rejected) {
        AppToast.error(
          context,
          transfer.errorMessage ?? '${transfer.fileName} transfer failed.',
        );
      }
    }
    setState(() {});
  }

  void _handleIncomingTransfer(IncomingTransferPrompt prompt) {
    if (!mounted) return;
    // Auto-jump to Transfers tab so user knows something is coming
    _tabController.animateTo(2);
    showModalBottomSheet(
      context: context,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: const Color(0xFF131D31),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => _IncomingTransferSheet(prompt: prompt),
    );
  }

  @override
  void dispose() {
    _service.removeListener(_onServiceUpdate);
    _errorSub?.cancel();
    _tabController.dispose();
    _radarPulseController.dispose();
    _radarRotateController.dispose();
    _scanRingController.dispose();
    super.dispose();
  }

  // ── File picking ───────────────────────────────────────────
  Future<void> _pickFiles() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        allowMultiple: true,
        type: FileType.any,
      );
      if (result != null) {
        final files = result.paths
            .whereType<String>()
            .map((path) => File(path))
            .toList();
        if (files.isEmpty) {
          if (mounted) {
            AppToast.error(context, 'Selected files have no valid paths.');
          }
          return;
        }
        if (!mounted) return;
        setState(() => _selectedFiles.addAll(files));
        AppToast.success(context, 'Selected ${files.length} file(s).');
      }
    } catch (e) {
      if (mounted) AppToast.error(context, 'Could not pick files: $e');
    }
  }

  Future<void> _sendToDevice(DiscoveredDevice device) async {
    if (_selectedFiles.isEmpty) {
      AppToast.error(context, 'Select at least one file before sending.');
      return;
    }
    final filesToSend = List<File>.from(_selectedFiles);
    setState(() => _selectedFiles.clear());
    _tabController.animateTo(2);
    try {
      await _service.sendFiles(targetDevice: device, files: filesToSend);
    } catch (error) {
      if (mounted) {
        AppToast.error(
          context,
          'Could not send files to ${device.name}: $error',
        );
      }
    }
  }

  void _clearHistory() {
    final prev = _service.transfers.length;
    _service.clearHistory();
    if (_service.transfers.length < prev) {
      AppToast.success(context, 'Finished transfers cleared.');
    } else {
      AppToast.error(context, 'No finished transfers to clear.');
    }
  }

  void _pauseTransfer(String id) {
    _service.pauseTransfer(id);
    AppToast.success(context, 'Transfer paused.');
  }

  void _resumeTransfer(String id) {
    _service.resumeTransfer(id);
    AppToast.success(context, 'Transfer resumed.');
  }

  void _cancelTransfer(String id) {
    _service.cancelTransfer(id);
    AppToast.success(context, 'Transfer cancelled.');
  }

  // ── QR / PIN dialog ────────────────────────────────────────
  void _showPairingDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'My QR Code & PIN',
          style: TextStyle(color: Colors.white),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
              ),
              child: QrImageView(
                data:
                    '${_service.deviceId}|${_service.currentLocalIp}|${DeviceSharingService.tcpTransferPort}|${_service.currentPin}',
                version: QrVersions.auto,
                size: 180,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'PIN: ${_service.currentPin}',
              style: const TextStyle(
                color: Color(0xFF38BDF8),
                fontSize: 26,
                fontWeight: FontWeight.bold,
                letterSpacing: 6,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${_service.currentLocalIp}:${DeviceSharingService.tcpTransferPort}',
              style:
                  const TextStyle(color: Colors.white54, fontSize: 13),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close',
                style: TextStyle(color: Color(0xFF38BDF8))),
          ),
        ],
      ),
    );
  }

  // ── Manual connect dialog ──────────────────────────────────
  void _showManualConnectDialog() {
    final ipCtrl = TextEditingController();
    final pinCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Connect by IP & PIN',
            style: TextStyle(color: Colors.white)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _dialogField(
              controller: ipCtrl,
              label: 'Target Device IP',
              hint: '192.168.1.50',
              inputType: TextInputType.number,
            ),
            const SizedBox(height: 12),
            _dialogField(
              controller: pinCtrl,
              label: 'Pairing PIN',
              hint: '4-digit PIN',
              inputType: TextInputType.number,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel',
                style: TextStyle(color: Colors.white60)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF38BDF8)),
            onPressed: () {
              final ip = ipCtrl.text.trim();
              final pin = pinCtrl.text.trim();
              if (ip.isEmpty) {
                AppToast.error(context, 'Enter the target device IP.');
                return;
              }
              final device = DiscoveredDevice(
                id: 'manual_${ip.hashCode}',
                name: 'Device ($ip)',
                platform: DevicePlatformType.unknown,
                ip: ip,
                port: DeviceSharingService.tcpTransferPort,
                lastSeen: DateTime.now(),
                pin: pin,
              );
              Navigator.pop(ctx);
              _sendToDevice(device);
            },
            child: const Text('Connect & Send',
                style: TextStyle(color: Colors.black)),
          ),
        ],
      ),
    );
  }

  Widget _dialogField({
    required TextEditingController controller,
    required String label,
    required String hint,
    TextInputType inputType = TextInputType.text,
  }) {
    return TextField(
      controller: controller,
      keyboardType: inputType,
      style: const TextStyle(color: Colors.white),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: Colors.white70),
        hintText: hint,
        hintStyle: const TextStyle(color: Colors.white30),
        filled: true,
        fillColor: const Color(0xFF0F172A),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Colors.white12),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Colors.white12),
        ),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════
  // BUILD
  // ══════════════════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: NexoraAppBar(
        backgroundColor: const Color(0xFF0C192E),
        title: Row(
          children: [
            AnimatedBuilder(
              animation: _radarPulseController,
              builder: (_, __) => Icon(
                Icons.wifi_tethering,
                color: Color.lerp(
                  const Color(0xFF38BDF8),
                  const Color(0xFF0EA5E9),
                  _radarPulseController.value,
                ),
              ),
            ),
            const SizedBox(width: 10),
            const Text(
              'Device Sharing',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 19),
            ),
          ],
        ),
        actions: [
          // Network status indicator
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: _NetworkStatusDot(
              isOnline: _service.isServerRunning,
              ip: _service.currentLocalIp,
            ),
          ),
          IconButton(
            icon: const Icon(Icons.qr_code, color: Colors.white),
            tooltip: 'My QR Code & PIN',
            onPressed: _showPairingDialog,
          ),
          IconButton(
            icon: const Icon(Icons.add_link, color: Colors.white),
            tooltip: 'Direct IP Connect',
            onPressed: _showManualConnectDialog,
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: const Color(0xFF38BDF8),
          indicatorWeight: 3,
          labelColor: const Color(0xFF38BDF8),
          unselectedLabelColor: const Color(0xFF94A3B8),
          tabs: [
            const Tab(icon: Icon(Icons.send_rounded), text: 'Send'),
            Tab(
              icon: _service.isScanning
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Color(0xFF38BDF8),
                      ),
                    )
                  : const Icon(Icons.devices_other),
              text: 'Nearby'
                  '${_service.nearbyDevices.isNotEmpty ? " (${_service.nearbyDevices.length})" : ""}',
            ),
            Tab(
              icon: Badge(
                isLabelVisible: _service.transfers.any(
                  (t) => t.status == TransferStatus.transferring,
                ),
                child: const Icon(Icons.swap_horiz_rounded),
              ),
              text: 'Transfers'
                  '${_service.transfers.isNotEmpty ? " (${_service.transfers.length})" : ""}',
            ),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildSendTab(),
          _buildNearbyTab(),
          _buildTransfersTab(),
        ],
      ),
    );
  }

  // ══════════════════════════════════════════════════════════
  // TAB 1 — SEND
  // ══════════════════════════════════════════════════════════
  Widget _buildSendTab() {
    return Column(
      children: [
        // Error banner
        if (_service.networkError.isNotEmpty)
          _NetworkErrorBanner(message: _service.networkError),

        // Action bar
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _pickFiles,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1E3A8A),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  icon: const Icon(Icons.add, color: Colors.white),
                  label: const Text(
                    'Select Files to Share',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
              if (_selectedFiles.isNotEmpty) ...[
                const SizedBox(width: 10),
                IconButton(
                  onPressed: () => setState(() => _selectedFiles.clear()),
                  icon: const Icon(Icons.clear_all, color: Colors.redAccent),
                  tooltip: 'Clear selection',
                ),
              ],
            ],
          ),
        ),

        // Selected files row
        if (_selectedFiles.isNotEmpty) ...[
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Selected (${_selectedFiles.length})',
                  style: const TextStyle(
                    color: Colors.white70,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  _formatTotalSize(_selectedFiles),
                  style: const TextStyle(
                    color: Color(0xFF38BDF8),
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 92,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: _selectedFiles.length,
              itemBuilder: (_, i) {
                final file = _selectedFiles[i];
                final name = file.path.split(Platform.pathSeparator).last;
                return _FileChip(
                  name: name,
                  icon: _getFileIcon(name),
                  onRemove: () => setState(() => _selectedFiles.removeAt(i)),
                );
              },
            ),
          ),
          const SizedBox(height: 10),
        ],

        // Send-to label
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Send to Nearby Device:',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                ),
              ),
              TextButton.icon(
                onPressed: _service.triggerScan,
                icon: const Icon(Icons.radar, color: Color(0xFF38BDF8), size: 18),
                label: const Text('Scan',
                    style: TextStyle(color: Color(0xFF38BDF8))),
              ),
            ],
          ),
        ),

        // Devices list
        Expanded(
          child: _service.nearbyDevices.isEmpty
              ? _buildSendEmptyState()
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: _service.nearbyDevices.length,
                  itemBuilder: (_, i) {
                    final dev = _service.nearbyDevices[i];
                    return _DeviceCard(
                      device: dev,
                      trailingLabel: 'Send',
                      trailingColor: const Color(0xFF10B981),
                      enabled: _selectedFiles.isNotEmpty,
                      onTap: () => _sendToDevice(dev),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildSendEmptyState() {
    if (_service.isScanning) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _RadarAnimation(controller: _radarRotateController),
            const SizedBox(height: 24),
            const Text(
              'Scanning nearby devices...',
              style: TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Make sure the other device has this app open\non the Device Sharing screen.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
            ),
          ],
        ),
      );
    }
    return _buildEmptyState(
      icon: Icons.radar,
      title: 'No devices found',
      subtitle:
          'Tap Scan to search, or use Direct IP Connect to connect manually.',
      action: TextButton.icon(
        onPressed: _service.triggerScan,
        icon: const Icon(Icons.radar, color: Color(0xFF38BDF8)),
        label: const Text('Scan Now', style: TextStyle(color: Color(0xFF38BDF8))),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════
  // TAB 2 — NEARBY DEVICES
  // ══════════════════════════════════════════════════════════
  Widget _buildNearbyTab() {
    return Column(
      children: [
        if (_service.networkError.isNotEmpty)
          _NetworkErrorBanner(message: _service.networkError),

        // ── My device card ──────────────────────────────────
        _MyDeviceCard(service: _service, onQrTap: _showPairingDialog),

        // ── Radar + scan header ─────────────────────────────
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  if (_service.isScanning) ...[
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Color(0xFF38BDF8),
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Text(
                      'Scanning...',
                      style: TextStyle(
                        color: Color(0xFF38BDF8),
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                      ),
                    ),
                  ] else
                    Text(
                      'Nearby Devices (${_service.nearbyDevices.length})',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                ],
              ),
              TextButton.icon(
                onPressed: _service.triggerScan,
                icon: const Icon(Icons.radar, color: Color(0xFF38BDF8), size: 18),
                label: const Text('Rescan',
                    style: TextStyle(color: Color(0xFF38BDF8))),
              ),
            ],
          ),
        ),

        // ── Devices or radar empty state ────────────────────
        Expanded(
          child: _service.nearbyDevices.isEmpty
              ? _buildNearbyEmptyState()
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: _service.nearbyDevices.length,
                  itemBuilder: (_, i) {
                    final dev = _service.nearbyDevices[i];
                    return _DeviceCard(
                      device: dev,
                      trailingLabel: 'Share',
                      trailingColor: const Color(0xFF38BDF8),
                      enabled: true,
                      onTap: () async {
                        await _pickFiles();
                        if (_selectedFiles.isNotEmpty) {
                          _sendToDevice(dev);
                        }
                      },
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildNearbyEmptyState() {
    if (_service.isScanning) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _RadarAnimation(controller: _radarRotateController),
            const SizedBox(height: 24),
            const Text(
              'Scanning for nearby devices...',
              style: TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Sending discovery beacons over the local network.\nMake sure both devices are on the same Wi-Fi.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
            ),
          ],
        ),
      );
    }
    return _buildEmptyState(
      icon: Icons.cell_tower,
      title: 'No devices found nearby',
      subtitle:
          'Make sure the other device is on the same Wi-Fi or Hotspot and has this app open.',
      action: TextButton.icon(
        onPressed: _service.triggerScan,
        icon: const Icon(Icons.radar, color: Color(0xFF38BDF8)),
        label: const Text('Scan Again', style: TextStyle(color: Color(0xFF38BDF8))),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════
  // TAB 3 — TRANSFERS
  // ══════════════════════════════════════════════════════════
  Widget _buildTransfersTab() {
    if (_service.transfers.isEmpty) {
      return _buildEmptyState(
        icon: Icons.swap_horiz_rounded,
        title: 'No transfers yet',
        subtitle:
            'Files you send or receive will appear here with live progress and speed.',
      );
    }

    final active = _service.transfers
        .where((t) =>
            t.status == TransferStatus.transferring ||
            t.status == TransferStatus.paused ||
            t.status == TransferStatus.connecting)
        .toList();
    final history = _service.transfers
        .where((t) =>
            t.status == TransferStatus.completed ||
            t.status == TransferStatus.failed ||
            t.status == TransferStatus.cancelled ||
            t.status == TransferStatus.rejected)
        .toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '${active.isNotEmpty ? "${active.length} Active" : ""}${active.isNotEmpty && history.isNotEmpty ? " • " : ""}${history.isNotEmpty ? "${history.length} Done" : ""}',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
              if (history.isNotEmpty)
                TextButton(
                  onPressed: _clearHistory,
                  child: const Text('Clear Done',
                      style: TextStyle(color: Color(0xFF94A3B8))),
                ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: _service.transfers.length,
            itemBuilder: (_, i) =>
                _buildTransferCard(_service.transfers[i]),
          ),
        ),
      ],
    );
  }

  Widget _buildTransferCard(TransferItem item) {
    final Color statusColor;
    final IconData statusIcon;

    switch (item.status) {
      case TransferStatus.completed:
        statusColor = const Color(0xFF10B981);
        statusIcon = Icons.check_circle_rounded;
        break;
      case TransferStatus.transferring:
        statusColor = const Color(0xFF38BDF8);
        statusIcon = Icons.sync_rounded;
        break;
      case TransferStatus.connecting:
        statusColor = const Color(0xFF60A5FA);
        statusIcon = Icons.link;
        break;
      case TransferStatus.paused:
        statusColor = const Color(0xFFF59E0B);
        statusIcon = Icons.pause_circle_filled_rounded;
        break;
      case TransferStatus.failed:
      case TransferStatus.rejected:
        statusColor = Colors.redAccent;
        statusIcon = Icons.error_rounded;
        break;
      case TransferStatus.cancelled:
        statusColor = const Color(0xFF64748B);
        statusIcon = Icons.cancel_rounded;
        break;
      default:
        statusColor = const Color(0xFF94A3B8);
        statusIcon = Icons.hourglass_top_rounded;
    }

    final isSending = item.direction == TransferDirection.send;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF131D31),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: statusColor.withOpacity(0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // Animated icon for active transfers
              item.status == TransferStatus.transferring
                  ? AnimatedBuilder(
                      animation: _radarPulseController,
                      builder: (_, __) => CircleAvatar(
                        backgroundColor: statusColor
                            .withOpacity(0.1 + 0.1 * _radarPulseController.value),
                        child: Icon(statusIcon, color: statusColor, size: 20),
                      ),
                    )
                  : CircleAvatar(
                      backgroundColor: statusColor.withOpacity(0.15),
                      child: Icon(statusIcon, color: statusColor, size: 20),
                    ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.fileName,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${isSending ? "→ To" : "← From"} ${item.remoteDeviceName}  •  ${item.formattedSize}',
                      style: const TextStyle(
                        color: Color(0xFF94A3B8),
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              // Controls
              if (item.status == TransferStatus.transferring) ...[
                _IconBtn(
                  icon: Icons.pause,
                  color: Colors.orangeAccent,
                  onPressed: () => _pauseTransfer(item.id),
                ),
                _IconBtn(
                  icon: Icons.close,
                  color: Colors.redAccent,
                  onPressed: () => _cancelTransfer(item.id),
                ),
              ] else if (item.status == TransferStatus.paused) ...[
                _IconBtn(
                  icon: Icons.play_arrow,
                  color: const Color(0xFF10B981),
                  onPressed: () => _resumeTransfer(item.id),
                ),
                _IconBtn(
                  icon: Icons.close,
                  color: Colors.redAccent,
                  onPressed: () => _cancelTransfer(item.id),
                ),
              ],
            ],
          ),

          // Progress bar
          if (item.status == TransferStatus.transferring ||
              item.status == TransferStatus.paused) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: item.progress,
                minHeight: 6,
                backgroundColor: Colors.white10,
                valueColor: AlwaysStoppedAnimation<Color>(statusColor),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '${(item.progress * 100).toStringAsFixed(1)}%  •  ${item.formattedSpeed}',
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  'ETA ${item.formattedTimeRemaining}',
                  style: const TextStyle(
                    color: Color(0xFF94A3B8),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ] else if (item.status == TransferStatus.connecting) ...[
            const SizedBox(height: 8),
            const Row(
              children: [
                SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Color(0xFF60A5FA),
                  ),
                ),
                SizedBox(width: 8),
                Text(
                  'Waiting for recipient to accept...',
                  style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                ),
              ],
            ),
          ] else if (item.status == TransferStatus.completed) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                const Icon(Icons.verified_rounded,
                    color: Color(0xFF10B981), size: 14),
                const SizedBox(width: 4),
                const Text(
                  'Transfer complete  •  SHA-256 verified',
                  style: TextStyle(color: Color(0xFF10B981), fontSize: 11),
                ),
              ],
            ),
            if (item.savedPath != null) ...[
              const SizedBox(height: 2),
              Text(
                'Saved to ${item.savedPath}',
                style: const TextStyle(
                    color: Color(0xFF64748B), fontSize: 10),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ] else if (item.errorMessage != null) ...[
            const SizedBox(height: 6),
            Text(
              item.errorMessage!,
              style: const TextStyle(color: Colors.redAccent, fontSize: 11),
            ),
          ],
        ],
      ),
    );
  }

  // ── Shared empty state ─────────────────────────────────────
  Widget _buildEmptyState({
    required IconData icon,
    required String title,
    required String subtitle,
    Widget? action,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 64, color: Colors.white12),
            const SizedBox(height: 16),
            Text(
              title,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              subtitle,
              style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
              textAlign: TextAlign.center,
            ),
            if (action != null) ...[
              const SizedBox(height: 16),
              action,
            ],
          ],
        ),
      ),
    );
  }

  // ── Utils ──────────────────────────────────────────────────
  IconData _getFileIcon(String fileName) {
    final ext = fileName.contains('.')
        ? fileName.split('.').last.toLowerCase()
        : '';
    switch (ext) {
      case 'jpg':
      case 'jpeg':
      case 'png':
      case 'gif':
      case 'webp':
      case 'heic':
        return Icons.image_rounded;
      case 'mp4':
      case 'mkv':
      case 'mov':
      case 'avi':
      case 'webm':
        return Icons.movie_rounded;
      case 'mp3':
      case 'wav':
      case 'm4a':
      case 'flac':
        return Icons.audio_file_rounded;
      case 'pdf':
        return Icons.picture_as_pdf_rounded;
      case 'zip':
      case 'rar':
      case '7z':
      case 'tar':
      case 'gz':
        return Icons.folder_zip_rounded;
      case 'apk':
        return Icons.android_rounded;
      case 'doc':
      case 'docx':
        return Icons.description_rounded;
      case 'xls':
      case 'xlsx':
        return Icons.table_chart_rounded;
      case 'ppt':
      case 'pptx':
        return Icons.slideshow_rounded;
      default:
        return Icons.insert_drive_file_rounded;
    }
  }

  String _formatTotalSize(List<File> files) {
    int total = 0;
    for (final f in files) {
      try {
        total += f.lengthSync();
      } catch (_) {}
    }
    if (total < 1024) return '$total B';
    if (total < 1024 * 1024)
      return '${(total / 1024).toStringAsFixed(1)} KB';
    if (total < 1024 * 1024 * 1024)
      return '${(total / (1024 * 1024)).toStringAsFixed(2)} MB';
    return '${(total / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }
}

// ═══════════════════════════════════════════════════════════
// HELPER WIDGETS
// ═══════════════════════════════════════════════════════════

// Radar animation widget
class _RadarAnimation extends StatelessWidget {
  final AnimationController controller;
  const _RadarAnimation({required this.controller});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 160,
      height: 160,
      child: AnimatedBuilder(
        animation: controller,
        builder: (_, __) => CustomPaint(
          painter: _RadarPainter(controller.value),
        ),
      ),
    );
  }
}

class _RadarPainter extends CustomPainter {
  final double sweep;
  _RadarPainter(this.sweep);

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;

    // Concentric rings
    final ringPaint = Paint()
      ..color = const Color(0xFF38BDF8).withOpacity(0.15)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final r in [radius * 0.33, radius * 0.66, radius]) {
      canvas.drawCircle(center, r, ringPaint);
    }

    // Sweep arc
    final sweepPaint = Paint()
      ..shader = SweepGradient(
        startAngle: 0,
        endAngle: pi / 2,
        colors: [
          const Color(0xFF38BDF8).withOpacity(0.0),
          const Color(0xFF38BDF8).withOpacity(0.5),
        ],
        transform: GradientRotation(sweep * 2 * pi - pi / 2),
      ).createShader(Rect.fromCircle(center: center, radius: radius))
      ..style = PaintingStyle.fill;

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      sweep * 2 * pi - pi / 2 - pi / 2,
      pi / 2,
      true,
      sweepPaint,
    );

    // Rotating line
    final linePaint = Paint()
      ..color = const Color(0xFF38BDF8).withOpacity(0.8)
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    final angle = sweep * 2 * pi - pi / 2;
    canvas.drawLine(
      center,
      Offset(center.dx + cos(angle) * radius,
          center.dy + sin(angle) * radius),
      linePaint,
    );

    // Center dot
    canvas.drawCircle(
      center,
      4,
      Paint()..color = const Color(0xFF38BDF8),
    );
  }

  @override
  bool shouldRepaint(_RadarPainter old) => old.sweep != sweep;
}

// Network status dot
class _NetworkStatusDot extends StatelessWidget {
  final bool isOnline;
  final String ip;
  const _NetworkStatusDot({required this.isOnline, required this.ip});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: isOnline ? 'Receiving on $ip' : 'Server offline',
      child: Container(
        width: 10,
        height: 10,
        margin: const EdgeInsets.symmetric(vertical: 16),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: isOnline
              ? const Color(0xFF10B981)
              : const Color(0xFF64748B),
          boxShadow: isOnline
              ? [
                  BoxShadow(
                    color: const Color(0xFF10B981).withOpacity(0.5),
                    blurRadius: 6,
                    spreadRadius: 1,
                  )
                ]
              : null,
        ),
      ),
    );
  }
}

// Network error banner
class _NetworkErrorBanner extends StatelessWidget {
  final String message;
  const _NetworkErrorBanner({required this.message});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      color: Colors.redAccent.withOpacity(0.15),
      child: Row(
        children: [
          const Icon(Icons.warning_rounded, color: Colors.redAccent, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(color: Colors.redAccent, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

// My device card (shown at top of Nearby tab)
class _MyDeviceCard extends StatelessWidget {
  final DeviceSharingService service;
  final VoidCallback onQrTap;
  const _MyDeviceCard({required this.service, required this.onQrTap});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0F2B48), Color(0xFF0B192C)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: service.isServerRunning
              ? const Color(0xFF38BDF8).withOpacity(0.4)
              : Colors.white12,
        ),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 24,
            backgroundColor: const Color(0xFF38BDF8).withOpacity(0.15),
            child: const Icon(
              Icons.wifi_tethering,
              color: Color(0xFF38BDF8),
              size: 26,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  service.deviceName,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: service.isServerRunning
                            ? const Color(0xFF10B981)
                            : Colors.redAccent,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      service.isServerRunning
                          ? 'Ready to receive  •  ${service.currentLocalIp}'
                          : 'Server offline',
                      style: const TextStyle(
                        color: Color(0xFF38BDF8),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
                Text(
                  'PIN: ${service.currentPin}',
                  style: const TextStyle(color: Colors.white54, fontSize: 12),
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.qr_code_rounded, color: Colors.white70),
            onPressed: onQrTap,
            tooltip: 'Show QR code',
          ),
        ],
      ),
    );
  }
}

// Device list card
class _DeviceCard extends StatelessWidget {
  final DiscoveredDevice device;
  final String trailingLabel;
  final Color trailingColor;
  final bool enabled;
  final VoidCallback onTap;

  const _DeviceCard({
    required this.device,
    required this.trailingLabel,
    required this.trailingColor,
    required this.enabled,
    required this.onTap,
  });

  IconData _platformIcon(DevicePlatformType type) {
    switch (type) {
      case DevicePlatformType.android:
        return Icons.phone_android_rounded;
      case DevicePlatformType.ios:
        return Icons.phone_iphone_rounded;
      case DevicePlatformType.windows:
        return Icons.desktop_windows_rounded;
      case DevicePlatformType.macos:
        return Icons.laptop_mac_rounded;
      default:
        return Icons.devices_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      color: const Color(0xFF131D31),
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ListTile(
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        leading: CircleAvatar(
          backgroundColor: const Color(0xFF1E3A8A),
          child: Icon(_platformIcon(device.platform),
              color: const Color(0xFF60A5FA)),
        ),
        title: Text(
          device.name,
          style: const TextStyle(
              color: Colors.white, fontWeight: FontWeight.bold),
        ),
        subtitle: Text(
          '${device.platform.name.toUpperCase()}  •  ${device.ip}',
          style:
              const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
        ),
        trailing: ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor:
                enabled ? trailingColor : const Color(0xFF334155),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10)),
            padding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          ),
          onPressed: enabled ? onTap : null,
          child: Text(
            trailingLabel,
            style: TextStyle(
              color: enabled ? Colors.white : Colors.white38,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ),
    );
  }
}

// File chip
class _FileChip extends StatelessWidget {
  final String name;
  final IconData icon;
  final VoidCallback onRemove;
  const _FileChip(
      {required this.name, required this.icon, required this.onRemove});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 130,
      margin: const EdgeInsets.only(right: 10),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Icon(icon, color: const Color(0xFF38BDF8), size: 22),
              GestureDetector(
                onTap: onRemove,
                child: const Icon(Icons.close,
                    size: 16, color: Colors.white54),
              ),
            ],
          ),
          Text(
            name,
            style: const TextStyle(color: Colors.white, fontSize: 11),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

// Icon button helper
class _IconBtn extends StatelessWidget {
  final IconData icon;
  final Color color;
  final VoidCallback onPressed;
  const _IconBtn(
      {required this.icon, required this.color, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: Icon(icon, color: color, size: 20),
      onPressed: onPressed,
      visualDensity: VisualDensity.compact,
    );
  }
}

// ═══════════════════════════════════════════════════════════
// Incoming Transfer Bottom Sheet (stateful to handle PIN UI)
// ═══════════════════════════════════════════════════════════
class _IncomingTransferSheet extends StatelessWidget {
  final IncomingTransferPrompt prompt;
  const _IncomingTransferSheet({required this.prompt});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 24,
        right: 24,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Handle
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.white24,
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          const SizedBox(height: 20),

          // Icon
          CircleAvatar(
            radius: 32,
            backgroundColor: const Color(0xFF1E3A8A),
            child: const Icon(
              Icons.download_rounded,
              color: Color(0xFF60A5FA),
              size: 34,
            ),
          ),
          const SizedBox(height: 14),

          const Text(
            'Incoming File Transfer',
            style: TextStyle(
              color: Colors.white,
              fontSize: 19,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${prompt.senderName} wants to send you a file',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 14),
          ),

          // PIN badge
          if (prompt.pinMatches) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFF10B981).withOpacity(0.15),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                    color: const Color(0xFF10B981).withOpacity(0.4)),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.verified, color: Color(0xFF10B981), size: 14),
                  SizedBox(width: 4),
                  Text(
                    'PIN verified',
                    style:
                        TextStyle(color: Color(0xFF10B981), fontSize: 12),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),

          // File info
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: const Color(0xFF0F172A),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white10),
            ),
            child: Row(
              children: [
                const Icon(Icons.insert_drive_file_rounded,
                    color: Color(0xFF38BDF8)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        prompt.fileName,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        prompt.formattedSize,
                        style: const TextStyle(
                          color: Color(0xFF94A3B8),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Action buttons
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.redAccent,
                    side: const BorderSide(color: Colors.redAccent),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () {
                    prompt.completer?.complete(false);
                    Navigator.pop(context);
                  },
                  child: const Text('Decline',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () {
                    prompt.completer?.complete(true);
                    Navigator.pop(context);
                  },
                  child: const Text('Accept',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
