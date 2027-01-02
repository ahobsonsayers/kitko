import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:kitko/api/cache.dart';
import 'package:kitko/api/cache_details.dart';
import 'package:kitko/api/cache_details_loader.dart';
import 'package:kitko/api/cache_logger.dart';
import 'package:kitko/api/cache_page_parser.dart';
import 'package:kitko/log/log_cache_screen.dart';
import 'package:kitko/log/my_logs_screen.dart';
import 'package:kitko/format/coordinates.dart';
import 'package:kitko/format/date.dart';
import 'package:kitko/widgets/error_retry_row.dart';
import 'package:kitko/widgets/external_link.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:phosphor_glyphs/phosphor_glyphs.dart';

import 'cache_help.dart';
import 'cache_card_controller.dart';
import 'html_colors.dart';
import 'log_faces.dart';
import 'cache_image_viewer.dart';
import 'cache_pin.dart';

Color? _darkSurfaceOf(BuildContext context) {
  final theme = Theme.of(context);
  return theme.brightness == Brightness.dark ? theme.colorScheme.surface : null;
}

double? _minTextSize(BuildContext context, TextStyle? style) {
  final size = style?.fontSize;
  return size == null ? null : MediaQuery.textScalerOf(context).scale(size);
}

/// The expanded body of the cache card: the facts, the page's own content and
/// the sections built from it.
///
/// Uses the popup's controller when given, otherwise creates and starts one so
/// the card can also be used on its own.
class CacheDetailsView extends StatefulWidget {
  const CacheDetailsView({
    super.key,
    required this.cache,
    required this.loader,
    this.controller,
    required this.onSessionExpired,
    required this.openUrl,
    this.onLogged,
    this.onLogState,
  });

  final Cache cache;
  final CacheDetailsLoader? loader;
  final CacheCardController? controller;
  final VoidCallback onSessionExpired;
  final Future<bool> Function(Uri url) openUrl;

  /// Called with the type id after the form posts a log.
  final ValueChanged<int>? onLogged;

  /// Called with my remaining found and DNF state after an edit or a delete.
  final void Function(bool found, bool dnf)? onLogState;

  @override
  State<CacheDetailsView> createState() => _CacheDetailsViewState();
}

