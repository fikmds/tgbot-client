import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../api/telegram_api.dart';

/// Global, live bot profile shared by every screen. Edits (name, bio,
/// description, photo) notify all listeners instantly — no screen reloads.
class BotProfile extends ChangeNotifier {
  BotProfile._();
  static final BotProfile instance = BotProfile._();

  TelegramApi? _api;

  Map<String, dynamic> me = {};
  String name = '', description = '', bio = '';
  Uint8List? photo;

  String get username => me['username']?.toString() ?? '';
  String get firstName =>
      (name.isNotEmpty ? name : me['first_name']?.toString()) ?? 'Bot';
  int get id => me['id'] as int? ?? 0;
  bool get loaded => me.isNotEmpty;

  /// Load once from the API (also called after edits / pull-to-refresh).
  Future<void> refresh(TelegramApi api) async {
    _api = api;
    try {
      final me = await api.getMe();
      final name = (await api.getMyName())['name']?.toString() ?? '';
      final desc =
          (await api.getMyDescription())['description']?.toString() ?? '';
      final bio = (await api.getMyShortDescription())['short_description']
              ?.toString() ??
          '';
      Uint8List? photo;
      try {
        final photos = await api.myProfilePhotos();
        if (photos.isNotEmpty) {
          final sizes =
              (photos.first['sizes'] as List).cast<Map<String, dynamic>>();
          photo =
              Uint8List.fromList(await api.downloadFile(sizes.last['file_id'].toString()));
        }
      } catch (_) {/* avatar optional */}
      this.me = me;
      this.name = name;
      this.description = desc;
      this.bio = bio;
      this.photo = photo;
      notifyListeners();
    } catch (_) {/* keep stale values; caller toasts the error */}
  }

  void applyName(String v) {
    name = v;
    notifyListeners();
  }

  void applyDescription(String v) {
    description = v;
    notifyListeners();
  }

  void applyBio(String v) {
    bio = v;
    notifyListeners();
  }

  void applyPhoto(Uint8List bytes) {
    photo = bytes;
    notifyListeners();
  }
}
