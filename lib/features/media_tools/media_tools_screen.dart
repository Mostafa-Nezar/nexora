import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/widgets/app_toast.dart';
import '../../core/widgets/nexora_app_bar.dart';

class MediaToolsScreen extends StatefulWidget {
  const MediaToolsScreen({super.key});

  @override
  State<MediaToolsScreen> createState() => _MediaToolsScreenState();
}

class _MediaToolsScreenState extends State<MediaToolsScreen> {
  static const MethodChannel _deviceChannel = MethodChannel(
    'com.mostafanazar.nexora/device',
  );
  static const MethodChannel _storageChannel = MethodChannel(
    'com.mostafanazar.nexora/bluetooth',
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
  double _cropLeft = 0;
  double _cropTop = 0;
  double _cropWidth = 1;
  double _cropHeight = 1;
  int _rotation = 0;
  bool _flipHorizontal = false;
  int _maxImageWidth = 0;
  String _imageFilter = 'none';

  // Video tools state
  PlatformFile? _selectedVideo;
  Map<String, dynamic>? _videoMetadata;
  bool _isProcessingVideo = false;
  double _videoStart = 0;
  double _videoEnd = 0;
  List<File> _videoFrames = [];

  // Audio tools state
  PlatformFile? _selectedAudio;
  Map<String, dynamic>? _audioMetadata;
  bool _isProcessingAudio = false;
  double _audioStart = 0;
  double _audioEnd = 0;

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
    // Keep processing output in app storage. Android publishes the completed
    // image to public Downloads through MediaStore below.
    final appDocDir = await getApplicationDocumentsDirectory();
    final nexoraDir = Directory('${appDocDir.path}${Platform.pathSeparator}nexora');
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
          _cropLeft = 0;
          _cropTop = 0;
          _cropWidth = 1;
          _cropHeight = 1;
          _rotation = 0;
          _flipHorizontal = false;
          _maxImageWidth = 0;
          _imageFilter = 'none';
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
          '${dir.path}${Platform.pathSeparator}${baseName}_edited_${DateTime.now().millisecondsSinceEpoch}.$_selectedFormat';

      final res = await _deviceChannel.invokeMapMethod<String, dynamic>(
        'editImage',
        {
          'path': _selectedImage!.path,
          'outputPath': outPath,
          'quality': _quality.round(),
          'format': _selectedFormat,
          'cropLeft': _cropLeft,
          'cropTop': _cropTop,
          'cropWidth': _cropWidth,
          'cropHeight': _cropHeight,
          'rotation': _rotation,
          'flipHorizontal': _flipHorizontal,
          'filter': _imageFilter,
          'maxWidth': _maxImageWidth,
        },
      );

      if (res != null && mounted) {
        final compressedPath = res['path'] as String;
        final compressedFile = File(compressedPath);
        if (Platform.isAndroid) {
          await _storageChannel.invokeMethod('publishFileToDownloads', {
            'sourcePath': compressedPath,
            'fileName': compressedFile.uri.pathSegments.last,
          });
        }
        if (!mounted) return;
        setState(() {
          _compressedImage = compressedFile;
          _compressedImageSize = (res['size'] as num).toInt();
          _imageDimensions = '${res['width']} × ${res['height']}';
        });
        AppToast.success(context, 'Image saved to Download/nexora');
      }
    } catch (e) {
      if (mounted) AppToast.error(context, 'Compression failed: $e');
    } finally {
      if (mounted) setState(() => _isCompressing = false);
    }
  }

  Future<void> _pickMedia({required bool audio}) async {
    setState(() {
      if (audio) {
        _isProcessingAudio = true;
      } else {
        _isProcessingVideo = true;
      }
    });
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: audio
            ? const ['m4a', 'aac', 'mp4']
            : const ['mp4', 'mov', 'mkv', 'webm', '3gp'],
      );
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
          final duration = ((meta?['durationMs'] as num?)?.toDouble() ?? 0) / 1000;
          if (audio) {
            _selectedAudio = picked;
            _audioMetadata = meta;
            _audioStart = 0;
            _audioEnd = duration;
          } else {
            _selectedVideo = picked;
            _videoMetadata = meta;
            _videoStart = 0;
            _videoEnd = duration;
            _videoFrames = [];
          }
        });
        if (!audio) {
          final paths = await _deviceChannel.invokeMethod<List<dynamic>>(
            'extractVideoFrames',
            {'path': picked.path, 'count': 8},
          );
          if (mounted && paths != null) {
            setState(() => _videoFrames = paths.map((path) => File(path.toString())).toList());
          }
        }
      }
    } catch (e) {
      if (mounted) AppToast.error(context, 'Could not inspect media: $e');
    } finally {
      if (mounted) {
        setState(() {
          if (audio) {
            _isProcessingAudio = false;
          } else {
            _isProcessingVideo = false;
          }
        });
      }
    }
  }

  Future<void> _trimMedia({required bool audio, bool extractAudio = false}) async {
    final source = audio ? _selectedAudio : _selectedVideo;
    final metadata = audio ? _audioMetadata : _videoMetadata;
    if (source?.path == null || metadata == null) return;
    final start = audio ? _audioStart : _videoStart;
    final end = audio ? _audioEnd : _videoEnd;
    if (end <= start) return;
    setState(() {
      if (audio) _isProcessingAudio = true; else _isProcessingVideo = true;
    });
    try {
      final dir = await _getNexoraDir();
      final name = source!.name.replaceFirst(RegExp(r'\.[^.]+$'), '');
      final extension = (audio || extractAudio) ? 'm4a' : 'mp4';
      final output = File('${dir.path}${Platform.pathSeparator}${name}_${extractAudio ? 'audio' : 'trim'}_${DateTime.now().millisecondsSinceEpoch}.$extension');
      await _deviceChannel.invokeMethod('trimMedia', {
        'inputPath': source.path,
        'outputPath': output.path,
        'startMs': (start * 1000).round(),
        'endMs': (end * 1000).round(),
        'audioOnly': audio || extractAudio,
      });
      if (Platform.isAndroid) {
        await _storageChannel.invokeMethod('publishFileToDownloads', {
          'sourcePath': output.path,
          'fileName': output.uri.pathSegments.last,
        });
      }
      if (mounted) AppToast.success(context, 'Saved to Download/nexora');
    } catch (e) {
      if (mounted) AppToast.error(context, _mediaErrorMessage(e));
    } finally {
      if (mounted) setState(() {
        if (audio) _isProcessingAudio = false; else _isProcessingVideo = false;
      });
    }
  }

  String _mediaErrorMessage(Object error) {
    if (error is PlatformException && error.message != null) {
      return error.message!;
    }
    return 'Could not process this media file.';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF030712),
      appBar: const NexoraAppBar(
        title: Text(
          'Media & Audio/Video Tools',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        backgroundColor: Color(0xFF03221C),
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
                  _buildCropStudio(),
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
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _imageToolChip('Rotate 90°', Icons.rotate_right, () => setState(() => _rotation = (_rotation + 90) % 360)),
                      _imageToolChip('Flip', Icons.flip, () => setState(() => _flipHorizontal = !_flipHorizontal)),
                      _imageToolChip(
                        _maxImageWidth == 0 ? 'Original size' : 'Max 1920px',
                        Icons.photo_size_select_large,
                        () => setState(() => _maxImageWidth = _maxImageWidth == 0 ? 1920 : 0),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Text('Filter:', style: TextStyle(color: Colors.white70)),
                      const SizedBox(width: 10),
                      DropdownButton<String>(
                        value: _imageFilter,
                        dropdownColor: const Color(0xFF0F172A),
                        style: const TextStyle(color: Colors.white),
                        items: const [
                          DropdownMenuItem(value: 'none', child: Text('Original')),
                          DropdownMenuItem(value: 'grayscale', child: Text('Mono')),
                          DropdownMenuItem(value: 'sepia', child: Text('Sepia')),
                          DropdownMenuItem(value: 'highContrast', child: Text('High contrast')),
                        ],
                        onChanged: (value) => setState(() => _imageFilter = value ?? 'none'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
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
                      _isCompressing ? 'Saving...' : 'Apply & Save Image',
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
            title: 'Video Editor',
            icon: Icons.video_library,
            accentColor: Colors.tealAccent,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Trim a video or extract its audio track. Results are saved in Download/nexora.',
                  style: TextStyle(color: Colors.white70, fontSize: 13),
                ),
                const SizedBox(height: 14),
                ElevatedButton.icon(
                  onPressed: _isProcessingVideo ? null : () => _pickMedia(audio: false),
                  icon: _isProcessingVideo
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                        )
                      : const Icon(Icons.perm_media, color: Colors.black),
                  label: Text(
                    _isProcessingVideo ? 'Working...' : 'Pick Video',
                    style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.tealAccent,
                    minimumSize: const Size.fromHeight(44),
                  ),
                ),
                if (_selectedVideo != null) ...[
                  const SizedBox(height: 14),
                  if (_videoFrames.isNotEmpty) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          AspectRatio(
                            aspectRatio: 16 / 9,
                            child: Image.file(_videoFrames.first, width: double.infinity, fit: BoxFit.cover),
                          ),
                          Container(
                            width: 46,
                            height: 46,
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.58),
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white54),
                            ),
                            child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 30),
                          ),
                          Positioned(
                            left: 10,
                            bottom: 9,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                              decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.7), borderRadius: BorderRadius.circular(6)),
                              child: Text(
                                _formatDuration(((_videoMetadata?['durationMs'] as num?)?.toInt() ?? 0)),
                                style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  _metaRow('File', _selectedVideo!.name),
                  _metaRow('Size', _formatBytes(_selectedVideo!.size)),
                  if (_videoMetadata != null) ...[
                    if (_videoMetadata!['durationMs'] != null)
                      _metaRow(
                        'Duration',
                        _formatDuration((_videoMetadata!['durationMs'] as num).toInt()),
                      ),
                    if (_videoMetadata!['width'] != null && _videoMetadata!['height'] != null)
                      _metaRow(
                        'Resolution',
                        '${_videoMetadata!['width']} × ${_videoMetadata!['height']}',
                      ),
                    if (_videoMetadata!['bitrate'] != null)
                      _metaRow(
                        'Bitrate',
                        '${((_videoMetadata!['bitrate'] as num) / 1000).round()} kbps',
                      ),
                    if (_videoMetadata!['mimeType'] != null)
                      _metaRow('Format', '${_videoMetadata!['mimeType']}'),
                  ],
                  if (_videoFrames.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    const Text('Timeline', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 62,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: _videoFrames.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 4),
                        itemBuilder: (_, index) => ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: AspectRatio(
                            aspectRatio: 16 / 9,
                            child: Image.file(_videoFrames[index], fit: BoxFit.cover),
                          ),
                        ),
                      ),
                    ),
                  ],
                  _trimControls(start: _videoStart, end: _videoEnd, duration: ((_videoMetadata?['durationMs'] as num?)?.toDouble() ?? 0) / 1000, onChanged: (range) => setState(() { _videoStart = range.start; _videoEnd = range.end; })),
                  const SizedBox(height: 8),
                  Row(children: [
                    Expanded(child: ElevatedButton.icon(onPressed: _isProcessingVideo ? null : () => _trimMedia(audio: false), icon: const Icon(Icons.content_cut, color: Colors.black), label: const Text('Trim Video', style: TextStyle(color: Colors.black)), style: ElevatedButton.styleFrom(backgroundColor: Colors.tealAccent))),
                    const SizedBox(width: 8),
                    Expanded(child: OutlinedButton.icon(onPressed: _isProcessingVideo ? null : () => _trimMedia(audio: false, extractAudio: true), icon: const Icon(Icons.graphic_eq, color: Colors.tealAccent), label: const Text('Extract Audio', style: TextStyle(color: Colors.tealAccent)))),
                  ]),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          _buildAudioCard(),
        ],
      ),
    );
  }

  Widget _imageToolChip(String label, IconData icon, VoidCallback onPressed) {
    return ActionChip(
      avatar: Icon(icon, size: 18, color: Colors.tealAccent),
      label: Text(label),
      labelStyle: const TextStyle(color: Colors.white70, fontSize: 12),
      backgroundColor: const Color(0xFF0F172A),
      side: const BorderSide(color: Colors.white12),
      onPressed: onPressed,
    );
  }

  Widget _buildCropStudio() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 14),
        Row(
          children: [
            const Icon(Icons.crop_free_rounded, color: Colors.tealAccent, size: 18),
            const SizedBox(width: 7),
            const Text('Crop Studio', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            const Spacer(),
            TextButton.icon(
              onPressed: () => setState(() {
                _cropLeft = 0;
                _cropTop = 0;
                _cropWidth = 1;
                _cropHeight = 1;
              }),
              icon: const Icon(Icons.restart_alt_rounded, size: 16),
              label: const Text('Reset'),
              style: TextButton.styleFrom(foregroundColor: Colors.tealAccent),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Center(
          child: Container(
            width: 300,
            height: 300,
            decoration: BoxDecoration(
              color: const Color(0xFF020617),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Colors.tealAccent.withValues(alpha: 0.35)),
              boxShadow: [BoxShadow(color: Colors.tealAccent.withValues(alpha: 0.08), blurRadius: 24)],
            ),
            clipBehavior: Clip.antiAlias,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final boxWidth = constraints.maxWidth;
                final boxHeight = constraints.maxHeight;
                final left = _cropLeft * boxWidth;
                final top = _cropTop * boxHeight;
                final width = _cropWidth * boxWidth;
                final height = _cropHeight * boxHeight;
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    _buildImagePreview(),
                    Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _CropShadePainter(Rect.fromLTWH(left, top, width, height))))),
                    Positioned(
                      left: left,
                      top: top,
                      width: width,
                      height: height,
                      child: GestureDetector(
                        onPanUpdate: (details) => _moveCrop(details.delta, boxWidth, boxHeight),
                        onScaleUpdate: (details) => _scaleCrop(details.scale, boxWidth, boxHeight),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            border: Border.all(color: Colors.white, width: 2),
                            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: 4)],
                          ),
                          child: Stack(children: [
                            const Positioned(top: 8, left: 0, right: 0, child: Center(child: Icon(Icons.open_with_rounded, color: Colors.white70, size: 18))),
                            Positioned(
                              right: -2,
                              bottom: -2,
                              child: GestureDetector(
                                onPanUpdate: (details) => _resizeCrop(details.delta, boxWidth, boxHeight),
                                child: Container(
                                  width: 28,
                                  height: 28,
                                  decoration: const BoxDecoration(color: Colors.tealAccent, shape: BoxShape.circle),
                                  child: const Icon(Icons.drag_handle_rounded, color: Colors.black, size: 17),
                                ),
                              ),
                            ),
                          ]),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 7),
        const Center(child: Text('Drag the frame to move • drag the teal handle to resize • pinch to zoom', style: TextStyle(color: Colors.white54, fontSize: 11))),
      ],
    );
  }

  void _moveCrop(Offset delta, double boxWidth, double boxHeight) {
    setState(() {
      _cropLeft = (_cropLeft + (delta.dx / boxWidth)).clamp(0.0, 1 - _cropWidth).toDouble();
      _cropTop = (_cropTop + (delta.dy / boxHeight)).clamp(0.0, 1 - _cropHeight).toDouble();
    });
  }

  void _resizeCrop(Offset delta, double boxWidth, double boxHeight) {
    setState(() {
      _cropWidth = (_cropWidth + (delta.dx / boxWidth)).clamp(0.12, 1 - _cropLeft).toDouble();
      _cropHeight = (_cropHeight + (delta.dy / boxHeight)).clamp(0.12, 1 - _cropTop).toDouble();
    });
  }

  void _scaleCrop(double scale, double boxWidth, double boxHeight) {
    if (scale == 1) return;
    final centerX = _cropLeft + (_cropWidth / 2);
    final centerY = _cropTop + (_cropHeight / 2);
    setState(() {
      _cropWidth = (_cropWidth / scale).clamp(0.12, 1.0).toDouble();
      _cropHeight = (_cropHeight / scale).clamp(0.12, 1.0).toDouble();
      _cropLeft = (centerX - (_cropWidth / 2)).clamp(0.0, 1 - _cropWidth).toDouble();
      _cropTop = (centerY - (_cropHeight / 2)).clamp(0.0, 1 - _cropHeight).toDouble();
    });
  }

  Widget _buildImagePreview() {
    final source = _selectedImage!;
    final filter = switch (_imageFilter) {
      'grayscale' => const ColorFilter.matrix(<double>[
          0.2126, 0.7152, 0.0722, 0, 0,
          0.2126, 0.7152, 0.0722, 0, 0,
          0.2126, 0.7152, 0.0722, 0, 0,
          0, 0, 0, 1, 0,
        ]),
      'sepia' => const ColorFilter.matrix(<double>[
          0.393, 0.769, 0.189, 0, 0,
          0.349, 0.686, 0.168, 0, 0,
          0.272, 0.534, 0.131, 0, 0,
          0, 0, 0, 1, 0,
        ]),
      'highContrast' => const ColorFilter.matrix(<double>[
          1.35, 0, 0, 0, -32,
          0, 1.35, 0, 0, -32,
          0, 0, 1.35, 0, -32,
          0, 0, 0, 1, 0,
        ]),
      _ => null,
    };
    final quarterTurns = (_rotation ~/ 90) % 4;
    Widget preview = Image.file(source, width: double.infinity, fit: BoxFit.contain);
    if (_flipHorizontal) {
      preview = Transform(
        alignment: Alignment.center,
        transform: Matrix4.diagonal3Values(-1, 1, 1),
        child: preview,
      );
    }
    if (quarterTurns != 0) preview = RotatedBox(quarterTurns: quarterTurns, child: preview);
    if (filter != null) preview = ColorFiltered(colorFilter: filter, child: preview);
    return preview;
  }

  Widget _trimControls({
    required double start,
    required double end,
    required double duration,
    required ValueChanged<RangeValues> onChanged,
  }) {
    if (duration <= 0) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 10),
        Text(
          'Trim: ${_formatDuration((start * 1000).round())} – ${_formatDuration((end * 1000).round())}',
          style: const TextStyle(color: Colors.white70, fontSize: 12),
        ),
        RangeSlider(
          values: RangeValues(
            start.clamp(0, duration).toDouble(),
            end.clamp(0, duration).toDouble(),
          ),
          min: 0,
          max: duration,
          divisions: duration.round().clamp(1, 240),
          activeColor: Colors.tealAccent,
          onChanged: onChanged,
        ),
      ],
    );
  }

  Widget _buildAudioCard() {
    return _buildCard(
      title: 'Audio Tools',
      icon: Icons.graphic_eq,
      accentColor: Colors.amberAccent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Trim AAC/M4A audio and save a clean M4A copy. Use Extract Audio for standard MP4 videos with AAC sound.',
            style: TextStyle(color: Colors.white70, fontSize: 13),
          ),
          const SizedBox(height: 14),
          ElevatedButton.icon(
            onPressed: _isProcessingAudio ? null : () => _pickMedia(audio: true),
            icon: _isProcessingAudio
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black))
                : const Icon(Icons.audiotrack, color: Colors.black),
            label: Text(_isProcessingAudio ? 'Working...' : 'Pick Audio', style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.amberAccent, minimumSize: const Size.fromHeight(44)),
          ),
          if (_selectedAudio != null) ...[
            const SizedBox(height: 14),
            _metaRow('File', _selectedAudio!.name),
            _metaRow('Size', _formatBytes(_selectedAudio!.size)),
            if (_audioMetadata?['durationMs'] != null)
              _metaRow('Duration', _formatDuration((_audioMetadata!['durationMs'] as num).toInt())),
            if (_audioMetadata?['bitrate'] != null)
              _metaRow('Bitrate', '${((_audioMetadata!['bitrate'] as num) / 1000).round()} kbps'),
            if (_audioMetadata?['mimeType'] != null) _metaRow('Format', '${_audioMetadata!['mimeType']}'),
            _trimControls(
              start: _audioStart,
              end: _audioEnd,
              duration: ((_audioMetadata?['durationMs'] as num?)?.toDouble() ?? 0) / 1000,
              onChanged: (range) => setState(() {
                _audioStart = range.start;
                _audioEnd = range.end;
              }),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _isProcessingAudio ? null : () => _trimMedia(audio: true),
                icon: const Icon(Icons.content_cut, color: Colors.black),
                label: const Text('Trim & Save Audio', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
                style: ElevatedButton.styleFrom(backgroundColor: Colors.amberAccent),
              ),
            ),
          ],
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

class _CropShadePainter extends CustomPainter {
  final Rect cropRect;

  const _CropShadePainter(this.cropRect);

  @override
  void paint(Canvas canvas, Size size) {
    final shade = Paint()..color = Colors.black.withValues(alpha: 0.58);
    final full = Path()..addRect(Offset.zero & size);
    final cutout = Path()..addRect(cropRect);
    canvas.drawPath(Path.combine(PathOperation.difference, full, cutout), shade);

    final grid = Paint()
      ..color = Colors.white.withValues(alpha: 0.38)
      ..strokeWidth = 1;
    for (var i = 1; i < 3; i++) {
      final dx = cropRect.left + (cropRect.width * i / 3);
      final dy = cropRect.top + (cropRect.height * i / 3);
      canvas.drawLine(Offset(dx, cropRect.top), Offset(dx, cropRect.bottom), grid);
      canvas.drawLine(Offset(cropRect.left, dy), Offset(cropRect.right, dy), grid);
    }
  }

  @override
  bool shouldRepaint(covariant _CropShadePainter oldDelegate) => oldDelegate.cropRect != cropRect;
}