class _CacheDetailsViewState extends State<CacheDetailsView>
    with AutomaticKeepAliveClientMixin {
  CacheCardController? _card;
  bool _ownsCard = false;
  bool _hintShown = false;

  CacheDetails? get _page => _card?.page;
  List<CacheLog>? get _logs => _card?.logs;
  List<CacheImage>? get _gallery => _card?.gallery;
  List<CacheLog> get _ownLogs => _card?.ownLogs ?? const [];
  String? get _dateFormat => _card?.dateFormat;
  bool get _loadingPage => _card?.loadingPage ?? false;
  bool get _loadingLogs => _card?.loadingLogs ?? false;
  bool get _loadingMore => _card?.loadingMore ?? false;
  bool get _loadingGallery => _card?.loadingGallery ?? false;
  bool get _logsExhausted => _card?.logsExhausted ?? false;
  bool get _locked => _card?.locked ?? false;
  String? get _pageError => _card?.pageError;
  String? get _logsError => _card?.logsError;
  String? get _moreError => _card?.moreError;
  String? get _galleryError => _card?.galleryError;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    final loader = widget.loader;
    if (loader == null) return;
    final provided = widget.controller;
    if (provided != null) {
      _card = provided;
    } else {
      _ownsCard = true;
      _card = CacheCardController(
        loader: loader,
        geocode: widget.cache.geocode,
        onSessionExpired: widget.onSessionExpired,
      );
      unawaited(_card!.start());
    }
    _card!.addListener(_onCardChanged);
  }

  @override
  void dispose() {
    final card = _card;
    if (card != null) {
      card.removeListener(_onCardChanged);
      if (_ownsCard) card.dispose();
    }
    super.dispose();
  }

  void _onCardChanged() {
    if (mounted) setState(() {});
  }

  Uri get _pageUrl =>
      Uri.parse('https://www.geocaching.com/geocache/${widget.cache.geocode}');

  static final Uri _membershipUrl = Uri.parse(
    'https://payments.geocaching.com/',
  );

  Future<void> _openLogForm() async {
    final loader = widget.loader;
    if (loader is! CacheLogger) return;
    final logger = loader as CacheLogger;
    final typeId = await Navigator.of(context).push<int>(
      MaterialPageRoute(
        builder: (_) => LogCacheScreen(
          cache: widget.cache,
          logger: logger,
          onSessionExpired: widget.onSessionExpired,
          openUrl: widget.openUrl,
        ),
      ),
    );
    if (!mounted || typeId == null) return;
    widget.onLogged?.call(typeId);
    await _card?.refreshPage();
  }

  Future<void> _openPage() => _openExternal(_pageUrl);

  Future<void> _openMembership() => _openExternal(_membershipUrl);

  Future<void> _openExternal(Uri url) => _openOrReport(
    context,
    url,
    widget.openUrl,
    'Could not open geocaching.com',
  );

  Future<void> _openCoordinates() => _openInMap(
    context,
    coordinatesLink(widget.cache.lat, widget.cache.lon, widget.cache.name),
    widget.openUrl,
  );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final page = _page;
    final coordinates = formatCoordinates(widget.cache.lat, widget.cache.lon);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _markers(page),
        if (widget.loader is CacheLogger) _logRow(),
        _DetailRow(
          key: const ValueKey('code-row'),
          label: 'Code',
          child: _ValueActions(
            id: 'code',
            label: widget.cache.geocode,
            openTooltip: 'Open on geocaching.com',
            onOpen: () => unawaited(_openPage()),
            copyText: widget.cache.geocode,
            copyTooltip: 'Copy code',
            copyMessage: 'Code copied',
          ),
        ),
        if (widget.cache.hasCoordinates)
          _DetailRow(
            key: const ValueKey('coordinates-row'),
            label: 'Coordinates',
            child: _ValueActions(
              id: 'coordinates',
              label: coordinates,
              openTooltip: 'Open in a map app',
              onOpen: () => unawaited(_openCoordinates()),
              copyText: coordinates,
              copyTooltip: 'Copy coordinates',
              copyMessage: 'Coordinates copied',
            ),
          ),
        if (widget.loader != null) ...[
          const Divider(height: 24),
          if (_loadingPage && page == null)
            const _DetailSkeleton(key: ValueKey('details-loading')),
          if (_pageError != null)
            ErrorRetryRow(
              key: const ValueKey('details-error'),
              message: _pageError!,
              onRetry: () => unawaited(_card!.refreshPage()),
            ),
          if (_locked)
            _LockedDetails(onGetPremium: () => unawaited(_openMembership())),
          if (page != null) ..._sections(page),
        ],
        const SizedBox(height: 24),
      ],
    );
  }

  Widget _logRow() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: FilledButton.icon(
              key: const ValueKey('log-cache'),
              onPressed: () => unawaited(_openLogForm()),
              icon: const Icon(PhosphorIconsFill.pencilSimple, size: 18),
              label: const Text('Log cache'),
            ),
          ),
          if (_ownLogs.isNotEmpty) ...[
            const SizedBox(width: 8),
            IconButton.filledTonal(
              key: const ValueKey('my-logs'),
              tooltip: 'My logs',
              onPressed: () => unawaited(_openMyLogs()),
              icon: const Icon(
                PhosphorIconsFill.clockCounterClockwise,
                size: 20,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _openMyLogs() async {
    final loader = widget.loader;
    final page = _page;
    if (loader is! CacheLogger || page == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => MyLogsScreen(
          cache: widget.cache,
          details: page,
          logger: loader as CacheLogger,
          onChanged: _onLogsChanged,
          onState: widget.onLogState,
          onSessionExpired: widget.onSessionExpired,
          openUrl: widget.openUrl,
        ),
      ),
    );
    if (!mounted) return;
    unawaited(_card!.refreshOwnLogs());
  }

  void _onLogsChanged() {
    // A delete can land after the card is gone.
    if (!mounted) return;
    unawaited(_card!.refreshPage());
  }

  /// The page's sections, each after the first opened by a hairline.
  ///
  /// Each block caches its pixels, so a slow scroll composites it instead of
  /// repainting its text on every frame.
  List<Widget> _sections(CacheDetails page) {
    final blocks = <(String, Widget)>[
      (
        'facts',
        _Facts(
          details: page,
          favoritePoints: widget.cache.favoritePoints,
          dateFormat: _dateFormat,
        ),
      ),
      (
        'description',
        _Description(details: page, pageUrl: _pageUrl, openUrl: widget.openUrl),
      ),
      if (page.hint != null) ('hint', _hint(page.hint!)),
      if (page.attributes.isNotEmpty)
        ('attributes', _Attributes(attributes: page.attributes)),
      if (page.waypoints.isNotEmpty)
        (
          'waypoints',
          _Waypoints(waypoints: page.waypoints, openUrl: widget.openUrl),
        ),
      if (page.trackables.isNotEmpty)
        (
          'trackables',
          _Trackables(trackables: page.trackables, openUrl: widget.openUrl),
        ),
      if (_hasPhotos) ('photos', _photosSection()),
    ];
    return [
      for (final (index, (id, block)) in blocks.indexed) ...[
        if (index > 0) const _SectionDivider(),
        RepaintBoundary(key: ValueKey('section-$id'), child: block),
      ],
      const _SectionDivider(),
      // The logbook caches each row instead, so its raster stays row-sized.
      _logsSection(),
    ];
  }

  bool get _hasPhotos =>
      (_gallery?.isNotEmpty ?? false) ||
      _galleryError != null ||
      _loadingGallery;

  /// The site's own total when it gives one; the loaded list otherwise.
  String? get _photoCount {
    final count = _page?.galleryCount ?? _gallery?.length;
    return count == null ? null : '$count';
  }

  Widget _photosSection() {
    final photos = _gallery;
    if ((photos == null || photos.isEmpty) &&
        _galleryError == null &&
        !_loadingGallery) {
      return const SizedBox.shrink();
    }
    return Column(
      key: const ValueKey('photos'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeader(
          icon: PhosphorIconsFill.images,
          title: 'Photos',
          count: _photoCount,
        ),
        if (_loadingGallery && photos == null)
          const _LoadingRow(
            key: ValueKey('gallery-loading'),
            label: 'Loading photos…',
          ),
        if (_galleryError != null)
          ErrorRetryRow(
            key: const ValueKey('photos-error'),
            message: _galleryError!,
            onRetry: () => unawaited(_card!.retryGallery()),
          ),
        if (photos != null && photos.isNotEmpty) _photoGrid(photos),
      ],
    );
  }

  /// The row follows the gallery: one photo spans it, two share it, more sit
  /// three a row; six at most, the last carrying the count of the rest.
  Widget _photoGrid(List<CacheImage> photos) {
    const gap = 8.0;
    final width = MediaQuery.sizeOf(context).width - 32;
    final shown = photos.take(6).toList();
    final extra = photos.length - shown.length;
    final columns = shown.length < 3 ? shown.length : 3;
    final tile = (width - gap * (columns - 1)) / columns;
    // A lone photo would be 380 dp tall as a square, so it keeps a 16:9 crop.
    final height = columns == 1 ? tile * 9 / 16 : tile;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final (index, photo) in shown.indexed)
            _photoTile(
              photos,
              photo,
              index: index,
              width: tile,
              height: height,
              extra: index == shown.length - 1 ? extra : 0,
            ),
        ],
      ),
    );
  }

  Widget _photoTile(
    List<CacheImage> photos,
    CacheImage photo, {
    required int index,
    required double width,
    required double height,
    required int extra,
  }) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final name = photo.caption ?? 'Photo ${index + 1}';
    return Semantics(
      key: ValueKey('photo-$index'),
      button: true,
      excludeSemantics: true,
      label: extra > 0 ? '$name, $extra more' : name,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => unawaited(showCacheImages(context, photos, index: index)),
        child: ClipRRect(
          borderRadius: const BorderRadius.all(Radius.circular(12)),
          child: SizedBox(
            width: width,
            height: height,
            child: Stack(
              fit: StackFit.expand,
              children: [
                CachedNetworkImage(
                  imageUrl: photo.url,
                  memCacheWidth: (width * dpr).round(),
                  fit: BoxFit.cover,
                  placeholder: (context, url) => const SizedBox.shrink(),
                  errorWidget: (context, url, error) =>
                      const Icon(Icons.broken_image_outlined),
                ),
                if (extra > 0)
                  ColoredBox(
                    color: Colors.black54,
                    child: Center(
                      child: Text(
                        '+$extra',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(color: Colors.white),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _logsSection() {
    final page = _page;
    if (page == null) return const SizedBox.shrink();
    final logs = _logs;
    final shown = logs ?? const <CacheLog>[];
    final quiet = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    final label = Theme.of(context).textTheme.labelLarge
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    return Column(
      key: const ValueKey('logs'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeader(
          icon: PhosphorIconsFill.chatsCircle,
          title: 'Logs',
          count: page.logCount == null ? null : '${page.logCount} total',
        ),
        if (logs != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: shown.isEmpty
                ? Text('No logs yet', style: quiet)
                : Row(
                    children: [
                      SizedBox(
                        width: 84,
                        child: Text('Recent logs', style: label),
                      ),
                      Expanded(
                        child: LogFaces(logs: shown, total: page.logCount),
                      ),
                    ],
                  ),
          ),
        if (_loadingLogs && logs == null)
          const _LoadingRow(
            key: ValueKey('logs-loading'),
            label: 'Loading logs…',
          ),
        if (_logsError != null)
          ErrorRetryRow(
            key: const ValueKey('logs-error'),
            message: _logsError!,
            onRetry: () => unawaited(_card!.retryLogs()),
          ),
        if (shown.isNotEmpty) ...[
          const _ListRule(key: ValueKey('logs-rule-start')),
          for (final (index, log) in shown.indexed)
            RepaintBoundary(
              key: ValueKey('log-raster-$index'),
              child: _LogTile(
                key: ValueKey('log-$index'),
                index: index,
                log: log,
                pageUrl: _pageUrl,
                openUrl: widget.openUrl,
                dateFormat: _dateFormat,
              ),
            ),
          const _ListRule(key: ValueKey('logs-rule-end')),
        ],
        // An unknown site total must not hide the rest of the logbook.
        if (logs != null &&
            !_logsExhausted &&
            (page.logCount == null || logs.length < page.logCount!))
          _LoadMore(
            key: const ValueKey('logs-more'),
            loading: _loadingMore,
            error: _moreError,
            onMore: () => unawaited(_card!.loadMoreLogs()),
          ),
      ],
    );
  }

  Widget _hint(String hint) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeader(
          icon: PhosphorIconsFill.lightbulb,
          title: 'Hint',
          trailing: _hintShown
              ? TextButton(
                  key: const ValueKey('hint-hide'),
                  onPressed: () => setState(() => _hintShown = false),
                  child: const Text('Hide'),
                )
              : TextButton(
                  key: const ValueKey('hint-show'),
                  onPressed: () => setState(() => _hintShown = true),
                  child: const Text('Show'),
                ),
        ),
        if (_hintShown)
          Padding(
            key: const ValueKey('hint-text'),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SelectableText(hint),
          ),
      ],
    );
  }

  Widget _markers(CacheDetails? page) {
    final theme = Theme.of(context);
    // One weight for every logged-state marker: a 12% tint of its own colour.
    Color tint(Color color) => Color.alphaBlend(
      color.withValues(alpha: 0.12),
      theme.colorScheme.surface,
    );
    final markers = <Widget>[
      if (widget.cache.userFound)
        _Marker(
          key: const ValueKey('found-marker'),
          icon: PhosphorIconsFill.smiley,
          label: 'You found this',
          background: tint(foundFaceColor),
          foreground: theme.brightness == Brightness.dark
              ? theme.colorScheme.primary
              : foundChipTextColor,
        ),
      if (widget.cache.userDidNotFind && !widget.cache.userFound)
        _Marker(
          key: const ValueKey('dnf-marker'),
          icon: PhosphorIconsFill.smileySad,
          label: 'You did not find this',
          background: tint(dnfFaceColor),
          foreground: theme.colorScheme.onErrorContainer,
        ),
      if (page != null && page.disabled)
        _Marker(
          key: const ValueKey('disabled-marker'),
          icon: PhosphorIconsFill.warning,
          label: 'Temporarily disabled',
          background: tint(theme.colorScheme.error),
          foreground: theme.colorScheme.onErrorContainer,
        ),
      if (page != null && page.archived)
        _Marker(
          key: const ValueKey('archived-marker'),
          icon: PhosphorIconsFill.archive,
          label: 'Archived',
          background: theme.colorScheme.surfaceContainerHighest,
          foreground: theme.colorScheme.onSurfaceVariant,
        ),
    ];
    if (markers.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Wrap(spacing: 8, runSpacing: 4, children: markers),
    );
  }
}

class _Facts extends StatelessWidget {
  const _Facts({required this.details, this.favoritePoints, this.dateFormat});

  final CacheDetails details;

  /// The search result's count, used when the page no longer carries one.
  final int? favoritePoints;
  final String? dateFormat;

  @override
  Widget build(BuildContext context) {
    Widget? fact(String key, IconData icon, String label, String? value) =>
        value == null
        ? null
        : _Fact(key: ValueKey(key), icon: icon, label: label, value: value);

    final size = fact(
      'fact-Size',
      PhosphorIconsFill.cube,
      'Size',
      details.size,
    );
    final favourites = fact(
      'fact-Favourites',
      PhosphorIconsFill.heart,
      'Favourites',
      (details.favoritePoints ?? favoritePoints)?.toString(),
    );
    final difficulty = fact(
      'fact-Difficulty',
      PhosphorIconsFill.gauge,
      'Difficulty',
      details.difficulty?.toStringAsFixed(1),
    );
    final terrain = fact(
      'fact-Terrain',
      PhosphorIconsFill.mountains,
      'Terrain',
      details.terrain?.toStringAsFixed(1),
    );
    final owner = fact(
      'fact-Owner',
      PhosphorIconsFill.user,
      'Owner',
      details.owner,
    );
    final placed = fact(
      'fact-Placed',
      PhosphorIconsFill.calendarBlank,
      'Placed',
      details.placedDate == null
          ? null
          : formatSiteDate(details.placedDate!, format: dateFormat),
    );

    // Each fact keeps its cell, so an absent one never moves its partner.
    final rows = <({String key, List<Widget?> cells})>[
      (key: 'fact-row-size', cells: [size, favourites]),
      (key: 'fact-row-difficulty', cells: [difficulty, terrain]),
      (key: 'fact-row-owner', cells: [owner, placed]),
    ];
    final shown = [
      for (final row in rows)
        if (row.cells.any((cell) => cell != null)) row,
    ];
    if (shown.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
      child: Column(
        children: [
          for (final (index, row) in shown.indexed)
            Padding(
              padding: EdgeInsets.only(
                bottom: index + 1 < shown.length ? 8 : 0,
              ),
              child: Row(
                key: ValueKey(row.key),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: row.cells[0] ?? const SizedBox.shrink()),
                  const SizedBox(width: 16),
                  Expanded(child: row.cells[1] ?? const SizedBox.shrink()),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.icon,
    required this.title,
    this.count,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final String? count;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 8, 4),
      child: Row(
        children: [
          Icon(icon, size: 18, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 6),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: title, style: theme.textTheme.titleSmall),
                  if (count != null)
                    TextSpan(
                      text: ' · $count',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 4), trailing!],
        ],
      ),
    );
  }
}

/// One hairline between sections: 8 dp above it, 16 dp below it in the header.
class _SectionDivider extends StatelessWidget {
  const _SectionDivider();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Divider(
        key: const ValueKey('section-divider'),
        height: 1,
        thickness: 1,
        color: Theme.of(context).colorScheme.outlineVariant,
      ),
    );
  }
}

class _Description extends StatefulWidget {
  const _Description({
    required this.details,
    required this.pageUrl,
    required this.openUrl,
  });

  final CacheDetails details;
  final Uri pageUrl;
  final Future<bool> Function(Uri url) openUrl;

  @override
  State<_Description> createState() => _DescriptionState();
}

class _DescriptionState extends State<_Description> {
  static const _imageIndexAttribute = 'data-kitko-image-index';

  late List<CacheImage> _images;
  late String _shortHtml;
  late String _longHtml;
  Color? _darkSurface;
  bool _prepared = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final surface = _darkSurfaceOf(context);
    if (_prepared && surface == _darkSurface) return;
    _darkSurface = surface;
    _prepareDescription();
  }

  @override
  void didUpdateWidget(_Description oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.details, oldWidget.details) ||
        widget.pageUrl != oldWidget.pageUrl) {
      _prepareDescription();
    }
  }

  void _prepareDescription() {
    _prepared = true;
    final images = <CacheImage>[];
    _shortHtml = _prepare(widget.details.shortDescriptionHtml, images);
    _longHtml = _prepare(widget.details.descriptionHtml, images);
    _images = images;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final short = widget.details.shortDescriptionHtml;
    final long = widget.details.descriptionHtml;
    return Column(
      key: const ValueKey('description'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionHeader(
          icon: PhosphorIconsFill.article,
          title: 'Description',
        ),
        if (short.isEmpty && long.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'No description on this cache.',
              style: theme.textTheme.bodyMedium,
            ),
          ),
        if (short.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: _html(context, _shortHtml, theme.textTheme.bodyMedium),
          ),
        if (long.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _html(context, _longHtml, theme.textTheme.bodyMedium),
          ),
      ],
    );
  }

  String _prepare(String html, List<CacheImage> images) {
    final fragment = html_parser.parseFragment(
      resolveHtmlLinks(html, widget.pageUrl),
    );
    final darkSurface = _darkSurface;
    if (darkSurface != null) adaptHtmlFragmentColors(fragment, darkSurface);
    for (final element in fragment.querySelectorAll('img')) {
      if (_linkOf(element) != null) continue;
      final src = element.attributes['src'];
      if (src == null || src.isEmpty) continue;
      element.attributes[_imageIndexAttribute] = '${images.length}';
      images.add(CacheImage(url: src, caption: element.attributes['alt']));
    }
    return fragment.outerHtml;
  }

  Widget _html(BuildContext context, String html, TextStyle? style) {
    return HtmlWidget(
      html,
      baseUrl: widget.pageUrl,
      renderMode: RenderMode.column,
      textStyle: style,
      factoryBuilder: () =>
          _CachedHtmlFactory(minFontSize: _minTextSize(context, style)),
      onTapUrl: (url) {
        _openWebLink(url, widget.openUrl);
        return true;
      },
      customWidgetBuilder: (element) =>
          element.localName == 'img' ? _image(context, element) : null,
    );
  }

  Widget _image(BuildContext context, dom.Element element) {
    final src = element.attributes['src'];
    if (src == null || src.isEmpty) return const SizedBox.shrink();
    final caption = element.attributes['alt'];
    final image = CachedNetworkImage(
      imageUrl: src,
      fit: BoxFit.cover,
      placeholder: (context, url) => const SizedBox(height: 80),
      errorWidget: (context, url, error) =>
          const SizedBox(height: 80, child: Icon(Icons.broken_image_outlined)),
    );
    final label = caption == null || caption.isEmpty ? 'Photo' : caption;
    final link = _linkOf(element);
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        key: ValueKey('description-image-$src'),
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (link != null) {
            _openWebLink(link, widget.openUrl);
          } else {
            final index = int.parse(element.attributes[_imageIndexAttribute]!);
            unawaited(showCacheImages(context, _images, index: index));
          }
        },
        child: image,
      ),
    );
  }

  String? _linkOf(dom.Element element) {
    for (var node = element.parent; node != null; node = node.parent) {
      if (node.localName != 'a') continue;
      final href = node.attributes['href'];
      if (href != null && href.isNotEmpty) return href;
    }
    return null;
  }
}

