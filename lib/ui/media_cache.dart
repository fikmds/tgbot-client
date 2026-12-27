import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../api/telegram_api.dart';

/// Two-layer media cache: in-memory bytes + disk files, so chat photos
/// load instantly on reopen and never re-download.
class MediaCache {
  MediaCache._();
  static final MediaCache instance = MediaCache._();

  static final Map<String, Uint8List> _mem = {};
  static final Set<String> _inFlight = {};
  static Directory? _dir;

  static Future<Directory> _cacheDir() async {
    final d = _dir;
    if (d != null) return d;
    final base = Directory.systemTemp; // replaced below on first use
    _dir ??= Directory(
        '${Platform.environment['HOME'] ?? base.path}/.tgclient_cache');
    final dir = _dir!;
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  static Uint8List? get(String fileId) => _mem[fileId];

  /// Memory hit → instant; disk hit → instant-ish; else download once.
  static Future<Uint8List?> load(TelegramApi api, String fileId) async {
    final mem = _mem[fileId];
    if (mem != null) return mem;
    if (_inFlight.contains(fileId)) return null;
    _inFlight.add(fileId);
    try {
      final dir = await _cacheDir();
      final f = File('${dir.path}/${Uri.encodeComponent(fileId)}');
      if (f.existsSync() && f.lengthSync() > 0) {
        final b = f.readAsBytesSync();
        _mem[fileId] = b;
        return b;
      }
      final b = Uint8List.fromList(await api.downloadFile(fileId));
      _mem[fileId] = b;
      // best-effort disk write
      try {
        f.writeAsBytesSync(b, flush: true);
      } catch (_) {}
      return b;
    } catch (_) {
      return null;
    } finally {
      _inFlight.remove(fileId);
    }
  }

  static void clear() {
    _mem.clear();
    final d = _dir;
    if (d != null && d.existsSync()) {
      for (final e in d.listSync()) {
        try {
          if (e is File) e.deleteSync();
        } catch (_) {}
      }
    }
  }
}

/// Photo widget that renders a cached/downloaded image without rebuilding
/// the whole message list (the old version setState-per-frame — a real
/// performance bug).
class CachedPhoto extends StatelessWidget {
  const CachedPhoto({
    super.key,
    required this.api,
    required this.fileId,
    this.width = 240,
    this.onOpen,
  });

  final TelegramApi api;
  final String fileId;
  final double width;
  final void Function(Uint8List bytes)? onOpen;

  @override
  Widget build(BuildContext context) {
    final cached = MediaCache.get(fileId);
    if (cached != null) {
      return _img(cached);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: width,
        height: 160,
        color: Colors.white.withValues(alpha: 0.06),
        child: FutureBuilder<Uint8List?>(
          future: MediaCache.load(api, fileId),
          builder: (ctx, snap) {
            if (snap.hasData) return _img(snap.data!);
            return const Center(
                child: CircularProgressIndicator(strokeWidth: 2));
          },
        ),
      ),
    );
  }

  Widget _img(Uint8List bytes) => Padding(
        padding: const EdgeInsets.only(top: 2),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: GestureDetector(
            onTap: () => onOpen?.call(bytes),
            child: Image.memory(bytes,
                width: width, fit: BoxFit.cover, gaplessPlayback: true),
          ),
        ),
      );
}
