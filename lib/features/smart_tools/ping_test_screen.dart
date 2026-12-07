import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_toast.dart';
import '../../core/widgets/nexora_app_bar.dart';

class PingTestScreen extends StatefulWidget {
  const PingTestScreen({super.key});

  @override
  State<PingTestScreen> createState() => _PingTestScreenState();
}

class _PingTestScreenState extends State<PingTestScreen> {
  final _hostController = TextEditingController(text: '1.1.1.1');
  bool _isRunning = false;
  final List<int?> _results = [];

  @override
  void dispose() {
    _hostController.dispose();
    super.dispose();
  }

  Future<void> _startPingTest() async {
    final host = _hostController.text.trim();
    if (host.isEmpty) {
      AppToast.error(context, 'Please enter a host or IP.');
      return;
    }

    setState(() {
      _isRunning = true;
      _results.clear();
    });

    for (int i = 0; i < 6; i++) {
      if (!mounted || !_isRunning) break;
      final sw = Stopwatch()..start();
      try {
        final socket = await Socket.connect(host, 443, timeout: const Duration(seconds: 3));
        sw.stop();
        socket.destroy();
        if (mounted) {
          setState(() => _results.add(sw.elapsedMilliseconds));
        }
      } catch (_) {
        if (mounted) {
          setState(() => _results.add(null));
        }
      }
      if (i < 5) {
        await Future.delayed(const Duration(milliseconds: 500));
      }
    }

    if (mounted) {
      setState(() => _isRunning = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final valid = _results.whereType<int>().toList();
    final avg = valid.isEmpty ? null : (valid.reduce((a, b) => a + b) / valid.length).round();
    final minMs = valid.isEmpty ? null : valid.reduce((a, b) => a < b ? a : b);
    final maxMs = valid.isEmpty ? null : valid.reduce((a, b) => a > b ? a : b);
    final loss = _results.isEmpty
        ? 0
        : (((_results.length - valid.length) / _results.length) * 100).round();

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: const NexoraAppBar(
        title: Text('Live Network Ping Test', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        backgroundColor: AppColors.background,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _hostController,
            style: const TextStyle(color: Colors.white),
            decoration: InputDecoration(
              labelText: 'Target Host / IP',
              hintText: 'e.g. 1.1.1.1 or google.com',
              labelStyle: const TextStyle(color: Colors.white70),
              hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.35)),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: Colors.cyanAccent),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: ['1.1.1.1', '8.8.8.8', 'google.com'].map((preset) {
              return ActionChip(
                label: Text(preset),
                backgroundColor: const Color(0xFF0F172A),
                labelStyle: const TextStyle(color: Colors.cyanAccent, fontSize: 12),
                onPressed: () => setState(() => _hostController.text = preset),
              );
            }).toList(),
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: _isRunning ? null : _startPingTest,
            icon: _isRunning
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                  )
                : const Icon(Icons.speed, color: Colors.black),
            label: Text(
              _isRunning ? 'Pinging...' : 'Run Ping Test (6x)',
              style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.cyanAccent,
              minimumSize: const Size.fromHeight(46),
            ),
          ),
          const SizedBox(height: 20),
          if (_results.isNotEmpty) ...[
            Row(
              children: [
                _statBox('AVG', avg != null ? '$avg ms' : '--', Colors.cyanAccent),
                const SizedBox(width: 8),
                _statBox('MIN', minMs != null ? '$minMs ms' : '--', Colors.greenAccent),
                const SizedBox(width: 8),
                _statBox('MAX', maxMs != null ? '$maxMs ms' : '--', Colors.amberAccent),
                const SizedBox(width: 8),
                _statBox('LOSS', '$loss%', loss > 0 ? Colors.redAccent : Colors.greenAccent),
              ],
            ),
            const SizedBox(height: 16),
            ..._results.asMap().entries.map((entry) {
              final ms = entry.value;
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFF0B1120),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: (ms == null ? Colors.redAccent : Colors.cyanAccent).withValues(alpha: 0.25),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Probe #${entry.key + 1}', style: const TextStyle(color: Colors.white70)),
                    Text(
                      ms == null ? 'TIMEOUT' : '$ms ms',
                      style: TextStyle(
                        color: ms == null ? Colors.redAccent : Colors.cyanAccent,
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
        ],
      ),
    );
  }

  Widget _statBox(String label, String value, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xFF0B1120),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Column(
          children: [
            Text(label, style: const TextStyle(color: Colors.white54, fontSize: 11)),
            const SizedBox(height: 4),
            Text(value, style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 14)),
          ],
        ),
      ),
    );
  }
}
