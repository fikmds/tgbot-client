import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import '../api/telegram_api.dart';
import '../core/poll_service.dart';
import '../core/store.dart';
import '../l10n.dart';
import '../ui/glass.dart';
import '../ui/media_cache.dart';
import '../ui/media_widgets.dart';
import 'chat_info_screen.dart';

/// One conversation: Telegram-style bubbles, date separators, media
/// previews, long-press actions (copy / reply / forward / delete).
class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.chatId,
    required this.title,
    required this.api,
  });

  final int chatId;
  final String title;
  final TelegramApi api;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _scroll = ScrollController();
  final _input = TextEditingController();
  final _focus = FocusNode();
  List<Map<String, dynamic>> _messages = [];
  bool _sending = false;
  StreamSubscription<Map<String, dynamic>>? _sub;
  Map<String, dynamic>? _replyTo;

  @override
  void initState() {
    super.initState();
    PollService.instance.openChatId = widget.chatId.toString();
    _loadHistory();
    _sub = PollService.instance.stream.listen(_onUpdate);
  }

  @override
  void dispose() {
    _sub?.cancel();
    PollService.instance.openChatId = null;
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  L10n get _s => L10n.of(context);

  Future<void> _loadHistory() async {
    final msgs = await Store.instance.messagesOf('${widget.chatId}');
    if (!mounted) return;
    setState(() => _messages = msgs);
    _jumpBottom();
  }

  void _onUpdate(Map<String, dynamic> update) {
    final msg = UpdateParser.messageOf(update);
    if (msg != null && UpdateParser.chatKey(msg) == '${widget.chatId}') {
      final existing = _messages.indexWhere((m) =>
          m['message_id'] != null && m['message_id'] == msg['message_id']);
      if (existing >= 0) {
        _messages[existing] = msg;
      } else {
        _messages.add(msg);
      }
      setState(() {});
      _jumpBottom();
    }
    if (update.containsKey('callback_query')) {
      final cq = Map<String, dynamic>.from(update['callback_query'] as Map);
      final cqMsg = cq['message'] == null
          ? null
          : Map<String, dynamic>.from(cq['message'] as Map);
      if (cqMsg != null && cqMsg['chat']['id'] == widget.chatId) {
        _messages.add({'callback_query': cq, 'date': cqMsg['date']});
        setState(() {});
        _jumpBottom();
      }
    }
  }

  void _jumpBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  // ---- sending ----

  Future<void> _sendText() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    _input.clear();
    setState(() => _sending = true);
    try {
      final sent = await widget.api.sendMessage(widget.chatId, text,
          replyTo: _replyTo?['message_id'] as int?);
      final out = Map<String, dynamic>.from(sent as Map)..['out'] = true;
      _messages.add(out);
      await Store.instance.saveMessage(out);
      _replyTo = null;
      setState(() {});
      _jumpBottom();
    } catch (e) {
      _toast(TelegramApi.friendlyError(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _pickAndSend(String kind) async {
    Navigator.pop(context); // close attachment sheet
    File? file;
    try {
      switch (kind) {
        case 'photo':
          final x = await ImagePicker().pickImage(source: ImageSource.gallery);
          file = x == null ? null : File(x.path);
        case 'video':
          final x = await ImagePicker().pickVideo(source: ImageSource.gallery);
          file = x == null ? null : File(x.path);
        case 'sticker':
        case 'document':
        case 'audio':
          final r = await FilePicker.pickFiles(
            type: kind == 'sticker' || kind == 'document'
                ? FileType.any
                : FileType.audio,
          );
          file = r.isEmpty ? null : File(r.single.path!);
      }
      if (file == null) return;

      final caption = await _askText('${_s.t('captionFor')} $kind',
          optional: true);
      if (caption == null) return;

      setState(() => _sending = true);
      final sent = await widget.api.sendAttachment(widget.chatId, kind, file,
          caption: caption);
      final out = Map<String, dynamic>.from(sent as Map)..['out'] = true;
      _messages.add(out);
      await Store.instance.saveMessage(out);
      setState(() {});
      _jumpBottom();
    } catch (e) {
      _toast(TelegramApi.friendlyError(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _sendLocation() async {
    Navigator.pop(context);
    final lat = await _askText(_s.t('latitude'), hint: '-6.2088');
    if (lat == null) return;
    final lon = await _askText(_s.t('longitude'), hint: '106.8456');
    if (lon == null) return;
    try {
      await widget.api
          .sendLocation(widget.chatId, double.parse(lat), double.parse(lon));
      _toast(_s.t('locationSent'));
    } catch (e) {
      _toast(TelegramApi.friendlyError(e));
    }
  }

  Future<void> _sendContact() async {
    Navigator.pop(context);
    final phone = await _askText(_s.t('phone'), hint: '+6281234567890');
    if (phone == null) return;
    final name = await _askText(_s.t('firstName'), hint: 'John');
    if (name == null) return;
    final lastName =
        await _askText(_s.t('lastName'), optional: true);
    if (lastName == null) return;
    try {
      await widget.api
          .sendContact(widget.chatId, phone, name, lastName: lastName);
      _toast(_s.t('contactSent'));
    } catch (e) {
      _toast(TelegramApi.friendlyError(e));
    }
  }

  Future<void> _sendPoll() async {
    Navigator.pop(context);
    final question = await _askText(_s.t('question'), hint: 'Pilih favorit?');
    if (question == null) return;
    final opts = await _askText(_s.t('pollOptions'), hint: 'A;B;C');
    if (opts == null) return;
    final list = opts
        .split(';')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    if (list.length < 2) {
      _toast(_s.t('pollMin'));
      return;
    }
    try {
      await widget.api.sendPoll(widget.chatId, question, list);
      _toast(_s.t('pollSent'));
    } catch (e) {
      _toast(TelegramApi.friendlyError(e));
    }
  }

  Future<String?> _askText(String label,
      {String hint = '', bool optional = false}) {
    final ctrl = TextEditingController(text: hint);
    return showDialog<String>(
      context: context,
      builder: (ctx) => GlassPanel(
        radius: 28,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(label + (optional ? ' ${_s.t('optional')}' : '')),
            const SizedBox(height: 12),
            TextField(controller: ctrl, autofocus: true),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: Text(_s.t('cancel'))),
                FilledButton(
                    onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
                    child: Text(_s.t('send'))),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _attachmentSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      showDragHandle: true,
      builder: (ctx) => GlassPanel(
        radius: 28,
        child: Wrap(
          children: [
            _sheetTile(ctx, Icons.photo, _s.t('photo'), () => _pickAndSend('photo')),
            _sheetTile(ctx, Icons.videocam, _s.t('video'), () => _pickAndSend('video')),
            _sheetTile(ctx, Icons.insert_drive_file, _s.t('document'), () => _pickAndSend('document')),
            _sheetTile(ctx, Icons.music_note, _s.t('audio'), () => _pickAndSend('audio')),
            _sheetTile(ctx, Icons.sticky_note_2_outlined, _s.t('sticker'), () => _pickAndSend('sticker')),
            _sheetTile(ctx, Icons.location_on, _s.t('location'), _sendLocation),
            _sheetTile(ctx, Icons.contact_phone, _s.t('contact'), _sendContact),
            _sheetTile(ctx, Icons.poll, _s.t('poll'), _sendPoll),
          ],
        ),
      ),
    );
  }

  ListTile _sheetTile(BuildContext ctx, IconData icon, String label, VoidCallback onTap) =>
      ListTile(leading: Icon(icon, color: Tg.accent), title: Text(label), onTap: onTap);

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating));
  }

  // ---- message actions (Nekogram-style long-press menu) ----

  void _messageActions(Map<String, dynamic> m, int index) {
    final text = m['text']?.toString() ??
        (m.containsKey('callback_query') ? '' : UpdateParser.summary(m));
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      showDragHandle: true,
      builder: (ctx) => GlassPanel(
        radius: 28,
        child: Wrap(
          children: [
            if (text.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.copy_all_outlined, color: Tg.accent),
                title: Text(_s.t('copy')),
                onTap: () {
                  Clipboard.setData(ClipboardData(text: text));
                  Navigator.pop(ctx);
                  _toast(_s.t('copied'));
                },
              ),
            if (m['message_id'] != null && m['out'] != true)
              ListTile(
                leading: const Icon(Icons.reply_outlined, color: Tg.accent),
                title: Text(_s.t('reply')),
                onTap: () {
                  setState(() => _replyTo = m);
                  Navigator.pop(ctx);
                  _focus.requestFocus();
                },
              ),
            if (m['message_id'] != null)
              ListTile(
                leading: const Icon(Icons.shortcut_outlined, color: Tg.accent),
                title: Text(_s.t('forward')),
                onTap: () {
                  Navigator.pop(ctx);
                  _forwardDialog(m);
                },
              ),
            if (m['message_id'] != null)
              ListTile(
                leading: const Icon(Icons.delete_outline, color: Colors.redAccent),
                title: Text(_s.t('delete'),
                    style: const TextStyle(color: Colors.redAccent)),
                onTap: () async {
                  Navigator.pop(ctx);
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (dctx) => AlertDialog(
                      title: Text(_s.t('deleteMsgQ')),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(dctx, false),
                            child: Text(_s.t('cancel'))),
                        FilledButton(
                            onPressed: () => Navigator.pop(dctx, true),
                            child: Text(_s.t('delete'))),
                      ],
                    ),
                  );
                  if (ok == true) {
                    try {
                      await widget.api.deleteMessage(widget.chatId,
                          m['message_id'] as int);
                      setState(() => _messages.removeWhere(
                          (x) => identical(x, m) ||
                              (x['message_id'] == m['message_id'])));
                    } catch (e) {
                      _toast(TelegramApi.friendlyError(e));
                    }
                  }
                },
              ),
          ],
        ),
      ),
    );
  }

  void _forwardDialog(Map<String, dynamic> m) async {
    final chats = await Store.instance.listChats();
    if (!mounted) return;
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      showDragHandle: true,
      builder: (ctx) => GlassPanel(
        radius: 28,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(_s.t('forwardTo'),
                  style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
            SizedBox(
              height: 260,
              width: double.maxFinite,
              child: chats.isEmpty
                  ? Center(child: Text(_s.t('noChats')))
                  : ListView(
                      children: chats
                          .map((c) => ListTile(
                                leading: TgAvatar(
                                    name: c['title']?.toString() ?? '?'),
                                title: Text(c['title']?.toString() ?? ''),
                                onTap: () async {
                                  Navigator.pop(ctx);
                                  try {
                                    await widget.api.forwardMessage(
                                      widget.chatId,
                                      m['message_id'] as int,
                                      int.parse(c['id'].toString()),
                                    );
                                    _toast(_s.t('sent'));
                                  } catch (e) {
                                    _toast(TelegramApi.friendlyError(e));
                                  }
                                },
                              ))
                          .toList(),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  // ---- bubbles ----

  Widget _bubble(Map<String, dynamic> m, int index) {
    final isOut = m['out'] == true;
    final isCallback = m.containsKey('callback_query');
    final fromName = m.containsKey('from')
        ? (Map<String, dynamic>.from(m['from'] as Map)['first_name'] ?? '')
        : '';
    Widget? extra;
    String? body;
    if (isCallback) {
      final cq = Map<String, dynamic>.from(m['callback_query'] as Map);
      body = '🔘 ${_s.t('buttonTapped')}: "${cq['data']}"';
    } else {
      extra = _mediaWidget(m);
      final text = m['text']?.toString();
      if (m['edited'] == true) {
        body = '${text ?? ''} (${_s.t('edited')})';
      } else {
        body = text;
      }
    }
    if (body == null && extra == null) {
      body = UpdateParser.summary(m);
    }

    final time = m['date'] != null
        ? DateFormat('HH:mm')
            .format(DateTime.fromMillisecondsSinceEpoch((m['date'] as int) * 1000))
        : '';
    final reply = m['reply_to_message'] is Map
        ? Map<String, dynamic>.from(m['reply_to_message'] as Map)
        : null;
    final rm = m['reply_markup'] is Map
        ? Map<String, dynamic>.from(m['reply_markup'] as Map)
        : null;

    return Align(
      alignment: isOut ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPress: () => _messageActions(m, index),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 3, horizontal: 10),
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
          constraints: const BoxConstraints(maxWidth: 320),
          decoration: BoxDecoration(
            color: isCallback
                ? Colors.deepPurple.shade900
                : isOut
                    ? Tg.bubbleOut
                    : Tg.bubbleIn,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(16),
              topRight: const Radius.circular(16),
              bottomLeft: Radius.circular(isOut ? 16 : 4),
              bottomRight: Radius.circular(isOut ? 4 : 16),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.18),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!isOut && !isCallback && fromName.toString().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text(
                    fromName,
                    style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF6AB3F3),
                        fontWeight: FontWeight.bold),
                  ),
                ),
              if (reply != null)
                Container(
                  margin: const EdgeInsets.only(bottom: 4),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.08),
                    border: Border(
                      left: BorderSide(
                          color: Tg.accent, width: 2.5),
                    ),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    (reply['text']?.toString() ??
                            UpdateParser.summary(reply))
                        .replaceAll('\n', ' '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, color: Colors.white70),
                  ),
                ),
              if (extra != null) extra,
              if (body != null && body.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: SelectableText(body,
                      style: const TextStyle(fontSize: 15)),
                ),
              if (rm != null)
                Builder(builder: (_) {
                  final kb = _inlineKeyboard(rm, index);
                  return kb ?? const SizedBox.shrink();
                }),
              Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(time,
                      style: const TextStyle(
                          fontSize: 10, color: Colors.white54)),
                  if (isOut)
                    const Padding(
                      padding: EdgeInsets.only(left: 2),
                      child: Icon(Icons.done,
                          size: 12, color: Colors.white54),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget? _mediaWidget(Map<String, dynamic> m) {
    if (m.containsKey('photo')) {
      final fileId = TelegramApi.biggestPhotoFileId(m);
      if (fileId == null) return null;
      final cached = MediaCache.get(fileId);
      if (cached != null) return _photo(cached);
      return _photoLoading(fileId);
    }
    if (m.containsKey('sticker')) {
      final s = Map<String, dynamic>.from(m['sticker'] as Map);
      final emoji = s['emoji']?.toString() ?? '🎭';
      return Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Text(emoji, style: const TextStyle(fontSize: 34)),
      );
    }
    if (m.containsKey('document')) {
      final d = Map<String, dynamic>.from(m['document'] as Map);
      return Container(
        margin: const EdgeInsets.only(top: 4, bottom: 2),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.insert_drive_file, color: Tg.accent),
            const SizedBox(width: 8),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(d['file_name']?.toString() ?? 'file',
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  Text(
                    _humanSize(d['file_size'] as int?),
                    style: const TextStyle(fontSize: 10, color: Colors.white54),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }
    if (m.containsKey('video')) {
      final v = Map<String, dynamic>.from(m['video'] as Map);
      return Container(
        margin: const EdgeInsets.only(top: 4, bottom: 2),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.videocam, color: Tg.accent),
            const SizedBox(width: 8),
            Text(_humanSize(v['file_size'] as int?)),
          ],
        ),
      );
    }
    if (m.containsKey('location')) {
      return Container(
        margin: const EdgeInsets.only(top: 4, bottom: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: const [
            Icon(Icons.location_on, color: Colors.redAccent),
            SizedBox(width: 6),
            Text('📍 Location'),
          ],
        ),
      );
    }
    if (m.containsKey('poll')) {
      final p = Map<String, dynamic>.from(m['poll'] as Map);
      final opts = (p['options'] as List).cast<Map<String, dynamic>>();
      return Container(
        margin: const EdgeInsets.only(top: 4, bottom: 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('📊 ${p['question'] ?? ''}',
                style: const TextStyle(fontWeight: FontWeight.bold)),
            ...opts.map((o) => Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(
                    children: [
                      const Icon(Icons.radio_button_unchecked,
                          size: 14, color: Colors.white54),
                      const SizedBox(width: 6),
                      Text(o['text']?.toString() ?? '',
                          style: const TextStyle(fontSize: 12)),
                    ],
                  ),
                )),
          ],
        ),
      );
    }
    return null;
  }

  Widget _photo(Uint8List bytes) => Padding(
        padding: const EdgeInsets.only(top: 2),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: GestureDetector(
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => PhotoViewerScreen(bytes: bytes),
            )),
            child: Image.memory(bytes,
                width: 240, fit: BoxFit.cover, gaplessPlayback: true),
          ),
        ),
      );

  Widget _photoLoading(String fileId) => Padding(
        padding: const EdgeInsets.only(top: 2),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Container(
            width: 240,
            height: 160,
            color: Colors.white.withValues(alpha: 0.06),
            child: FutureBuilder<Uint8List?>(
              future: MediaCache.load(widget.api, fileId),
              builder: (ctx, snap) {
                if (snap.hasData) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) setState(() {});
                  });
                  return GestureDetector(
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => PhotoViewerScreen(bytes: snap.data!),
                    )),
                    child: Image.memory(snap.data!,
                        width: 240, fit: BoxFit.cover, gaplessPlayback: true),
                  );
                }
                return const Center(
                    child: CircularProgressIndicator(strokeWidth: 2));
              },
            ),
          ),
        ),
      );

  String _humanSize(int? bytes) {
    if (bytes == null) return '';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    return TgBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          title: GestureDetector(
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => ChatInfoScreen(
                api: widget.api,
                chatId: widget.chatId,
                title: widget.title,
              ),
            )),
            child: Row(
              children: [
                TgAvatar(name: widget.title, size: 36),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.title,
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                      Text(_s.t('tapForInfo'),
                          style: const TextStyle(
                              fontSize: 10, color: Colors.white38)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        body: Column(
          children: [
            Expanded(
              child: _messages.isEmpty
                  ? Center(
                      child: GlassPanel(
                        radius: 24,
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Text(_s.t('noMessages'),
                              textAlign: TextAlign.center),
                        ),
                      ),
                    )
                  : ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.only(top: 8, bottom: 8),
                      itemCount: _messages.length,
                      itemBuilder: (ctx, i) {
                        final bubble = _bubble(_messages[i], i);
                        return Column(
                          children: [
                            if (_showDateSeparator(i))
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 6),
                                child: DateSeparator(
                                    date: DateTime.fromMillisecondsSinceEpoch(
                                        ((_messages[i]['date'] ?? 0) as int) *
                                            1000)),
                              ),
                            bubble,
                          ],
                        );
                      },
                    ),
            ),
            if (_replyTo != null)
              Container(
                margin: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                child: GlassPanel(
                  radius: 16,
                  blur: 16,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: Row(
                    children: [
                      Container(
                        width: 3,
                        height: 30,
                        color: Tg.accent,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(_s.t('reply'),
                                style: const TextStyle(
                                    fontSize: 11,
                                    color: Tg.accent,
                                    fontWeight: FontWeight.bold)),
                            Text(
                              (_replyTo!['text']?.toString() ??
                                      UpdateParser.summary(_replyTo!))
                                  .replaceAll('\n', ' '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () => setState(() => _replyTo = null),
                      ),
                    ],
                  ),
                ),
              ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                child: GlassPanel(
                  radius: 26,
                  blur: 22,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: _sending ? null : _attachmentSheet,
                        icon:
                            const Icon(Icons.attach_file, color: Tg.accent),
                      ),
                      Expanded(
                        child: TextField(
                          controller: _input,
                          focusNode: _focus,
                          minLines: 1,
                          maxLines: 4,
                          textInputAction: TextInputAction.send,
                          onChanged: (_) => _typingIndicator(),
                          onSubmitted: (_) => _sendText(),
                          style: const TextStyle(fontSize: 15),
                          decoration: InputDecoration(
                            hintText: _s.t('message'),
                            border: InputBorder.none,
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      _sending
                          ? const Padding(
                              padding: EdgeInsets.all(12),
                              child: SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2)),
                            )
                          : IconButton(
                              onPressed: _sendText,
                              icon: const Icon(Icons.arrow_upward,
                                  color: Tg.accent),
                            ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  bool _showDateSeparator(int i) {
    if (i == 0) return (_messages[i]['date'] ?? 0) != 0;
    final prev = _messages[i - 1]['date'] as int?;
    final cur = _messages[i]['date'] as int?;
    if (prev == null || cur == null) return false;
    final pd = DateTime.fromMillisecondsSinceEpoch(prev * 1000);
    final cd = DateTime.fromMillisecondsSinceEpoch(cur * 1000);
    return pd.day != cd.day || pd.month != cd.month || pd.year != cd.year;
  }

  Timer? _typingTimer;

  /// Throttled typing indicator so the peer sees the bot is "typing".
  void _typingIndicator() {
    if (_typingTimer?.isActive == true) return;
    _typingTimer = Timer(const Duration(seconds: 4), () {});
    widget.api.sendChatAction(widget.chatId, 'typing').catchError((_) {});
  }

  // ---- inline keyboards (bots often send buttons) ----

  Widget? _inlineKeyboard(Map<String, dynamic> rm, int msgIndex) {
    final rows = rm['inline_keyboard'] as List?;
    if (rows == null) return null;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        children: rows.map<Widget>((row) {
          final btns = (row as List).cast<Map<String, dynamic>>();
          return Row(
            children: btns.map<Widget>((b) {
              final text = b['text'] ?? '';
              final hasCb = b.containsKey('callback_data');
              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: OutlinedButton(
                    onPressed: hasCb
                        ? () => _answerCallback(
                            msgIndex, b['callback_data'].toString())
                        : null,
                    child: Text(
                      text,
                      style: const TextStyle(fontSize: 12),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              );
            }).toList(),
          );
        }).toList(),
      ),
    );
  }

  Future<void> _answerCallback(int msgIndex, String data) async {
    try {
      final m = _messages[msgIndex];
      if (m.containsKey('callback_query')) {
        final cq = Map<String, dynamic>.from(m['callback_query'] as Map);
        await widget.api.answerCallbackQuery(cq['id'].toString());
      }
      _toast('${_s.t('callbackSent')}: $data');
    } catch (e) {
      _toast(TelegramApi.friendlyError(e));
    }
  }
}
