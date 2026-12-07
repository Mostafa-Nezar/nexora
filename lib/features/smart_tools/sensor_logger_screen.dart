import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_toast.dart';
import '../../core/widgets/nexora_app_bar.dart';

class SensorLoggerScreen extends StatefulWidget {
  const SensorLoggerScreen({super.key});

  @override
  State<SensorLoggerScreen> createState() => _SensorLoggerScreenState();
}

class _SensorLoggerScreenState extends State<SensorLoggerScreen> {
  bool _isRecording = false;
  final List<String> _csvRows = [];
  StreamSubscription<AccelerometerEvent>? _accelSub;
  StreamSubscription<GyroscopeEvent>? _gyroSub;

  double _ax = 0, _ay = 0, _az = 0;
  double _gx = 0, _gy = 0, _gz = 0;
  File? _savedFile;

  @override
  void dispose() {
    _accelSub?.cancel();
    _gyroSub?.cancel();
    super.dispose();
  }

  void _toggleRecording() {
    if (_isRecording) {
      _accelSub?.cancel();
      _gyroSub?.cancel();
      setState(() => _isRecording = false);
    } else {
      _csvRows.clear();
      _savedFile = null;
      setState(() => _isRecording = true);

      _accelSub = accelerometerEventStream().listen((e) {
        _ax = e.x;
        _ay = e.y;
        _az = e.z;
        if (mounted && _isRecording) {
          setState(() {
            _csvRows.add(
              '${DateTime.now().toIso8601String()},${_ax.toStringAsFixed(4)},${_ay.toStringAsFixed(4)},${_az.toStringAsFixed(4)},${_gx.toStringAsFixed(4)},${_gy.toStringAsFixed(4)},${_gz.toStringAsFixed(4)}',
            );
          });
        }
      });

      _gyroSub = gyroscopeEventStream().listen((e) {
        _gx = e.x;
        _gy = e.y;
        _gz = e.z;
      });
    }
  }

  Future<void> _exportCsv() async {
    if (_csvRows.isEmpty) {
      AppToast.error(context, 'No sensor samples recorded yet.');
      return;
    }

    try {
      Directory dir = Directory('/storage/emulated/0/Download/nexora');
      try {
        if (!await dir.exists()) await dir.create(recursive: true);
      } catch (_) {
        dir = await getApplicationDocumentsDirectory();
      }

      final fileName = 'nexora_sensors_${DateTime.now().millisecondsSinceEpoch}.csv';
      final file = File('${dir.path}/$fileName');
      final header = 'timestamp,accel_x,accel_y,accel_z,gyro_x,gyro_y,gyro_z';
      await file.writeAsString('$header\n${_csvRows.join('\n')}');

      if (mounted) {
        setState(() => _savedFile = file);
        AppToast.success(context, 'Exported ${_csvRows.length} rows to Download/nexora/$fileName');
      }
    } catch (e) {
      if (mounted) AppToast.error(context, 'Export failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: const NexoraAppBar(
        title: Text('Sensor Data Logger', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        backgroundColor: AppColors.background,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFF0B1120),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.amberAccent.withValues(alpha: 0.3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _isRecording ? 'RECORDING LIVE...' : 'READY TO RECORD',
                  style: TextStyle(
                    color: _isRecording ? Colors.redAccent : Colors.amberAccent,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Samples Captured: ${_csvRows.length}',
                  style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 10),
                Text(
                  'Accel: (${_ax.toStringAsFixed(2)}, ${_ay.toStringAsFixed(2)}, ${_az.toStringAsFixed(2)})',
                  style: const TextStyle(color: Colors.white70, fontFamily: 'monospace', fontSize: 12),
                ),
                Text(
                  'Gyro:  (${_gx.toStringAsFixed(2)}, ${_gy.toStringAsFixed(2)}, ${_gz.toStringAsFixed(2)})',
                  style: const TextStyle(color: Colors.white70, fontFamily: 'monospace', fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: _toggleRecording,
            icon: Icon(_isRecording ? Icons.stop : Icons.fiber_manual_record, color: Colors.black),
            label: Text(
              _isRecording ? 'Stop Recording' : 'Start Recording',
              style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: _isRecording ? Colors.redAccent : Colors.amberAccent,
              minimumSize: const Size.fromHeight(46),
            ),
          ),
          const SizedBox(height: 12),
          ElevatedButton.icon(
            onPressed: _isRecording || _csvRows.isEmpty ? null : _exportCsv,
            icon: const Icon(Icons.file_download, color: Colors.black),
            label: const Text('Export CSV to Download/nexora', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF10B981),
              minimumSize: const Size.fromHeight(46),
            ),
          ),
          if (_savedFile != null) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => Share.shareXFiles([XFile(_savedFile!.path)]),
              icon: const Icon(Icons.share, color: Colors.amberAccent),
              label: const Text('Share CSV File', style: TextStyle(color: Colors.amberAccent)),
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: Colors.amberAccent),
                minimumSize: const Size.fromHeight(44),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
