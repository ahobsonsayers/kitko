import 'package:flutter/material.dart';
import 'package:kitko/api/cache_details.dart';
import 'package:kitko/api/log_kind.dart';
import 'package:kitko/log/log_type.dart';
import 'package:phosphor_glyphs/phosphor_glyphs.dart';

import 'cache_pin.dart';

export 'package:kitko/api/log_kind.dart' show LogKind;

LogKind logKindOf(String type) => LogType.fromName(type)?.kind ?? LogKind.other;

/// One log's status, as the face the pins and lists already wear.
class LogFace extends StatelessWidget {
  const LogFace({super.key, required this.kind, this.size = 12});

  final LogKind kind;
  final double size;

  @override
  Widget build(BuildContext context) {
    final quiet = Theme.of(context).colorScheme.onSurfaceVariant;
    // Colour is the answer; shape is the kind. Only finds and DNFs are coloured.
    final (icon, color) = switch (kind) {
      LogKind.found => (PhosphorIconsFill.smiley, foundFaceColor),
      LogKind.dnf => (PhosphorIconsFill.smileySad, dnfFaceColor),
      LogKind.note => (PhosphorIconsFill.notepad, quiet),
      LogKind.maintenance => (PhosphorIconsFill.wrench, quiet),
      LogKind.other => (PhosphorIconsFill.chatsCircle, quiet),
    };
    return StatusFace(
      found: kind == LogKind.found,
      glyphSize: size * 2,
      diameter: size,
      elevated: false,
      icon: icon,
      color: color,
    );
  }
}

/// The newest logs as a row of faces: newest on the left, ending in a cue
/// that says whether older logs follow.
class LogFaces extends StatelessWidget {
  const LogFaces({super.key, required this.logs, this.max = 10, this.total});

  /// Newest first, as the logbook returns them.
  final List<CacheLog> logs;
  final int max;

  /// The site's log total, when the page reports it.
  final int? total;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shown = logs.take(max).toList();
    final older = logs.length > max || (total ?? 0) > max;
    final cue = Text(
      older ? '…' : 'oldest',
      style: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
    final children = <Widget>[];
    for (final (index, log) in shown.indexed) {
      final face = LogFace(
        key: ValueKey('face-$index'),
        kind: logKindOf(log.type),
        size: 22,
      );
      // The cue rides with the last face so a narrow strip wraps them together.
      children.add(
        index == shown.length - 1
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  face,
                  const SizedBox(width: 4),
                  older ? ExcludeSemantics(child: cue) : cue,
                ],
              )
            : face,
      );
    }
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: children,
    );
  }
}
