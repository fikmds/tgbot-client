import 'dart:typed_data';

import '../api/telegram_api.dart';

/// In-memory cache for downloaded media (photo previews etc.).
class MediaCache {
  MediaCache._();
  static final _map = <String, Uint8List>{};

  static Uint8List? get(String fileId) => _map[fileId];

  static Future<Uint8List?> load(TelegramApi api, String fileId) async {
    if (_map.containsKey(fileId)) return _map[fileId];
    try {
      final bytes = Uint8List.fromList(await api.downloadFile(fileId));
      _map[fileId] = bytes;
      return bytes;
    } catch (_) {
      return null;
    }
  }
}
