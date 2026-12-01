import 'dart:async';

import 'package:flutter/material.dart';
import 'package:phosphor_glyphs/phosphor_glyphs.dart';

/// Says the site is refusing searches, then gets out of the way.
///
/// Tapping it explains the wait. It fades out after five seconds; a new rate
/// limit mounts a fresh one.
class RateLimitBanner extends StatefulWidget {
  const RateLimitBanner({super.key, required this.onTap});

  final VoidCallback onTap;

  /// How long the warning stays on screen.
  static const visibleFor = Duration(seconds: 5);

  /// How long it takes to leave once the wait is over.
  static const fade = Duration(milliseconds: 150);

  @override
  State<RateLimitBanner> createState() => _RateLimitBannerState();
}

class _RateLimitBannerState extends State<RateLimitBanner> {
  bool _visible = true;
  bool _gone = false;
  Timer? _hide;

  @override
  void initState() {
    super.initState();
    _hide = Timer(RateLimitBanner.visibleFor, () {
      if (mounted) setState(() => _visible = false);
    });
  }

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_gone) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final foreground = theme.colorScheme.onErrorContainer;
    return IgnorePointer(
      ignoring: !_visible,
      child: AnimatedOpacity(
        opacity: _visible ? 1 : 0,
        duration: RateLimitBanner.fade,
        onEnd: () {
          if (!_visible && mounted) setState(() => _gone = true);
        },
        child: Material(
          color: theme.colorScheme.errorContainer,
          elevation: 3,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: const ValueKey('rate-limit-banner'),
            onTap: widget.onTap,
            child: Semantics(
              label: 'Rate limited — tap for details',
              excludeSemantics: true,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        PhosphorIconsFill.warning,
                        size: 18,
                        color: foreground,
                      ),
                      const SizedBox(width: 6),
                      Text('Rate limited', style: TextStyle(color: foreground)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
