import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../api/telegram_api.dart';
import '../main.dart' show prefs;
import 'chat_screen.dart';
import 'token_screen.dart';

/// Main shell: chat list with live long-polling updates + drawer.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  TelegramApi? _api;
  List<Map<String, dynamic>> _chats = [];
  int _updateOffset = 0;
  bool _loading = true;
  String? _error;
  Timer? _pollTimer;
  StreamSubscription? _pollSub;

  @override
  void initState() {
    super.initState();
    _loadCachedChats();
    _startPolling();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _pollSub?.cancel();
    super.dispose();
  }

  String get _token => prefs.getString('bot_token') ?? '';

  void _loadCachedChats() {
    final raw = prefs.getString('cached_chats');
    if (raw != null) {
      setState(() {
        _chats = (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
        _loading = false;
      });
    }
  }

  Future<void> _saveCachedChats() async {
    await prefs.setString('cached_chats', jsonEncode(_chats));
  }

  void _startPolling() {
    _api = TelegramApi(_token);
    _pollLoop();
  }

  Future<void> _pollLoop() async {
    while (mounted) {
      try {
        final updates = await _api!.getUpdates(offset: _updateOffset);
        if (!mounted) return;
        if (updates.isNotEmpty) {
          _updateOffset =
              (updates.last['update_id'] as int) + 1; // ack old updates
          _absorbUpdates(updates);
        }
        setState(() => _error = null);
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _error = TelegramApi.friendlyError(e);
        });
        await Future.delayed(const Duration(seconds: 5));
      }
    }
  }

  void _absorbUpdates(List<Map<String, dynamic>> updates) {
    bool changed = false;
    for (final u in updates) {
      final msg = UpdateParser.messageOf(u);
      if (msg == null) continue;
      final key = UpdateParser.chatKey(msg);
      final chat = UpdateParser.chatOf(msg);
      final idx = _chats.indexWhere((c) => c['id'] == key);
      final entry = {
        'id': key,
        'title': _chatTitle(chat),
        'type': chat['type'],
        'last_text': UpdateParser.summary(msg),
        'last_date': msg['date'] ?? 0,
        'unread': idx < 0,
      };
      if (idx >= 0) {
        _chats[idx] = entry;
      } else {
        _chats.add(entry);
      }
      changed = true;
    }
    if (changed) {
      _chats.sort((a, b) =>
          ((b['last_date'] ?? 0) as int).compareTo((a['last_date'] ?? 0) as int));
      setState(() => _loading = false);
      _saveCachedChats();
    }
  }

  String _chatTitle(Map<String, dynamic> chat) {
    final type = chat['type'];
    if (type == 'private') {
      return [
        chat['first_name'],
        chat['last_name'],
      ].whereType<String>().join(' ');
    }
    return chat['title']?.toString() ??
        chat['username']?.toString() ??
        'Chat ${chat['id']}';
  }

  void _openChat(Map<String, dynamic> chat) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ChatScreen(
        chatId: int.parse(chat['id'].toString()),
        title: chat['title'].toString(),
        api: TelegramApi(_token),
      ),
    ));
    setState(() => chat['unread'] = false);
    _saveCachedChats();
  }

  void _openNewChatDialog() {
    final ctrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Chat baru'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Chat ID',
            helperText:
                'ID numerik user/grup/channel. Kirim /start dulu ke bot supaya bot bisa chat.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () {
              final id = int.tryParse(ctrl.text.trim());
              Navigator.pop(ctx);
              if (id != null) {
                _openChat({
                  'id': id.toString(),
                  'title': 'Chat $id',
                  'type': 'private',
                });
              }
            },
            child: const Text('Buka'),
          ),
        ],
      ),
    );
  }

  Future<void> _logout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Logout?'),
        content: const Text('Token akan dihapus dari device ini.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Logout'),
          ),
        ],
      ),
    );
    if (ok == true) {
      _pollTimer?.cancel();
      await prefs.clear();
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const TokenScreen()),
        (_) => false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final botName = prefs.getString('bot_name') ?? 'Bot';
    final botUsername = prefs.getString('bot_username') ?? '';
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(botName),
            if (botUsername.isNotEmpty)
              Text('@$botUsername', style: const TextStyle(fontSize: 12)),
          ],
        ),
        actions: [
          if (_error != null)
            IconButton(
              icon: const Icon(Icons.error_outline, color: Colors.redAccent),
              tooltip: _error,
              onPressed: () {},
            ),
        ],
      ),
      drawer: Drawer(
        child: ListView(
          children: [
            UserAccountsDrawerHeader(
              accountName: Text(botName),
              accountEmail: Text(botUsername.isNotEmpty ? '@$botUsername' : ''),
              currentAccountPicture: const CircleAvatar(
                child: Icon(Icons.smart_toy),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.add_comment_outlined),
              title: const Text('Chat baru (by ID)'),
              onTap: () {
                Navigator.pop(context);
                _openNewChatDialog();
              },
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.logout),
              title: const Text('Logout'),
              onTap: _logout,
            ),
            AboutListTile(
              applicationName: 'TG Bot Client',
              applicationVersion: '1.0.0',
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openNewChatDialog,
        icon: const Icon(Icons.chat_bubble_outline),
        label: const Text('New Chat'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _chats.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.inbox_outlined, size: 64),
                        const SizedBox(height: 12),
                        const Text(
                          'Belum ada chat.\n'
                          'Kirim pesan ke bot lo di Telegram, '
                          'atau buka chat baru pakai Chat ID.',
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: () async {
                    _absorbUpdates(await _api!.getUpdates(offset: _updateOffset, timeoutSec: 0));
                  },
                  child: ListView.separated(
                    itemCount: _chats.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (ctx, i) {
                      final c = _chats[i];
                      return ListTile(
                        leading: CircleAvatar(child: Text(c['title'][0].toUpperCase())),
                        title: Text(
                          c['title'].toString(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          c['last_text']?.toString() ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: c['unread'] == true
                            ? const CircleAvatar(
                                radius: 5,
                                backgroundColor: Color(0xFF2AABEE),
                              )
                            : null,
                        onTap: () => _openChat(c),
                      );
                    },
                  ),
                ),
    );
  }
}
