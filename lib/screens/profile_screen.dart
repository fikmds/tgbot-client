import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../api/telegram_api.dart';
import '../core/bot_profile.dart';
import '../l10n.dart';
import '../ui/glass.dart';
import '../ui/toast.dart';

/// Bot profile: view + edit name, description, bio, photo.
/// All edits update the global BotProfile instantly — every screen
/// listening sees the change live (no reload needed).
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, required this.api});

  final TelegramApi api;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  L10n get _s => L10n.of(context);

  Future<void> _load() async {
    setState(() => _busy = true);
    await BotProfile.instance.refresh(widget.api);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _editField({
    required String title,
    required String current,
    required String hint,
    required int maxLen,
    required int maxLines,
    required Future<void> Function(String) save,
    required void Function(String) applyLocal,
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
              maxLines: maxLines,
              autofocus: true,
              decoration: InputDecoration(hintText: hint, counterText: ''),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: Text(_s.t('cancel'))),
                FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: Text(_s.t('save'))),
              ],
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final value = ctrl.text.trim();
    try {
      await save(value);
      applyLocal(value); // live update everywhere
      if (!mounted) return;
      showGlassToast(context, _s.t('saved'));
    } catch (e) {
      if (!mounted) return;
      showGlassToast(context, TelegramApi.friendlyError(e));
    }
  }

  Future<void> _changePhoto() async {
    try {
      final x = await ImagePicker()
          .pickImage(source: ImageSource.gallery, maxWidth: 800, maxHeight: 800);
      if (x == null || !mounted) return;
      showGlassToast(context, _s.t('uploading'));
      await widget.api.setMyProfilePhoto(File(x.path));
      await _load(); // pulls the new avatar bytes
      if (!mounted) return;
      showGlassToast(context, _s.t('photoUpdated'));
    } catch (e) {
      if (!mounted) return;
      showGlassToast(context, TelegramApi.friendlyError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = BotProfile.instance;
    final me = p.me;
    return TgBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          title: Text(_s.t('botProfile')),
        ),
        body: RefreshIndicator(
          onRefresh: _load,
          child: AnimatedBuilder(
            animation: p,
            builder: (ctx, _) => ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Center(
                  child: GestureDetector(
                    onTap: _changePhoto,
                    child: Stack(
                      children: [
                        TgAvatar(
                          name: p.firstName,
                          size: 110,
                          photoBytes: p.photo == null
                              ? null
                              : MemoryImage(p.photo!),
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
                  child: Text(p.firstName,
                      style: const TextStyle(
                          fontSize: 22, fontWeight: FontWeight.bold)),
                ),
                Center(
                  child: Text(
                    p.username.isEmpty ? '' : '@${p.username}',
                    style: const TextStyle(color: Tg.accent),
                  ),
                ),
                const SizedBox(height: 6),
                Center(
                  child: GlassPanel(
                    radius: 14,
                    blur: 14,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 4),
                    child: Text('ID: ${me['id'] ?? '—'}',
                        style: const TextStyle(fontSize: 12)),
                  ),
                ),
                const SizedBox(height: 20),
                GlassPanel(
                  radius: 24,
                  child: Column(
                    children: [
                      _row(
                        Icons.badge_outlined,
                        _s.t('fieldName'),
                        p.name.isEmpty ? '(${_s.t('default')})' : p.name,
                        () => _editField(
                          title: _s.t('fieldName'),
                          current: p.name,
                          hint: _s.t('nameHint'),
                          maxLen: 64,
                          maxLines: 1,
                          save: widget.api.setMyName,
                          applyLocal: BotProfile.instance.applyName,
                        ),
                      ),
                      const Divider(height: 24),
                      _row(
                        Icons.description_outlined,
                        _s.t('fieldDescription'),
                        p.description.isEmpty
                            ? '(${_s.t('empty')})'
                            : p.description,
                        () => _editField(
                          title: _s.t('fieldDescription'),
                          current: p.description,
                          hint: _s.t('descriptionHint'),
                          maxLen: 512,
                          maxLines: 3,
                          save: widget.api.setMyDescription,
                          applyLocal:
                              BotProfile.instance.applyDescription,
                        ),
                      ),
                      const Divider(height: 24),
                      _row(
                        Icons.info_outline,
                        _s.t('bio'),
                        p.bio.isEmpty ? '(${_s.t('empty')})' : p.bio,
                        () => _editField(
                          title: _s.t('bio'),
                          current: p.bio,
                          hint: _s.t('bioHint'),
                          maxLen: 120,
                          maxLines: 1,
                          save: widget.api.setMyShortDescription,
                          applyLocal: BotProfile.instance.applyBio,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                GlassPanel(
                  radius: 24,
                  child: Column(
                    children: [
                      _row(Icons.photo_camera_outlined, _s.t('changePhoto'),
                          _s.t('changePhotoHint'), _changePhoto),
                    ],
                  ),
                ),
                if (_busy)
                  const Padding(
                    padding: EdgeInsets.all(12),
                    child: Center(
                        child: CircularProgressIndicator(strokeWidth: 2)),
                  ),
              ],
            ),
          ),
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
                  Text(value,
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
