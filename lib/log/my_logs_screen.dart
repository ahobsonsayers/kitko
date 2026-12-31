import 'dart:async';

import 'package:flutter/material.dart';
import 'package:kitko/api/cache.dart';
import 'package:kitko/api/cache_details.dart';
import 'package:kitko/api/cache_logger.dart';
import 'package:kitko/api/error_message.dart';
import 'package:kitko/api/geocaching_client.dart';
import 'package:kitko/api/log_models.dart';
import 'package:kitko/format/date.dart';
import 'package:kitko/format/log_date.dart';
import 'package:kitko/log/log_cache_screen.dart';
import 'package:kitko/log/log_edit_target.dart';
import 'package:kitko/log/log_editor.dart';
import 'package:kitko/log/my_logs_fetch.dart';
import 'package:kitko/log/log_type.dart';

/// My own logs on one cache: see them, edit one, or delete one.
class MyLogsScreen extends StatefulWidget {
  const MyLogsScreen({
    super.key,
    required this.cache,
    required this.details,
    required this.logger,
    this.onChanged,
    this.onState,
    this.onSessionExpired,
    this.openUrl,
  });

  final Cache cache;
  final CacheDetails details;
  final CacheLogger logger;

  /// Called after a delete or an edit landed, so the card can reload.
  final VoidCallback? onChanged;

  /// Called with my remaining found and DNF state after a change.
  final void Function(bool found, bool dnf)? onState;
  final VoidCallback? onSessionExpired;
  final Future<bool> Function(Uri url)? openUrl;

  @override
  State<MyLogsScreen> createState() => _MyLogsScreenState();
}

class _MyLogsScreenState extends State<MyLogsScreen> {
  final _logs = <CacheLog>[];
  final _deleting = <String>{};
  bool _loading = true;
  String? _error;
  String? _dateFormat;

