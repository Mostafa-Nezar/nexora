import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_toast.dart';
import '../../core/widgets/native_context_menu_wrapper.dart';
import '../device_sharing/device_sharing_screen.dart';

class FileManagerScreen extends StatefulWidget {
  const FileManagerScreen({super.key});

  @override
  State<FileManagerScreen> createState() => _FileManagerScreenState();
}

class _FileManagerScreenState extends State<FileManagerScreen>
    with SingleTickerProviderStateMixin {
  List<PlatformFile> _pickedFiles = [];
  bool _isLoading = false;
  late AnimationController _animController;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
    _animController.forward();
    _loadSavedFiles();
  }

  Future<File> _getIndexFile() async {
    final appDocDir = await getApplicationDocumentsDirectory();
    return File('${appDocDir.path}/nexora_file_manager_index.json');
  }

  Future<void> _saveFilesIndex() async {
    try {
      final indexFile = await _getIndexFile();
      final paths = _pickedFiles
          .map((f) => f.path)
          .whereType<String>()
          .toSet()
          .toList();
      await indexFile.writeAsString(jsonEncode(paths));
    } catch (_) {
      // Ignore index write errors
    }
  }

  Future<void> _loadSavedFiles() async {
    setState(() => _isLoading = true);
    try {
      final seenPaths = <String>{};
      final loaded = <PlatformFile>[];

      Future<void> addIfValid(String path) async {
        if (seenPaths.contains(path)) return;
        final f = File(path);
        if (await f.exists()) {
          seenPaths.add(path);
          final size = await f.length();
          final name = path.split(Platform.pathSeparator).last.split('/').last;
          loaded.add(PlatformFile(name: name, path: path, size: size));
        }
      }

      // 1. Load from persisted index
      final indexFile = await _getIndexFile();
      if (await indexFile.exists()) {
        final raw = await indexFile.readAsString();
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is String) {
              await addIfValid(item);
            }
          }
        }
      }

      // 2. Scan target nexora directory for any files created/stored there
      try {
        final targetDir = await _getTargetDirectory();
        if (await targetDir.exists()) {
          await for (final entity in targetDir.list()) {
            if (entity is File) {
              await addIfValid(entity.path);
            }
          }
        }
      } catch (_) {}

      if (mounted) {
        setState(() {
          _pickedFiles = loaded;
        });
        await _saveFilesIndex();
      }
    } catch (_) {
      // Ignore load errors
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  Future<void> _pickFiles({bool multiple = false}) async {
    setState(() => _isLoading = true);
    try {
      final result = await FilePicker.platform.pickFiles(allowMultiple: multiple);
      if (!mounted) return;
      if (result != null && result.files.isNotEmpty) {
        setState(() {
          final existingPaths = _pickedFiles.map((f) => f.path).toSet();
          for (final f in result.files) {
            if (f.path == null || !existingPaths.contains(f.path)) {
              _pickedFiles.insert(0, f);
              if (f.path != null) existingPaths.add(f.path);
            }
          }
        });
        await _saveFilesIndex();
        final count = result.files.length;
        AppToast.success(context, count == 1
            ? 'Selected: ${result.files.first.name}'
            : 'Selected $count files');
      }
    } catch (e) {
      if (mounted) AppToast.error(context, 'Could not pick file: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<Directory> _getTargetDirectory() async {
    if (Platform.isAndroid) {
      final downloadsDir = Directory('/storage/emulated/0/Download/nexora');
      try {
        if (!await downloadsDir.exists()) {
          await downloadsDir.create(recursive: true);
        }
        return downloadsDir;
      } catch (_) {
        final externalDir = await getExternalStorageDirectory();
        if (externalDir != null) {
          final fallbackDir = Directory('${externalDir.path}/nexora');
          if (!await fallbackDir.exists()) {
            await fallbackDir.create(recursive: true);
          }
          return fallbackDir;
        }
      }
    }
    final appDocDir = await getApplicationDocumentsDirectory();
    final nexoraDir = Directory('${appDocDir.path}/nexora');
    if (!await nexoraDir.exists()) {
      await nexoraDir.create(recursive: true);
    }
    return nexoraDir;
  }

  Future<void> _createCustomFile() async {
    final nameController = TextEditingController();
    final extController = TextEditingController(text: 'txt');
    final contentController = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
          backgroundColor: const Color(0xFF0F172A),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
          ),
          title: const Text(
            'Create New File',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: nameController,
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    labelText: 'File Name',
                    hintText: 'e.g. notes',
                    labelStyle: const TextStyle(color: Colors.white70),
                    hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.35)),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: Colors.cyanAccent),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: extController,
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    labelText: 'Extension',
                    hintText: 'e.g. txt, png, jpg, json',
                    prefixText: '.',
                    prefixStyle: const TextStyle(color: Colors.cyanAccent),
                    labelStyle: const TextStyle(color: Colors.white70),
                    hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.35)),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: Colors.cyanAccent),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: contentController,
                  maxLines: 3,
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    labelText: 'Content (Optional)',
                    hintText: 'Write file content here...',
                    labelStyle: const TextStyle(color: Colors.white70),
                    hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.35)),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: Colors.cyanAccent),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel', style: TextStyle(color: Colors.white54)),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.cyanAccent,
                foregroundColor: Colors.black,
              ),
              child: const Text('Create', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
    );

    if (confirmed != true) return;

    final rawName = nameController.text.trim();
    if (rawName.isEmpty) {
      if (mounted) AppToast.error(context, 'Please enter a file name.');
      return;
    }

    final rawExt = extController.text.trim().replaceFirst(RegExp(r'^\.+'), '');
    final fileName = rawName.contains('.') || rawExt.isEmpty
        ? rawName
        : '$rawName.$rawExt';
    final content = contentController.text;

    try {
      Directory dir = await _getTargetDirectory();
      File file = File('${dir.path}/$fileName');
      try {
        await file.writeAsString(content);
      } catch (_) {
        // Fallback to app documents directory if public Download is restricted
        dir = await getApplicationDocumentsDirectory();
        file = File('${dir.path}/$fileName');
        await file.writeAsString(content);
      }

      final fileSize = await file.length();
      final platformFile = PlatformFile(
        name: fileName,
        path: file.path,
        size: fileSize,
      );

      HapticFeedback.lightImpact();
      if (mounted) {
        setState(() {
          _pickedFiles.insert(0, platformFile);
        });
        await _saveFilesIndex();
        AppToast.success(context, 'Created: $fileName');
      }
    } catch (e) {
      if (mounted) AppToast.error(context, 'Failed to create file: $e');
    }
  }

  Future<void> _shareFile(PlatformFile file) async {
    final path = file.path;
    if (path == null) {
      if (mounted) AppToast.error(context, 'File has no local path to share.');
      return;
    }
    await Share.shareXFiles([XFile(path)], text: 'Sharing ${file.name}');
  }

  Future<void> _shareFilesViaBluetooth(List<PlatformFile> files) async {
    final paths = files.map((f) => f.path).whereType<String>().toList();
    if (paths.isEmpty) {
      if (mounted) AppToast.error(context, 'Selected files have no local path.');
      return;
    }
    const btChannel = MethodChannel('com.mostafanazar.nexora/bluetooth');
    try {
      await btChannel.invokeMethod('requestBluetoothPermissions');
      final rawDevices = await btChannel.invokeMethod<List<dynamic>>('getPairedDevices');
      final devices = (rawDevices ?? [])
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();

      if (!mounted) return;

      final selectedAddress = await showModalBottomSheet<String>(
        context: context,
        backgroundColor: const Color(0xFF0F172A),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: (ctx) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.bluetooth_rounded, color: Colors.cyanAccent),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Select Bluetooth Device',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, color: Colors.white54),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (devices.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Text(
                      'No paired Bluetooth devices found. Pair a device in settings or use system Bluetooth below.',
                      style: TextStyle(color: Colors.white70, fontSize: 13),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 260),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: devices.length,
                      separatorBuilder: (_, __) => Divider(
                        color: Colors.white.withValues(alpha: 0.08),
                        height: 1,
                      ),
                      itemBuilder: (_, i) {
                        final d = devices[i];
                        final name = (d['name'] ?? 'Unknown Device').toString();
                        final addr = (d['address'] ?? '').toString();
                        return ListTile(
                          leading: const Icon(Icons.devices_rounded, color: Colors.cyanAccent),
                          title: Text(name, style: const TextStyle(color: Colors.white)),
                          subtitle: Text(addr, style: const TextStyle(color: Colors.white54, fontSize: 12)),
                          trailing: const Icon(Icons.send_rounded, color: Colors.cyanAccent, size: 18),
                          onTap: () => Navigator.pop(ctx, addr),
                        );
                      },
                    ),
                  ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.pop(ctx, '__system__'),
                    icon: const Icon(Icons.bluetooth_searching_rounded, color: Colors.cyanAccent),
                    label: const Text(
                      'Open Bluetooth Share',
                      style: TextStyle(color: Colors.cyanAccent),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(color: Colors.cyanAccent.withValues(alpha: 0.4)),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      if (selectedAddress == null) return;
      await btChannel.invokeMethod('shareViaBluetooth', {
        'paths': paths,
        if (selectedAddress != '__system__') 'address': selectedAddress,
      });
    } catch (e) {
      if (mounted) {
        AppToast.error(context, 'Bluetooth share failed: $e');
      }
    }
  }

  void _removeFile(PlatformFile file) {
    setState(() => _pickedFiles.remove(file));
    _saveFilesIndex();
    HapticFeedback.selectionClick();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text(
          'File Manager & Storage',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        backgroundColor: AppColors.background,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
        children: [
          // ── Storage Actions Card ───────────────────────────────────
          _buildSectionLabel('Storage Actions', Icons.storage_rounded, AppColors.fileAccent),
          const SizedBox(height: 10),
          _buildActionGrid(),
          const SizedBox(height: 24),

          // ── Selected Files ─────────────────────────────────────────
          if (_pickedFiles.isNotEmpty) ...[
            _buildSectionLabel(
              '${_pickedFiles.length} Selected File${_pickedFiles.length > 1 ? 's' : ''}',
              Icons.check_circle_outline_rounded,
              AppColors.fileAccent,
            ),
            const SizedBox(height: 10),
            ..._pickedFiles.asMap().entries.map(
              (entry) => _buildFileCard(entry.value, entry.key),
            ),
          ] else ...[
            _buildEmptyState(),
          ],
        ],
      ),
    );
  }

  Widget _buildSectionLabel(String label, IconData icon, Color color) {
    return Row(
      children: [
        Icon(icon, color: color, size: 18),
        const SizedBox(width: 8),
        Text(
          label,
          style: TextStyle(
            color: color,
            fontWeight: FontWeight.bold,
            fontSize: 14,
            letterSpacing: 0.5,
          ),
        ),
      ],
    );
  }

  Widget _buildActionGrid() {
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _buildActionTile(
                icon: Icons.insert_drive_file_rounded,
                label: 'Pick File',
                sublabel: 'Single select',
                color: AppColors.fileAccent,
                onTap: () => _pickFiles(multiple: false),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildActionTile(
                icon: Icons.file_copy_rounded,
                label: 'Pick Files',
                sublabel: 'Multi select',
                color: const Color(0xFFE67E22),
                onTap: () => _pickFiles(multiple: true),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _buildActionTile(
                icon: Icons.note_add_rounded,
                label: 'Create File',
                sublabel: 'Sample .txt',
                color: AppColors.scannerAccent,
                onTap: _createCustomFile,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildActionTile(
                icon: Icons.delete_sweep_rounded,
                label: 'Clear All',
                sublabel: 'Remove selection',
                color: Colors.redAccent,
                onTap: _pickedFiles.isEmpty
                    ? null
                    : () {
                        setState(() => _pickedFiles = []);
                        _saveFilesIndex();
                        HapticFeedback.heavyImpact();
                      },
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildActionTile({
    required IconData icon,
    required String label,
    required String sublabel,
    required Color color,
    VoidCallback? onTap,
  }) {
    final disabled = onTap == null;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: _isLoading ? null : onTap,
        borderRadius: BorderRadius.circular(16),
        splashColor: color.withValues(alpha: 0.15),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
          decoration: BoxDecoration(
            color: color.withValues(alpha: disabled ? 0.03 : 0.08),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: color.withValues(alpha: disabled ? 0.1 : 0.3),
              width: 1.2,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: disabled ? 0.05 : 0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: disabled ? Colors.white24 : color, size: 20),
              ),
              const SizedBox(height: 10),
              Text(
                label,
                style: TextStyle(
                  color: disabled ? Colors.white24 : Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                sublabel,
                style: TextStyle(
                  color: disabled ? Colors.white12 : Colors.white54,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFileCard(PlatformFile file, int index) {
    final ext = file.extension?.toUpperCase() ?? '?';
    final sizeKb = (file.size / 1024).toStringAsFixed(1);
    final sizeMb = (file.size / (1024 * 1024)).toStringAsFixed(2);
    final displaySize = file.size > 1024 * 1024 ? '$sizeMb MB' : '$sizeKb KB';

    Color extColor = AppColors.fileAccent;
    IconData extIcon = Icons.insert_drive_file_rounded;
    if (['JPG', 'JPEG', 'PNG', 'GIF', 'WEBP'].contains(ext)) {
      extColor = Colors.cyanAccent;
      extIcon = Icons.image_rounded;
    } else if (['MP4', 'MOV', 'AVI', 'MKV'].contains(ext)) {
      extColor = Colors.deepPurpleAccent;
      extIcon = Icons.movie_rounded;
    } else if (['MP3', 'WAV', 'AAC', 'FLAC'].contains(ext)) {
      extColor = AppColors.mediaAccent;
      extIcon = Icons.music_note_rounded;
    } else if (['PDF'].contains(ext)) {
      extColor = Colors.redAccent;
      extIcon = Icons.picture_as_pdf_rounded;
    } else if (['ZIP', 'RAR', '7Z', 'TAR'].contains(ext)) {
      extColor = Colors.orangeAccent;
      extIcon = Icons.folder_zip_rounded;
    } else if (['TXT', 'MD', 'LOG', 'JSON', 'XML', 'CSV'].contains(ext)) {
      extColor = AppColors.scannerAccent;
      extIcon = Icons.description_rounded;
    }

    return NativeContextMenuWrapper(
      title: file.name,
      shareContent: file.path ?? file.name,
      onShare: () => _shareFile(file),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            HapticFeedback.selectionClick();
            _showFileOperationsSheet(file, index);
          },
          onLongPress: () {
            HapticFeedback.mediumImpact();
            _showFileOperationsSheet(file, index);
          },
          child: Container(
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: extColor.withValues(alpha: 0.2), width: 1),
            ),
        child: Row(
          children: [
            // File type icon block
            Container(
              width: 60,
              height: 70,
              decoration: BoxDecoration(
                color: extColor.withValues(alpha: 0.1),
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(16),
                  bottomLeft: Radius.circular(16),
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(extIcon, color: extColor, size: 22),
                  const SizedBox(height: 4),
                  Text(
                    ext,
                    style: TextStyle(
                      color: extColor,
                      fontSize: 9,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.5,
                    ),
                  ),
                ],
              ),
            ),
            // File details
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      file.name,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Icon(Icons.sd_storage_rounded,
                            color: Colors.white38, size: 12),
                        const SizedBox(width: 4),
                        Text(
                          displaySize,
                          style: const TextStyle(
                              color: Colors.white38, fontSize: 11),
                        ),
                        if (file.path != null) ...[
                          const SizedBox(width: 10),
                          const Icon(Icons.link_rounded,
                              color: Colors.white24, size: 12),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              file.path!.replaceFirst(RegExp(r'.*/'), '…/'),
                              style: const TextStyle(
                                  color: Colors.white24, fontSize: 10),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
            // Actions
            Column(
              children: [
                IconButton(
                  icon: const Icon(Icons.share_rounded,
                      color: Colors.white38, size: 18),
                  onPressed: () => _shareFile(file),
                  tooltip: 'Share',
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded,
                      color: Colors.white24, size: 18),
                  onPressed: () => _removeFile(file),
                  tooltip: 'Remove',
                ),
              ],
            ),
          ],
        ),
      ),
        ),
      ),
    );
  }

  void _showFileOperationsSheet(PlatformFile file, int index) {
    final ext = file.extension?.toUpperCase() ?? '';
    final isImage = ['JPG', 'JPEG', 'PNG', 'GIF', 'WEBP'].contains(ext);
    final isText = [
      'TXT', 'MD', 'LOG', 'JSON', 'XML', 'CSV', 'YAML', 'YML', 'DART', 'HTML', 'CSS', 'JS'
    ].contains(ext);

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF0F172A),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: DraggableScrollableSheet(
          initialChildSize: 0.65,
          minChildSize: 0.4,
          maxChildSize: 0.9,
          expand: false,
          builder: (_, scrollController) => ListView(
            controller: scrollController,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  const Icon(Icons.insert_drive_file_rounded,
                      color: AppColors.fileAccent, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      file.name,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _buildSheetCategory('Preview & Inspect'),
              if (isImage)
                _buildSheetAction(
                  ctx,
                  icon: Icons.image_search_rounded,
                  color: Colors.cyanAccent,
                  title: 'Preview Image',
                  subtitle: 'View full-resolution image',
                  onTap: () => _previewImage(file),
                ),
              if (isText)
                _buildSheetAction(
                  ctx,
                  icon: Icons.edit_document,
                  color: AppColors.scannerAccent,
                  title: 'View & Edit Text',
                  subtitle: 'Read or modify file contents',
                  onTap: () => _viewAndEditText(file, index),
                ),
              _buildSheetAction(
                ctx,
                icon: Icons.info_outline_rounded,
                color: Colors.lightBlueAccent,
                title: 'File Properties',
                subtitle: 'Path, size, modified date & status',
                onTap: () => _showFileProperties(file),
              ),
              const SizedBox(height: 12),
              _buildSheetCategory('File Management'),
              _buildSheetAction(
                ctx,
                icon: Icons.drive_file_rename_outline_rounded,
                color: Colors.amberAccent,
                title: 'Rename File',
                subtitle: 'Change file name on disk',
                onTap: () => _renameFile(file, index),
              ),
              _buildSheetAction(
                ctx,
                icon: Icons.file_copy_rounded,
                color: Colors.tealAccent,
                title: 'Duplicate to Nexora',
                subtitle: 'Create a copy in Nexora folder',
                onTap: () => _duplicateFile(file),
              ),
              _buildSheetAction(
                ctx,
                icon: Icons.delete_forever_rounded,
                color: Colors.redAccent,
                title: 'Delete from Disk',
                subtitle: 'Permanently delete file from storage',
                onTap: () => _deleteFileFromDisk(file, index),
              ),
              _buildSheetAction(
                ctx,
                icon: Icons.close_rounded,
                color: Colors.white54,
                title: 'Remove from List',
                subtitle: 'Keep on disk, remove from selection',
                onTap: () => _removeFile(file),
              ),
              const SizedBox(height: 12),
              _buildSheetCategory('Security & Tools'),
              _buildSheetAction(
                ctx,
                icon: Icons.fingerprint_rounded,
                color: Colors.purpleAccent,
                title: 'Compute Hashes',
                subtitle: 'MD5, SHA-1, SHA-256 checksums',
                onTap: () => _computeHashes(file),
              ),
              _buildSheetAction(
                ctx,
                icon: Icons.qr_code_2_rounded,
                color: Colors.orangeAccent,
                title: 'Generate QR Code',
                subtitle: 'Encode file path or text as QR',
                onTap: () => _showQrCode(file),
              ),
              _buildSheetAction(
                ctx,
                icon: Icons.copy_rounded,
                color: Colors.white70,
                title: 'Copy File Path',
                subtitle: 'Copy local path to clipboard',
                onTap: () => _copyPath(file),
              ),
              const SizedBox(height: 12),
              _buildSheetCategory('Share & Transfer'),
              _buildSheetAction(
                ctx,
                icon: Icons.share_rounded,
                color: AppColors.fileAccent,
                title: 'Share via System',
                subtitle: 'Open native share sheet',
                onTap: () => _shareFile(file),
              ),
              _buildSheetAction(
                ctx,
                icon: Icons.bluetooth_rounded,
                color: Colors.lightBlueAccent,
                title: 'Share via Bluetooth',
                subtitle: _pickedFiles.length > 1
                    ? 'Send ${_pickedFiles.length} selected files via Bluetooth'
                    : 'Send file via Bluetooth',
                onTap: () => _shareFilesViaBluetooth(
                  _pickedFiles.length > 1 ? _pickedFiles : [file],
                ),
              ),
              _buildSheetAction(
                ctx,
                icon: Icons.devices_rounded,
                color: Colors.greenAccent,
                title: 'Device Sharing',
                subtitle: 'Open local network transfer',
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const DeviceSharingScreen()),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSheetCategory(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6, left: 4),
      child: Text(
        title.toUpperCase(),
        style: const TextStyle(
          color: Colors.white38,
          fontSize: 11,
          fontWeight: FontWeight.bold,
          letterSpacing: 1.0,
        ),
      ),
    );
  }

  Widget _buildSheetAction(
    BuildContext sheetCtx, {
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, color: color, size: 20),
      ),
      title: Text(
        title,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: const TextStyle(color: Colors.white54, fontSize: 12),
      ),
      trailing: const Icon(Icons.chevron_right_rounded, color: Colors.white24),
      onTap: () {
        Navigator.of(sheetCtx).pop();
        onTap();
      },
    );
  }

  void _previewImage(PlatformFile file) {
    final path = file.path;
    if (path == null || !File(path).existsSync()) {
      AppToast.error(context, 'Image file not found on disk.');
      return;
    }
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(16),
        child: Stack(
          children: [
            InteractiveViewer(
              child: Center(child: Image.file(File(path))),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton(
                icon: const Icon(Icons.close_rounded, color: Colors.white),
                onPressed: () => Navigator.of(ctx).pop(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _viewAndEditText(PlatformFile file, int index) async {
    final path = file.path;
    if (path == null || !await File(path).exists()) {
      if (mounted) AppToast.error(context, 'File not found on disk.');
      return;
    }
    String initialText;
    try {
      initialText = await File(path).readAsString();
    } catch (e) {
      if (mounted) AppToast.error(context, 'Could not read text: $e');
      return;
    }
    if (!mounted) return;

    final controller = TextEditingController(text: initialText);
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0F172A),
        title: Text(
          file.name,
          style: const TextStyle(color: Colors.white, fontSize: 16),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: TextField(
            controller: controller,
            maxLines: 14,
            style: const TextStyle(
              color: Colors.white,
              fontFamily: 'monospace',
              fontSize: 13,
            ),
            decoration: InputDecoration(
              filled: true,
              fillColor: Colors.black26,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Close', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.fileAccent),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Save', style: TextStyle(color: Colors.black)),
          ),
        ],
      ),
    );

    if (saved == true) {
      try {
        final f = File(path);
        await f.writeAsString(controller.text);
        final newSize = await f.length();
        if (mounted) {
          setState(() {
            _pickedFiles[index] = PlatformFile(
              name: file.name,
              path: path,
              size: newSize,
            );
          });
          await _saveFilesIndex();
          AppToast.success(context, 'Saved ${file.name}');
        }
      } catch (e) {
        if (mounted) AppToast.error(context, 'Failed to save: $e');
      }
    }
  }

  Future<void> _showFileProperties(PlatformFile file) async {
    final path = file.path;
    FileStat? stat;
    bool exists = false;
    if (path != null) {
      final f = File(path);
      exists = await f.exists();
      if (exists) stat = await f.stat();
    }
    if (!mounted) return;

    final modifiedStr = stat != null
        ? DateFormat('yyyy-MM-dd HH:mm:ss').format(stat.modified)
        : 'Unknown';

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0F172A),
        title: const Text('File Properties',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _propRow('Name', file.name),
            _propRow('Extension', file.extension?.toUpperCase() ?? 'None'),
            _propRow('Size', '${file.size} bytes'),
            _propRow('Exists on Disk', exists ? 'Yes' : 'No'),
            _propRow('Modified', modifiedStr),
            _propRow('Path', path ?? 'N/A'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close', style: TextStyle(color: AppColors.fileAccent)),
          ),
        ],
      ),
    );
  }

  Widget _propRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: Colors.white38, fontSize: 11)),
          const SizedBox(height: 2),
          SelectableText(value,
              style: const TextStyle(color: Colors.white, fontSize: 13)),
        ],
      ),
    );
  }

  Future<void> _renameFile(PlatformFile file, int index) async {
    final path = file.path;
    if (path == null || !await File(path).exists()) {
      if (mounted) AppToast.error(context, 'File not found on disk.');
      return;
    }
    if (!mounted) return;

    final controller = TextEditingController(text: file.name);
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0F172A),
        title: const Text('Rename File', style: TextStyle(color: Colors.white)),
        content: TextField(
          controller: controller,
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(
            labelText: 'New File Name',
            labelStyle: TextStyle(color: Colors.white70),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.fileAccent),
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: const Text('Rename', style: TextStyle(color: Colors.black)),
          ),
        ],
      ),
    );

    if (newName == null || newName.isEmpty || newName == file.name) return;
    try {
      final oldFile = File(path);
      final newPath = '${oldFile.parent.path}${Platform.pathSeparator}$newName';
      final renamed = await oldFile.rename(newPath);
      final size = await renamed.length();
      if (mounted) {
        setState(() {
          _pickedFiles[index] = PlatformFile(
            name: newName,
            path: renamed.path,
            size: size,
          );
        });
        await _saveFilesIndex();
        AppToast.success(context, 'Renamed to $newName');
      }
    } catch (e) {
      if (mounted) AppToast.error(context, 'Rename failed: $e');
    }
  }

  Future<void> _duplicateFile(PlatformFile file) async {
    final path = file.path;
    if (path == null || !await File(path).exists()) {
      if (mounted) AppToast.error(context, 'File not found on disk.');
      return;
    }
    try {
      final dir = await _getTargetDirectory();
      final copyName = 'copy_${DateTime.now().millisecondsSinceEpoch}_${file.name}';
      final dest = File('${dir.path}${Platform.pathSeparator}$copyName');
      await File(path).copy(dest.path);
      final size = await dest.length();
      if (mounted) {
        setState(() {
          _pickedFiles.insert(
            0,
            PlatformFile(name: copyName, path: dest.path, size: size),
          );
        });
        await _saveFilesIndex();
        AppToast.success(context, 'Duplicated: $copyName');
      }
    } catch (e) {
      if (mounted) AppToast.error(context, 'Duplicate failed: $e');
    }
  }

  Future<void> _deleteFileFromDisk(PlatformFile file, int index) async {
    final path = file.path;
    if (path == null) {
      _removeFile(file);
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0F172A),
        title: const Text('Delete File?', style: TextStyle(color: Colors.white)),
        content: Text(
          'Permanently delete "${file.name}" from storage? This cannot be undone.',
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      final f = File(path);
      if (await f.exists()) await f.delete();
      if (mounted) {
        setState(() => _pickedFiles.removeAt(index));
        await _saveFilesIndex();
        AppToast.success(context, 'Deleted ${file.name}');
      }
    } catch (e) {
      if (mounted) AppToast.error(context, 'Delete failed: $e');
    }
  }

  Future<void> _computeHashes(PlatformFile file) async {
    final path = file.path;
    if (path == null || !await File(path).exists()) {
      if (mounted) AppToast.error(context, 'File not found on disk.');
      return;
    }
    try {
      final bytes = await File(path).readAsBytes();
      final md5Hash = md5.convert(bytes).toString();
      final sha1Hash = sha1.convert(bytes).toString();
      final sha256Hash = sha256.convert(bytes).toString();
      if (!mounted) return;

      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: const Color(0xFF0F172A),
          title: const Text('File Checksums', style: TextStyle(color: Colors.white)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _hashRow('MD5', md5Hash),
              _hashRow('SHA-1', sha1Hash),
              _hashRow('SHA-256', sha256Hash),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Close', style: TextStyle(color: AppColors.fileAccent)),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) AppToast.error(context, 'Hash failed: $e');
    }
  }

  Widget _hashRow(String label, String hash) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(label,
                  style: const TextStyle(
                      color: AppColors.fileAccent,
                      fontSize: 11,
                      fontWeight: FontWeight.bold)),
              InkWell(
                onTap: () {
                  Clipboard.setData(ClipboardData(text: hash));
                  AppToast.success(context, '$label copied');
                },
                child: const Icon(Icons.copy_rounded,
                    color: Colors.white54, size: 15),
              ),
            ],
          ),
          const SizedBox(height: 2),
          SelectableText(
            hash,
            style: const TextStyle(
                color: Colors.white70, fontSize: 11, fontFamily: 'monospace'),
          ),
        ],
      ),
    );
  }

  Future<void> _showQrCode(PlatformFile file) async {
    String qrData = file.path ?? file.name;
    final path = file.path;
    if (path != null && file.size < 1024 && await File(path).exists()) {
      try {
        final content = await File(path).readAsString();
        if (content.trim().isNotEmpty) qrData = content;
      } catch (_) {}
    }
    if (!mounted) return;

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0F172A),
        title: Text(file.name,
            style: const TextStyle(color: Colors.white, fontSize: 15),
            maxLines: 1,
            overflow: TextOverflow.ellipsis),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
              ),
              child: QrImageView(
                data: qrData,
                version: QrVersions.auto,
                size: 200,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Encoded ${utf8.encode(qrData).length} bytes',
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close', style: TextStyle(color: AppColors.fileAccent)),
          ),
        ],
      ),
    );
  }

  void _copyPath(PlatformFile file) {
    final text = file.path ?? file.name;
    Clipboard.setData(ClipboardData(text: text));
    AppToast.success(context, 'Copied to clipboard');
  }

  Widget _buildEmptyState() {
    return Container(
      margin: const EdgeInsets.only(top: 24),
      padding: const EdgeInsets.symmetric(vertical: 40),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: AppColors.fileAccent.withValues(alpha: 0.08),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.folder_open_rounded,
                color: AppColors.fileAccent.withValues(alpha: 0.5), size: 40),
          ),
          const SizedBox(height: 16),
          const Text(
            'No files selected yet',
            style: TextStyle(
                color: Colors.white60, fontSize: 16, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          const Text(
            'Pick files or create a sample document\nusing the actions above.',
            style: TextStyle(color: Colors.white38, fontSize: 12, height: 1.5),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
