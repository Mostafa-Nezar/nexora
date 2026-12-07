import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:battery_plus/battery_plus.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_toast.dart';
import '../../core/widgets/nexora_app_bar.dart';

class DeviceHealthScreen extends StatefulWidget {
  const DeviceHealthScreen({super.key});

  @override
  State<DeviceHealthScreen> createState() => _DeviceHealthScreenState();
}

class _DeviceHealthScreenState extends State<DeviceHealthScreen> {
  bool _isLoading = true;
  int _batteryLevel = 0;
  BatteryState _batteryState = BatteryState.unknown;
  List<ConnectivityResult> _connectivity = [ConnectivityResult.none];
  Map<String, dynamic> _deviceInfo = {};

  @override
  void initState() {
    super.initState();
    _runDiagnostics();
  }

  Future<void> _runDiagnostics() async {
    setState(() => _isLoading = true);
    try {
      final battery = Battery();
      final level = await battery.batteryLevel;
      final state = await battery.batteryState;
      final conn = await Connectivity().checkConnectivity();

      final devicePlugin = DeviceInfoPlugin();
      Map<String, dynamic> info = {};
      if (Platform.isAndroid) {
        final android = await devicePlugin.androidInfo;
        info = {
          'Brand': android.brand,
          'Model': android.model,
          'Android Version': android.version.release,
          'SDK': android.version.sdkInt,
          'Hardware': android.hardware,
          'Physical Device': android.isPhysicalDevice,
        };
      } else {
        final base = await devicePlugin.deviceInfo;
        info = base.data;
      }

      if (mounted) {
        setState(() {
          _batteryLevel = level;
          _batteryState = state;
          _connectivity = conn;
          _deviceInfo = info;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        AppToast.error(context, 'Diagnostics failed: $e');
      }
    }
  }

  Map<String, dynamic> _buildReportMap() {
    return {
      'generatedAt': DateTime.now().toIso8601String(),
      'battery': {
        'level': '$_batteryLevel%',
        'state': _batteryState.name,
      },
      'network': _connectivity.map((e) => e.name).toList(),
      'device': _deviceInfo,
    };
  }

  Future<void> _saveReport({required bool asJson}) async {
    try {
      Directory dir = Directory('/storage/emulated/0/Download/nexora');
      try {
        if (!await dir.exists()) await dir.create(recursive: true);
      } catch (_) {
        dir = await getApplicationDocumentsDirectory();
      }

      final ext = asJson ? 'json' : 'txt';
      final fileName = 'nexora_health_${DateTime.now().millisecondsSinceEpoch}.$ext';
      final file = File('${dir.path}/$fileName');

      final report = _buildReportMap();
      final content = asJson
          ? const JsonEncoder.withIndent('  ').convert(report)
          : [
              '=== NEXORA DEVICE HEALTH REPORT ===',
              'Generated: ${report['generatedAt']}',
              '',
              '[Battery]',
              'Level: $_batteryLevel%',
              'State: ${_batteryState.name}',
              '',
              '[Network]',
              'Connections: ${_connectivity.map((e) => e.name).join(', ')}',
              '',
              '[Device]',
              ..._deviceInfo.entries.map((e) => '${e.key}: ${e.value}'),
            ].join('\n');

      await file.writeAsString(content);
      if (mounted) {
        AppToast.success(context, 'Saved to Download/nexora/$fileName');
      }
    } catch (e) {
      if (mounted) AppToast.error(context, 'Failed to save report: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: NexoraAppBar(
        title: const Text('Device Health Report', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        backgroundColor: AppColors.background,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, color: Color(0xFF10B981)),
            onPressed: _runDiagnostics,
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: Color(0xFF10B981)))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _buildSection(
                  title: 'Battery & Power',
                  icon: Icons.battery_charging_full,
                  color: const Color(0xFF10B981),
                  rows: {
                    'Level': '$_batteryLevel%',
                    'State': _batteryState.name.toUpperCase(),
                  },
                ),
                const SizedBox(height: 14),
                _buildSection(
                  title: 'Network Status',
                  icon: Icons.wifi,
                  color: Colors.cyanAccent,
                  rows: {
                    'Active Interfaces': _connectivity.map((e) => e.name.toUpperCase()).join(', '),
                  },
                ),
                const SizedBox(height: 14),
                _buildSection(
                  title: 'Hardware & OS',
                  icon: Icons.memory,
                  color: Colors.amberAccent,
                  rows: _deviceInfo.map((k, v) => MapEntry(k, '$v')),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () => _saveReport(asJson: false),
                        icon: const Icon(Icons.save_alt, color: Colors.black),
                        label: const Text('Save TXT', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF10B981),
                          minimumSize: const Size.fromHeight(46),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _saveReport(asJson: true),
                        icon: const Icon(Icons.code, color: Color(0xFF10B981)),
                        label: const Text('Save JSON', style: TextStyle(color: Color(0xFF10B981), fontWeight: FontWeight.bold)),
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: Color(0xFF10B981)),
                          minimumSize: const Size.fromHeight(46),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ElevatedButton.icon(
                  onPressed: () {
                    final text = const JsonEncoder.withIndent('  ').convert(_buildReportMap());
                    Share.share(text, subject: 'Nexora Device Health Report');
                  },
                  icon: const Icon(Icons.share, color: Colors.white),
                  label: const Text('Share Report', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1E293B),
                    minimumSize: const Size.fromHeight(46),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildSection({
    required String title,
    required IconData icon,
    required Color color,
    required Map<String, String> rows,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF0B1120),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 22),
              const SizedBox(width: 10),
              Text(title, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
            ],
          ),
          const Divider(color: Colors.white12, height: 20),
          ...rows.entries.map(
            (e) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(e.key, style: const TextStyle(color: Colors.white54, fontSize: 13)),
                  Flexible(
                    child: Text(
                      e.value,
                      textAlign: TextAlign.end,
                      style: const TextStyle(color: Colors.white, fontFamily: 'monospace', fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
