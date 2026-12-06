import 'package:flutter/material.dart';

class VoidBackground extends StatelessWidget {
  final Widget child;
  final double imageOpacity;
  final double scrimOpacity;

  const VoidBackground({
    super.key,
    required this.child,
    this.imageOpacity = 0.28,
    this.scrimOpacity = 0.72,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: Color(0xFF04060B)),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0, -0.1),
              radius: 0.95,
              colors: [
                const Color(0xFF991B1B).withAlpha(58),
                const Color(0xFF0A0F1E).withAlpha(180),
                const Color(0xFF04060B),
              ],
            ),
          ),
        ),
        IgnorePointer(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Opacity(
                opacity: imageOpacity,
                child: Image.asset(
                  'assets/images/void_bg.png',
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.high,
                  errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                ),
              ),
            ),
          ),
        ),
        IgnorePointer(
          child: ColoredBox(
            color: Color.fromRGBO(4, 6, 11, scrimOpacity),
          ),
        ),
        child,
      ],
    );
  }
}