/// Lifts author text sizes up to a floor so small text stays readable.
class _MinFontSizeHtmlFactory extends WidgetFactory {
  _MinFontSizeHtmlFactory({this.minFontSize});

  final double? minFontSize;

  @override
  InlineSpan? buildTextSpan({
    List<InlineSpan>? children,
    GestureRecognizer? recognizer,
    TextStyle? style,
    String? text,
  }) {
    final minimum = minFontSize;
    if (minimum != null &&
        style != null &&
        style.fontSize != null &&
        style.fontSize! < minimum) {
      style = style.copyWith(fontSize: minimum);
    }
    return super.buildTextSpan(
      children: children,
      recognizer: recognizer,
      style: style,
      text: text,
    );
  }
}

/// Wraps each top-level HTML block in a RepaintBoundary so a scroll reuses
/// its pixels, while the blocks keep their own margins between them.
class _CachedHtmlFactory extends _MinFontSizeHtmlFactory {
  _CachedHtmlFactory({super.minFontSize});

  @override
  Widget buildBodyWidget(BuildContext context, Widget child) {
    final body = super.buildBodyWidget(context, child);
    if (body is! Column) return _block(0, body);

    final children = <Widget>[];
    var block = 0;
    for (final child in body.children) {
      if (child is WidgetPlaceholder) {
        children.add(child);
      } else {
        children.add(_block(block++, child));
      }
    }
    return Column(
      crossAxisAlignment: body.crossAxisAlignment,
      mainAxisSize: body.mainAxisSize,
      textDirection: body.textDirection,
      verticalDirection: body.verticalDirection,
      textBaseline: body.textBaseline,
      children: children,
    );
  }

