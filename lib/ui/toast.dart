import 'dart:async';

import 'package:flutter/material.dart';

import 'glass.dart';

/// Telegram-style floating glass toast — replaces the default SnackBar
/// (which looked messy over the transparent scaffold).
OverlayEntry? _current;

void showGlassToast(BuildContext context, String msg) {
  // Removing an old entry mid-build can throw; defer to the next frame.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    final overlay = Overlay.of(context, rootOverlay: true);
    _current?.remove();
    _current = null;
    final entry = OverlayEntry(
    builder: (entryCtx) => Positioned(
      bottom: MediaQuery.of(entryCtx).padding.bottom + 72,
      left: 24,
      right: 24,
      child: Center(
        child: GlassPanel(
          radius: 22,
          blur: 20,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          child: Text(
            msg,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13.5),
          ),
        ),
      ),
    ),
    );
    _current = entry;
    overlay.insert(entry);
    Timer(const Duration(milliseconds: 2200), () {
      if (_current == entry) {
        entry.remove();
        _current = null;
      }
    });
  });
}
