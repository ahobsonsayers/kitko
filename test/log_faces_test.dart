import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/api/cache_details.dart';
import 'package:geocache/map/cache_pin.dart';
import 'package:geocache/map/log_faces.dart';
import 'package:phosphor_glyphs/phosphor_glyphs.dart';

List<CacheLog> _logs(List<String> types) => [
  for (final (index, type) in types.indexed)
    CacheLog(type: type, author: 'Finder $index', date: '05/03/2026', text: ''),
];

Future<void> pumpFaces(WidgetTester tester, List<CacheLog> logs) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(body: LogFaces(logs: logs)),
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
    expect(logKindOf('Temporarily Disable Listing'), LogKind.other);
    expect(logKindOf('Archive'), LogKind.other);
  });

  testWidgets('faces follow the log kind, oldest on the left', (tester) async {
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

    // The list arrives newest first; the row reads left to right in time.
    expect(iconOf('face-0').icon, PhosphorIconsFill.wrench);
    expect(iconOf('face-1').icon, PhosphorIconsFill.notepad);
    expect(iconOf('face-2').icon, PhosphorIconsFill.smileySad);
    expect(iconOf('face-2').color, dnfFaceColor);
    expect(iconOf('face-3').icon, PhosphorIconsFill.smiley);
    expect(iconOf('face-3').color, foundFaceColor);
    expect(
      iconOf('face-0').color,
      iconOf('face-1').color,
      reason: 'notes and maintenance do not borrow the status colours',
    );
  });

  testWidgets('only the newest ten logs get a face', (tester) async {
    await pumpFaces(tester, _logs(List.filled(15, 'Found it')));

    expect(find.byKey(const ValueKey('face-9')), findsOneWidget);
    expect(find.byKey(const ValueKey('face-10')), findsNothing);
  });
}
