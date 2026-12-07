import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter/services.dart';
import 'package:battery_plus/battery_plus.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:geolocator/geolocator.dart';
import '../connectivity/bluetooth_screen.dart';
import '../../core/widgets/app_toast.dart';
import '../../core/widgets/nexora_app_bar.dart';
import '../../core/widgets/native_context_menu_wrapper.dart';

class DeviceControlsScreen extends StatefulWidget {
  const DeviceControlsScreen({super.key});

  @override
  State<DeviceControlsScreen> createState() => _DeviceControlsScreenState();
}

class _DeviceControlsScreenState extends State<DeviceControlsScreen> {
  static const MethodChannel _deviceChannel = MethodChannel(
    'com.mostafanazar.nexora/device',
  );

  final Battery _battery = Battery();
  final DeviceInfoPlugin _deviceInfoPlugin = DeviceInfoPlugin();

  bool _isTorchOn = false;
  int _batteryLevel = 0;
  BatteryState _batteryState = BatteryState.unknown;
  StreamSubscription<BatteryState>? _batterySubscription;

  // Sensors
  AccelerometerEvent? _accelerometerEvent;
  GyroscopeEvent? _gyroscopeEvent;
  StreamSubscription<AccelerometerEvent>? _accelSubscription;
  StreamSubscription<GyroscopeEvent>? _gyroSubscription;

  // Device Info
  Map<String, dynamic> _deviceData = {};

  // GPS Test
  bool _isTestingGps = false;
  Position? _gpsPosition;
  String? _gpsError;
  int? _gpsResponseMs;

