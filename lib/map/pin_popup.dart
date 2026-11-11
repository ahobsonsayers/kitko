import 'package:flutter/material.dart';

import '../api/cache.dart';
import 'cache_pin.dart';

/// A non-modal card over the map: a small peek when a pin is tapped, which
/// swipes up (or uses "More details") to the full height of the body.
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

  final DraggableScrollableController _sheet = DraggableScrollableController();
  late final AnimationController _entrance;

  /// One instance for the card's life: a CurvedAnimation registers a listener
  /// on its parent that only dispose() removes.
  late final CurvedAnimation _entranceCurve = CurvedAnimation(
    parent: _entrance,
    curve: Curves.easeOutCubic,
  );

  /// Built only when expanded: at the peek the rows would be off-screen but
  /// still in the tree.
  bool _expanded = false;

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
    if (notification.extent <= notification.minExtent + 0.001) {
      WidgetsBinding.instance.addPostFrameCallback((_) => widget.onClose());
      return true;
    }
    final expanded =
        notification.extent >
        (notification.minExtent + notification.maxExtent) / 2;
    if (expanded != _expanded) setState(() => _expanded = expanded);
    return false;
  }

  void _expand() {
    _sheet.animateTo(
      _maxSize,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // 176 dp of content plus the bottom system inset, which the sheet's
        // own SafeArea would otherwise take out of the peek.
        final peekPixels = 176 + MediaQuery.viewPaddingOf(context).bottom;
        final peek = (peekPixels / constraints.maxHeight).clamp(0.18, 0.4);
        return SlideTransition(
          position: Tween(
            begin: Offset(0, peek),
            end: Offset.zero,
          ).animate(_entranceCurve),
          child: NotificationListener<DraggableScrollableNotification>(
            onNotification: _onSheetChanged,
            child: DraggableScrollableSheet(
              controller: _sheet,
              expand: true,
              minChildSize: 0,
              initialChildSize: peek,
              maxChildSize: _maxSize,
              snap: true,
              snapSizes: [peek],
              builder: _buildSheet,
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
        child: ListView(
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
            if (!_expanded)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: TextButton.icon(
                  onPressed: _expand,
                  icon: const Icon(Icons.keyboard_arrow_up),
                  label: const Text('More details'),
                ),
              ),
            if (_expanded) ...[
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
