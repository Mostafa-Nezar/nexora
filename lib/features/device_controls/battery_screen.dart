import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:battery_plus/battery_plus.dart';
import '../../core/theme/app_colors.dart';

class BatteryScreen extends StatefulWidget {
  const BatteryScreen({super.key});

  @override
  State<BatteryScreen> createState() => _BatteryScreenState();
}

class _BatteryScreenState extends State<BatteryScreen> {
  final Battery _battery = Battery();
  int _level = 0;
  BatteryState _state = BatteryState.unknown;
  bool _isPowerSave = false;
  bool _isLoading = true;
  StreamSubscription<BatteryState>? _sub;

  @override
  void initState() {
    super.initState();
    _loadBatteryInfo();
    _sub = _battery.onBatteryStateChanged.listen((state) async {
      final level = await _battery.batteryLevel;
      final saveMode = await _battery.isInBatterySaveMode;
      if (mounted) {
        setState(() {
          _state = state;
          _level = level;
          _isPowerSave = saveMode;
        });
      }
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _loadBatteryInfo() async {
    setState(() => _isLoading = true);
    try {
      final level = await _battery.batteryLevel;
      final state = await _battery.batteryState;
      final saveMode = await _battery.isInBatterySaveMode;
      if (mounted) {
        setState(() {
          _level = level;
          _state = state;
          _isPowerSave = saveMode;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Color get _levelColor {
    if (_level < 20) return Colors.redAccent;
    if (_level < 50) return Colors.orangeAccent;
    return Colors.greenAccent;
  }

  String get _stateLabel {
    switch (_state) {
      case BatteryState.charging:
        return 'Charging';
      case BatteryState.discharging:
        return 'Discharging';
      case BatteryState.full:
        return 'Full';
      case BatteryState.connectedNotCharging:
        return 'Plugged in (Not Charging)';
      case BatteryState.unknown:
        return 'Unknown';
    }
  }

  IconData get _stateIcon {
    switch (_state) {
      case BatteryState.charging:
        return Icons.battery_charging_full_rounded;
      case BatteryState.full:
        return Icons.battery_full_rounded;
      default:
        return _level < 20 ? Icons.battery_alert_rounded : Icons.battery_std_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text(
          'Battery & Power',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        backgroundColor: AppColors.background,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: Colors.cyanAccent),
            onPressed: _loadBatteryInfo,
            tooltip: 'Refresh',
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: Colors.cyanAccent))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: _levelColor.withValues(alpha: 0.3)),
                  ),
                  child: Column(
                    children: [
                      Icon(_stateIcon, color: _levelColor, size: 52),
                      const SizedBox(height: 10),
                      Text(
                        '$_level%',
                        style: TextStyle(
                          color: _levelColor,
                          fontSize: 40,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _stateLabel,
                        style: const TextStyle(color: Colors.white70, fontSize: 15),
                      ),
                      const SizedBox(height: 16),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: LinearProgressIndicator(
                          value: (_level / 100.0).clamp(0.0, 1.0),
                          minHeight: 10,
                          backgroundColor: Colors.white12,
                          valueColor: AlwaysStoppedAnimation<Color>(_levelColor),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                _buildDetailTile(
                  icon: Icons.power_rounded,
                  title: 'Charging Status',
                  value: _stateLabel,
                  color: _state == BatteryState.charging ? Colors.greenAccent : Colors.cyanAccent,
                ),
                const SizedBox(height: 10),
                _buildDetailTile(
                  icon: Icons.energy_savings_leaf_rounded,
                  title: 'Battery Saver Mode',
                  value: _isPowerSave ? 'Enabled' : 'Disabled',
                  color: _isPowerSave ? Colors.orangeAccent : Colors.white70,
                ),
                const SizedBox(height: 10),
                _buildDetailTile(
                  icon: Icons.shield,
                  title: 'Estimated Health',
                  value: _level >= 20 ? 'Good' : 'Low Battery — Charge Soon',
                  color: _level >= 20 ? Colors.greenAccent : Colors.redAccent,
                ),
              ],
            ),
      bottomNavigationBar: SafeArea(
        child: Container(
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: _isPowerSave
                  ? Colors.orangeAccent.withValues(alpha: 0.4)
                  : Colors.white.withValues(alpha: 0.1),
            ),
          ),
          child: SwitchListTile(
            secondary: Icon(
              Icons.energy_savings_leaf_rounded,
              color: _isPowerSave ? Colors.orangeAccent : Colors.white54,
            ),
            title: const Text(
              'Battery Saver Mode',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              _isPowerSave ? 'Enabled' : 'Disabled',
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
            value: _isPowerSave,
            activeThumbColor: Colors.orangeAccent,
            onChanged: (val) async {
              setState(() => _isPowerSave = val);
              const ch = MethodChannel('com.mostafanazar.nexora/bluetooth');
              await ch.invokeMethod<bool>('setBatterySaver', {'enable': val});
            },
          ),
        ),
      ),
    );
  }

  Widget _buildDetailTile({
    required IconData icon,
    required String title,
    required String value,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Text(title, style: const TextStyle(color: Colors.white70, fontSize: 14)),
          ),
          Text(
            value,
            style: TextStyle(color: color, fontSize: 14, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}
