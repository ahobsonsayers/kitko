import 'dart:async';

import 'package:flutter/material.dart';
import 'package:selectable/selectable.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/cache.dart';
import '../api/cache_details_loader.dart';
import '../format/distance.dart';
import '../theme/motion.dart';
import 'cache_details_view.dart';
import 'cache_help.dart';
import 'cache_card_controller.dart';
import 'cache_pin.dart';

/// A non-modal card over the map: a small peek when a pin is tapped, which
/// swipes up (or uses the header button) to the full height of the body.
///
/// The card is not a route: the map stays live, and the screen decides when
/// the card goes away through [onClose].
class PinPopup extends StatefulWidget {
  const PinPopup({
    super.key,
    required this.cache,
    required this.distanceMeters,
    required this.onClose,
    this.loader,
    this.onSessionExpired,
    this.openUrl,
    this.onLogged,
    this.onLogState,
    this.onExpandedChanged,
  });

  final Cache cache;

  /// Meters from the user to the cache; null when the cache has no position.
  final double? distanceMeters;
  final VoidCallback onClose;

  /// The fetches the expanded card needs. Without one the card still shows the
  /// type, code and coordinates it already has.
  final CacheDetailsLoader? loader;

  /// Called when a detail fetch meets a dead session.
  final VoidCallback? onSessionExpired;

  /// Opens links and trackables; the test seam for the system browser.
  final Future<bool> Function(Uri url)? openUrl;

  /// Called with the type id after the log form posts.
  final ValueChanged<int>? onLogged;

  /// Called with my remaining found and DNF state after an edit or a delete.
  final void Function(bool found, bool dnf)? onLogState;

  /// Called when the card crosses between peek and expanded height.
  final ValueChanged<bool>? onExpandedChanged;

  @override
  State<PinPopup> createState() => _PinPopupState();
}

