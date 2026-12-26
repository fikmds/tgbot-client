import 'package:flutter/material.dart';

import '../ui/glass.dart';

/// Fullscreen photo viewer (tap a photo bubble to open).
class PhotoViewerScreen extends StatelessWidget {
  const PhotoViewerScreen({super.key, required this.bytes});

  final dynamic bytes;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        onTap: () => Navigator.pop(context),
        child: Center(
          child: InteractiveViewer(
            maxScale: 5,
            child: Image.memory(bytes),
          ),
        ),
      ),
    );
  }
}

/// Rounded day separator pill used between message groups.
class DateSeparator extends StatelessWidget {
  const DateSeparator({super.key, required this.date});

  final DateTime date;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final sameDay = date.day == now.day && date.month == now.month && date.year == now.year;
    final yesterday = DateTime.now().subtract(const Duration(days: 1));
    final label = sameDay
        ? MaterialLocalizations.of(context).formatFullDate(date)
        : (date.day == yesterday.day
            ? 'Yesterday'
            : MaterialLocalizations.of(context).formatFullDate(date));
    return Center(
      child: GlassPanel(
        radius: 14,
        blur: 14,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Text(label, style: const TextStyle(fontSize: 11)),
      ),
    );
  }
}
