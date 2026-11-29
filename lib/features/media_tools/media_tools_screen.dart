import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/widgets/app_toast.dart';

class MediaToolsScreen extends StatefulWidget {
  const MediaToolsScreen({super.key});

  @override
  State<MediaToolsScreen> createState() => _MediaToolsScreenState();
}

class _MediaToolsScreenState extends State<MediaToolsScreen> {
  static const MethodChannel _deviceChannel = MethodChannel(
    'com.mostafanazar.nexora/device',
  );

  // Image Compression state
  File? _selectedImage;
  int? _originalImageSize;
  String _selectedFormat = 'jpeg';
  double _quality = 80;
  bool _isCompressing = false;
  File? _compressedImage;
  int? _compressedImageSize;
  String? _imageDimensions;

  // Media Inspector state
  PlatformFile? _selectedMedia;
  Map<String, dynamic>? _mediaMetadata;
  bool _isLoadingMedia = false;

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  String _formatDuration(int ms) {
    final duration = Duration(milliseconds: ms);
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (duration.inHours > 0) {
      return '${duration.inHours}:$minutes:$seconds';
    }
    return '$minutes:$seconds';
  }

  Future<Directory> _getNexoraDir() async {
    if (Platform.isAndroid) {
      final downloadsDir = Directory('/storage/emulated/0/Download/nexora');
      try {
        if (!await downloadsDir.exists()) {
          await downloadsDir.create(recursive: true);
        }
        return downloadsDir;
      } catch (_) {}
    }
    final appDocDir = await getApplicationDocumentsDirectory();
    final nexoraDir = Directory('${appDocDir.path}/nexora');
    if (!await nexoraDir.exists()) {
      await nexoraDir.create(recursive: true);
    }
    return nexoraDir;
  }

  Future<void> _pickImage() async {
    try {
      final result = await FilePicker.platform.pickFiles(type: FileType.image);
      if (result == null || result.files.isEmpty || result.files.first.path == null) {
        return;
      }
      final file = File(result.files.first.path!);
      final size = await file.length();
      if (mounted) {
        setState(() {
          _selectedImage = file;
          _originalImageSize = size;
          _compressedImage = null;
          _compressedImageSize = null;
          _imageDimensions = null;
        });
      }
    } catch (e) {
      if (mounted) AppToast.error(context, 'Could not pick image: $e');
    }
  }

  Future<void> _compressImage() async {
    if (_selectedImage == null) return;
    setState(() => _isCompressing = true);
    try {
      final dir = await _getNexoraDir();
      final baseName = _selectedImage!.path.split(Platform.pathSeparator).last.split('.').first;
      final outPath =
          '${dir.path}/${baseName}_compressed_${DateTime.now().millisecondsSinceEpoch}.$_selectedFormat';

      final res = await _deviceChannel.invokeMapMethod<String, dynamic>(
        'compressImage',
        {
          'path': _selectedImage!.path,
          'outputPath': outPath,
          'quality': _quality.round(),
          'format': _selectedFormat,
        },
      );

      if (res != null && mounted) {
        setState(() {
          _compressedImage = File(res['path'] as String);
          _compressedImageSize = (res['size'] as num).toInt();
          _imageDimensions = '${res['width']} × ${res['height']}';
        });
        AppToast.success(context, 'Saved to Download/nexora');
      }
    } catch (e) {
      if (mounted) AppToast.error(context, 'Compression failed: $e');
    } finally {
      if (mounted) setState(() => _isCompressing = false);
    }
  }

