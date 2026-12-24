import 'package:flutter/material.dart';
import 'package:kitko/api/cache.dart';
import 'package:kitko/map/cache_filter.dart';
import 'package:kitko/map/cache_pin.dart';
import 'package:kitko/theme/motion.dart';
import 'package:kitko/widgets/compact_dialog.dart';

/// Opens the map's basic filter sheet.
///
/// Returns null when the sheet is dismissed without Apply.
Future<CacheFilter?> showCacheFilterSheet(
  BuildContext context, {
  required CacheFilter current,
}) => showModalBottomSheet<CacheFilter>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  sheetAnimationStyle: AppMotion.sheetStyle(context),
  builder: (context) => _CacheFilterSheet(current: current),
);

class _CacheFilterSheet extends StatefulWidget {
  const _CacheFilterSheet({required this.current});

  final CacheFilter current;

  @override
  State<_CacheFilterSheet> createState() => _CacheFilterSheetState();
}

class _CacheFilterSheetState extends State<_CacheFilterSheet> {
  late Set<int>? _typeIds = widget.current.typeIds == null
      ? null
      : {...widget.current.typeIds!};
  late RangeValues _difficulty = RangeValues(
    widget.current.minDifficulty,
    widget.current.maxDifficulty,
  );
  late RangeValues _terrain = RangeValues(
    widget.current.minTerrain,
    widget.current.maxTerrain,
  );
  late Set<CacheStatus> _statuses = {...widget.current.statuses};
  late CacheFoundFilter _found = widget.current.found;
  late CachePremiumFilter _premium = widget.current.premium;

  void _clear() {
    const defaults = CacheFilter();
    setState(() {
      _typeIds = null;
      _difficulty = const RangeValues(1, 5);
      _terrain = const RangeValues(1, 5);
      _statuses = {...defaults.statuses};
      _found = defaults.found;
      _premium = defaults.premium;
    });
  }

  CacheFilter _draft() => CacheFilter(
    typeIds: _typeIds == null ? null : {..._typeIds!},
    minDifficulty: _difficulty.start,
    maxDifficulty: _difficulty.end,
    minTerrain: _terrain.start,
    maxTerrain: _terrain.end,
    statuses: {..._statuses},
    found: _found,
    premium: _premium,
  );