  /// A change landed whose state could not be reported yet, because the read
  /// that followed it failed. The next good read reports it.
  bool _reportPending = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<bool> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final dateFormatFuture = siteDateFormatOf(widget.logger);
      final logs = await allMyLogs(widget.logger, widget.details);
      final dateFormat = await dateFormatFuture;
      if (!mounted) return false;
      setState(() {
        _logs
          ..clear()
          ..addAll(logs);
        _dateFormat = dateFormat ?? _dateFormat;
        _loading = false;
      });
      if (_reportPending) {
        _reportPending = false;
        _reportState(widget.onState);
      }
      return true;
    } on SessionExpiredException {
      if (!mounted) return false;
      setState(() => _loading = false);
      _expireSession();
      return false;
    } on Object catch (error) {
      if (!mounted) return false;
      setState(() {
        _loading = false;
        _error = requestErrorMessage(error);
      });
      return false;
    }
  }

  void _expireSession() {
    final expired = widget.onSessionExpired;
    if (expired == null) {
      _show('Your session has expired. Sign in again.');
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop();
    expired();
  }

  Future<void> _edit(CacheLog log) async {
    final date = _dateOf(log);
    final type = LogType.fromName(log.type);
    if (date == null || type == null || !_editableType(type)) return;
    final result = await Navigator.of(context).push<int>(
      MaterialPageRoute(
        builder: (_) => LogCacheScreen(
          cache: widget.cache,
          logger: widget.logger,
          onSessionExpired: widget.onSessionExpired,
          openUrl: widget.openUrl,
          details: widget.details,
          siteDateFormat: _dateFormat,
          editing: LogEditTarget(
            code: log.code,
            typeId: type.id,
            date: logDateFor(date, DateTime.now()),
            html: log.text,
            favorite: log.favorite,
            photos: _photosOf(log),
          ),
        ),
      ),
    );
    if (result == null || !mounted) return;
    widget.onChanged?.call();
    _reportPending = true;
    await _load();
  }

  List<LogEditPhoto> _photosOf(CacheLog log) {
    final photos = <LogEditPhoto>[];
    final seen = <String>{};
    for (final image in log.images) {
      final guid = image.guid;
      if (guid == null || !seen.add(guid)) continue;
      photos.add(
        LogEditPhoto(
          guid: guid,
          url: image.url,
          name: image.caption ?? '',
          description: image.description ?? '',
        ),
      );
    }
    for (final guid in log.imageGuids) {
      if (seen.add(guid)) photos.add(LogEditPhoto(guid: guid, url: ''));
    }
    return photos;
  }

  Future<void> _delete(CacheLog log) async {
    if (!_deleting.add(log.code)) return;
    setState(() {});
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Delete this log?'),
          content: Text(
            '${log.type} on ${formatSiteDate(log.date, format: _dateFormat)}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Delete'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      final onChanged = widget.onChanged;
      final onState = widget.onState;
      try {
        await widget.logger.deleteLog(log.code);
        _landed(log.code, onChanged, onState);
      } on LogPostException catch (error) {
        if (error.statusCode >= 500) {
          await _resolveDelete(log.code, onChanged, onState);
        } else {
          _show(error.message);
        }
      } on SessionExpiredException {
        _expireSession();
      } on Object {
        await _resolveDelete(log.code, onChanged, onState);
      }
    } finally {
      _deleting.remove(log.code);
      if (mounted) setState(() {});
    }
  }

  /// The site did not say what happened: my logs decide.
  Future<void> _resolveDelete(
    String code,
    VoidCallback? onChanged,
    void Function(bool found, bool dnf)? onState,
  ) async {
    final gone = await _refetch(code);
    if (gone) {
      _landed(code, onChanged, onState);
    } else {
      _show(
        'The site did not say whether that worked. Check the cache before trying again.',
      );
    }
  }

  Future<bool> _refetch(String code) async {
    try {
      final logs = await allMyLogs(widget.logger, widget.details);
      if (mounted) {
        setState(() {
          _logs
            ..clear()
            ..addAll(logs);
        });
      }
      return !logs.any((log) => log.code == code);
    } on Object {
      return false;
    }
  }

  /// The row is gone on the site. The card still hears about it when this
  /// screen is already closed, which is why the callbacks were captured.
  void _landed(
    String code,
    VoidCallback? onChanged,
    void Function(bool found, bool dnf)? onState,
  ) {
    _logs.removeWhere((log) => log.code == code);
    if (mounted) setState(() {});
    onChanged?.call();
    // The list is known stale when an error is up. Claim nothing from it.
    if (_error == null) _reportState(onState);
  }

  /// Found wins over a DNF, as the site's own marker does.
  void _reportState(void Function(bool found, bool dnf)? onState) {
    final types = [
      for (final log in _logs) LogType.fromName(log.type)?.id ?? 0,
    ];
    final found = types.any((id) => LogType.of(id)?.isFind ?? false);
    onState?.call(found, !found && types.contains(3));
  }

  void _show(String message) {
    if (!mounted) return;
    setState(() => _error = message);
  }

  /// The form's grid leaves Update coordinates out: the write has no field
  /// for its coordinates, so editing one here would drop them.
  static bool _editableType(LogType? type) => type != null && type.id != 47;

  DateTime? _dateOf(CacheLog log) =>
      parseLogVisited(log.date, dayFirst: deviceDayFirst, format: _dateFormat);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('My logs')),
      body: _body(theme),
    );
  }

  Widget _body(ThemeData theme) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Row(
          children: [
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            SizedBox(width: 12),
            Text('Loading your logs…'),
          ],
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        if (_error != null) ...[
          Text(
            _error!,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
          TextButton(
            onPressed: () => unawaited(_load()),
            child: const Text('Retry'),
          ),
          const SizedBox(height: 12),
        ],
        if (_logs.isEmpty && _error == null)
          const Text('You have not logged this cache.'),
        for (final log in _logs) _row(theme, log),
      ],
    );
  }

  Widget _row(ThemeData theme, CacheLog log) {
    final type = LogType.fromName(log.type);
    final date = _dateOf(log);
    final deleting = _deleting.contains(log.code);
    return Padding(
      key: ValueKey('my-log-${log.code}'),
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            type?.icon ?? Icons.chat_bubble_outline,
            size: 20,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(log.type, style: theme.textTheme.titleSmall),
                Text(
                  formatSiteDate(log.date, format: _dateFormat),
                  style: theme.textTheme.bodySmall,
                ),
                if (date == null)
                  Text(
                    "This log's date cannot be read, edit it on the site",
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                if (type == null)
                  Text(
                    "This log's type cannot be read, edit it on the site",
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                if (type != null && !_editableType(type))
                  Text(
                    'This kind of log can be edited on the site only',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                Text(
                  plainLogText(log.text),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium,
                ),
              ],
            ),
          ),
          if (date != null && _editableType(type))
            TextButton(
              key: ValueKey('edit-${log.code}'),
              onPressed: deleting ? null : () => unawaited(_edit(log)),
              child: const Text('Edit'),
            ),
          TextButton(
            key: ValueKey('delete-${log.code}'),
            onPressed: deleting ? null : () => unawaited(_delete(log)),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }
}
