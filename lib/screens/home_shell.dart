import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/material.dart';

import '../api/telegram_api.dart';
import '../main.dart' show prefs;
import '../ui/glass.dart';
import 'chat_info_screen.dart';
import 'chat_screen.dart';
import 'profile_screen.dart';
import 'token_screen.dart';

/// Telegram-style chat list with liquid glass header, search and
/// avatar-tap access to the bot profile.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  TelegramApi? _api;
  List<Map<String, dynamic>> _chats = [];
  List<Map<String, dynamic>> _filtered = [];
  String _query = '';
  int _updateOffset = 0;
  bool _loading = true;
  String? _error;
  StreamSubscription? _pollSub;
  Uint8List? _botPhoto;

  @override
  void initState() {
    super.initState();
    _loadCachedChats();
    _api = TelegramApi(prefs.getString('bot_token') ?? '');
    _loadBotAvatar();
    _pollLoop();
  }

  @override
  void dispose() {
    _pollSub?.cancel();
    super.dispose();
  }

  Future<void> _loadBotAvatar() async {
    try {
      final photos = await _api!.myProfilePhotos();
      if (photos.isNotEmpty && mounted) {
        final sizes =
            (photos.first['sizes'] as List).cast<Map<String, dynamic>>();
        final bytes = Uint8List.fromList(
            await _api!.downloadFile(sizes.last['file_id'].toString()));
        setState(() => _botPhoto = bytes);
      }
    } catch (_) {/* optional */}
  }

  void _loadCachedChats() {
    final raw = prefs.getString('cached_chats');
    if (raw != null) {
      setState(() {
        _chats = (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
        _filtered = _chats;
        _loading = false;
      });
    }
  }

  Future<void> _saveCachedChats() async {
    await prefs.setString('cached_chats', jsonEncode(_chats));
  }

  Future<void> _pollLoop() async {
    while (mounted) {
      try {
        final updates = await _api!.getUpdates(offset: _updateOffset);
        if (!mounted) return;
        if (updates.isNotEmpty) {
          _updateOffset = (updates.last['update_id'] as int) + 1;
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
      _applyFilter();
      _saveCachedChats();
    }
  }

  void _applyFilter() {
    final q = _query.toLowerCase();
    setState(() {
      _loading = false;
      _filtered = q.isEmpty
          ? _chats
          : _chats
              .where((c) => (c['title'] as String?)?.toLowerCase().contains(q) == true ||
                  (c['last_text'] as String?)?.toLowerCase().contains(q) == true)
              .toList();
    });
  }

  String _chatTitle(Map<String, dynamic> chat) {
    final type = chat['type'];
    if (type == 'private') {
      return [chat['first_name'], chat['last_name']]
          .whereType<String>()
          .join(' ');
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
        api: _api!,
      ),
    ));
    setState(() => chat['unread'] = false);
    _saveCachedChats();
  }

  void _openNewChatDialog() {
    final ctrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => GlassPanel(
        radius: 28,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Chat baru',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              keyboardType: TextInputType.number,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Chat ID',
                helperText: 'Kirim /start dulu ke bot supaya bisa chat.',
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Batal')),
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
          ],
        ),
      ),
    );
  }

  Future<void> _logout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => GlassPanel(
        radius: 28,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Logout?',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 8),
            const Text('Token akan dihapus dari device ini.'),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Batal')),
                FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Logout')),
              ],
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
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
    return TgBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: CustomScrollView(
          slivers: [
            SliverAppBar(
              expandedHeight: 150,
              pinned: true,
              automaticallyImplyLeading: false,
              backgroundColor: Colors.transparent,
              flexibleSpace: ClipRect(
                child: BackdropFilter(
                  filter:
                      ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                  child: FlexibleSpaceBar(
                    background: SafeArea(
                      child: Padding(
                        padding:
                            const EdgeInsets.fromLTRB(16, 8, 16, 8),
                        child: Row(
                          children: [
                            GestureDetector(
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) =>
                                      ProfileScreen(api: _api!),
                                ),
                              ),
                              child: TgAvatar(
                                name: botName,
                                size: 52,
                                photoBytes: _botPhoto == null
                                    ? null
                                    : MemoryImage(_botPhoto!),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment:
                                    CrossAxisAlignment.start,
                                mainAxisAlignment:
                                    MainAxisAlignment.center,
                                children: [
                                  Text(botName,
                                      style: const TextStyle(
                                          fontWeight:
                                              FontWeight.bold,
                                          fontSize: 18)),
                                  if (botUsername.isNotEmpty)
                                    Text('@$botUsername',
                                        style: TextStyle(
                                            fontSize: 12,
                                            color: Colors.white60)),
                                ],
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.more_vert),
                              onPressed: () {
                                showModalBottomSheet(
                                  context: context,
                                  backgroundColor:
                                      Colors.transparent,
                                  showDragHandle: true,
                                  builder: (_) => GlassPanel(
                                    radius: 28,
                                    child: Column(
                                      mainAxisSize:
                                          MainAxisSize.min,
                                      children: [
                                        ListTile(
                                          leading: const Icon(
                                              Icons
                                                  .person_outline),
                                          title: const Text(
                                              'Profil Bot'),
                                          onTap: () {
                                            Navigator.pop(context);
                                            Navigator.of(context)
                                                .push(MaterialPageRoute(
                                              builder: (_) =>
                                                  ProfileScreen(
                                                      api:
                                                          _api!),
                                            ));
                                          },
                                        ),
                                        ListTile(
                                          leading: const Icon(Icons
                                              .logout),
                                          title:
                                              const Text('Logout'),
                                          onTap: () {
                                            Navigator.pop(context);
                                            _logout();
                                          },
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                    titlePadding: EdgeInsets.zero,
                  ),
                ),
              ),
              bottom: PreferredSize(
                preferredSize: const Size.fromHeight(64),
                child: Padding(
                  padding:
                      const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: GlassPanel(
                    radius: 18,
                    blur: 18,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 4),
                    child: TextField(
                      onChanged: (v) {
                        _query = v;
                        _applyFilter();
                      },
                      decoration: const InputDecoration(
                        icon: Icon(Icons.search,
                            size: 20, color: Colors.white60),
                        hintText: 'Cari chat…',
                        border: InputBorder.none,
                        isDense: true,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  children: [
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: GlassPanel(
                          radius: 14,
                          blur: 14,
                          padding: const EdgeInsets.all(10),
                          child: Row(
                            children: [
                              const Icon(Icons.error_outline,
                                  color: Colors.redAccent, size: 18),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(_error!,
                                    style: const TextStyle(
                                        fontSize: 12)),
                              ),
                            ],
                          ),
                        ),
                      ),
                    const SizedBox(height: 8),
                  ],
                ),
              ),
            ),
            if (_loading && _chats.isEmpty)
              const SliverFillRemaining(
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_filtered.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: GlassPanel(
                    radius: 24,
                    child: const Padding(
                      padding: EdgeInsets.all(20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.inbox_outlined, size: 48),
                          SizedBox(height: 12),
                          Text(
                            'Belum ada chat.\nKirim pesan ke bot lo,\natau buka chat baru via tombol +',
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              )
            else
              SliverList(
                delegate: SliverChildBuilderDelegate(
                  (ctx, i) {
                    final c = _filtered[i];
                    final title = c['title'].toString();
                    final date = c['last_date'] != null
                        ? DateTime.fromMillisecondsSinceEpoch(
                            (c['last_date'] as int) * 1000)
                        : null;
                    final timeStr = date == null
                        ? ''
                        : (DateTime.now().difference(date).inDays == 0
                            ? '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}'
                            : '${date.day}/${date.month}');
                    return ListTile(
                      leading: TgAvatar(name: title),
                      title: Text(title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text(
                        c['last_text']?.toString() ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white54),
                      ),
                      trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(timeStr,
                              style: const TextStyle(
                                  fontSize: 11, color: Colors.white38)),
                          if (c['unread'] == true)
                            Container(
                              margin: const EdgeInsets.only(top: 4),
                              padding: const EdgeInsets.all(6),
                              decoration: const BoxDecoration(
                                color: Tg.accent,
                                shape: BoxShape.circle,
                              ),
                            ),
                        ],
                      ),
                      onTap: () => _openChat(c),
                      onLongPress: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => ChatInfoScreen(
                            api: _api!,
                            chatId: int.parse(c['id'].toString()),
                            title: title,
                          ),
                        ),
                      ),
                    );
                  },
                  childCount: _filtered.length,
                ),
              ),
          ],
        ),
        floatingActionButton: GlassPanel(
          radius: 28,
          blur: 20,
          padding: EdgeInsets.zero,
          child: FloatingActionButton(
            backgroundColor: Colors.transparent,
            elevation: 0,
            onPressed: _openNewChatDialog,
            child: const Icon(Icons.edit_outlined),
          ),
        ),
      ),
    );
  }
}
