import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../api/telegram_api.dart';
import '../ui/glass.dart';

/// Bot profile: view + edit name, description, bio (short description),
/// and change the profile photo.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, required this.api});

  final TelegramApi api;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  Map<String, dynamic>? _me;
  String _name = '', _description = '', _bio = '';
  Uint8List? _photo;
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final me = await widget.api.getMe();
      final name = (await widget.api.getMyName())['name']?.toString() ?? '';
      final desc =
          (await widget.api.getMyDescription())['description']?.toString() ?? '';
      final bio =
          (await widget.api.getMyShortDescription())['short_description']
                  ?.toString() ??
              '';
      Uint8List? photo;
      try {
        final photos = await widget.api.myProfilePhotos();
        if (photos.isNotEmpty) {
          final sizes = (photos.first['sizes'] as List).cast<Map<String, dynamic>>();
          final fileId = sizes.last['file_id'].toString();
          photo = Uint8List.fromList(await widget.api.downloadFile(fileId));
        }
      } catch (_) {/* avatar optional */}
      if (!mounted) return;
      setState(() {
        _me = me;
        _name = name;
        _description = desc;
        _bio = bio;
        _photo = photo;
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _toast(TelegramApi.friendlyError(e));
    }
  }

  void _toast(String m) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(m), behavior: SnackBarBehavior.floating));

  Future<void> _editField({
    required String title,
    required String current,
    required String hint,
    required int maxLen,
    required Future<void> Function(String) save,
  }) async {
    final ctrl = TextEditingController(text: current);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => GlassPanel(
        radius: 28,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              maxLength: maxLen,
              maxLines: title == 'Description' ? 3 : 1,
              autofocus: true,
              decoration: InputDecoration(hintText: hint, counterText: ''),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Batal')),
                FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Simpan')),
              ],
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      await save(ctrl.text.trim());
      _toast('Tersimpan ✓');
      _load();
    } catch (e) {
      _toast(TelegramApi.friendlyError(e));
    }
  }

  Future<void> _changePhoto() async {
    try {
      final x = await ImagePicker()
          .pickImage(source: ImageSource.gallery, maxWidth: 800, maxHeight: 800);
      if (x == null) return;
      setState(() => _busy = true);
      await widget.api.setMyProfilePhoto(File(x.path));
      _toast('Foto profil bot diupdate ✓');
      _load();
    } catch (e) {
      setState(() => _busy = false);
      _toast(TelegramApi.friendlyError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_busy && _me == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final me = _me ?? {};
    final username = me['username']?.toString() ?? '';
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Text('Profil Bot'),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Center(
              child: GestureDetector(
                onTap: _changePhoto,
                child: Stack(
                  children: [
                    TgAvatar(
                      name: me['first_name']?.toString() ?? 'Bot',
                      size: 110,
                      photoBytes:
                          _photo == null ? null : MemoryImage(_photo!),
                    ),
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: GlassPanel(
                        radius: 16,
                        blur: 16,
                        padding: const EdgeInsets.all(6),
                        child: const Icon(Icons.photo_camera, size: 18),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Center(
              child: Text(
                me['first_name']?.toString() ?? '',
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
            ),
            Center(
              child: Text(
                username.isEmpty ? '' : '@$username',
                style: const TextStyle(color: Tg.accent),
              ),
            ),
            const SizedBox(height: 6),
            Center(
              child: GlassPanel(
                radius: 14,
                blur: 14,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: Text('ID: ${me['id']}',
                    style: const TextStyle(fontSize: 12)),
              ),
            ),
            const SizedBox(height: 20),
            GlassPanel(
              radius: 24,
              child: Column(
                children: [
                  _row(Icons.badge_outlined, 'Name',
                      _name.isEmpty ? '(default)' : _name, () => _editField(
                        title: 'Name',
                        current: _name,
                        hint: 'Nama bot (0-64)',
                        maxLen: 64,
                        save: widget.api.setMyName,
                      )),
                  const Divider(height: 24),
                  _row(Icons.description_outlined, 'Description',
                      _description.isEmpty ? '(kosong)' : _description,
                      () => _editField(
                        title: 'Description',
                        current: _description,
                        hint: 'Ditampilkan saat chat kosong (0-512)',
                        maxLen: 512,
                        save: widget.api.setMyDescription,
                      )),
                  const Divider(height: 24),
                  _row(Icons.info_outline, 'Bio',
                      _bio.isEmpty ? '(kosong)' : _bio, () => _editField(
                        title: 'Bio',
                        current: _bio,
                        hint: 'Short description di profil (0-120)',
                        maxLen: 120,
                        save: widget.api.setMyShortDescription,
                      )),
                ],
              ),
            ),
            const SizedBox(height: 12),
            GlassPanel(
              radius: 24,
              child: Column(
                children: [
                  _row(Icons.photo_camera_outlined, 'Ganti Foto Profil',
                      'Ketuk avatar atau baris ini', _changePhoto),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(IconData icon, String label, String value, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Icon(icon, size: 20, color: Tg.accent),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label,
                      style: const TextStyle(
                          fontSize: 12, color: Colors.white60)),
                  const SizedBox(height: 2),
                  Text(value.isEmpty ? '(kosong)' : value,
                      maxLines: 2, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, size: 20, color: Colors.white38),
          ],
        ),
      ),
    );
  }
}
