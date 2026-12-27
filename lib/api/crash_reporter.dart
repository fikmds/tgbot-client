import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'telegram_api.dart';

/// Global crash reporter: uncaught Flutter/framework errors are sent to
/// the developer's Telegram (@FikXzXmodsTzy) via the logged-in bot.
/// Errors are also mirrored to the console so local debug still works.
class CrashReporter {
  CrashReporter._();
  static const devUsername = '@FikXzXmodsTzy';
  static TelegramApi? _api;
  static int? _devChatId;
  static final _recent = <String>{}; // dedupe identical crashes

  /// Call right after the bot token is validated/loaded.
  static void init(TelegramApi api) {
    _api = api;
    SharedPreferences.getInstance().then((p) {
      final saved = p.getInt('dev_chat_id');
      if (saved != null) _devChatId = saved;
    });
    FlutterError.onError = (details) {
      FlutterError.presentError(details);
      _report('Flutter: ${details.exception}', details.stack?.toString());
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      _report('Runtime: $error', stack.toString());
      return true;
    };
  }

  static Future<void> _report(String error, String? stack) async {
    final api = _api;
    if (api == null) return;
    final key = error.hashCode.toString();
    if (_recent.contains(key)) return;
    _recent.add(key);
    if (_recent.length > 50) _recent.remove(_recent.first);
    try {
      _devChatId ??= (await api.getChat(devUsername))['id'] as int;
      await SharedPreferences.getInstance()
          .then((p) => p.setInt('dev_chat_id', _devChatId!));
      final text = '🐞 <b>App crash</b>\n'
          '<code>${_clip(error, 500)}</code>\n'
          '<pre>${_clip(stack ?? '', 1200)}</pre>';
      await api.sendMessage(_devChatId!, text);
    } catch (_) {
      // Never let the reporter itself crash the app (bot may not have
      // been /start'ed by the dev yet).
    }
  }

  static String _clip(String s, int max) =>
      s.length <= max ? s : '${s.substring(0, max)}…';
}
