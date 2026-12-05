import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import '../../../models/api_models.dart';
import '../../../utils/image_decode.dart';
import '../../../utils/image_upload.dart';

class EditPlaylistResult {
  final String name;
  final String? description, newImagePath;
  final bool clearCustomImage;

  EditPlaylistResult({required this.name, this.description, this.newImagePath, required this.clearCustomImage});
}

class EditPlaylistDialog extends StatefulWidget {
  final PlaylistModel playlist;
  const EditPlaylistDialog({super.key, required this.playlist});

  @override
  State<EditPlaylistDialog> createState() => _EditPlaylistDialogState();
}

class _EditPlaylistDialogState extends State<EditPlaylistDialog> {
  late final _nameCtrl = TextEditingController(text: widget.playlist.name);
  late final _descCtrl = TextEditingController(text: widget.playlist.description ?? '');
  String? _newImagePath;
  bool _removeImage = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    final pickedPath = (await FilePicker.pickFile(type: FileType.image))?.path;
    if (pickedPath == null) return;
    final dir = Directory('${(await getApplicationDocumentsDirectory()).path}/playlist_images');
    if (!await dir.exists()) await dir.create(recursive: true);
    final original = await File(pickedPath).readAsBytes();
    final bytes = await downscaleIfOversized(original);
    final ext = identical(bytes, original) ? path.extension(pickedPath) : '.png';
    final dest = '${dir.path}/${widget.playlist.id}_${DateTime.now().millisecondsSinceEpoch}$ext';
    await File(dest).writeAsBytes(bytes, flush: true);
    if (!mounted) return;
    setState(() {
      _newImagePath = dest;
      _removeImage = false;
    });
  }

  Widget _buildImagePreview() {
    final imagePath = _removeImage ? null : (_newImagePath ?? widget.playlist.customImagePath);
    if (imagePath != null && File(imagePath).existsSync()) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image(
          image: resizedForDisplay(context, FileImage(File(imagePath)), 120),
          width: 120,
          height: 120,
          fit: BoxFit.cover,
        ),
      );
    }
    return Container(
      width: 120,
      height: 120,
      decoration: BoxDecoration(color: Colors.grey[800], borderRadius: BorderRadius.circular(8)),
      child: const Icon(Icons.queue_music, size: 48, color: Colors.grey),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasImage = (_newImagePath != null || widget.playlist.customImagePath != null) && !_removeImage;
    return AlertDialog(
      title: const Text('Edit Playlist'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GestureDetector(onTap: _pickImage, child: _buildImagePreview()),
            const SizedBox(height: 8),
            TextButton.icon(onPressed: _pickImage, icon: const Icon(Icons.camera_alt, size: 18), label: const Text('Change Photo')),
            if (hasImage)
              TextButton.icon(
                onPressed: () => setState(() {
                  _removeImage = true;
                  _newImagePath = null;
                }),
                icon: const Icon(Icons.delete, size: 16),
                label: const Text('Remove Photo'),
                style: TextButton.styleFrom(foregroundColor: Colors.red),
              ),
            const SizedBox(height: 16),
            TextField(
              controller: _nameCtrl,
              decoration: const InputDecoration(labelText: 'Name', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _descCtrl,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Description (optional)', border: OutlineInputBorder()),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            final desc = _descCtrl.text.trim();
            Navigator.pop(
              context,
              EditPlaylistResult(
                name: _nameCtrl.text.trim(),
                description: desc.isEmpty ? null : desc,
                newImagePath: _newImagePath,
                clearCustomImage: _removeImage,
              ),
            );
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}

Future<EditPlaylistResult?> showEditPlaylistDialog(BuildContext context, PlaylistModel playlist) =>
    showDialog<EditPlaylistResult>(context: context, builder: (_) => EditPlaylistDialog(playlist: playlist));