  Widget _block(int index, Widget child) =>
      RepaintBoundary(key: ValueKey('description-block-$index'), child: child);
}

class _Attributes extends StatefulWidget {
  const _Attributes({required this.attributes});

  final List<CacheAttribute> attributes;

  @override
  State<_Attributes> createState() => _AttributesState();
}

class _AttributesState extends State<_Attributes> {
  // A cache can carry twenty attributes, which buries the logs. The site's
  // order is arbitrary, so a cut here hides nothing the order promised.
  static const _limit = 8;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final attributes = widget.attributes;
    final shown = _all ? attributes : attributes.take(_limit);
    // A 12% wash of the attribute's own side, over the card surface.
    Color shade(CacheAttribute attribute) => Color.alphaBlend(
      (attribute.negative ? theme.colorScheme.error : theme.colorScheme.primary)
          .withValues(alpha: 0.12),
      theme.colorScheme.surface,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeader(
          icon: PhosphorIconsFill.listChecks,
          title: 'Attributes',
          trailing: CacheHelpButton(
            key: const ValueKey('help-attributes'),
            title: 'Attributes',
            body:
                "Attributes are the site's facts about the cache: whether "
                'dogs are allowed, if it is open at night, how long the walk '
                'is. The owner sets them.',
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final attribute in shown)
                Container(
                  key: ValueKey('attribute-${attribute.label}'),
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width - 64,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: shade(attribute),
                    borderRadius: const BorderRadius.all(Radius.circular(12)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (attribute.iconUrl != null) ...[
                        SizedBox(
                          width: 16,
                          height: 16,
                          child: CachedNetworkImage(
                            imageUrl: attribute.iconUrl!,
                            placeholder: (context, url) =>
                                const SizedBox.shrink(),
                            errorWidget: (context, url, error) =>
                                const SizedBox.shrink(),
                          ),
                        ),
                        const SizedBox(width: 4),
                      ],
                      Flexible(
                        child: Text(
                          attribute.label,
                          style: theme.textTheme.labelMedium,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (!_all && attributes.length > _limit)
          // TextButton pads its label to 12 dp. Chips start at 16.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: TextButton(
              key: const ValueKey('attributes-all'),
              onPressed: () => setState(() => _all = true),
              child: Text('Show all ${attributes.length}'),
            ),
          ),
      ],
    );
  }
}

class _Waypoints extends StatelessWidget {
  const _Waypoints({required this.waypoints, required this.openUrl});

