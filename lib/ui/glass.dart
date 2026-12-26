import 'dart:ui';

import 'package:flutter/material.dart';

/// Telegram iOS dark palette.
class Tg {
  static const bgTop = Color(0xFF1B2836);
  static const bgBottom = Color(0xFF0E1621);
  static const accent = Color(0xFF2AABEE);
  static const bubbleOut = Color(0xFF2B5278);
  static const bubbleIn = Color(0xFF182533);
  static const glassTint = Color(0x141B2836);

  static const List<Color> avatarColors = [
    Color(0xFFE17076), Color(0xFF7BC862), Color(0xFF65AADD),
    Color(0xFFA695E7), Color(0xFFEE7AAE), Color(0xFF6EC9CB),
    Color(0xFFFAA774), Color(0xFFEC9165),
  ];

  static Color avatarColor(String seed) {
    var h = 0;
    for (final c in seed.codeUnits) {
      h = (h * 31 + c) & 0xFFFF;
    }
    return avatarColors[h % avatarColors.length];
  }
}

/// Background: deep Telegram gradient with a soft accent glow (needed so
/// BackdropFilter glass has something to refract).
class TgBackground extends StatelessWidget {
  const TgBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Tg.bgTop, Tg.bgBottom],
        ),
      ),
      child: child,
    );
  }
}

/// Liquid-glass panel: translucent tint + backdrop blur + saturation +
/// rim light on the top edge. Place over colorful backgrounds.
class GlassPanel extends StatelessWidget {
  const GlassPanel({
    super.key,
    required this.child,
    this.radius = 24,
    this.padding = const EdgeInsets.all(16),
    this.blur = 24,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final double blur;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.compose(
          outer: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          inner: const ColorFilter.matrix(<double>[
            1.35, 0, 0, 0, 0, //
            0, 1.35, 0, 0, 0,
            0, 0, 1.35, 0, 0,
            0, 0, 0, 1, 0,
          ]),
        ),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.white.withValues(alpha: 0.14),
                Colors.white.withValues(alpha: 0.05),
              ],
            ),
            borderRadius: BorderRadius.circular(radius),
            border: Border(
              top: BorderSide(color: Colors.white.withValues(alpha: 0.35)),
              left: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
              right: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
              bottom: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// Telegram-style avatar: colored gradient circle with initials,
/// or a photo if provided.
class TgAvatar extends StatelessWidget {
  const TgAvatar({
    super.key,
    this.name = '',
    this.photoBytes,
    this.size = 44,
  });

  final String name;
  final ImageProvider? photoBytes;
  final double size;

  @override
  Widget build(BuildContext context) {
    final letter = name.isEmpty ? '?' : name[0].toUpperCase();
    final color = Tg.avatarColor(name.isEmpty ? '?' : name);
    final inner = photoBytes != null
        ? Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              image: DecorationImage(image: photoBytes!, fit: BoxFit.cover),
            ),
          )
        : Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [color.withValues(alpha: 0.9), color],
              ),
            ),
            child: Text(
              letter,
              style: TextStyle(
                color: Colors.white,
                fontSize: size * 0.42,
                fontWeight: FontWeight.w600,
              ),
            ),
          );
    return inner;
  }
}
