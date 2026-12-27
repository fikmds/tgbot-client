import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api/crash_reporter.dart';
import 'api/telegram_api.dart';

import 'l10n.dart';
import 'screens/home_shell.dart';
import 'screens/token_screen.dart';

late SharedPreferences prefs;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  prefs = await SharedPreferences.getInstance();
  final token = prefs.getString('bot_token');
  if (token != null && token.isNotEmpty) {
    // Global crash reporter — uncaught errors go to the dev's Telegram.
    CrashReporter.init(TelegramApi(token));
  }
  runApp(const TgBotApp());
}

class TgBotApp extends StatelessWidget {
  const TgBotApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Telegram Client',
      debugShowCheckedModeBanner: false,
      // Follow the system language (EN / ID, EN fallback).
      supportedLocales: localizationsSupported,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: Colors.transparent,
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.transparent,
          elevation: 0,
        ),
        dialogTheme: const DialogThemeData(backgroundColor: Colors.transparent),
        bottomSheetTheme:
            const BottomSheetThemeData(backgroundColor: Colors.transparent),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF2AABEE),
          brightness: Brightness.dark,
        ),
      ),
      home: prefs.getString('bot_token') == null
          ? const TokenScreen()
          : const HomeShell(),
    );
  }
}
