import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_toast.dart';
import '../../core/widgets/nexora_app_bar.dart';

class QrGeneratorScreen extends StatefulWidget {
  const QrGeneratorScreen({super.key});

  @override
  State<QrGeneratorScreen> createState() => _QrGeneratorScreenState();
}

class _QrGeneratorScreenState extends State<QrGeneratorScreen> {
  bool _isWifiMode = true;
  final _ssidController = TextEditingController();
  final _passwordController = TextEditingController();
  String _encryption = 'WPA';
  final _textController = TextEditingController(text: 'https://nexora.app');

  String get _qrPayload {
    if (_isWifiMode) {
      final ssid = _ssidController.text.trim();
      final pass = _passwordController.text;
      if (ssid.isEmpty) return '';
      if (_encryption == 'nopass') {
        return 'WIFI:T:nopass;S:$ssid;;';
      }
      return 'WIFI:T:$_encryption;S:$ssid;P:$pass;;';
    }
    return _textController.text.trim();
  }

  @override
  void dispose() {
    _ssidController.dispose();
    _passwordController.dispose();
    _textController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final payload = _qrPayload;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: const NexoraAppBar(
        title: Text('Wi-Fi & Text QR Generator', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        backgroundColor: AppColors.background,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              Expanded(
                child: ChoiceChip(
                  label: const Center(child: Text('Wi-Fi Network')),
                  selected: _isWifiMode,
                  selectedColor: Colors.purpleAccent,
                  backgroundColor: const Color(0xFF0F172A),
                  labelStyle: TextStyle(
                    color: _isWifiMode ? Colors.black : Colors.white70,
                    fontWeight: FontWeight.bold,
                  ),
                  onSelected: (_) => setState(() => _isWifiMode = true),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ChoiceChip(
                  label: const Center(child: Text('Text / URL')),
                  selected: !_isWifiMode,
                  selectedColor: Colors.purpleAccent,
                  backgroundColor: const Color(0xFF0F172A),
                  labelStyle: TextStyle(
                    color: !_isWifiMode ? Colors.black : Colors.white70,
                    fontWeight: FontWeight.bold,
                  ),
                  onSelected: (_) => setState(() => _isWifiMode = false),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_isWifiMode) ...[
            _inputField(_ssidController, 'Network Name (SSID)', 'e.g. Home_WiFi'),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _encryption,
              dropdownColor: const Color(0xFF1E293B),
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                labelText: 'Security',
                labelStyle: const TextStyle(color: Colors.white70),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Colors.purpleAccent),
                ),
              ),
              items: const [
                DropdownMenuItem(value: 'WPA', child: Text('WPA / WPA2 / WPA3')),
                DropdownMenuItem(value: 'WEP', child: Text('WEP')),
                DropdownMenuItem(value: 'nopass', child: Text('Open (No Password)')),
              ],
              onChanged: (val) {
                if (val != null) setState(() => _encryption = val);
              },
            ),
            if (_encryption != 'nopass') ...[
              const SizedBox(height: 12),
              _inputField(_passwordController, 'Password', 'Enter Wi-Fi password'),
            ],
          ] else ...[
            _inputField(_textController, 'Text or URL', 'https://example.com', maxLines: 3),
          ],
          const SizedBox(height: 24),
          Center(
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
              ),
              child: payload.isEmpty
                  ? const SizedBox(
                      width: 200,
                      height: 200,
                      child: Center(
                        child: Text(
                          'Enter details above\nto generate QR',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.black54, fontWeight: FontWeight.w600),
                        ),
                      ),
                    )
                  : QrImageView(
                      data: payload,
                      version: QrVersions.auto,
                      size: 210,
                      backgroundColor: Colors.white,
                    ),
            ),
          ),
          const SizedBox(height: 20),
          if (payload.isNotEmpty)
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: payload));
                      if (context.mounted) AppToast.success(context, 'Payload copied!');
                    },
                    icon: const Icon(Icons.copy, color: Colors.purpleAccent),
                    label: const Text('Copy Payload', style: TextStyle(color: Colors.purpleAccent)),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Colors.purpleAccent),
                      minimumSize: const Size.fromHeight(44),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => Share.share(payload),
                    icon: const Icon(Icons.share, color: Colors.black),
                    label: const Text('Share', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.purpleAccent,
                      minimumSize: const Size.fromHeight(44),
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _inputField(TextEditingController controller, String label, String hint, {int maxLines = 1}) {
    return TextField(
      controller: controller,
      maxLines: maxLines,
      style: const TextStyle(color: Colors.white),
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        labelStyle: const TextStyle(color: Colors.white70),
        hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.35)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Colors.purpleAccent),
        ),
      ),
    );
  }
}
