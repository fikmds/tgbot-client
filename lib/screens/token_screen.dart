import 'package:flutter/material.dart';

import '../api/telegram_api.dart';
import '../main.dart' show prefs;
import '../l10n.dart';
import '../ui/glass.dart';
import 'home_shell.dart';

/// First-launch screen: user pastes the token from @BotFather.
class TokenScreen extends StatefulWidget {
  const TokenScreen({super.key});

  @override
  State<TokenScreen> createState() => _TokenScreenState();
}

class _TokenScreenState extends State<TokenScreen> {
  final _controller = TextEditingController();
  bool _busy = false;
  bool _obscure = true;
  String? _error;

  Future<void> _connect() async {
    final token = _controller.text.trim();
    if (token.isEmpty) {
      setState(() => _error = L10n.of(context).t('emptyToken'));
      return;
    }
    // Bot tokens look like 123456789:AAxxxxxxxx — reject nonsense early.
    if (!RegExp(r'^\d{6,12}:[A-Za-z0-9_-]{20,}$').hasMatch(token)) {
      setState(() => _error = L10n.of(context).t('invalidToken'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final me = await TelegramApi(token).getMe();
      await botInfoSave(me, token);
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const HomeShell()),
      );
    } catch (e) {
      setState(() {
        _busy = false;
        _error = TelegramApi.friendlyError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return TgBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(Icons.smart_toy_outlined, size: 72),
              const SizedBox(height: 12),
              Text(
                'Telegram Bot Client',
                style: Theme.of(context).textTheme.headlineMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                L10n.of(context).t('tokenHelp'),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              TextField(
                controller: _controller,
                obscureText: _obscure,
                keyboardType: TextInputType.visiblePassword,
                decoration: InputDecoration(
                  labelText: L10n.of(context).t('tokenHint'),
                  border: const OutlineInputBorder(),
                  errorText: _error,
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscure ? Icons.visibility_off : Icons.visibility,
                    ),
                    onPressed: () => setState(() => _obscure = !_obscure),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _busy ? null : _connect,
                icon: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.login),
                label: const Text('Connect'),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}

/// Saves bot identity + token to shared preferences.
Future<void> botInfoSave(Map<String, dynamic> me, String token) async {
  await prefs.setString('bot_token', token);
  await prefs.setString('bot_name', me['first_name']?.toString() ?? 'Bot');
  await prefs.setString('bot_username', me['username']?.toString() ?? '');
}
