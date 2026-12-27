import 'dart:async';
import 'dart:typed_data';
import 'dart:ui';

import 'dart:async';

import 'package:flutter/material.dart';

import '../api/telegram_api.dart';
import '../core/poll_service.dart';
import '../core/bot_profile.dart';
import '../core/store.dart';
import '../l10n.dart';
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
  late final TelegramApi _api;
  List<Map<String, dynamic>> _chats = [];
  List<Map<String, dynamic>> _filtered = [];
  String _query = '';
  bool _loading = true;
  String? _error;
  StreamSubscription<Map<String, dynamic>>? _sub;
  Timer? _reloadDeb;

  @override
  void initState() {
    super.initState();
    _api = TelegramApi(prefs.getString('bot_token') ?? '');
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    if (prefs.getBool('migrated_v2') != true) {
      await Store.instance.migrateFromPrefs();
      await prefs.setBool('migrated_v2', true);
    }
    await PollService.instance.start(_api);
    _sub = PollService.instance.stream.listen((_) => _scheduleReload());
    await _reloadChats();
    BotProfile.instance.refresh(_api);
  }

  @override
  /// Debounced: a burst of updates reloads the list once, not per update.
  void _scheduleReload() {
    _reloadDeb?.cancel();
    _reloadDeb = Timer(const Duration(milliseconds: 400), _reloadChats);
  }

  void dispose() {
    _sub?.cancel();
    _reloadDeb?.cancel();
    super.dispose();
  }

  Future<void> _reloadChats() async {
    try {
      final chats = await Store.instance.listChats();
      if (!mounted) return;
      setState(() {
        _chats = chats;
        _loading = false;
        _error = null;
      });
      _applyFilter();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  void _applyFilter() {
    final q = _query.toLowerCase();
    setState(() {
      _filtered = q.isEmpty
          ? _chats
          : _chats
              .where((c) =>
                  (c['title'] as String?)?.toLowerCase().contains(q) == true ||
                  (c['last_text'] as String?)?.toLowerCase().contains(q) == true)
              .toList();
    });
  }

  void _openChat(Map<String, dynamic> chat) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ChatScreen(
        chatId: int.parse(chat['id'].toString()),
        title: chat['title']?.toString() ?? 'Chat',
        api: _api,
      ),
    ));
    _reloadChats();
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
            Text(L10n.of(context).t('newChat'),
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              keyboardType: TextInputType.number,
              autofocus: true,
              decoration: InputDecoration(
                labelText: L10n.of(context).t('chatId'),
                helperText: L10n.of(context).t('chatIdHelp'),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: Text(L10n.of(context).t('cancel'))),
                FilledButton(
                  onPressed: () {
                    final id = int.tryParse(ctrl.text.trim());
                    Navigator.pop(ctx);
                    if (id != null) {
                      _openChat({
                        'id': id.toString(),
                        'title': 'Chat $id',
                      });
                    }
                  },
                  child: Text(L10n.of(context).t('open')),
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
            Text(L10n.of(context).t('logoutQ'),
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 8),
            Text(L10n.of(context).t('logoutBody')),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: Text(L10n.of(context).t('cancel'))),
                FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: Text(L10n.of(context).t('logout'))),
              ],
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      PollService.instance.stop();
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
    return AnimatedBuilder(
      animation: BotProfile.instance,
      builder: (context, _) {
        final botName = BotProfile.instance.firstName;
        final botUsername = BotProfile.instance.username;
        final botPhoto = BotProfile.instance.photo;
        return _buildBody(context, botName, botUsername, botPhoto);
      },
    );
  }

  Widget _buildBody(BuildContext context, String botName, String botUsername,
      Uint8List? botPhoto) {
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
                  filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                  child: FlexibleSpaceBar(
                    background: SafeArea(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                        child: Row(
                          children: [
                            GestureDetector(
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => ProfileScreen(api: _api),
                                ),
                              ),
                              child: TgAvatar(
                                name: botName,
                                size: 52,
                                photoBytes: botPhoto == null
                                    ? null
                                    : MemoryImage(botPhoto),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(botName,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 18)),
                                  if (botUsername.isNotEmpty)
                                    Text('@$botUsername',
                                        style: const TextStyle(
                                            fontSize: 12, color: Colors.white60)),
                                ],
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.more_vert),
                              onPressed: () {
                                showModalBottomSheet(
                                  context: context,
                                  backgroundColor: Colors.transparent,
                                  showDragHandle: true,
                                  builder: (_) => GlassPanel(
                                    radius: 28,
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        ListTile(
                                          leading:
                                              const Icon(Icons.person_outline),
                                          title: Text(L10n.of(context).t('botProfile')),
                                          onTap: () {
                                            Navigator.pop(context);
                                            Navigator.of(context).push(
                                                MaterialPageRoute(
                                              builder: (_) =>
                                                  ProfileScreen(api: _api),
                                            ));
                                          },
                                        ),
                                        ListTile(
                                          leading: const Icon(Icons.logout),
                                          title: Text(L10n.of(context).t('logout')),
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
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: GlassPanel(
                    radius: 18,
                    blur: 18,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    child: TextField(
                      onChanged: (v) {
                        _query = v;
                        _applyFilter();
                      },
                      decoration: InputDecoration(
                        icon: const Icon(Icons.search,
                            size: 20, color: Colors.white60),
                        hintText: L10n.of(context).t('searchChats'),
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
                                    style: const TextStyle(fontSize: 12)),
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
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.inbox_outlined, size: 48),
                          SizedBox(height: 12),
                          Text(
                            L10n.of(context).t('noChats'),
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
                    final title = c['title']?.toString() ?? 'Chat';
                    final date = c['last_date'] != null
                        ? DateTime.fromMillisecondsSinceEpoch(
                            (c['last_date'] as int) * 1000)
                        : null;
                    final now = DateTime.now();
                    final timeStr = date == null
                        ? ''
                        : (date.day == now.day &&
                                date.month == now.month &&
                                date.year == now.year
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
                      trailing: Text(timeStr,
                          style: const TextStyle(
                              fontSize: 11, color: Colors.white38)),
                      onTap: () => _openChat(c),
                      onLongPress: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => ChatInfoScreen(
                            api: _api,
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