  final List<CacheWaypoint> waypoints;
  final Future<bool> Function(Uri url) openUrl;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      key: const ValueKey('waypoints'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeader(
          icon: PhosphorIconsFill.signpost,
          title: 'Waypoints',
          trailing: CacheHelpButton(
            key: const ValueKey('help-waypoints'),
            title: 'Waypoints',
            body:
                'A waypoint is an extra place the owner points you to: '
                'parking, a trailhead, or one stage of a multi-cache. It is '
                "not the cache's own pin. For a mystery, the final is often "
                'one of these.',
          ),
        ),
        for (final (index, waypoint) in waypoints.indexed)
          ListTile(
            key: ValueKey('waypoint-$index-${waypoint.name}'),
            dense: true,
            leading: Icon(
              PhosphorIconsFill.mapPin,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            title: Text(waypoint.name),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (waypoint.type != null) Text(waypoint.type!),
                _ValueActions(
                  id: 'waypoint-$index',
                  label: formatCoordinates(waypoint.lat, waypoint.lon),
                  openTooltip: 'Open in a map app',
                  onOpen: () => unawaited(
                    _openInMap(
                      context,
                      coordinatesLink(
                        waypoint.lat,
                        waypoint.lon,
                        waypoint.name,
                        decimals: 6,
                      ),
                      openUrl,
                    ),
                  ),
                  copyText: formatCoordinates(waypoint.lat, waypoint.lon),
                  copyTooltip: 'Copy waypoint coordinates',
                  copyMessage: 'Coordinates copied',
                ),
                if (waypoint.note != null) Text(waypoint.note!),
              ],
            ),
          ),
      ],
    );
  }
}