  Future<void> _openTypeDialog() async {
    final allIds = Cache.types.keys.toSet();
    final selected = _typeIds == null ? {...allIds} : {..._typeIds!};
    final tileHeight = 48 * MediaQuery.textScalerOf(context).scale(1);
    final result = await showDialog<Set<int>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => CompactDialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 24,
            vertical: 24,
          ),
          horizontalPadding: 16,
          maxWidth: 420,
          title: const Text('Cache Type'),
          content: SizedBox(
            width: double.maxFinite,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.65,
              ),
              child: GridView.builder(
                key: const ValueKey('filter-type-grid'),
                shrinkWrap: true,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisExtent: tileHeight,
                  mainAxisSpacing: 4,
                  crossAxisSpacing: 6,
                ),
                itemCount: Cache.types.length,
                itemBuilder: (context, index) {
                  final entry = Cache.types.entries.elementAt(index);
                  final id = entry.key;
                  final style = pinStyleFor(id);
                  return _TypeTile(
                    key: ValueKey('filter-type-$id'),
                    name: entry.value.name,
                    style: style,
                    selected: selected.contains(id),
                    onTap: () {
                      setDialogState(() {
                        if (!selected.remove(id)) selected.add(id);
                      });
                    },
                  );
                },
              ),
            ),
          ),
          actionsAlignment: MainAxisAlignment.spaceBetween,
          actions: [
            _dialogAction(
              'filter-select-all-types',
              'Select all',
              () => setDialogState(() => selected.addAll(allIds)),
            ),
            _dialogAction(
              'filter-deselect-all-types',
              'Deselect all',
              () => setDialogState(selected.clear),
            ),
            _dialogAction(
              'filter-type-done',
              'Done',
              () => Navigator.of(dialogContext).pop(selected),
            ),
          ],
        ),
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      _typeIds = result.length == allIds.length ? null : result;
    });
  }

  Widget _dialogAction(String key, String label, VoidCallback onPressed) =>
      TextButton(key: ValueKey(key), onPressed: onPressed, child: Text(label));

  String get _typeSummary {
    final selected = _typeIds;
    if (selected == null) return 'All types';
    if (selected.isEmpty) return 'None';
    return '${selected.length} selected';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.9,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Filter', style: theme.textTheme.titleLarge),
                    const SizedBox(height: 8),
                    ListTile(
                      key: const ValueKey('filter-cache-type'),
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Cache Type'),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_typeSummary),
                          const Icon(Icons.chevron_right),
                        ],
                      ),
                      onTap: _openTypeDialog,
                    ),
                    const Divider(height: 1),
                    _RangeRow(
                      label: 'Difficulty',
                      rangeKey: 'filter-difficulty-range',
                      value: _difficulty,
                      onChanged: (value) => setState(() => _difficulty = value),
                    ),
                    _RangeRow(
                      label: 'Terrain',
                      rangeKey: 'filter-terrain-range',
                      value: _terrain,
                      onChanged: (value) => setState(() => _terrain = value),
                    ),
                    const SizedBox(height: 8),
                    Text('Status', style: theme.textTheme.labelLarge),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        _statusChip(
                          key: 'filter-status-active',
                          label: 'Active',
                          status: CacheStatus.active,
                        ),
                        _statusChip(
                          key: 'filter-status-disabled',
                          label: 'Disabled',
                          status: CacheStatus.disabled,
                        ),
                        _statusChip(
                          key: 'filter-status-archived',
                          label: 'Archived',
                          status: CacheStatus.archived,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text('Found', style: theme.textTheme.labelLarge),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        _choiceChip(
                          'filter-found-all',
                          'All',
                          _found,
                          CacheFoundFilter.all,
                          (value) => _found = value,
                        ),
                        _choiceChip(
                          'filter-found-yes',
                          'Yes',
                          _found,
                          CacheFoundFilter.yes,
                          (value) => _found = value,
                        ),
                        _choiceChip(
                          'filter-found-no',
                          'No',
                          _found,
                          CacheFoundFilter.no,
                          (value) => _found = value,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text('Premium', style: theme.textTheme.labelLarge),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        _choiceChip(
                          'filter-premium-all',
                          'All',
                          _premium,
                          CachePremiumFilter.all,
                          (value) => _premium = value,
                        ),
                        _choiceChip(
                          'filter-premium-yes',
                          'Yes',
                          _premium,
                          CachePremiumFilter.premiumOnly,
                          (value) => _premium = value,
                        ),
                        _choiceChip(
                          'filter-premium-no',
                          'No',
                          _premium,
                          CachePremiumFilter.notPremiumOnly,
                          (value) => _premium = value,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      key: const ValueKey('filter-clear'),
                      onPressed: _clear,
                      child: const Text('Clear'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      key: const ValueKey('filter-apply'),
                      onPressed: () => Navigator.of(context).pop(_draft()),
                      child: const Text('Apply'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _statusChip({
    required String key,
    required String label,
    required CacheStatus status,
  }) => FilterChip(
    key: ValueKey(key),
    label: Text(label),
    selected: _statuses.contains(status),
    onSelected: (selected) {
      setState(() {
        if (selected) {
          _statuses.add(status);
        } else {
          _statuses.remove(status);
        }
      });
    },
  );

  Widget _choiceChip<T>(
    String key,
    String label,
    T current,
    T value,
    ValueChanged<T> onChanged,
  ) => ChoiceChip(
    key: ValueKey(key),
    label: Text(label),
    selected: current == value,
    onSelected: (_) => setState(() => onChanged(value)),
  );
}

class _RangeRow extends StatelessWidget {
  const _RangeRow({
    required this.label,
    required this.rangeKey,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final String rangeKey;
  final RangeValues value;
  final ValueChanged<RangeValues> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    String text(double rating) => rating.toStringAsFixed(1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(child: Text(label, style: theme.textTheme.labelLarge)),
            Text('${text(value.start)} - ${text(value.end)}'),
          ],
        ),
        RangeSlider(
          key: ValueKey(rangeKey),
          values: value,
          min: 1,
          max: 5,
          divisions: 8,
          labels: RangeLabels(text(value.start), text(value.end)),
          onChanged: onChanged,
        ),
      ],
    );
  }
}

class _TypeTile extends StatelessWidget {
  const _TypeTile({
    super.key,
    required this.name,
    required this.style,
    required this.selected,
    required this.onTap,
  });

  final String name;
  final CachePinStyle style;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: name,
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: selected
            ? scheme.secondaryContainer
            : scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            child: Row(
              children: [
                CacheGlyph(style: style, size: 18, color: style.color),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                const SizedBox(width: 4),
                SizedBox(
                  width: 14,
                  child: selected
                      ? Icon(
                          Icons.check,
                          size: 14,
                          color: scheme.onSecondaryContainer,
                        )
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
