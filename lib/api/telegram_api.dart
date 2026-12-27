import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

/// Thin wrapper around the Telegram Bot API.
class TelegramApi {
  TelegramApi(this.token) : _base = 'https://api.telegram.org/bot$token';

  final String token;
  final String _base;

  /// Maps errors to friendly messages (e.g. 401 = wrong token).
  static String friendlyError(Object e) {
    if (e is ApiException) return e.message;
    if (e is SocketException || e is http.ClientException) {
      return 'No internet connection';
    }
    if (e is TimeoutException) return 'Connection timed out';
    return 'Unexpected error: $e';
  }

  Future<dynamic> _get(String method) async {
    final res = await http
        .get(Uri.parse('$_base/$method'))
        .timeout(const Duration(seconds: 60));
    return _parse(res, method);
  }

  Future<dynamic> _post(String method, [Map<String, dynamic>? fields]) async {
    try {
      final res = await http
          .post(
            Uri.parse('$_base/$method'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(fields ?? {}),
          )
          .timeout(const Duration(seconds: 60));
      return _parse(res, method);
    } on TimeoutException {
      rethrow;
    }
  }

  /// Multipart upload for media files.
  Future<dynamic> _upload(
    String method,
    String fileField,
    File file,
    Map<String, dynamic> fields,
  ) async {
    final req = http.MultipartRequest('POST', Uri.parse('$_base/$method'))
      ..fields.addAll(fields.map((k, v) => MapEntry(k, v.toString())))
      ..files.add(await http.MultipartFile.fromPath(fileField, file.path));
    final streamed =
        await req.send().timeout(const Duration(seconds: 300));
    final res = await http.Response.fromStream(streamed);
    return _parse(res, method);
  }

  dynamic _parse(http.Response res, String method) {
    final body = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    if (body['ok'] != true) {
      final desc = body['description'] ?? 'Unknown error';
      throw ApiException(_friendly(res.statusCode, desc.toString()),
          desc.toString(),
          statusCode: res.statusCode);
    }
    return body['result'];
  }

  static String _friendly(int code, String desc) {
    if (code == 401) return 'Invalid bot token. Check the token from @BotFather.';
    if (code == 404) return 'Bot API endpoint not found (404).';
    if (desc.contains('chat not found')) return 'Chat not found. Send /start to your bot first.';
    if (desc.contains('blocked')) return 'The user has blocked this bot.';
    if (desc.contains('group chat was migrated')) return 'Group was upgraded to a supergroup. Reopen the chat list.';
    return desc;
  }

  // ---- Core ----

  Future<Map<String, dynamic>> getMe() async =>
      Map<String, dynamic>.from(await _post('getMe') as Map);

  /// Long-polling for new updates.
  Future<List<Map<String, dynamic>>> getUpdates({
    int offset = 0,
    int timeoutSec = 30,
  }) async {
    final res = await _post('getUpdates', {
      'offset': offset,
      'timeout': timeoutSec,
      'allowed_updates': ['message', 'edited_message', 'callback_query', 'poll'],
    });
    return (res as List).cast<Map<String, dynamic>>();
  }

  // ---- Messaging ----

  /// Escape user text for Telegram's HTML parse mode so literal
  /// <, >, & in a message don't fail the whole send (400 error).
  static String escapeHtml(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');

  Future<dynamic> sendMessage(int chatId, String text, {int? replyTo}) =>
      _post('sendMessage', {
        'chat_id': chatId,
        'text': escapeHtml(text),
        'parse_mode': 'HTML',
        if (replyTo != null) 'reply_to_message_id': replyTo,
      });

  Future<dynamic> sendPhoto(int chatId, File f, {String? caption}) =>
      _upload('sendPhoto', 'photo', f, {'chat_id': chatId, if (caption != null && caption.isNotEmpty) 'caption': caption});

  Future<dynamic> sendVideo(int chatId, File f, {String? caption}) =>
      _upload('sendVideo', 'video', f, {'chat_id': chatId, if (caption != null && caption.isNotEmpty) 'caption': caption});

  Future<dynamic> sendDocument(int chatId, File f, {String? caption}) =>
      _upload('sendDocument', 'document', f, {'chat_id': chatId, if (caption != null && caption.isNotEmpty) 'caption': caption});

  Future<dynamic> sendAudio(int chatId, File f, {String? caption}) =>
      _upload('sendAudio', 'audio', f, {'chat_id': chatId, if (caption != null && caption.isNotEmpty) 'caption': caption});

  Future<dynamic> sendSticker(int chatId, File f) =>
      _upload('sendSticker', 'sticker', f, {'chat_id': chatId});

  Future<dynamic> sendLocation(int chatId, double lat, double lon) =>
      _post('sendLocation', {
        'chat_id': chatId,
        'latitude': lat,
        'longitude': lon,
      });

  Future<dynamic> sendContact(int chatId, String phone, String name, {String? lastName}) =>
      _post('sendContact', {
        'chat_id': chatId,
        'phone_number': phone,
        'first_name': name,
        if (lastName != null && lastName.isNotEmpty) 'last_name': lastName,
      });

  Future<dynamic> sendPoll(int chatId, String question, List<String> options) =>
      _post('sendPoll', {
        'chat_id': chatId,
        'question': question,
        'options': options,
      });

  Future<dynamic> answerCallbackQuery(String callbackQueryId, {String? text}) =>
      _post('answerCallbackQuery', {
        'callback_query_id': callbackQueryId,
        if (text != null) 'text': text,
      });

  /// Sends any attachment chosen from the gallery/files based on its type.
  Future<dynamic> sendAttachment(
    int chatId,
    String kind,
    File f, {
    String? caption,
  }) {
    switch (kind) {
      case 'photo':
        return sendPhoto(chatId, f, caption: caption);
      case 'video':
        return sendVideo(chatId, f, caption: caption);
      case 'audio':
        return sendAudio(chatId, f, caption: caption);
      case 'sticker':
        return sendSticker(chatId, f);
      default:
        return sendDocument(chatId, f, caption: caption);
    }
  }

  /// Largest photo variant of a photo message.
  static String? biggestPhotoFileId(Map<String, dynamic> msg) {
    final photos = msg['photo'];
    if (photos is! List || photos.isEmpty) return null;
    final sizes = photos.cast<Map<String, dynamic>>();
    Map<String, dynamic>? best;
    for (final s in sizes) {
      if (best == null || (s['width'] as int) * (s['height'] as int) >
          (best['width'] as int) * (best['height'] as int)) {
        best = s;
      }
    }
    return best?['file_id']?.toString();
  }

}

class ApiException implements Exception {
  ApiException(this.message, this.raw, {this.statusCode});
  final String message;
  final String raw;
  final int? statusCode;
  @override
  String toString() => message;
}

/// Extracts the latest chat/message data from a Telegram update.
class UpdateParser {
  static Map<String, dynamic>? messageOf(Map<String, dynamic> update) {
    if (update.containsKey('message')) {
      return Map<String, dynamic>.from(update['message'] as Map);
    }
    if (update.containsKey('edited_message')) {
      final m = Map<String, dynamic>.from(update['edited_message'] as Map);
      m['edited'] = true;
      return m;
    }
    return null;
  }

  /// Stable id used to group updates into chats.
  static String chatKey(Map<String, dynamic> msg) {
    final chat = Map<String, dynamic>.from(msg['chat'] as Map);
    return '${chat['id']}';
  }

  static Map<String, dynamic> chatOf(Map<String, dynamic> msg) =>
      Map<String, dynamic>.from(msg['chat'] as Map);

  /// Short, human-readable summary of a message for the chat list.
  static String summary(Map<String, dynamic> msg) {
    if (msg.containsKey('text')) return msg['text'].toString();
    if (msg.containsKey('photo')) return '📷 Photo';
    if (msg.containsKey('video')) return '🎬 Video';
    if (msg.containsKey('video_note')) return '🎬 Video note';
    if (msg.containsKey('voice')) return '🎤 Voice';
    if (msg.containsKey('audio')) return '🎵 Audio';
    if (msg.containsKey('document')) {
      final d = Map<String, dynamic>.from(msg['document'] as Map);
      return '📄 ${d['file_name'] ?? 'Document'}';
    }
    if (msg.containsKey('sticker')) return '🎭 Sticker';
    if (msg.containsKey('location')) return '📍 Location';
    if (msg.containsKey('contact')) return '👤 Contact';
    if (msg.containsKey('poll')) return '📊 Poll';
    if (msg.containsKey('new_chat_members')) return '👋 New member joined';
    if (msg.containsKey('left_chat_member')) return '🚪 Member left';
    return 'Unsupported message';
  }
}

// ---- Profile management (bot) ----

extension BotProfileApi on TelegramApi {
  Future<Map<String, dynamic>> getMyName() async => Map<String, dynamic>.from(await _get('getMyName') as Map);
  Future<Map<String, dynamic>> getMyDescription() async => Map<String, dynamic>.from(await _get('getMyDescription') as Map);
  Future<Map<String, dynamic>> getMyShortDescription() async =>
      Map<String, dynamic>.from(await _get('getMyShortDescription') as Map);

  Future<void> setMyName(String name) =>
      _post('setMyName', {'name': name});
  Future<void> setMyDescription(String description) =>
      _post('setMyDescription', {'description': description});
  Future<void> setMyShortDescription(String desc) =>
      _post('setMyShortDescription', {'short_description': desc});

  /// Uploads a new bot profile photo (setMyProfilePhoto, InputProfilePhotoStatic).
  Future<void> setMyProfilePhoto(File f) async {
    final req = http.MultipartRequest('POST', Uri.parse('$_base/setMyProfilePhoto'))
      ..fields['photo'] = '{"type":"static","photo":"attach://pp"}'
      ..files.add(await http.MultipartFile.fromPath('pp', f.path));
    final streamed = await req.send().timeout(const Duration(seconds: 120));
    final res = await http.Response.fromStream(streamed);
    _parse(res, 'setMyProfilePhoto');
  }

  /// Current chat info (title, photo, bio, username, ...).
  Future<Map<String, dynamic>> getChat(int chatId) async =>
      Map<String, dynamic>.from(await _post('getChat', {'chat_id': chatId}) as Map);

  /// Bot avatar (works via getUserProfilePhotos on the bot's own id).
  Future<List<Map<String, dynamic>>> myProfilePhotos() async {
    final me = await getMe();
    final res = await _post('getUserProfilePhotos', {
      'user_id': me['id'],
      'limit': 1,
    });
    final photos = (res['photos'] as List?) ?? [];
    return photos.cast<Map<String, dynamic>>();
  }

  /// Downloads a file by file_id, returns raw bytes (photos etc.).
  Future<List<int>> downloadFile(String fileId) async {
    final f = await _post('getFile', {'file_id': fileId});
    final path = f['file_path']?.toString() ?? '';
    final res = await http
        .get(Uri.parse('https://api.telegram.org/file/bot$token/$path'))
        .timeout(const Duration(seconds: 60));
    if (res.statusCode != 200) throw ApiException('Failed to download file', '');
    return res.bodyBytes;
  }
}

extension MessageActionsApi on TelegramApi {
  Future<void> deleteMessage(int chatId, int messageId) =>
      _post('deleteMessage', {'chat_id': chatId, 'message_id': messageId});

  Future<void> forwardMessage(int fromChatId, int messageId, int toChatId) =>
      _post('forwardMessage', {
        'chat_id': toChatId,
        'from_chat_id': fromChatId,
        'message_id': messageId,
      });

  Future<void> sendChatAction(int chatId, String action) =>
      _post('sendChatAction', {'chat_id': chatId, 'action': action});

  /// Largest photo variant of a photo message (for previews).
}