class _Trackables extends StatelessWidget {
  const _Trackables({required this.trackables, required this.openUrl});

  final List<CacheTrackable> trackables;
  final Future<bool> Function(Uri url) openUrl;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      key: const ValueKey('trackables'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeader(
          icon: PhosphorIconsFill.tag,
          title: 'Trackables',
          trailing: CacheHelpButton(
            key: const ValueKey('help-trackables'),
            title: 'Trackables',
            body:
                'A trackable is a tag with its own code that travels from '
                'cache to cache. Finders move it and log where it went. These '
                'are the ones currently in this cache.',
          ),
        ),
        for (final (index, trackable) in trackables.indexed)
          ListTile(
            key: ValueKey('trackable-$index-${trackable.name}'),
            dense: true,
            leading: Icon(
              PhosphorIconsFill.tag,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            title: Text(trackable.name),
            subtitle: trackable.code == null ? null : Text(trackable.code!),
            trailing: const Icon(Icons.open_in_new, size: 18),
            onTap: () => _open(context, trackable),
          ),
      ],
    );
  }

  Future<void> _open(BuildContext context, CacheTrackable trackable) =>
      _openOrReport(
        context,
        Uri.parse(trackable.url),
        openUrl,
        'Could not open geocaching.com',
      );
}

class _Fact extends StatelessWidget {
  const _Fact({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(width: 4),
            Flexible(child: Text(label, style: theme.textTheme.labelMedium)),
          ],
        ),
        Text(value, style: theme.textTheme.bodyLarge),
      ],
    );
  }
}

class _Marker extends StatelessWidget {
  const _Marker({
    super.key,
    required this.icon,
    required this.label,
    this.background,
    this.foreground,
  });

  final IconData icon;
  final String label;
  final Color? background;
  final Color? foreground;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bg = background ?? theme.colorScheme.primaryContainer;
    final fg = foreground ?? theme.colorScheme.onPrimaryContainer;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: const BorderRadius.all(Radius.circular(12)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: fg),
          const SizedBox(width: 4),
          Text(label, style: theme.textTheme.labelMedium?.copyWith(color: fg)),
        ],
      ),
    );
  }
}

/// The card's details when the site refuses them: a skeleton above and below
/// the lock notice, with the reason and a link to buy membership.
class _LockedDetails extends StatelessWidget {
  const _LockedDetails({required this.onGetPremium});