class _PinPopupState extends State<PinPopup>
    with SingleTickerProviderStateMixin {
  static const _maxSize = 0.92;
  static const _slide = Duration(milliseconds: 250);

  /// Finger travel below this is a tap, not a drag.
  static const _dragSlop = 8.0;

  /// Share of the body a downward drag needs before the card leaves full
  /// height.
  static const _collapseDrop = 0.05;

  final DraggableScrollableController _sheet = DraggableScrollableController();
  late final AnimationController _entrance;
  CacheCardController? _card;

  /// One instance for the card's life: a CurvedAnimation registers a listener
  /// on its parent that only dispose() removes.
  late final CurvedAnimation _entranceCurve = CurvedAnimation(
    parent: _entrance,
    curve: AppMotion.ease,
  );
  bool _started = false;

  /// Built only when expanded: at the peek the rows would be off-screen but
  /// still in the tree.
  double _peek = 0.2;

  /// How far the card must move to leave the screen when closing.
  double _closingDistance = 0.2;

  /// Whether the expanded body has ever been built. Keeping it in the list
  /// after a collapse lets its keep-alive carry the loaded detail.
  bool _detailsStarted = false;
  bool _expanded = false;

  /// The extent at the last change: comparing it tells an upward drag from a
  /// downward one when the finger lifts.
  double _lastExtent = 0;
  bool _draggingUp = false;

  /// Finger travel since touch-down, so a tap is not read as a drag.
  double _dragMoved = 0;
  double _downY = 0;

  @override
  void initState() {
    super.initState();
    _entrance = AnimationController(
      vsync: this,
      duration: AppMotion.emphasized,
    );
    _startCard();
  }

  @override
  void didUpdateWidget(covariant PinPopup oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cache.geocode != widget.cache.geocode ||
        oldWidget.loader != widget.loader) {
      _card?.dispose();
      _card = null;
      _startCard();
    }
  }

  void _startCard() {
    final loader = widget.loader;
    if (loader == null) return;
    _card = CacheCardController(
      loader: loader,
      geocode: widget.cache.geocode,
      onSessionExpired: widget.onSessionExpired ?? () {},
    );
    unawaited(_card!.start());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = AppMotion.reduced(context);
    if (reduced) _entrance.value = 1;
    if (_started) return;
    _started = true;
    if (!reduced) _entrance.forward();
  }

  @override
  void dispose() {
    _card?.dispose();
    _entranceCurve.dispose();
    _entrance.dispose();
    _sheet.dispose();
    super.dispose();
  }

  String get _distanceText => widget.distanceMeters == null
      ? ''
      : formatDistance(widget.distanceMeters!);

  static Future<bool> _openExternal(Uri url) =>
      launchUrl(url, mode: LaunchMode.externalApplication);

  /// Closing rebuilds the parent, which must not happen mid-layout.
  bool _onSheetChanged(DraggableScrollableNotification notification) {
    if ((notification.extent - _lastExtent).abs() > 1e-6) {
      _draggingUp = notification.extent > _lastExtent;
      _lastExtent = notification.extent;
    }
    if (notification.extent <= notification.minExtent + 0.001) {
      WidgetsBinding.instance.addPostFrameCallback((_) => widget.onClose());
      return true;
    }
    final expanded =
        notification.extent >
        (notification.minExtent + notification.maxExtent) / 2;
    if (expanded != _expanded) {
      _expanded = expanded;
      final onExpandedChanged = widget.onExpandedChanged;
      if (onExpandedChanged != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) onExpandedChanged(expanded);
        });
      }
    }
    // The first expansion is what makes the body build; the notification fires
    // mid-drag, so the rebuild is deferred rather than set during layout.
    if (expanded && !_detailsStarted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_detailsStarted) {
          setState(() => _detailsStarted = true);
        }
      });
    }
    return false;
  }

  /// Closes the way it arrived: the card slides out, then the parent drops it.
  Future<void> _close() async {
    if (AppMotion.reduced(context)) {
      widget.onClose();
      return;
    }
    setState(() {
      _closingDistance = _sheet.isAttached ? _sheet.size : _peek;
    });
    try {
      await _entrance.reverse().orCancel;
    } on TickerCanceled {
      // Reduced motion turned on mid-close: the card still has to leave.
    }
    if (mounted) widget.onClose();
  }

  /// Rests the card where the finger left it: above the peek, an upward move
  /// always means the details, however short.
  void _settle() {
    if (!_sheet.isAttached || _dragMoved < _dragSlop) return;
    // At full height the list owns the gesture; animating the sheet here
    // would stop the list's fling.
    if (_sheet.size >= _maxSize - 1e-3) return;
    _sheet.animateTo(
      _restingStop(_sheet.size),
      duration: _slide,
      curve: Curves.easeOutCubic,
    );
  }

  double _restingStop(double size) {
    if (_draggingUp && size > _peek) return _maxSize;
    if (size >= _maxSize - _collapseDrop) return _maxSize;
    if (size >= _peek / 2) return _peek;
    return 0;
  }

  /// The height of the pinned header: the handle, the title row and its room.
  double _headerHeight(BuildContext context, double width) {
    final theme = Theme.of(context);
    final titleStyle = theme.textTheme.titleLarge ?? const TextStyle();
    // The title shares its row with the close button and loses the row's
    // padding.
    final title = _textHeight(
      context,
      widget.cache.name,
      titleStyle,
      width - 68,
      2,
    );
    // The title's top padding makes its row, unless the icon buttons are taller.
    final row = title + 8 > 48 ? title + 8 : 48.0;
    // The handle's 16 sits outside the row.
    return 16 + row;
  }

  /// The height of the peek's rows, measured with the font that will render
  /// them: a fixed height under-sizes the card as soon as text wraps.
  double _peekHeight(BuildContext context, double width) {
    final bodyStyle =
        Theme.of(context).textTheme.bodyMedium ?? const TextStyle();
    // One row carries the glyph, the type, the help button and the distance;
    // the name wraps inside what those leave, and the row is as tall as the
    // help button (48 dp) even when the name is short.
    final typeText = _textHeight(
      context,
      widget.cache.typeName,
      bodyStyle,
      width -
          32 -
          24 -
          48 -
          8 -
          _textWidth(
            context,
            _distanceText,
            Theme.of(context).textTheme.labelLarge ?? const TextStyle(),
            width,
          ),
    );
    // The help button is an M3 IconButton, 48 dp tall.
    final type = typeText < 48 ? 48.0 : typeText;
    return _headerHeight(context, width) + type + 8;
  }

  double _textWidth(
    BuildContext context,
    String text,
    TextStyle style,
    double maxWidth,
  ) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: maxWidth);
    final width = painter.width;
    painter.dispose();
    return width;
  }

  double _textHeight(
    BuildContext context,
    String text,
    TextStyle style,
    double maxWidth, [
    int? maxLines,
  ]) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      maxLines: maxLines,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: maxWidth);
    final height = painter.height;
    painter.dispose();
    return height;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final peekPixels =
            _peekHeight(context, constraints.maxWidth) +
            MediaQuery.viewPaddingOf(context).bottom;
        final peek = (peekPixels / constraints.maxHeight).clamp(0.08, 0.4);
        _peek = peek;
        final distance = _entrance.status == AnimationStatus.reverse
            ? _closingDistance
            : peek;
        return SlideTransition(
          key: const ValueKey('pin-card-slide'),
          position: Tween(
            begin: Offset(0, distance),
            end: Offset.zero,
          ).animate(_entranceCurve),
          child: Listener(
            onPointerDown: (event) {
              _downY = event.position.dy;
              _dragMoved = 0;
              _draggingUp = false;
              _lastExtent = _sheet.isAttached ? _sheet.size : 0;
            },
            onPointerMove: (event) {
              final moved = (event.position.dy - _downY).abs();
              if (moved > _dragMoved) _dragMoved = moved;
            },
            onPointerUp: (_) => _settle(),
            onPointerCancel: (_) => _settle(),
            child: NotificationListener<DraggableScrollableNotification>(
              onNotification: _onSheetChanged,
              child: DraggableScrollableSheet(
                controller: _sheet,
                expand: true,
                minChildSize: 0,
                initialChildSize: peek,
                maxChildSize: _maxSize,
                snap: false,
                builder: _buildSheet,
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildSheet(BuildContext context, ScrollController scrollController) {
    final theme = Theme.of(context);
    final typeStyle = pinStyleFor(widget.cache.typeId);
    final headerExtent = _headerHeight(
      context,
      MediaQuery.sizeOf(context).width,
    );
    return Material(
      elevation: 8,
      color: theme.colorScheme.surface,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        top: false,
        child: CustomScrollView(
          controller: scrollController,
          slivers: [
            SliverPersistentHeader(
              pinned: true,
              delegate: _PinnedHeader(
                extent: headerExtent,
                child: Column(
                  children: [
                    const _DragHandle(),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 4, 0),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(
                                widget.cache.name,
                                style: theme.textTheme.titleLarge,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: _close,
                            tooltip: 'Close',
                            icon: const Icon(Icons.close),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Selectable(
                useExperimentalPopupMenu: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            key: const ValueKey('peek-type-row'),
                            children: [
                              Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  CacheGlyph(
                                    style: typeStyle,
                                    size: 18,
                                    color: typeStyle.color,
                                  ),
                                  if (widget.cache.userFound ||
                                      widget.cache.userDidNotFind)
                                    Positioned(
                                      right: -2,
                                      top: -2,
                                      child: StatusFace(
                                        found: widget.cache.userFound,
                                        glyphSize: 18,
                                        semanticLabel: widget.cache.userFound
                                            ? 'Found'
                                            : 'Did not find',
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Flexible(
                                      child: Text(widget.cache.typeName),
                                    ),
                                    CacheHelpButton(
                                      key: const ValueKey('type-help'),
                                      title: 'Cache type',
                                      body: widget.cache.typeDescription,
                                    ),
                                  ],
                                ),
                              ),
                              if (_distanceText.isNotEmpty) ...[
                                const SizedBox(width: 8),
                                Text(
                                  _distanceText,
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (_detailsStarted)
                      TweenAnimationBuilder<double>(
                        key: const ValueKey('pin-details-reveal'),
                        tween: Tween(begin: 0, end: 1),
                        duration: AppMotion.durationOf(
                          context,
                          AppMotion.emphasized,
                        ),
                        curve: AppMotion.ease,
                        builder: (context, t, child) => Opacity(
                          opacity: t.clamp(0.0, 1.0).toDouble(),
                          child: Transform.translate(
                            offset: Offset(0, 8 * (1 - t)),
                            child: child,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Divider(height: 24),
                            CacheDetailsView(
                              key: ValueKey('details-${widget.cache.geocode}'),
                              cache: widget.cache,
                              loader: widget.loader,
                              controller: _card,
                              onSessionExpired:
                                  widget.onSessionExpired ?? () {},
                              openUrl: widget.openUrl ?? _openExternal,
                              onLogged: widget.onLogged,
                              onLogState: widget.onLogState,
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The pinned card header: the drag handle and the title's buttons stay at the
/// top while the body scrolls under them.
class _PinnedHeader extends SliverPersistentHeaderDelegate {
  _PinnedHeader({required this.extent, required this.child});

  final double extent;
  final Widget child;

  @override
  double get minExtent => extent;

  @override
  double get maxExtent => extent;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => ColoredBox(color: Theme.of(context).colorScheme.surface, child: child);

  @override
  bool shouldRebuild(covariant _PinnedHeader oldDelegate) => true;
}

class _DragHandle extends StatelessWidget {
  const _DragHandle();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 4),
      child: Center(
        child: Container(
          key: const ValueKey('pin-drag-handle'),
          width: 32,
          height: 4,
          decoration: BoxDecoration(
            color: scheme.onSurfaceVariant.withValues(alpha: 0.45),
            borderRadius: const BorderRadius.all(Radius.circular(2)),
          ),
        ),
      ),
    );
  }
}
