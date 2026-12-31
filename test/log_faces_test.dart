import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/api/cache_details.dart';
import 'package:kitko/map/cache_pin.dart';
import 'package:kitko/map/log_faces.dart';
import 'package:phosphor_glyphs/phosphor_glyphs.dart';

List<CacheLog> _logs(List<String> types) => [
  for (final (index, type) in types.indexed)
    CacheLog(type: type, author: 'Finder $index', date: '05/03/2026', text: ''),
];

Future<void> pumpFaces(
  WidgetTester tester,
  List<CacheLog> logs, {
  int? total,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: LogFaces(logs: logs, total: total),
      ),
    ),
  );
}

void main() {
  test('log types are matched on their words, whatever their punctuation', () {
    expect(logKindOf('Found it'), LogKind.found);
    expect(logKindOf('Attended'), LogKind.found);
    expect(logKindOf('Webcam Photo Taken'), LogKind.found);
    expect(logKindOf('FOUND IT'), LogKind.found);
    expect(logKindOf("Didn't find it"), LogKind.dnf);
    expect(logKindOf('Didn\u2019t find it'), LogKind.dnf);
    expect(logKindOf("Didn't find it "), LogKind.dnf);
    expect(logKindOf('Write note'), LogKind.note);
    expect(logKindOf('Needs Maintenance'), LogKind.maintenance);
    expect(logKindOf('Owner Maintenance'), LogKind.maintenance);
    expect(logKindOf('Owner attention requested'), LogKind.maintenance);
    expect(logKindOf('Reviewer attention'), LogKind.maintenance);
    expect(logKindOf('Reviewer attention requested'), LogKind.maintenance);
    expect(logKindOf('Needs archived'), LogKind.maintenance);
    expect(logKindOf('Temporarily Disable Listing'), LogKind.other);
    expect(logKindOf('Archive'), LogKind.other);
  });

  testWidgets('faces read newest first, with the newest on the left', (
    tester,
  ) async {
    await pumpFaces(
      tester,
      _logs(['Found it', "Didn't find it", 'Write note', 'Needs Maintenance']),
    );

    Icon iconOf(String key) => tester.widget<Icon>(
      find.descendant(
        of: find.byKey(ValueKey(key)),
        matching: find.byType(Icon),
      ),
    );

    expect(
      tester.getSize(find.byKey(const ValueKey('face-0'))).width,
      22,
      reason: 'the strip is read at a glance, not as a row of dots',
    );

    // The list arrives newest first; the row now reads in that same order.
    expect(iconOf('face-0').icon, PhosphorIconsFill.smiley);
    expect(iconOf('face-0').color, foundFaceColor);
    expect(iconOf('face-1').icon, PhosphorIconsFill.smileySad);
    expect(iconOf('face-1').color, dnfFaceColor);
    expect(iconOf('face-2').icon, PhosphorIconsFill.notepad);
    expect(iconOf('face-3').icon, PhosphorIconsFill.wrench);
    expect(
      iconOf('face-2').color,
      iconOf('face-3').color,
      reason: 'notes and maintenance do not borrow the status colours',
    );
  });

  testWidgets('older logs past the ten end the strip with an ellipsis', (
    tester,
  ) async {
    await pumpFaces(tester, _logs(List.filled(15, 'Found it')));

    final last = tester.getRect(find.byKey(const ValueKey('face-9')));
    expect(find.byKey(const ValueKey('face-10')), findsNothing);
    expect(find.text('…'), findsOneWidget);
    expect(find.text('oldest'), findsNothing);
    expect(
      tester.getRect(find.text('…')).left,
      greaterThanOrEqualTo(last.right),
      reason: 'the cue follows the oldest face shown',
    );
  });

  testWidgets('a complete logbook ends the strip with oldest', (tester) async {
    await pumpFaces(tester, _logs(List.filled(4, 'Found it')));

    expect(find.text('oldest'), findsOneWidget);
    expect(find.text('…'), findsNothing);
  });

  testWidgets('the word oldest rides the last face on a narrow card', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 277,
              child: LogFaces(
                logs: _logs(List.filled(10, 'Found it')),
                total: 10,
              ),
            ),
          ),
        ),
      ),
    );

    final last = tester.getRect(find.byKey(const ValueKey('face-9')));
    final cue = tester.getRect(find.text('oldest'));

    expect(
      cue.center.dy,
      closeTo(last.center.dy, 1),
      reason: 'the cue wraps with the last face, never alone',
    );
  });

  testWidgets('the cue grows with double text instead of clipping', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: Scaffold(body: LogFaces(logs: _logs(List.filled(4, 'Found it')))),
      ),
    );

    expect(
      tester.getSize(find.text('oldest')).height,
      greaterThan(22),
      reason: 'a fixed 22 dp box cut the 2x line in half',
    );
  });

  testWidgets('a site total above the sample promises older logs', (
    tester,
  ) async {
    await pumpFaces(tester, _logs(List.filled(8, 'Found it')), total: 143);

    expect(find.text('…'), findsOneWidget);
    expect(find.text('oldest'), findsNothing);
  });

  testWidgets('no logs means no faces and no cue', (tester) async {
    await pumpFaces(tester, const []);

    expect(find.byType(LogFace), findsNothing);
    expect(find.text('oldest'), findsNothing);
    expect(find.text('…'), findsNothing);
  });
}
