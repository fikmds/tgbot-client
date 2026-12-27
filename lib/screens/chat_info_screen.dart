import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../api/telegram_api.dart';
import '../ui/glass.dart';
import '../ui/toast.dart';

/// Chat info viewer: avatar, title, username, id, bio/description.
class ChatInfoScreen extends StatefulWidget {
  const ChatInfoScreen({
    super.key,
    required this.api,
    required this.chatId,
    required this.title,
  });

  final TelegramApi api;
  final int chatId;
  final String title;

  @override
  State<ChatInfoScreen> createState() => _ChatInfoScreenState();
}

class _ChatInfoScreenState extends State<ChatInfoScreen> {
  Map<String, dynamic>? _chat;
  Uint8List? _photo;
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final chat = await widget.api.getChat(widget.chatId);
      Uint8List? photo;
      final p = chat['photo'];
      if (p is Map) {
        final sizes =
            (Map<String, dynamic>.from(p)['sizes'] as List).cast<Map<String, dynamic>>();
        photo = Uint8List.fromList(
            await widget.api.downloadFile(sizes.last['file_id'].toString()));
      }
      if (!mounted) return;
      setState(() {
        _chat = chat;
        _photo = photo;
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(TelegramApi.friendlyError(e)),
        behavior: SnackBarBehavior.floating,
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _chat ?? {};
    final username = c['username']?.toString();
    final bio = c['bio']?.toString() ?? c['description']?.toString() ?? '';
    final type = c['type']?.toString() ?? '';
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: Text(c['title']?.toString() ?? widget.title),
      ),
      body: _busy
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const SizedBox(height: 8),
                Center(
                  child: TgAvatar(
                    name: c['title']?.toString() ?? widget.title,
                    size: 110,
                    photoBytes: _photo == null ? null : MemoryImage(_photo!),
                  ),
                ),
                const SizedBox(height: 12),
                Center(
                  child: Text(
                    c['title']?.toString() ?? widget.title,
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                  ),
                ),
                if (bio.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Center(
                    child: Text(
                      bio,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white70),
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                GlassPanel(
                  radius: 24,
                  child: Column(
                    children: [
                      _row('Tipe', type),
                      if (username != null && username.isNotEmpty)
                        _row('Username', '@$username'),
                      _row('Chat ID', '${c['id'] ?? widget.chatId}'),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  Widget _row(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: const TextStyle(fontSize: 12, color: Colors.white60)),
                  const SizedBox(height: 2),
                  Text(value),
                ],
              ),
            ),
          ],
        ),
      );
}
