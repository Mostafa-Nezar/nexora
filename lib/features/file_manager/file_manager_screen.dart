import 'dart:async';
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
        final additions = result.files.where((candidate) {
          final candidateKey = candidate.path ?? candidate.name;
          return !_pickedFiles.any(
            (existing) => (existing.path ?? existing.name) == candidateKey,
          );
        }).toList();
        setState(() => _pickedFiles.addAll(additions));
        final count = additions.length;
        AppToast.success(context, count == 1
            ? 'Added: ${additions.first.name}'
            : count == 0
                ? 'Those files are already selected.'
                : 'Added $count files');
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

    void disposeDialogControllersAfterFrame() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        nameController.dispose();
        extController.dispose();
        contentController.dispose();
      });
    }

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

    if (confirmed != true) {
      disposeDialogControllersAfterFrame();
      return;
    }

    final rawName = nameController.text.trim();
    final rawExt = extController.text.trim().replaceFirst(RegExp(r'^\.+'), '');
    final content = contentController.text;
    disposeDialogControllersAfterFrame();

    // Let the dialog route finish removing its inherited widgets before the
    // file operation or a SnackBar updates the underlying screen.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;

    if (rawName.isEmpty) {
      AppToast.error(context, 'Please enter a file name.');
      return;
    }

    final fileName = rawName.contains('.') || rawExt.isEmpty
        ? rawName
        : '$rawName.$rawExt';

    try {
      // Always create the working copy in app storage first. Direct writes to
      // /storage/emulated/0/Download are blocked by Scoped Storage on modern
      // Android devices.
      final appDocDir = await getApplicationDocumentsDirectory();
      final dir = Directory('${appDocDir.path}${Platform.pathSeparator}nexora');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final file = File('${dir.path}${Platform.pathSeparator}$fileName');
      await file.writeAsString(content);

      final fileSize = await file.length();
      final platformFile = PlatformFile(
        name: fileName,
        path: file.path,
        size: fileSize,
      );

      if (Platform.isAndroid) {
        // MediaStore owns the public Downloads collection and creates
        // Downloads/nexora on the first successful insert.
        const deviceChannel = MethodChannel('com.mostafanazar.nexora/bluetooth');
        await deviceChannel.invokeMethod('publishFileToDownloads', {
          'sourcePath': file.path,
          'fileName': fileName,
        });
      }

      HapticFeedback.lightImpact();
      if (mounted) {
        setState(() {
          _pickedFiles.insert(0, platformFile);
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) AppToast.success(context, 'Created: $fileName');
        });
      }
    } catch (e) {
      if (mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) AppToast.error(context, 'Failed to create file: $e');
        });
      }
    }
  }

  Future<File> _syncToDeviceFiles(File file, {String? oldFileName}) async {
    File syncedFile = file;
    try {
      final targetDir = await _getTargetDirectory();
      final fileName = file.uri.pathSegments.last;
      if (oldFileName != null && oldFileName != fileName) {
        final oldPublic = File('${targetDir.path}${Platform.pathSeparator}$oldFileName');
        if (await oldPublic.exists()) {
          await oldPublic.delete();
        }
      }
      if (!file.path.startsWith(targetDir.path)) {
        final publicPath = '${targetDir.path}${Platform.pathSeparator}$fileName';
        syncedFile = await file.copy(publicPath);
      }
      if (Platform.isAndroid) {
        const btChannel = MethodChannel('com.mostafanazar.nexora/bluetooth');
        await btChannel.invokeMethod('scanFile', {'path': syncedFile.path});
      }
    } catch (_) {
      // Best-effort sync to public Downloads/nexora and MediaStore
    }
    return syncedFile;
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
    final validFiles = files.where((f) => f.path != null).toList();
    if (validFiles.isEmpty) {
      if (mounted) AppToast.error(context, 'Selected file has no local path.');
      return;
    }
    try {
      const btChannel = MethodChannel('com.mostafanazar.nexora/bluetooth');
      await btChannel.invokeMethod('shareViaBluetooth', {
        'paths': validFiles.map((file) => file.path!).toList(),
      });
      if (mounted) {
        AppToast.success(
          context,
          validFiles.length == 1
              ? 'Choose a Bluetooth device to send ${validFiles.first.name}.'
              : 'Choose a Bluetooth device to send ${validFiles.length} files.',
        );
      }
    } catch (e) {
      if (mounted) AppToast.error(context, 'Could not start Bluetooth sharing: $e');
    }
  }

  void _removeFile(PlatformFile file) {
    setState(() => _pickedFiles.remove(file));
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
    final String displaySize;
    if (file.size < 1024) {
      displaySize = '${file.size} B';
    } else if (file.size < 1024 * 1024) {
      displaySize = '${(file.size / 1024).toStringAsFixed(1)} KB';
    } else {
      displaySize = '${(file.size / (1024 * 1024)).toStringAsFixed(2)} MB';
    }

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
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // File type icon block
              Container(
                width: 60,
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
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.more_vert_rounded,
                      color: Colors.white70, size: 20),
                  onPressed: () => _showFileOperationsSheet(file, index),
                  tooltip: 'More actions',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded,
                      color: Colors.white38, size: 18),
                  onPressed: () => _removeFile(file),
                  tooltip: 'Remove',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                ),
                const SizedBox(width: 4),
              ],
            ),
          ],
        ),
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
                subtitle: 'Send this file via Bluetooth',
                onTap: () => _shareFilesViaBluetooth([file]),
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
        final synced = await _syncToDeviceFiles(f);
        final newSize = await synced.length();
        if (mounted) {
          setState(() {
            _pickedFiles[index] = PlatformFile(
              name: file.name,
              path: synced.path,
              size: newSize,
            );
          });
          AppToast.success(context, 'Saved changes to ${file.name}');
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
      final synced = await _syncToDeviceFiles(renamed, oldFileName: file.name);
      final size = await synced.length();
      if (mounted) {
        setState(() {
          _pickedFiles[index] = PlatformFile(
            name: newName,
            path: synced.path,
            size: size,
          );
        });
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

class _BluetoothShareSheet extends StatefulWidget {
  final PlatformFile file;
  const _BluetoothShareSheet({required this.file});

  @override
  State<_BluetoothShareSheet> createState() => _BluetoothShareSheetState();
}

class _BluetoothShareSheetState extends State<_BluetoothShareSheet> {
  static const _btChannel = MethodChannel('com.mostafanazar.nexora/bluetooth');
  static const _btEvents = EventChannel('com.mostafanazar.nexora/bluetooth_events');

  StreamSubscription? _sub;
  final List<Map<String, dynamic>> _devices = [];
  bool _isScanning = false;
  String _statusText = 'Initializing Bluetooth...';
  String _transferState = 'idle'; // idle | connecting | sending | success | error
  double _progress = 0.0;
  String? _selectedAddress;

  @override
  void initState() {
    super.initState();
    _initBluetoothAndScan();
  }

  @override
  void dispose() {
    _sub?.cancel();
    _btChannel.invokeMethod('stopClassicDiscovery').catchError((_) {});
    super.dispose();
  }

  Future<void> _initBluetoothAndScan() async {
    try {
      final granted = await _btChannel.invokeMethod<bool>('requestPermissions') ?? false;
      if (!granted) {
        if (mounted) setState(() => _statusText = 'Bluetooth permissions denied.');
        return;
      }
      final enabled = await _btChannel.invokeMethod<bool>('enableBluetooth') ?? false;
      if (!enabled) {
        if (mounted) setState(() => _statusText = 'Please turn on Bluetooth, then tap Scan.');
        return;
      }
      _sub = _btEvents.receiveBroadcastStream().listen(_onBtEvent);
      await _loadBondedAndScan();
    } catch (_) {
      if (mounted) setState(() => _statusText = 'Unable to initialize Bluetooth.');
    }
  }

  Future<void> _loadBondedAndScan() async {
    if (!mounted) return;
    setState(() {
      _isScanning = true;
      _statusText = 'Scanning for nearby devices...';
    });
    try {
      final bonded = await _btChannel.invokeMethod<List<dynamic>>('getBondedDevices') ?? [];
      for (final item in bonded) {
        if (item is Map) {
          _upsertDevice(Map<String, dynamic>.from(item));
        }
      }
      await _btChannel.invokeMethod('startClassicDiscovery');
    } catch (_) {
      if (mounted) {
        setState(() {
          _isScanning = false;
          _statusText = 'Could not scan for nearby devices.';
        });
      }
    }
  }

  void _upsertDevice(Map<String, dynamic> dev) {
    final addr = dev['address']?.toString();
    if (addr == null || addr.isEmpty) return;
    final idx = _devices.indexWhere((d) => d['address'] == addr);
    if (idx >= 0) {
      _devices[idx] = {..._devices[idx], ...dev};
    } else {
      _devices.add(dev);
    }
    if (mounted) setState(() {});
  }

  void _onBtEvent(dynamic event) {
    if (event is! Map || !mounted) return;
    final type = event['type']?.toString();
    if (type == 'device_found') {
      _upsertDevice({
        'name': event['name'] ?? 'Unknown Device',
        'address': event['address'] ?? '',
        'bonded': event['bonded'] ?? false,
      });
    } else if (type == 'discovery_finished') {
      setState(() {
        _isScanning = false;
        if (_transferState == 'idle') {
          _statusText = _devices.isEmpty ? 'No devices found.' : 'Select a device to send';
        }
      });
    } else if (type == 'transfer_progress') {
      final status = event['status']?.toString() ?? 'sending';
      final sent = (event['sent'] as num?)?.toDouble() ?? 0.0;
      final total = (event['total'] as num?)?.toDouble() ?? 1.0;
      final msg = event['message']?.toString() ?? '';
      setState(() {
        _transferState = status;
        _progress = total > 0 ? (sent / total).clamp(0.0, 1.0) : 0.0;
        _statusText = msg.isNotEmpty ? msg : status;
      });
    }
  }

  Future<void> _sendToDevice(Map<String, dynamic> device) async {
    final addr = device['address']?.toString();
    final path = widget.file.path;
    if (addr == null || path == null) return;
    setState(() {
      _selectedAddress = addr;
      _transferState = 'connecting';
      _progress = 0.0;
      _statusText = 'Connecting to ${device['name']}...';
    });
    try {
      await _btChannel.invokeMethod('sendFileToDevice', {
        'address': addr,
        'path': path,
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _transferState = 'error';
          _statusText = 'Could not start file transfer.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.bluetooth_rounded, color: Colors.cyanAccent, size: 22),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Share "${widget.file.name}"',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (_transferState == 'idle')
                  IconButton(
                    icon: Icon(
                      _isScanning ? Icons.stop_rounded : Icons.refresh_rounded,
                      color: Colors.cyanAccent,
                    ),
                    onPressed: _isScanning
                        ? () => _btChannel.invokeMethod('stopClassicDiscovery')
                        : _loadBondedAndScan,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              _statusText,
              style: TextStyle(
                color: _transferState == 'error'
                    ? Colors.redAccent
                    : _transferState == 'success'
                        ? Colors.greenAccent
                        : Colors.white70,
                fontSize: 13,
              ),
            ),
            if (_transferState == 'connecting' || _transferState == 'sending') ...[
              const SizedBox(height: 12),
              LinearProgressIndicator(
                value: _transferState == 'connecting' ? null : _progress,
                backgroundColor: Colors.white12,
                color: Colors.cyanAccent,
              ),
              const SizedBox(height: 6),
              Text(
                '${(_progress * 100).toStringAsFixed(0)}%',
                style: const TextStyle(color: Colors.cyanAccent, fontSize: 12),
              ),
            ],
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 280),
              child: _devices.isEmpty
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'No Bluetooth devices yet.',
                          style: TextStyle(color: Colors.white38),
                        ),
                      ),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      itemCount: _devices.length,
                      separatorBuilder: (_, __) => const Divider(color: Colors.white10, height: 1),
                      itemBuilder: (ctx, i) {
                        final d = _devices[i];
                        final name = d['name']?.toString() ?? 'Unknown';
                        final addr = d['address']?.toString() ?? '';
                        final isSelected = addr == _selectedAddress;
                        return ListTile(
                          leading: Icon(
                            Icons.devices_rounded,
                            color: isSelected ? Colors.cyanAccent : Colors.white54,
                          ),
                          title: Text(name, style: const TextStyle(color: Colors.white, fontSize: 14)),
                          subtitle: Text(addr, style: const TextStyle(color: Colors.white38, fontSize: 11)),
                          trailing: isSelected && _transferState == 'sending'
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.cyanAccent),
                                )
                              : const Icon(Icons.send_rounded, color: Colors.cyanAccent, size: 18),
                          onTap: (_transferState == 'connecting' || _transferState == 'sending')
                              ? null
                              : () => _sendToDevice(d),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
