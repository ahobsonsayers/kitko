import 'package:flutter/material.dart';

import '../theme/motion.dart';

/// Keeps every page alive and animates the visible one without losing state.
class InPlaceSwitcher extends StatelessWidget {
  const InPlaceSwitcher({
    super.key,
    required this.index,
    required this.children,
  });

  final int index;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final duration = AppMotion.durationOf(context, AppMotion.standard);
    return Stack(
      fit: StackFit.expand,
      children: [
        for (var i = 0; i < children.length; i++)
          Builder(
            builder: (context) {
              final pageDuration = i == index ? duration : Duration.zero;
              return Offstage(
                offstage: i != index,
                child: IgnorePointer(
                  ignoring: i != index,
                  child: ExcludeSemantics(
                    excluding: i != index,
                    child: TickerMode(
                      enabled: i == index,
                      child: AnimatedOpacity(
                        key: ValueKey('in-place-page-$i'),
                        opacity: i == index ? 1 : 0,
                        duration: pageDuration,
                        curve: AppMotion.ease,
                        child: AnimatedSlide(
                          offset: i == index
                              ? Offset.zero
                              : const Offset(0, 0.02),
                          duration: pageDuration,
                          curve: AppMotion.ease,
                          child: children[i],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}
