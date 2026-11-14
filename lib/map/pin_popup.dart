import 'package:flutter/material.dart';

import '../api/cache.dart';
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
  });

  final Cache cache;
  final double distanceMeters;
  final VoidCallback onClose;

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

  /// One instance for the card's life: a CurvedAnimation registers a listener
  /// on its parent that only dispose() removes.
  late final CurvedAnimation _entranceCurve = CurvedAnimation(
    parent: _entrance,
    curve: Curves.easeOutCubic,
  );

  /// Built only when expanded: at the peek the rows would be off-screen but
  /// still in the tree. A notifier, not setState, because rebuilding the sheet
  /// replaces its extent and leaves a running animation that cannot be cancelled.
  final ValueNotifier<bool> _expanded = ValueNotifier(false);

  double _peek = 0.2;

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
      duration: const Duration(milliseconds: 200),
    )..forward();
  }

  @override
  void dispose() {
    _expanded.dispose();
    _entranceCurve.dispose();
    _entrance.dispose();
    _sheet.dispose();
    super.dispose();
  }

  String get _distanceText {
    if (widget.distanceMeters < 1000) {
      return '${widget.distanceMeters.round()} m';
    }
    return '${(widget.distanceMeters / 1000).toStringAsFixed(1)} km';
  }

  String get _coordinates =>
      '${widget.cache.lat.toStringAsFixed(5)}, '
      '${widget.cache.lon.toStringAsFixed(5)}';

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
    if (expanded != _expanded.value) _expanded.value = expanded;
    return false;
  }

  /// Rests the card where the finger left it: above the peek, an upward move
  /// always means the details, however short.
  void _settle() {
    if (!_sheet.isAttached || _dragMoved < _dragSlop) return;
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

  void _expand() {
    _sheet.animateTo(_maxSize, duration: _slide, curve: Curves.easeOutCubic);
  }

  void _collapse() {
    _sheet.animateTo(_peek, duration: _slide, curve: Curves.easeOutCubic);
  }

  /// The height of the peek's rows, measured with the font that will render
  /// them: a fixed height under-sizes the card as soon as text wraps.
  double _peekHeight(BuildContext context, double width) {
    final theme = Theme.of(context);
    final titleStyle = theme.textTheme.titleLarge ?? const TextStyle();
    final bodyStyle = theme.textTheme.bodyMedium ?? const TextStyle();
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);

    double textHeight(
      String text,
      TextStyle style,
      double maxWidth, [
      int? maxLines,
    ]) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        maxLines: maxLines,
        textDirection: direction,
        textScaler: scaler,
      )..layout(maxWidth: maxWidth);
      final height = painter.height;
      painter.dispose();
      return height;
    }

    // The title shares its row with two icon buttons and loses the row's
    // padding; the type row carries the glyph and its gap.
    final title = textHeight(widget.cache.name, titleStyle, width - 116, 2);
    final type = textHeight(widget.cache.typeName, bodyStyle, width - 56);
    final distance = textHeight(_distanceText, bodyStyle, width - 32);
    // The title's top padding makes its row, unless the icon buttons are taller.
    final row = title + 8 > 48 ? title + 8 : 48;
    // Handle 16 and bottom room 8 sit outside the rows.
    return 24 + row + type + distance;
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
        return SlideTransition(
          position: Tween(
            begin: Offset(0, peek),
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
    return Material(
      elevation: 8,
      color: theme.colorScheme.surface,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        top: false,
        child: ValueListenableBuilder<bool>(
          valueListenable: _expanded,
          builder: (context, expanded, _) => ListView(
            controller: scrollController,
            padding: EdgeInsets.zero,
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
                      onPressed: expanded ? _collapse : _expand,
                      tooltip: expanded ? 'Collapse' : 'Expand',
                      icon: Icon(
                        expanded
                            ? Icons.keyboard_arrow_down
                            : Icons.keyboard_arrow_up,
                      ),
                    ),
                    IconButton(
                      onPressed: widget.onClose,
                      tooltip: 'Close',
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        CacheGlyph(
                          style: typeStyle,
                          size: 18,
                          color: typeStyle.color,
                        ),
                        const SizedBox(width: 6),
                        Flexible(child: Text(widget.cache.typeName)),
                      ],
                    ),
                    Text(_distanceText),
                  ],
                ),
              ),
              if (expanded) ...[
                const Divider(height: 24),
                _TypeDetail(
                  style: typeStyle,
                  name: widget.cache.typeName,
                  description: widget.cache.typeDescription,
                ),
                _DetailRow(label: 'Code', value: widget.cache.geocode),
                _DetailRow(label: 'Coordinates', value: _coordinates),
                const SizedBox(height: 24),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _DragHandle extends StatelessWidget {
  const _DragHandle();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 4),
      child: Center(
        child: Container(
          width: 32,
          height: 4,
          decoration: const BoxDecoration(
            color: Colors.black26,
            borderRadius: BorderRadius.all(Radius.circular(2)),
          ),
        ),
      ),
    );
  }
}

class _TypeDetail extends StatelessWidget {
  const _TypeDetail({
    required this.style,
    required this.name,
    required this.description,
  });

  final CachePinStyle style;
  final String name;
  final String description;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Type', style: theme.textTheme.labelMedium),
          const SizedBox(height: 2),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CacheGlyph(style: style, size: 18, color: style.color),
              const SizedBox(width: 6),
              Expanded(child: Text(name, style: theme.textTheme.bodyLarge)),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            description,
            key: const ValueKey('type-description'),
            style: theme.textTheme.bodyMedium,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.labelMedium),
          Text(value, style: theme.textTheme.bodyLarge),
        ],
      ),
    );
  }
}
