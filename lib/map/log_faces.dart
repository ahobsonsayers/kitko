import 'package:flutter/material.dart';
import 'package:geocache/api/cache_details.dart';
import 'package:phosphor_glyphs/phosphor_glyphs.dart';

import 'cache_pin.dart';

/// What a log says about the cache: the answer, or the kind of activity.
enum LogKind { found, dnf, note, maintenance, other }

const _foundTypes = {'found it', 'attended', 'webcam photo taken'};
const _dnfTypes = {"didn't find it"};
const _noteTypes = {'write note'};
const _maintenanceTypes = {'needs maintenance', 'owner maintenance'};

LogKind logKindOf(String type) {
  final normalised = type.trim().replaceAll('\u2019', "'").toLowerCase();
  if (_foundTypes.contains(normalised)) return LogKind.found;
  if (_dnfTypes.contains(normalised)) return LogKind.dnf;
  if (_maintenanceTypes.contains(normalised)) return LogKind.maintenance;
  if (_noteTypes.contains(normalised)) return LogKind.note;
  return LogKind.other;
}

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

/// The newest logs as a row of faces: oldest on the left.
class LogFaces extends StatelessWidget {
  const LogFaces({super.key, required this.logs, this.max = 10});

  /// Newest first, as the logbook returns them.
  final List<CacheLog> logs;
  final int max;

  @override
  Widget build(BuildContext context) {
    final shown = logs.take(max).toList().reversed.toList();
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        for (final (index, log) in shown.indexed)
          LogFace(
            key: ValueKey('face-$index'),
            kind: logKindOf(log.type),
            size: 22,
          ),
      ],
    );
  }
}