  final VoidCallback onGetPremium;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      key: const ValueKey('premium-notice'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 12),
          child: _LockedSkeleton(
            key: const ValueKey('locked-skeleton-top'),
            widths: const [0.42, 0.86, 0.66],
            firstHeight: 9,
            barHeight: 11,
            gap: 8,
            fadeTop: false,
          ),
        ),
        Padding(
          key: const ValueKey('locked-notice'),
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  PhosphorIconsFill.lock,
                  size: 24,
                  color: theme.colorScheme.onPrimaryContainer,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Geocaching Premium\nMembers Only',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              _LinkChip(
                key: const ValueKey('get-premium'),
                label: 'Get Premium on geocaching.com',
                tooltip: 'Open geocaching.com membership',
                onPressed: onGetPremium,
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _LockedSkeleton(
            key: const ValueKey('locked-skeleton-bottom'),
            widths: const [1, 0.78, 0.55],
            firstHeight: 11,
            barHeight: 11,
            gap: 7,
            fadeTop: true,
          ),
        ),
      ],
    );
  }
}

class _LockedSkeleton extends StatelessWidget {
  const _LockedSkeleton({
    super.key,
    required this.widths,
    required this.firstHeight,
    required this.barHeight,
    required this.gap,
    required this.fadeTop,
  });

  final List<double> widths;
  final double firstHeight;
  final double barHeight;
  final double gap;
  final bool fadeTop;

  @override
  Widget build(BuildContext context) {
    final fill = Theme.of(context).colorScheme.surfaceContainerHighest;
    return ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Opacity(
          opacity: 0.62,
          child: ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (bounds) => LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                fadeTop ? Colors.transparent : Colors.white,
                Colors.white,
                fadeTop ? Colors.white : Colors.transparent,
              ],
              stops: const [0, 0.45, 1],
            ).createShader(bounds),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (i, width) in widths.indexed)
                  Padding(
                    padding: EdgeInsets.only(
                      bottom: i == widths.length - 1 ? 0 : gap,
                    ),
                    child: FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: width,
                      child: Container(
                        height: i == 0 ? firstHeight : barHeight,
                        decoration: BoxDecoration(
                          color: fill,
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The card's shape while the page is on its way: fact cells and a description
/// where the loaded content lands, so nothing jumps when it arrives.
class _DetailSkeleton extends StatelessWidget {
  const _DetailSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final fill = Theme.of(context).colorScheme.surfaceContainerHighest;

    Widget bar({double widthFactor = 1, double height = 12}) =>
        FractionallySizedBox(
          alignment: Alignment.centerLeft,
          widthFactor: widthFactor,
          child: Container(
            height: height,
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(6),
            ),
          ),
        );

    Widget fact() => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        bar(widthFactor: 0.4, height: 10),
        const SizedBox(height: 8),
        bar(widthFactor: 0.75),
      ],
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var row = 0; row < 3; row++)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Row(
                children: [
                  Expanded(child: fact()),
                  const SizedBox(width: 16),
                  Expanded(child: fact()),
                ],
              ),
            ),
          const SizedBox(height: 8),
          bar(widthFactor: 0.3, height: 14),
          const SizedBox(height: 12),
          bar(),
          const SizedBox(height: 8),
          bar(widthFactor: 0.92),
          const SizedBox(height: 8),
          bar(widthFactor: 0.6),
        ],
      ),
    );
  }
}

class _LoadingRow extends StatelessWidget {
  const _LoadingRow({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(label)),
        ],
      ),
    );
  }
}

/// A rule inside the card, inset like a list, so it never reads as the
/// full-bleed rule that opens a section.
class _ListRule extends StatelessWidget {
  const _ListRule({super.key});

  @override
  Widget build(BuildContext context) {
    return Divider(
      height: 1,
      thickness: 1,
      indent: 16,
      endIndent: 16,
      color: Theme.of(context).colorScheme.outlineVariant,
    );
  }
}

class _LoadMore extends StatelessWidget {
  const _LoadMore({
    super.key,
    required this.loading,
    required this.error,
    required this.onMore,
  });

  final bool loading;
  final String? error;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (error != null)
            Text(
              error!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          TextButton(
            onPressed: loading ? null : onMore,
            style: TextButton.styleFrom(
              minimumSize: const Size(0, 44),
              padding: const EdgeInsets.only(right: 12),
              alignment: Alignment.centerLeft,
            ),
            child: Text(loading ? 'Loading…' : 'Show 25 more'),
          ),
        ],
      ),
    );
  }
}

class _LogTile extends StatefulWidget {
  const _LogTile({
    super.key,
    required this.index,
    required this.log,
    required this.pageUrl,
    required this.openUrl,
    this.dateFormat,
  });

  final int index;
  final CacheLog log;
  final Uri pageUrl;
  final Future<bool> Function(Uri url) openUrl;
  final String? dateFormat;

  @override
  State<_LogTile> createState() => _LogTileState();
}