  Future<void> _testGps() async {
    setState(() {
      _isTestingGps = true;
      _gpsError = null;
    });

    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        throw StateError('Location services are disabled on this device.');
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          throw StateError('Location permission denied.');
        }
      }

      if (permission == LocationPermission.deniedForever) {
        throw StateError(
          'Location permission permanently denied. Enable it in settings.',
        );
      }

      final stopwatch = Stopwatch()..start();
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );
      stopwatch.stop();

      if (mounted) {
        setState(() {
          _gpsPosition = position;
          _gpsResponseMs = stopwatch.elapsedMilliseconds;
          _isTestingGps = false;
        });
        AppToast.success(context, 'GPS test completed.');
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _gpsError = error.toString();
          _isTestingGps = false;
        });
        AppToast.error(context, 'GPS test failed.');
      }
    }
  }

  Future<void> _toggleTorch(bool value) async {
    try {
      await _deviceChannel.invokeMethod<bool>('setTorch', {'enabled': value});
      if (mounted) {
        setState(() => _isTorchOn = value);
      }
    } on PlatformException catch (error) {
      if (mounted) {
        AppToast.error(
          context,
          error.message ?? 'Could not toggle flashlight.',
        );
      }
    } catch (error) {
      if (mounted) {
        AppToast.error(context, 'Could not toggle flashlight: $error');
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _initBattery();
    _initSensors();
    _initDeviceInfo();
  }

  Future<void> _initBattery() async {
    try {
      final level = await _battery.batteryLevel;
      final state = await _battery.batteryState;
      if (mounted) {
        setState(() {
          _batteryLevel = level;
          _batteryState = state;
        });
      }
      _batterySubscription = _battery.onBatteryStateChanged.listen(
        (state) async {
          try {
            final lvl = await _battery.batteryLevel;
            if (mounted) {
              setState(() {
                _batteryState = state;
                _batteryLevel = lvl;
              });
            }
          } catch (error) {
            if (mounted) {
              AppToast.error(context, 'Could not read battery status: $error');
            }
          }
        },
        onError: (Object error) {
          if (mounted) {
            AppToast.error(context, 'Battery monitoring failed: $error');
          }
        },
      );
    } catch (error) {
      if (mounted) {
        AppToast.error(context, 'Could not read battery status: $error');
      }
    }
  }

  void _initSensors() {
    try {
      _accelSubscription = accelerometerEventStream().listen(
        (event) {
          if (mounted) {
            setState(() => _accelerometerEvent = event);
          }
        },
        onError: (Object error) {
          if (mounted) AppToast.error(context, 'Accelerometer failed: $error');
        },
      );
      _gyroSubscription = gyroscopeEventStream().listen(
        (event) {
          if (mounted) {
            setState(() => _gyroscopeEvent = event);
          }
        },
        onError: (Object error) {
          if (mounted) AppToast.error(context, 'Gyroscope failed: $error');
        },
      );
    } catch (error) {
      if (mounted) {
        AppToast.error(context, 'Could not start device sensors: $error');
      }
    }
  }

  Future<void> _initDeviceInfo() async {
    try {
      final info = await _deviceInfoPlugin.deviceInfo;
      if (mounted) {
        setState(() {
          _deviceData = info.data;
        });
      }
    } catch (error) {
      if (mounted) {
        AppToast.error(context, 'Could not read device information: $error');
      }
    }
  }

  Future<void> _triggerHaptic(HapticFeedbackType type) async {
    try {
      switch (type) {
        case HapticFeedbackType.light:
          await HapticFeedback.lightImpact();
          break;
        case HapticFeedbackType.medium:
          await HapticFeedback.mediumImpact();
          break;
        case HapticFeedbackType.heavy:
          await HapticFeedback.heavyImpact();
          break;
        case HapticFeedbackType.vibrate:
          await HapticFeedback.vibrate();
          break;
      }
      if (mounted) AppToast.success(context, 'Haptic feedback triggered.');
    } catch (error) {
      if (mounted) AppToast.error(context, 'Haptic feedback failed: $error');
    }
  }

  @override
  void dispose() {
    _batterySubscription?.cancel();
    _accelSubscription?.cancel();
    _gyroSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF030712),
      appBar: const NexoraAppBar(
        title: Text(
          'Device Controls & Hardware',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        backgroundColor: Color(0xFF08152B),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Flashlight / Torch
          _buildCard(
            title: 'Flashlight (Torch)',
            icon: Icons.highlight,
            accentColor: Colors.blueAccent,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _isTorchOn ? 'Torch is ON' : 'Torch is OFF',
                  style: const TextStyle(color: Colors.white70, fontSize: 16),
                ),
                Switch(
                  value: _isTorchOn,
                  activeThumbColor: Colors.amberAccent,
                  onChanged: _toggleTorch,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Haptics & Vibration
          _buildCard(
            title: 'Vibration & Haptic Feedback',
            icon: Icons.vibration,
            accentColor: Colors.purpleAccent,
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ElevatedButton(
                  onPressed: () => _triggerHaptic(HapticFeedbackType.light),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1E293B),
                  ),
                  child: const Text(
                    'Light',
                    style: TextStyle(color: Colors.white),
                  ),
                ),
                ElevatedButton(
                  onPressed: () => _triggerHaptic(HapticFeedbackType.medium),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1E293B),
                  ),
                  child: const Text(
                    'Medium',
                    style: TextStyle(color: Colors.white),
                  ),
                ),
                ElevatedButton(
                  onPressed: () => _triggerHaptic(HapticFeedbackType.heavy),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1E293B),
                  ),
                  child: const Text(
                    'Heavy',
                    style: TextStyle(color: Colors.white),
                  ),
                ),
                ElevatedButton(
                  onPressed: () => _triggerHaptic(HapticFeedbackType.vibrate),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.purple,
                  ),
                  child: const Text(
                    'Vibrate',
                    style: TextStyle(color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Sensors (Live Accelerometer & Gyroscope)
          _buildCard(
            title: 'Live Hardware Sensors',
            icon: Icons.sensors,
            accentColor: Colors.cyanAccent,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Accelerometer (m/s²):',
                  style: TextStyle(
                    color: Colors.white70,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  _accelerometerEvent != null
                      ? 'X: ${_accelerometerEvent!.x.toStringAsFixed(2)} | Y: ${_accelerometerEvent!.y.toStringAsFixed(2)} | Z: ${_accelerometerEvent!.z.toStringAsFixed(2)}'
                      : 'Waiting for sensor input...',
                  style: const TextStyle(
                    color: Colors.cyanAccent,
                    fontFamily: 'monospace',
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Gyroscope (rad/s):',
                  style: TextStyle(
                    color: Colors.white70,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  _gyroscopeEvent != null
                      ? 'X: ${_gyroscopeEvent!.x.toStringAsFixed(2)} | Y: ${_gyroscopeEvent!.y.toStringAsFixed(2)} | Z: ${_gyroscopeEvent!.z.toStringAsFixed(2)}'
                      : 'Waiting for gyro input...',
                  style: const TextStyle(
                    color: Colors.cyanAccent,
                    fontFamily: 'monospace',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // GPS Hardware Test
          _buildCard(
            title: 'GPS & Location Hardware Test',
            icon: Icons.gps_fixed,
            accentColor: Colors.greenAccent,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ElevatedButton.icon(
                  onPressed: _isTestingGps ? null : _testGps,
                  icon: _isTestingGps
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.black,
                          ),
                        )
                      : const Icon(Icons.my_location),
                  label: Text(_isTestingGps ? 'Testing GPS...' : 'Run GPS Test'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.greenAccent,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
                if (_gpsError != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.redAccent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: Colors.redAccent.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Text(
                      _gpsError!,
                      style: const TextStyle(color: Colors.redAccent),
                    ),
                  ),
                ],
                if (_gpsPosition != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0F172A),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: Colors.greenAccent.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'GPS Coordinates',
                              style: TextStyle(
                                color: Colors.greenAccent,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Copy Coordinates',
                              icon: const Icon(
                                Icons.copy,
                                size: 18,
                                color: Colors.white70,
                              ),
                              onPressed: () {
                                final coords =
                                    '${_gpsPosition!.latitude.toStringAsFixed(6)}, ${_gpsPosition!.longitude.toStringAsFixed(6)}';
                                Clipboard.setData(ClipboardData(text: coords));
                                AppToast.success(
                                  context,
                                  'Coordinates copied to clipboard.',
                                );
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Lat: ${_gpsPosition!.latitude.toStringAsFixed(6)}\nLng: ${_gpsPosition!.longitude.toStringAsFixed(6)}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontFamily: 'monospace',
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 12,
                          runSpacing: 6,
                          children: [
                            Text(
                              'Accuracy: ${_gpsPosition!.accuracy.toStringAsFixed(1)} m',
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                              ),
                            ),
                            Text(
                              'Altitude: ${_gpsPosition!.altitude.toStringAsFixed(1)} m',
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                              ),
                            ),
                            if (_gpsResponseMs != null)
                              Text(
                                'Fix Time: ${_gpsResponseMs} ms',
                                style: const TextStyle(
                                  color: Colors.greenAccent,
                                  fontSize: 12,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Device Information (with Native Context Menu on Long-Press)
          NativeContextMenuWrapper(
            title: 'Device Hardware Metadata',
            shareContent: _deviceData.entries
                .take(15)
                .map((e) => '${e.key}: ${e.value}')
                .join('\n'),
            onSave: () async {
              try {
                Directory dir = Directory('/storage/emulated/0/Download/nexora');
                try {
                  if (!await dir.exists()) await dir.create(recursive: true);
                } catch (_) {
                  dir = await getApplicationDocumentsDirectory();
                }
                final fileName = 'device_info_${DateTime.now().millisecondsSinceEpoch}.txt';
                final file = File('${dir.path}/$fileName');
                final content = _deviceData.entries
                    .map((e) => '${e.key}: ${e.value}')
                    .join('\n');
                await file.writeAsString(content);
                if (context.mounted) {
                  AppToast.success(context, 'Saved to Download/nexora/$fileName');
                }
              } catch (e) {
                if (context.mounted) {
                  AppToast.error(context, 'Failed to save: $e');
                }
              }
            },
            child: _buildCard(
              title: 'Device & OS Information (Long-press for options)',
              icon: Icons.info_outline,
              accentColor: Colors.blue,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Hold (Long Press) this card to copy or share device details!',
                    style: TextStyle(color: Colors.amberAccent, fontSize: 12),
                  ),
                  const SizedBox(height: 8),
                  ..._deviceData.entries
                      .take(6)
                      .map(
                        (e) => Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2.0),
                          child: Text(
                            '${e.key}: ${e.value}',
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 13,
                              fontFamily: 'monospace',
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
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

  Widget _buildCard({
    required String title,
    required IconData icon,
    required Color accentColor,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF0B132B),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accentColor.withOpacity(0.3), width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: accentColor, size: 24),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
          const Divider(color: Colors.white12, height: 24),
          child,
        ],
      ),
    );
  }
}

enum HapticFeedbackType { light, medium, heavy, vibrate }
