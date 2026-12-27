import 'dart:async';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../api/telegram_api.dart';
import '../main.dart' show prefs;
import 'store.dart';

/// App-wide single long-polling engine.
/// - One loop for the whole app (no duplicated polling per screen)
/// - Offset persisted -> no missed/duplicated messages, no re-fetch delay
/// - Broadcasts updates to UI via [stream]
/// - Shows a notification for new incoming messages
class PollService {
  PollService._();
  static final PollService instance = PollService._();

  final _controller = StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get stream => _controller.stream;

  TelegramApi? _api;
  int _offset = 0;
  bool _running = false;
  int _loopGen = 0;
  String? openChatId; // set by ChatScreen; suppress notifications there

  final _notifications = FlutterLocalNotificationsPlugin();

  Future<void> start(TelegramApi api) async {
    if (_running) return;
    _api = api;
    _offset = prefs.getInt('update_offset') ?? 0;
    _running = true;

    await _notifications.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
    );

    _loop();
  }

  void _loop() {
    final gen = _loopGen;
    Future<void> run() async {
      while (_running && _loopGen == gen) {
        try {
          final updates = await _api!.getUpdates(offset: _offset);
          if (!_running || _loopGen != gen) return;
          if (updates.isNotEmpty) {
            _offset = (updates.last['update_id'] as int) + 1;
            await prefs.setInt('update_offset', _offset);
            for (final u in updates) {
              _controller.add(u);
              await _absorb(u);
            }
          }
        } catch (e) {
          if (!_running || _loopGen != gen) return;
          // Bad token: stop polling and surface the error instead of
          // retrying forever in silence.
          if (e is ApiException && e.statusCode == 401) {
            _running = false;
            _controller.addError(e);
            return;
          }
          await Future.delayed(const Duration(seconds: 3));
        }
      }
    }

    unawaited(run());
  }

  Future<void> _absorb(Map<String, dynamic> update) async {
    final msg = UpdateParser.messageOf(update);
    if (msg != null) {
      await Store.instance.saveMessage(msg);
      final key = UpdateParser.chatKey(msg);
      final chat = UpdateParser.chatOf(msg);
      await Store.instance.upsertChat(
        id: key,
        title: chat['title']?.toString() ??
            [chat['first_name'], chat['last_name']]
                .whereType<String>()
                .join(' '),
        lastText: UpdateParser.summary(msg),
        lastDate: (msg['date'] ?? 0) as int,
      );
      await _maybeNotify(key, msg);
    }
  }

  Future<void> _maybeNotify(String chatId, Map<String, dynamic> msg) async {
    if (openChatId == chatId) return; // user is watching this chat
    final isOut = msg['out'] == true;
    if (isOut) return;
    final text = UpdateParser.summary(msg);
    final title =
        (await Store.instance.getChat(chatId))?['title']?.toString() ?? 'Bot';
    await _notifications.show(
      chatId.hashCode & 0x7fffffff,
      title,
      text,
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'messages',
          'Messages',
          channelDescription: 'New incoming bot messages',
          importance: Importance.high,
          priority: Priority.high,
        ),
      ),
    );
  }

  void stop() {
    _running = false;
    _loopGen++; // kill any in-flight long-poll loop
  }
}