class _LogTileState extends State<_LogTile> {
  late String _resolvedText;
  Color? _darkSurface;
  bool _prepared = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final surface = _darkSurfaceOf(context);
    if (_prepared && surface == _darkSurface) return;
    _darkSurface = surface;
    _resolveText();
  }

  @override
  void didUpdateWidget(_LogTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.log, oldWidget.log) ||
        widget.pageUrl != oldWidget.pageUrl) {
      _resolveText();
    }
  }

  void _resolveText() {
    _prepared = true;
    var text = resolveHtmlLinks(widget.log.text, widget.pageUrl);
    final darkSurface = _darkSurface;
    if (darkSurface != null) text = adaptHtmlColorsForDark(text, darkSurface);
    _resolvedText = text;
  }

  @override
  Widget build(BuildContext context) {
    final log = widget.log;
    final theme = Theme.of(context);
    final bodyStyle = theme.textTheme.bodyMedium;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: LogFace(
              key: ValueKey('log-face-${widget.index}'),
              kind: logKindOf(log.type),
              size: 16,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  log.type,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (log.text.isNotEmpty)
                  HtmlWidget(
                    _resolvedText,
                    baseUrl: widget.pageUrl,
                    renderMode: RenderMode.column,
                    textStyle: bodyStyle,
                    factoryBuilder: () => _MinFontSizeHtmlFactory(
                      minFontSize: _minTextSize(context, bodyStyle),
                    ),
                    onTapUrl: (url) {
                      _openWebLink(url, widget.openUrl);
                      return true;
                    },
                  ),
                if (log.images.isNotEmpty)
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (
                        var imageIndex = 0;
                        imageIndex < log.images.length;
                        imageIndex++
                      )
                        Semantics(
                          button: true,
                          label:
                              log.images[imageIndex].caption ??
                              'Photo ${imageIndex + 1}',
                          child: GestureDetector(
                            key: ValueKey(
                              'log-image-${widget.index}-$imageIndex',
                            ),
                            behavior: HitTestBehavior.opaque,
                            onTap: () => unawaited(
                              showCacheImages(
                                context,
                                log.images,
                                index: imageIndex,
                              ),
                            ),
                            child: ClipRRect(
                              borderRadius: const BorderRadius.all(
                                Radius.circular(8),
                              ),
                              child: SizedBox(
                                width: 64,
                                height: 64,
                                child: CachedNetworkImage(
                                  imageUrl: log.images[imageIndex].url,
                                  memCacheWidth: (64 * dpr).round(),
                                  fit: BoxFit.cover,
                                  placeholder: (context, url) =>
                                      const SizedBox.shrink(),
                                  errorWidget: (context, url, error) =>
                                      const Icon(Icons.broken_image_outlined),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                Text(
                  '${log.author} · ${formatSiteDate(log.date, format: widget.dateFormat)}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> _copy(BuildContext context, String text, String message) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

/// Opens only web links from user-generated HTML.
void _openWebLink(String text, Future<bool> Function(Uri) openUrl) {
  final uri = Uri.tryParse(text);
  if (uri == null) return;
  final scheme = uri.scheme.toLowerCase();
  if (scheme == 'http' || scheme == 'https') unawaited(openUrl(uri));
}

Future<void> _openInMap(
  BuildContext context,
  Uri link,
  Future<bool> Function(Uri) openUrl,
) => openExternalUrl(context, link, open: openUrl, failure: 'No map app found');

Future<void> _openOrReport(
  BuildContext context,
  Uri url,
  Future<bool> Function(Uri) openUrl,
  String failure,
) => openExternalUrl(context, url, open: openUrl, failure: failure);

class _DetailRow extends StatelessWidget {
  const _DetailRow({super.key, required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.labelMedium),
          child,
        ],
      ),
    );
  }
}

/// A value that leaves the app: the value as a tonal pill, a plain copy button
/// beside it.
class _ValueActions extends StatelessWidget {
  const _ValueActions({
    required this.id,
    required this.label,
    required this.openTooltip,
    required this.onOpen,
    required this.copyText,
    required this.copyTooltip,
    required this.copyMessage,
  });

  final String id;
  final String label;
  final String openTooltip;
  final VoidCallback onOpen;
  final String copyText;
  final String copyTooltip;
  final String copyMessage;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: _LinkChip(
            key: ValueKey('open-$id'),
            label: label,
            tooltip: openTooltip,
            onPressed: onOpen,
          ),
        ),
        const SizedBox(width: 4),
        _CopyButton(
          key: ValueKey('copy-$id'),
          text: copyText,
          tooltip: copyTooltip,
          message: copyMessage,
        ),
      ],
    );
  }
}

/// The value itself is the tap target, and the trailing icon says where it goes.
class _LinkChip extends StatelessWidget {
  const _LinkChip({
    super.key,
    required this.label,
    required this.tooltip,
    required this.onPressed,
  });

  final String label;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: FilledButton.tonalIcon(
        iconAlignment: IconAlignment.end,
        icon: const Icon(Icons.open_in_new),
        label: Text(label),
        style: FilledButton.styleFrom(
          textStyle: Theme.of(context).textTheme.bodyLarge,
        ),
        onPressed: onPressed,
      ),
    );
  }
}

/// Copies its value, then shows a check in place for a moment.
class _CopyButton extends StatefulWidget {
  const _CopyButton({
    super.key,
    required this.text,
    required this.tooltip,
    required this.message,
  });

  final String text;
  final String tooltip;
  final String message;

  @override
  State<_CopyButton> createState() => _CopyButtonState();
}

class _CopyButtonState extends State<_CopyButton> {
  static const _tick = Duration(milliseconds: 1200);

  bool _copied = false;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _press() async {
    await _copy(context, widget.text, widget.message);
    if (!mounted) return;
    setState(() => _copied = true);
    _timer?.cancel();
    _timer = Timer(_tick, () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: Icon(_copied ? Icons.check : Icons.copy, size: 20),
      tooltip: widget.tooltip,
      onPressed: () => unawaited(_press()),
    );
  }
}
