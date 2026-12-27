import 'dart:io';
import 'dart:typed_data';

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../api/telegram_api.dart';

/// Two-layer media cache: in-memory bytes + disk files, so chat photos
/// load instantly on reopen and never re-download.
class MediaCache {
  MediaCache._();
  static final MediaCache instance = MediaCache._();

  static final Map<String, Uint8List> _mem = {};
  static final Map<String, Future<Uint8List?>> _inFlight = {};
  static Directory? _dir;
  static const _maxEntries = 40;

  static Future<Directory> _cacheDir() async {
    final d = _dir;
    if (d != null) return d;
    final dir = await getTemporaryDirectory(); // correct per-platform
    _dir = dir;
    return dir;
  }

  static Uint8List? get(String fileId) => _mem[fileId];

  /// Memory hit → instant; disk hit → async; else download once.
  /// Concurrent callers share the same in-flight future (no stuck
  /// spinners, no duplicate downloads).
  static Future<Uint8List?> load(TelegramApi api, String fileId) {
    final mem = _mem[fileId];
    if (mem != null) return SynchronousFuture<Uint8List?>(mem);
    return _inFlight.putIfAbsent(fileId, () => _load(api, fileId));
  }

  static Future<Uint8List?> _load(TelegramApi api, String fileId) async {
    try {
      final dir = await _cacheDir();
      final f = File('${dir.path}/${Uri.encodeComponent(fileId)}');
      if (await f.exists()) {
        final len = await f.length();
        if (len > 0) {
          final b = await f.readAsBytes();
          _remember(fileId, b);
          return b;
        }
      }
      final b = Uint8List.fromList(await api.downloadFile(fileId));
      _remember(fileId, b);
      // best-effort async disk write
      unawaited(f.writeAsBytes(b, flush: true).catchError((_) {}));
      return b;
    } catch (_) {
      return null;
    } finally {
      _inFlight.remove(fileId);
    }
  }

  static void _remember(String fileId, Uint8List b) {
    _mem.remove(fileId); // move to end (insertion-order LRU)
    _mem[fileId] = b;
    while (_mem.length > _maxEntries) {
      _mem.remove(_mem.keys.first);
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
