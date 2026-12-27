import 'dart:async';
import 'dart:convert';

import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

import '../main.dart' show prefs;

/// SQLite storage for chats and messages.
/// Messages are cached per chat (history survives restarts, no JSON blobs).
class Store {
  Store._();
  static final Store instance = Store._();

  Database? _db;
  final _dbReady = Completer<Database>();

  /// Single shared open (completer-guarded) — concurrent first calls
  /// never open the database twice.
  Future<Database> get db async {
    if (_db != null) return _db!;
    if (!_dbReady.isCompleted) {
      _dbReady.complete(_open());
    }
    return _dbReady.future;
  }

  Future<Database> _open() async {
    final dir = await getDatabasesPath();
    final db = await openDatabase(
      join(dir, 'teleclient.db'),
      version: 1,
      onCreate: (db, v) async {
        await db.execute('''
          CREATE TABLE chats(
            id TEXT PRIMARY KEY,
            title TEXT,
            last_text TEXT,
            last_date INTEGER
          )''');
        await db.execute('''
          CREATE TABLE messages(
            key TEXT PRIMARY KEY,
            chat_id TEXT,
            json TEXT,
            date INTEGER
          )''');
        await db.execute(
            'CREATE INDEX idx_msg_chat ON messages(chat_id, date)');
      },
    );
    _db = db;
    return db;
  }

  Future<void> upsertChat({
    required String id,
    required String title,
    required String lastText,
    required int lastDate,
  }) async {
    final d = await db;
    await d.insert(
      'chats',
      {
        'id': id,
        'title': title,
        'last_text': lastText,
        'last_date': lastDate,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<Map<String, dynamic>?> getChat(String id) async {
    final d = await db;
    final rows =
        await d.query('chats', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : rows.first;
  }

  Future<List<Map<String, dynamic>>> listChats() async {
    final d = await db;
    return d.query('chats', orderBy: 'last_date DESC');
  }

  Future<void> saveMessage(Map<String, dynamic> msg) async {
    String chatId = '';
    final chat = msg['chat'];
    if (chat is Map) {
      chatId = chat['id'].toString();
    } else {
      final cq = msg['callback_query'];
      if (cq is Map) {
        final m = cq['message'];
        if (m is Map && m['chat'] is Map) {
          chatId = (m['chat'] as Map)['id'].toString();
        }
      }
    }
    if (chatId.isEmpty) return;
    final key = msg['message_id'] != null
        ? '$chatId-${msg['message_id']}'
        : 'cq-${msg.hashCode}';
    final d = await db;
    await d.insert(
      'messages',
      {
        'key': key,
        'chat_id': chatId,
        'json': jsonEncode(msg),
        'date': (msg['date'] ?? 0) as int,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Map<String, dynamic>>> messagesOf(String chatId) async {
    final d = await db;
    final rows = await d.query(
      'messages',
      where: 'chat_id = ?',
      whereArgs: [chatId],
      orderBy: 'date ASC, key ASC',
      limit: 200,
    );
    return rows
        .map((r) => jsonDecode(r['json'].toString()) as Map<String, dynamic>)
        .toList();
  }

  /// One-time migration from the old JSON-in-prefs cache.
  Future<void> migrateFromPrefs() async {
    final rawChats = prefs.getString('cached_chats');
    if (rawChats != null) {
      for (final c in (jsonDecode(rawChats) as List).cast<Map<String, dynamic>>()) {
        await upsertChat(
          id: c['id'].toString(),
          title: c['title']?.toString() ?? '',
          lastText: c['last_text']?.toString() ?? '',
          lastDate: (c['last_date'] ?? 0) as int,
        );
      }
      await prefs.remove('cached_chats');
    }
    final keys = prefs.getKeys().where((k) => k.startsWith('chat_history_'));
    for (final k in keys) {
      final chatId = k.substring('chat_history_'.length);
      for (final m
          in (jsonDecode(prefs.getString(k)!) as List).cast<Map<String, dynamic>>()) {
        await saveMessage(m..putIfAbsent('chat', () => {'id': chatId}));
      }
      await prefs.remove(k);
    }
  }
}
