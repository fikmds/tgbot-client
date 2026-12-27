import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tgbot_client/api/telegram_api.dart';
import 'package:tgbot_client/core/bot_profile.dart';
import 'package:tgbot_client/core/store.dart';
import 'package:tgbot_client/l10n.dart';
import 'package:tgbot_client/main.dart' as app;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('UpdateParser extracts message, chat and summaries', () {
    final update = {
      'update_id': 1,
      'message': {
        'message_id': 10,
        'date': 1766000000,
        'chat': {'id': 42, 'type': 'private', 'first_name': 'Budi'},
        'from': {'id': 42, 'first_name': 'Budi'},
        'text': 'halo bot',
      },
    };
    final msg = UpdateParser.messageOf(update)!;
    expect(UpdateParser.chatKey(msg), '42');
    expect(UpdateParser.summary(msg), 'halo bot');
    expect(UpdateParser.chatOf(msg)['first_name'], 'Budi');
  });

  test('UpdateParser handles media summaries', () {
    final photo = {
      'chat': {'id': 1, 'type': 'private'},
      'photo': [{}],
      'date': 0,
    };
    expect(UpdateParser.summary(photo), '📷 Photo');
    final doc = {
      'chat': {'id': 1, 'type': 'private'},
      'document': {'file_name': 'report.pdf'},
      'date': 0,
    };
    expect(UpdateParser.summary(doc), '📄 report.pdf');
  });

  test('biggestPhotoFileId picks the largest size', () {
    final msg = {
      'photo': [
        {'file_id': 'small', 'width': 90, 'height': 90},
        {'file_id': 'big', 'width': 800, 'height': 600},
        {'file_id': 'mid', 'width': 320, 'height': 240},
      ],
    };
    expect(TelegramApi.biggestPhotoFileId(msg), 'big');
    expect(TelegramApi.biggestPhotoFileId({}), null);
  });

  test('Store saves and lists chats and messages', () async {
    await Store.instance.upsertChat(
        id: '42', title: 'Budi', lastText: 'halo', lastDate: 100);
    await Store.instance.upsertChat(
        id: '7', title: 'Grup', lastText: 'yo', lastDate: 200);
    final chats = await Store.instance.listChats();
    expect(chats.length, 2);
    expect(chats.first['id'], '7'); // newest first

    await Store.instance.saveMessage({
      'message_id': 1,
      'date': 100,
      'chat': {'id': 42},
      'text': 'pesan pertama',
    });
    final msgs = await Store.instance.messagesOf('42');
    expect(msgs.length, 1);
    expect(msgs.first['text'], 'pesan pertama');
  });

  test('L10n follows locale', () {
    final en = L10n.forLocale(const Locale('en'));
    final id = L10n.forLocale(const Locale('id'));
    expect(en.t('connect'), 'Connect');
    expect(id.t('connect'), 'Connect');
    expect(id.t('delete'), 'Hapus');
    expect(en.t('searchChats'), 'Search chats…');
  });

  test('BotProfile edits apply live', () {
    final p = BotProfile.instance;
    var notified = 0;
    p.addListener(() => notified++);
    p.applyName('NyaBot');
    p.applyBio('hello');
    expect(p.name, 'NyaBot');
    expect(p.bio, 'hello');
    expect(notified, 2);
  });

  testWidgets('App shows token screen when no token is stored', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    app.prefs = prefs;
    await tester.pumpWidget(const app.TgBotApp());
    await tester.pump();
    expect(find.textContaining('Bot Token'), findsWidgets);
  });
}