  Future<void> _pickMedia() async {
    setState(() => _isLoadingMedia = true);
    try {
      final result = await FilePicker.platform.pickFiles(type: FileType.media);
      if (result == null || result.files.isEmpty || result.files.first.path == null) {
        return;
      }
      final picked = result.files.first;
      final meta = await _deviceChannel.invokeMapMethod<String, dynamic>(
        'getMediaMetadata',
        {'path': picked.path},
      );
      if (mounted) {
        setState(() {
          _selectedMedia = picked;
          _mediaMetadata = meta;
        });
      }
    } catch (e) {
      if (mounted) AppToast.error(context, 'Could not inspect media: $e');
    } finally {
      if (mounted) setState(() => _isLoadingMedia = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF030712),
      appBar: AppBar(
        title: const Text(
          'Media & Audio/Video Tools',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        backgroundColor: const Color(0xFF03221C),
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _buildCard(
            title: 'Image Compression & Converter',
            icon: Icons.image,
            accentColor: const Color(0xFF14B8A6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Convert images to JPEG, WebP, or PNG, adjust compression quality, and save directly to Download/nexora.',
                  style: TextStyle(color: Colors.white70, fontSize: 13),
                ),
                const SizedBox(height: 14),
                ElevatedButton.icon(
                  onPressed: _pickImage,
                  icon: const Icon(Icons.photo_library, color: Colors.black),
                  label: Text(
                    _selectedImage == null ? 'Pick Image' : 'Change Image',
                    style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF14B8A6),
                    minimumSize: const Size.fromHeight(44),
                  ),
                ),
                if (_selectedImage != null) ...[
                  const SizedBox(height: 14),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 260),
                      child: Image.file(
                        _selectedImage!,
                        width: double.infinity,
                        fit: BoxFit.contain,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Original Size: ${_formatBytes(_originalImageSize ?? 0)}',
                    style: const TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Text('Format:', style: TextStyle(color: Colors.white70)),
                      const SizedBox(width: 12),
                      ...['jpeg', 'webp', 'png'].map((fmt) {
                        final selected = _selectedFormat == fmt;
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(fmt.toUpperCase()),
                            selected: selected,
                            selectedColor: const Color(0xFF14B8A6),
                            backgroundColor: const Color(0xFF0F172A),
                            labelStyle: TextStyle(
                              color: selected ? Colors.black : Colors.white70,
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                            onSelected: (_) => setState(() => _selectedFormat = fmt),
                          ),
                        );
                      }),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Quality:', style: TextStyle(color: Colors.white70)),
                      Text(
                        '${_quality.round()}%',
                        style: const TextStyle(
                          color: Colors.tealAccent,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    value: _quality,
                    min: 10,
                    max: 100,
                    divisions: 18,
                    activeColor: const Color(0xFF14B8A6),
                    onChanged: (val) => setState(() => _quality = val),
                  ),
                  ElevatedButton.icon(
                    onPressed: _isCompressing ? null : _compressImage,
                    icon: _isCompressing
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                          )
                        : const Icon(Icons.compress, color: Colors.black),
                    label: Text(
                      _isCompressing ? 'Compressing...' : 'Compress & Save',
                      style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.tealAccent,
                      minimumSize: const Size.fromHeight(44),
                    ),
                  ),
                ],
                if (_compressedImage != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.teal.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.tealAccent.withValues(alpha: 0.3)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Compressed: ${_formatBytes(_compressedImageSize ?? 0)}',
                                style: const TextStyle(
                                  color: Colors.tealAccent,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              if (_imageDimensions != null)
                                Text(
                                  'Dimensions: $_imageDimensions',
                                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                                ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.share, color: Colors.tealAccent),
                          onPressed: () => Share.shareXFiles([XFile(_compressedImage!.path)]),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          _buildCard(
            title: 'Video & Audio Inspector',
            icon: Icons.video_library,
            accentColor: Colors.tealAccent,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Pick any audio or video file to inspect its native metadata (duration, resolution, bitrate, MIME type) and share it.',
                  style: TextStyle(color: Colors.white70, fontSize: 13),
                ),
                const SizedBox(height: 14),
                ElevatedButton.icon(
                  onPressed: _isLoadingMedia ? null : _pickMedia,
                  icon: _isLoadingMedia
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                        )
                      : const Icon(Icons.perm_media, color: Colors.black),
                  label: Text(
                    _isLoadingMedia ? 'Inspecting...' : 'Pick Audio / Video',
                    style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.tealAccent,
                    minimumSize: const Size.fromHeight(44),
                  ),
                ),
                if (_selectedMedia != null) ...[
                  const SizedBox(height: 14),
                  _metaRow('File', _selectedMedia!.name),
                  _metaRow('Size', _formatBytes(_selectedMedia!.size)),
                  if (_mediaMetadata != null) ...[
                    if (_mediaMetadata!['durationMs'] != null)
                      _metaRow(
                        'Duration',
                        _formatDuration((_mediaMetadata!['durationMs'] as num).toInt()),
                      ),
                    if (_mediaMetadata!['width'] != null && _mediaMetadata!['height'] != null)
                      _metaRow(
                        'Resolution',
                        '${_mediaMetadata!['width']} × ${_mediaMetadata!['height']}',
                      ),
                    if (_mediaMetadata!['bitrate'] != null)
                      _metaRow(
                        'Bitrate',
                        '${((_mediaMetadata!['bitrate'] as num) / 1000).round()} kbps',
                      ),
                    if (_mediaMetadata!['mimeType'] != null)
                      _metaRow('Format', '${_mediaMetadata!['mimeType']}'),
                  ],
                  const SizedBox(height: 8),
                  if (_selectedMedia!.path != null)
                    OutlinedButton.icon(
                      onPressed: () => Share.shareXFiles([XFile(_selectedMedia!.path!)]),
                      icon: const Icon(Icons.share, color: Colors.tealAccent),
                      label: const Text(
                        'Share Media File',
                        style: TextStyle(color: Colors.tealAccent),
                      ),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: Colors.tealAccent),
                        minimumSize: const Size.fromHeight(40),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _metaRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: Colors.white54, fontSize: 13)),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontFamily: 'monospace',
                fontSize: 13,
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
        color: const Color(0xFF031915),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accentColor.withValues(alpha: 0.3), width: 1.2),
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
