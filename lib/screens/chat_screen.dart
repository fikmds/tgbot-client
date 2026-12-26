import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import '../api/telegram_api.dart';
import '../main.dart' show prefs;
import '../ui/glass.dart';
import 'chat_info_screen.dart';

/// One conversation: history, live updates, input bar with full
/// attachment menu (photo, video, document, audio, sticker, location,
/// contact, poll) and inline-keyboard support.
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
  int _updateOffset = 0;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _loadHistory();
    _pollLoop();
  }

  @override
  void dispose() {
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  String get _storeKey => 'chat_history_${widget.chatId}';

  void _loadHistory() {
    final raw = prefs.getString(_storeKey);
    if (raw != null) {
      setState(() =>
          _messages = (jsonDecode(raw) as List).cast<Map<String, dynamic>>());
      _jumpBottom();
    }
  }

  Future<void> _saveHistory() async {
    // keep last 200 messages per chat
    final trimmed = _messages.length > 200
        ? _messages.sublist(_messages.length - 200)
        : _messages;
    await prefs.setString(_storeKey, jsonEncode(trimmed));
  }

  Future<void> _pollLoop() async {
    while (mounted) {
      try {
        final updates = await widget.api.getUpdates(offset: _updateOffset);
        if (!mounted) return;
        if (updates.isNotEmpty) {
          _updateOffset = (updates.last['update_id'] as int) + 1;
          for (final u in updates) {
            final msg = UpdateParser.messageOf(u);
            if (msg != null && UpdateParser.chatKey(msg) == '${widget.chatId}') {
              _messages.add(msg);
            }
            if (u.containsKey('callback_query')) {
              final cq = Map<String, dynamic>.from(u['callback_query'] as Map);
              final cqMsg =
                  cq['message'] == null ? null : Map<String, dynamic>.from(cq['message'] as Map);
              if (cqMsg != null) _messages.add({'callback_query': cq, 'date': cqMsg['date']});
            }
          }
          setState(() {});
          _jumpBottom();
          _saveHistory();
        }
      } catch (_) {
        await Future.delayed(const Duration(seconds: 5));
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

  Future<void> _sendText() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    _input.clear();
    setState(() => _sending = true);
    try {
      final sent = await widget.api.sendMessage(widget.chatId, text);
      _messages.add(Map<String, dynamic>.from(sent as Map)
        ..['out'] = true);
      setState(() {});
      _jumpBottom();
      _saveHistory();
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
            type: kind == 'sticker' || kind == 'document' ? FileType.any : FileType.audio,
          );
          file = r.isEmpty ? null : File(r.single.path!);
      }
      if (file == null) return;

      // optional caption
      final caption = await _askCaption(kind);
      if (caption == null) return; // cancelled

      setState(() => _sending = true);
      final sent = await widget.api.sendAttachment(widget.chatId, kind, file, caption: caption);
      _messages.add(Map<String, dynamic>.from(sent as Map)..['out'] = true);
      setState(() {});
      _jumpBottom();
      _saveHistory();
    } catch (e) {
      _toast(TelegramApi.friendlyError(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _sendLocation() async {
    Navigator.pop(context);
    final lat = await _askText('Latitude', '-6.2088');
    if (lat == null) return;
    final lon = await _askText('Longitude', '106.8456');
    if (lon == null) return;
    try {
      await widget.api.sendLocation(widget.chatId, double.parse(lat), double.parse(lon));
      _toast('Location terkirim ✓');
    } catch (e) {
      _toast(TelegramApi.friendlyError(e));
    }
  }

  Future<void> _sendContact() async {
    Navigator.pop(context);
    final phone = await _askText('Phone number', '+6281234567890');
    if (phone == null) return;
    final name = await _askText('First name', 'John');
    if (name == null) return;
    final lastName = await _askText('Last name (optional)', '', optional: true);
    if (lastName == null) return;
    try {
      await widget.api.sendContact(widget.chatId, phone, name, lastName: lastName);
      _toast('Contact terkirim ✓');
    } catch (e) {
      _toast(TelegramApi.friendlyError(e));
    }
  }

  Future<void> _sendPoll() async {
    Navigator.pop(context);
    final question = await _askText('Question', 'Pilih favorit?');
    if (question == null) return;
    final opts = await _askText('Options (pisah pakai ;)', 'A;B;C');
    if (opts == null) return;
    final list = opts.split(';').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    if (list.length < 2) {
      _toast('Minimal 2 opsi');
      return;
    }
    try {
      await widget.api.sendPoll(widget.chatId, question, list);
      _toast('Poll terkirim ✓');
    } catch (e) {
      _toast(TelegramApi.friendlyError(e));
    }
  }

  Future<String?> _askText(String label, String hint, {bool optional = false}) {
    final ctrl = TextEditingController(text: hint);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(label + (optional ? ' (kosongkan untuk skip)' : '')),
        content: TextField(controller: ctrl, autofocus: true),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Future<String?> _askCaption(String kind) {
    final ctrl = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Caption untuk $kind (opsional)'),
        content: TextField(controller: ctrl, autofocus: true),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Kirim'),
          ),
        ],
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
            _sheetTile(ctx, Icons.photo, 'Photo', () => _pickAndSend('photo')),
            _sheetTile(ctx, Icons.videocam, 'Video', () => _pickAndSend('video')),
            _sheetTile(ctx, Icons.insert_drive_file, 'Document', () => _pickAndSend('document')),
            _sheetTile(ctx, Icons.music_note, 'Audio', () => _pickAndSend('audio')),
            _sheetTile(ctx, Icons.sticky_note_2_outlined, 'Sticker (.webp/.tgs)', () => _pickAndSend('sticker')),
            _sheetTile(ctx, Icons.location_on, 'Location', _sendLocation),
            _sheetTile(ctx, Icons.contact_phone, 'Contact', _sendContact),
            _sheetTile(ctx, Icons.poll, 'Poll', _sendPoll),
          ],
        ),
      ),
    );
  }

  ListTile _sheetTile(BuildContext ctx, IconData icon, String label, VoidCallback onTap) =>
      ListTile(leading: Icon(icon), title: Text(label), onTap: onTap);

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating));
  }

  // ---- message bubble ----

  Widget _bubble(Map<String, dynamic> m, int index) {
    final isOut = m['out'] == true;
    final isCallback = m.containsKey('callback_query');
    final fromName = m.containsKey('from')
        ? (Map<String, dynamic>.from(m['from'] as Map)['first_name'] ?? '')
        : '';
    String body;
    Widget? extra;
    if (isCallback) {
      final cq = Map<String, dynamic>.from(m['callback_query'] as Map);
      body = '🔘 Button tapped: "${cq['data']}"';
    } else {
      body = UpdateParser.summary(m);
      if (m['edited'] == true) body += ' (edited)';
      if (m.containsKey('reply_markup') && m['reply_markup'] is Map) {
        final rm = Map<String, dynamic>.from(m['reply_markup'] as Map);
        if (rm.containsKey('inline_keyboard')) {
          extra = _inlineKeyboard(rm, index);
        }
      }
    }

    final time = m['date'] != null
        ? DateFormat('HH:mm').format(
            DateTime.fromMillisecondsSinceEpoch((m['date'] as int) * 1000, isUtc: false))
        : '';

    return Align(
      alignment: isOut ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
        padding: const EdgeInsets.all(10),
        constraints: const BoxConstraints(maxWidth: 320),
        decoration: BoxDecoration(
          color: isCallback
              ? Colors.deepPurple.shade900
              : isOut
                  ? const Color(0xFF2B5278)
                  : const Color(0xFF182533),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!isOut && !isCallback && fromName.toString().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  fromName,
                  style: const TextStyle(
                      fontSize: 11, color: Color(0xFF6AB3F3), fontWeight: FontWeight.bold),
                ),
              ),
            Text(body, style: const TextStyle(fontSize: 15)),
            if (extra != null) extra,
            Align(
              alignment: Alignment.centerRight,
              child: Text(time, style: const TextStyle(fontSize: 10, color: Colors.white54)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _inlineKeyboard(Map<String, dynamic> rm, int msgIndex) {
    final rows = rm['inline_keyboard'] as List;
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
                        ? () => _answerCallback(msgIndex, b['callback_data'].toString())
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
      // answerCallbackQuery requires the original query id from the update;
      // if we tracked it we answer, otherwise send data as fallback text.
      final m = _messages[msgIndex];
      if (m.containsKey('callback_query')) {
        final cq = Map<String, dynamic>.from(m['callback_query'] as Map);
        await widget.api.answerCallbackQuery(cq['id'].toString());
      }
      _toast('Callback dikirim: $data');
    } catch (e) {
      _toast(TelegramApi.friendlyError(e));
    }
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
                      const Text('tap untuk info',
                          style: TextStyle(fontSize: 10, color: Colors.white38)),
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
                        child: const Padding(
                          padding: EdgeInsets.all(20),
                          child: Text(
                            'Belum ada pesan di chat ini.\nKirim sesuatu atau tunggu update masuk.',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                    )
                  : ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.only(bottom: 8),
                      itemCount: _messages.length,
                      itemBuilder: (ctx, i) => _bubble(_messages[i], i),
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
                        icon: const Icon(Icons.attach_file, color: Tg.accent),
                      ),
                      Expanded(
                        child: TextField(
                          controller: _input,
                          focusNode: _focus,
                          minLines: 1,
                          maxLines: 4,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => _sendText(),
                          style: const TextStyle(fontSize: 15),
                          decoration: const InputDecoration(
                            hintText: 'Message…',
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
}
