import 'dart:math' as math;
import 'package:flutter/material.dart';

Duration motionDuration(BuildContext context, int ms) =>
    MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : Duration(milliseconds: ms);

/// A new key starts the entrance only when the destination changes.
class PageEntrance extends StatelessWidget {
  const PageEntrance({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: motionDuration(context, 220),
    curve: Curves.easeOutCubic,
    child: child,
    builder: (_, t, page) => Opacity(
      opacity: t,
      child: Transform.translate(offset: Offset(0, 10 * (1 - t)), child: page),
    ),
  );
}

/// A single pulse around the existing artwork or completion checkmark.
class Sparkle extends StatelessWidget {
  const Sparkle({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final palette = Theme.of(context).colorScheme;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 680),
      child: child,
      builder: (_, t, icon) {
        final pulse = math.sin(math.pi * t);
        return Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            Transform.scale(scale: 1 + .08 * pulse, child: icon),
            if (t < 1)
              for (final (x, y, size) in const [
                (-1.0, -.65, 14.0),
                (.85, -.95, 18.0),
                (1.0, .65, 12.0),
                (-.8, .95, 10.0),
              ])
                Positioned.fill(
                  child: IgnorePointer(
                    child: ExcludeSemantics(
                      child: Align(
                        alignment: Alignment(x, y),
                        child: Transform.translate(
                          offset:
                              Offset(x, y) * (14 * Curves.easeOut.transform(t)),
                          child: Transform.rotate(
                            angle: t * .65,
                            child: Transform.scale(
                              scale: pulse,
                              child: Icon(
                                Icons.auto_awesome,
                                size: size,
                                color: x > 0
                                    ? palette.primary
                                    : palette.tertiary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
          ],
        );
      },
    );
  }
}
