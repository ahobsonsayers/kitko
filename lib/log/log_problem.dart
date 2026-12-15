import 'package:flutter/material.dart';
import 'package:phosphor_glyphs/phosphor_glyphs.dart';

/// One reason a cacher can give for a problem report.
///
/// Four reasons carry the site's own sentence. Other and archive write
/// nothing, so the cacher's own words survive.
class LogProblem {
  const LogProblem(
    this.code,
    this.label,
    this.sentence, {
    this.typeId = 45,
    this.archive = false,
  });

  /// Saved in the draft, never shown.
  final String code;
  final String label;

  /// The text this reason writes, empty when it writes nothing.
  final String sentence;

  /// The log type the site receives.
  final int typeId;

  /// Whether this asks a reviewer to remove the cache.
  final bool archive;

  static const all = <LogProblem>[
    LogProblem(
      'logFull',
      'Logbook is full',
      'This geocacher reported that the logbook is full.',
    ),
    LogProblem(
      'logWet',
      'Logbook is wet',
      'This geocacher reported that the logbook is wet.',
    ),
    LogProblem(
      'damaged',
      'Container is damaged',
      'This geocacher reported that the container is damaged.',
    ),
    LogProblem(
      'missing',
      'Cache might be missing',
      'This geocacher reported that the cache might be missing.',
    ),
    LogProblem('other', 'Other', ''),
    LogProblem('archive', 'Should be archived', '', typeId: 7, archive: true),
  ];

  static LogProblem? byCode(String? code) {
    for (final problem in all) {
      if (problem.code == code) return problem;
    }
    return null;
  }

  IconData get icon =>
      archive ? PhosphorIconsFill.archiveBox : PhosphorIconsFill.wrench;
}

/// Every sentence a reason writes, so ours can be told from the cacher's.
final _sentences = {
  for (final problem in LogProblem.all)
    if (problem.sentence.isNotEmpty) problem.sentence,
};

/// Whether [text] is one of our sentences, so writing over it loses nothing.
bool isProblemSentence(String text) => _sentences.contains(text.trim());

/// The site's own guidance for an empty box, or null for any other log type.
String? problemHintForType(int? typeId) => switch (typeId) {
  45 =>
    'Let the cache owner know if the container might be missing, damaged, '
        'or the logbook is full.',
  7 =>
    'Explain how this geocache does not meet guidelines and why it needs to '
        'be permanently removed from the game. This log notifies the cache '
        'owner and a geocaching community volunteer reviewer.',
  _ => null,
};

/// The reason chooser: one row per reason, the current one marked.
class LogProblemSheet extends StatelessWidget {
  const LogProblemSheet({super.key, this.selected});

  final String? selected;

  static Future<String?> show(BuildContext context, {String? selected}) =>
      showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        builder: (context) => LogProblemSheet(selected: selected),
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 8),
            Center(
              child: Container(
                width: 32,
                height: 4,
                decoration: BoxDecoration(
                  color: theme.colorScheme.outlineVariant,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Report a problem', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 2),
                  Text(
                    'Pick a reason.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
                children: [
                  for (final problem in LogProblem.all)
                    _ProblemRow(
                      problem: problem,
                      selected: problem.code == selected,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Color _markColor(
  ThemeData theme, {
  required bool selected,
  required bool warn,
}) => switch ((selected, warn)) {
  (true, true) => theme.colorScheme.error,
  (true, false) => theme.colorScheme.primary,
  _ => theme.colorScheme.outline,
};

class _ProblemRow extends StatelessWidget {
  const _ProblemRow({required this.problem, required this.selected});

  final LogProblem problem;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final warn = problem.archive;
    final ink = warn ? theme.colorScheme.onErrorContainer : null;
    final String subtitle;
    if (problem.sentence.isNotEmpty) {
      subtitle = problem.sentence;
    } else if (warn) {
      subtitle = 'Asks a volunteer reviewer to check the cache.';
    } else {
      subtitle = 'Enter your own text.';
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: warn ? theme.colorScheme.errorContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          onTap: () => Navigator.of(context).pop(problem.code),
          title: Text(
            problem.label,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w500,
              color: ink,
            ),
          ),
          subtitle: Text(
            subtitle,
            style: theme.textTheme.bodySmall?.copyWith(
              color: warn
                  ? theme.colorScheme.onErrorContainer
                  : theme.colorScheme.onSurfaceVariant,
            ),
          ),
          trailing: Icon(
            selected
                ? Icons.radio_button_checked
                : Icons.radio_button_unchecked,
            size: 20,
            color: _markColor(theme, selected: selected, warn: warn),
          ),
        ),
      ),
    );
  }
}
