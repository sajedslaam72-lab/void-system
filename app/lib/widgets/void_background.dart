import 'package:flutter/material.dart';

class VoidBackground extends StatelessWidget {
  final Widget child;
  final double imageOpacity;
  final double scrimOpacity;

  const VoidBackground({
    super.key,
    required this.child,
    this.imageOpacity = 0.88,
    this.scrimOpacity = 0.22,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: Color(0xFF03050A)),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0, 0),
              radius: 1.0,
              colors: [
                const Color(0xFF991B1B).withAlpha(90),
                const Color(0xFF0A0F1E).withAlpha(180),
                const Color(0xFF03050A),
              ],
            ),
          ),
        ),
        IgnorePointer(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Opacity(
                opacity: imageOpacity,
                child: Image.asset(
                  'assets/images/void_bg.png',
                  width: double.infinity,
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
            color: Color.fromRGBO(3, 5, 10, scrimOpacity),
          ),
        ),
        child,
      ],
    );
  }
}
