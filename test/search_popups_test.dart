import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:kitko/api/cache.dart';
import 'package:kitko/api/geocaching_client.dart';
import 'package:kitko/auth/session_store.dart';
import 'package:kitko/map/map_reference.dart';
import 'package:kitko/search/place_search.dart';
import 'package:kitko/search/search_history_store.dart';
import 'package:kitko/search/search_screen.dart';

import 'support/in_memory_secure_storage.dart';
import 'support/mock_client.dart';

class _MemoryHistoryStore implements SearchHistoryStore {
  List<String> _terms = const [];

  @override
  Future<List<String>> read() async => _terms;

  @override
  Future<void> save(List<String> terms) async => _terms = terms;

  @override
  Future<void> clear() async => _terms = const [];
}

void main() {
  const codePage = '''
<html><body>
  <span id="ctl00_ContentBody_CacheName">Riverside Walk</span>
  <span class="CoordInfoCode">GC9XKQ1</span>
  <span id="uxLatLon">N 39° 51.180 W 081° 36.270</span>
  <svg><use xlink:href="/app/ui-icons/sprites/cache-types.svg#icon-2" /></svg>
</body></html>
''';

  late List<Request> siteRequests;
  late List<Request> osmRequests;
  late MapReference reference;
  Cache? shownCache;
  ({double lat, double lon})? shownCoordinate;
  String? clipboardText;

  setUp(() {
    siteRequests = [];
    osmRequests = [];
    reference = MapReference()..centre = (lat: 51.45, lon: -2.59);
    shownCache = null;
    shownCoordinate = null;
    clipboardText = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.getData') {
            return {'text': clipboardText};
          }
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  Future<void> pump(
    WidgetTester tester, {
    Future<Response> Function(Request)? site,
    Future<Response> Function(Request)? osm,
  }) async {
    final session = SessionStore(InMemorySecureStorage());
    await session.save({'gspkauth': 'tok'});
    final client = GeocachingClient(
      session,
      client: MockClient((request) async {
        siteRequests.add(request);
        if (request.url.path.contains('oauth/token')) return tokenResponse();
        if (request.url.path.contains('serverparameters')) {
          return Response(
            jsonEncode({
              'user:info': {
                'isLoggedIn': true,
                'username': 'Cacher',
                'userType': 'Premium',
              },
            }),
            200,
          );
        }
        if (site != null) return site(request);
        return Response('{"total": 0, "results": []}', 200);
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: SearchScreen(
          client: client,
          mapReference: reference,
          onShowOnMap: (cache) => shownCache = cache,
          onShowPlace: (_) {},
          onShowCoordinate: ({required double lat, required double lon}) {
            shownCoordinate = (lat: lat, lon: lon);
          },
          onSessionExpired: () {},
          placeSearch: PlaceSearch(
            client: MockClient((request) async {
              osmRequests.add(request);
              return osm != null
                  ? await osm(request)
                  : Response('{"features": []}', 200);
            }),
          ),
          historyStore: _MemoryHistoryStore(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> openCodeDialog(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('search-code-shortcut')));
    await tester.pumpAndSettle();
  }

  Future<void> openCoordinateDialog(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('search-coordinate-shortcut')));
    await tester.pumpAndSettle();
  }

  Finder dialogField() => find.descendant(
    of: find.byType(AlertDialog),
    matching: find.byType(TextField),
  );

  Future<void> chooseCodeKind(WidgetTester tester, String kind) async {
    await tester.tap(find.byKey(const ValueKey('code-kind-toggle')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(kind).last);
    await tester.pumpAndSettle();
  }

  String fieldText(WidgetTester tester, String key) =>
      tester.widget<TextField>(find.byKey(ValueKey(key))).controller!.text;

  testWidgets(
    'main search is generic and has persistent code and coordinate cards',
    (tester) async {
      await pump(
        tester,
        osm: (_) async => Response(
          jsonEncode({
            'features': [
              {
                'geometry': {
                  'type': 'Point',
                  'coordinates': [-2.59, 51.45],
                },
                'properties': {'name': 'Bristol'},
              },
            ],
          }),
          200,
        ),
      );

      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.decoration?.hintText, 'Cache name or place');
      expect(find.text('Try “Church Micro” or “London”.'), findsOneWidget);
      expect(find.text('Search directly by'), findsNothing);
      expect(find.text('Geocache / Trackable code'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('search-code-shortcut')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('search-coordinate-shortcut')),
        findsOneWidget,
      );

      await tester.enterText(find.byType(TextField), 'GC9XKQ1');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(
        siteRequests.where(
          (request) => request.url.path.startsWith('/geocache/'),
        ),
        isEmpty,
        reason: 'the search box must not do code lookups',
      );
      expect(
        siteRequests.where((request) => request.url.path.contains('/search/')),
        isNotEmpty,
        reason: 'the search box still searches cache names',
      );
      expect(
        osmRequests,
        isNotEmpty,
        reason: 'the search box still searches places',
      );
      expect(
        find.byKey(const ValueKey('search-code-shortcut')),
        findsOneWidget,
        reason: 'cards stay visible with results',
      );
      expect(
        find.byKey(const ValueKey('search-coordinate-shortcut')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'code pop-up selects type, locks the prefix and validates the suffix',
    (tester) async {
      await pump(tester);
      await openCodeDialog(tester);

      final toggle = find.byKey(const ValueKey('code-kind-toggle'));
      final confirm = find.byKey(const ValueKey('code-confirm'));
      final controller = tester.widget<TextField>(dialogField()).controller!;
      expect(
        find.descendant(of: toggle, matching: find.text('Geocache')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: toggle,
          matching: find.byIcon(Icons.arrow_drop_down),
        ),
        findsOneWidget,
      );
      expect(controller.text, 'GC');
      expect(find.textContaining('Type after'), findsNothing);
      expect(find.byIcon(Icons.swap_horiz), findsNothing);
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);

      controller.selection = const TextSelection(
        baseOffset: 0,
        extentOffset: 2,
      );
      await tester.pump();
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: '',
          selection: TextSelection.collapsed(offset: 0),
        ),
      );
      await tester.pump();
      expect(controller.text, 'GC');

      await chooseCodeKind(tester, 'Trackable');
      expect(
        find.descendant(of: toggle, matching: find.text('Trackable')),
        findsOneWidget,
      );
      expect(controller.text, 'TB');

      await tester.enterText(dialogField(), 'TB1234567');
      await tester.pump();
      expect(find.text('Enter a valid GC or TB code'), findsOneWidget);
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);

      await tester.enterText(dialogField(), 'TB123456');
      await tester.pump();
      expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);

      await chooseCodeKind(tester, 'Geocache');
      expect(
        find.descendant(of: toggle, matching: find.text('Geocache')),
        findsOneWidget,
      );
      expect(controller.text, 'GC123456');
      expect(find.text('Enter a valid GC or TB code'), findsOneWidget);
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);

      await tester.enterText(dialogField(), 'GC9XKQ1');
      await tester.pump();
      expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);

      await tester.enterText(dialogField(), 'GC9XKQ!');
      await tester.pump();
      expect(find.text('Enter a valid GC or TB code'), findsOneWidget);
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);

      await tester.testTextInput.receiveAction(TextInputAction.go);
      await tester.pump();
      expect(find.byType(AlertDialog), findsOneWidget);
    },
  );

  testWidgets('code pop-up stacks its type dropdown and pastes full codes', (
    tester,
  ) async {
    await pump(tester);
    await openCodeDialog(tester);

    final toggle = find.byKey(const ValueKey('code-kind-toggle'));
    final field = find.byKey(const ValueKey('code-field'));
    final toggleRect = tester.getRect(toggle);
    final fieldRect = tester.getRect(field);
    expect(toggleRect.bottom, lessThan(fieldRect.top));
    expect(toggleRect.width, closeTo(fieldRect.width, 1));

    clipboardText = ' tb1234 ';
    await tester.tap(find.byKey(const ValueKey('code-paste')));
    await tester.pump();
    expect(tester.widget<TextField>(dialogField()).controller!.text, 'TB1234');
    expect(
      find.descendant(of: toggle, matching: find.text('Trackable')),
      findsOneWidget,
    );
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('code-confirm')))
          .onPressed,
      isNotNull,
    );

    clipboardText = 'GC9XKQ1';
    await tester.tap(find.byKey(const ValueKey('code-paste')));
    await tester.pump();
    expect(tester.widget<TextField>(dialogField()).controller!.text, 'GC9XKQ1');
    expect(
      find.descendant(of: toggle, matching: find.text('Geocache')),
      findsOneWidget,
    );
  });

  testWidgets('code type menu stays anchored when the keyboard closes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    addTearDown(tester.view.reset);
    await pump(tester);
    await openCodeDialog(tester);

    final toggle = find.byKey(const ValueKey('code-kind-toggle'));
    final before = tester.getRect(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();

    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();

    final after = tester.getRect(toggle);
    expect(after.top, greaterThan(before.top + 80));
    final option = tester.getRect(find.text('Trackable').last);
    expect(option.top, greaterThan(after.top));
    expect(option.bottom, lessThan(after.bottom + 80));
  });

  testWidgets('a valid GC code opens the cache on the map', (tester) async {
    await pump(
      tester,
      site: (request) async {
        if (request.url.path == '/geocache/GC9XKQ1') {
          return Response.bytes(utf8.encode(codePage), 200);
        }
        return Response('', 404);
      },
    );
    await openCodeDialog(tester);

    await tester.enterText(dialogField(), 'GC9XKQ1');
    await tester.pump();
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('code-confirm')))
          .onPressed,
      isNotNull,
    );
    await tester.testTextInput.receiveAction(TextInputAction.go);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(AlertDialog), findsNothing);
    expect(shownCache?.geocode, 'GC9XKQ1');
    expect(shownCache?.name, 'Riverside Walk');
    expect(osmRequests, isEmpty);
    expect(
      siteRequests.where(
        (request) => request.url.queryParameters.containsKey('cn'),
      ),
      isEmpty,
      reason: 'a code lookup must not run a cache name search',
    );
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '',
    );
  });

  testWidgets('a missing GC code shows the site error', (tester) async {
    await pump(
      tester,
      site: (request) async {
        if (request.url.path == '/geocache/GCZZ9') {
          return Response('', 404);
        }
        return Response('{"total": 0, "results": []}', 200);
      },
    );
    await openCodeDialog(tester);

    await tester.enterText(dialogField(), 'GCZZ9');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('code-confirm')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(shownCache, isNull);
    expect(find.text('No cache with code GCZZ9'), findsOneWidget);
  });

  testWidgets('code pop-up trims pasted duplicate prefixes and whitespace', (
    tester,
  ) async {
    await pump(tester);
    await openCodeDialog(tester);
    final controller = tester.widget<TextField>(dialogField()).controller!;
    final toggle = find.byKey(const ValueKey('code-kind-toggle'));

    controller.selection = const TextSelection.collapsed(offset: 2);
    await tester.pump();
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'GCGC9XKQ1',
        selection: TextSelection.collapsed(offset: 9),
      ),
    );
    await tester.pump();
    expect(controller.text, 'GC9XKQ1');

    controller.selection = const TextSelection(baseOffset: 0, extentOffset: 2);
    await tester.pump();
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '',
        selection: TextSelection.collapsed(offset: 0),
      ),
    );
    await tester.pump();
    expect(controller.text, 'GC');

    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'GCG',
        selection: TextSelection.collapsed(offset: 3),
      ),
    );
    await tester.pump();
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'GCGC',
        selection: TextSelection.collapsed(offset: 4),
      ),
    );
    await tester.pump();
    expect(controller.text, 'GCGC');

    controller.selection = const TextSelection(baseOffset: 0, extentOffset: 4);
    await tester.pump();
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '',
        selection: TextSelection.collapsed(offset: 0),
      ),
    );
    await tester.pump();
    controller.selection = const TextSelection.collapsed(offset: 2);
    await tester.pump();
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'GCgc9xkq1',
        selection: TextSelection.collapsed(offset: 9),
      ),
    );
    await tester.pump();
    expect(controller.text, 'GC9XKQ1');

    controller.selection = const TextSelection(baseOffset: 0, extentOffset: 7);
    await tester.pump();
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '',
        selection: TextSelection.collapsed(offset: 0),
      ),
    );
    await tester.pump();
    controller.selection = const TextSelection.collapsed(offset: 2);
    await tester.pump();
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'GCtb12',
        selection: TextSelection.collapsed(offset: 6),
      ),
    );
    await tester.pump();
    expect(controller.text, 'TB12');
    expect(
      find.descendant(of: toggle, matching: find.text('Trackable')),
      findsOneWidget,
    );

    clipboardText = ' tb 1234 ';
    await tester.tap(find.byKey(const ValueKey('code-paste')));
    await tester.pump();
    expect(controller.text, 'TB1234');
  });

  testWidgets('code pop-up compacts system paste over a selection', (
    tester,
  ) async {
    await pump(tester);
    await openCodeDialog(tester);
    final controller = tester.widget<TextField>(dialogField()).controller!;
    final toggle = find.byKey(const ValueKey('code-kind-toggle'));

    controller.selection = const TextSelection(baseOffset: 0, extentOffset: 2);
    await tester.pump();
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'GC9XKQ1',
        selection: TextSelection.collapsed(offset: 7),
      ),
    );
    await tester.pump();
    expect(controller.text, 'GC9XKQ1');

    controller.selection = const TextSelection(baseOffset: 0, extentOffset: 7);
    await tester.pump();
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: ' tb12 ',
        selection: TextSelection.collapsed(offset: 6),
      ),
    );
    await tester.pump();

    expect(controller.text, 'TB12');
    expect(
      find.descendant(of: toggle, matching: find.text('Trackable')),
      findsOneWidget,
    );
  });

  testWidgets(
    'coordinate pop-up toggles hemispheres and pastes decimal degrees',
    (tester) async {
      await pump(tester);
      await openCoordinateDialog(tester);

      expect(find.text('Latitude'), findsOneWidget);
      expect(find.text('Longitude'), findsOneWidget);
      expect(find.text('Degrees'), findsNWidgets(2));
      expect(find.text('Minutes'), findsNWidgets(2));
      expect(find.text('Decimals'), findsNWidgets(2));
      expect(find.textContaining('Format:'), findsNothing);
      expect(find.byIcon(Icons.swap_horiz), findsNothing);
      expect(find.text('°'), findsNWidgets(2));
      expect(find.text('.'), findsNWidgets(2));
      expect(find.text("'"), findsNWidgets(2));
      for (final key in [
        'lat-degrees',
        'lat-minutes',
        'lat-decimals',
        'lon-degrees',
        'lon-minutes',
        'lon-decimals',
      ]) {
        final field = tester.widget<TextField>(find.byKey(ValueKey(key)));
        expect(field.decoration?.hintText, isNull, reason: key);
      }

      final latToggle = find.byKey(const ValueKey('lat-hemisphere-toggle'));
      final lonToggle = find.byKey(const ValueKey('lon-hemisphere-toggle'));
      expect(tester.getRect(latToggle).size, const Size(56, 56));
      expect(tester.getRect(lonToggle).size, const Size(56, 56));
      for (final prefix in ['lat', 'lon']) {
        final toggle = tester.getRect(
          find.byKey(ValueKey('$prefix-hemisphere-toggle')),
        );
        final degrees = tester.getRect(find.byKey(ValueKey('$prefix-degrees')));
        final minutes = tester.getRect(find.byKey(ValueKey('$prefix-minutes')));
        final decimals = tester.getRect(
          find.byKey(ValueKey('$prefix-decimals')),
        );
        final gap = degrees.left - toggle.right;
        expect(minutes.left - degrees.right, closeTo(gap, 0.5));
        expect(decimals.left - minutes.right, closeTo(gap, 0.5));
      }
      expect(
        find.descendant(of: latToggle, matching: find.text('N')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: lonToggle, matching: find.text('W')),
        findsOneWidget,
      );

      await tester.tap(latToggle);
      await tester.pump();
      await tester.tap(lonToggle);
      await tester.pump();
      expect(tester.getRect(latToggle).size, const Size(56, 56));
      expect(tester.getRect(lonToggle).size, const Size(56, 56));
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('lat-hemisphere-toggle')),
          matching: find.text('S'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('lon-hemisphere-toggle')),
          matching: find.text('E'),
        ),
        findsOneWidget,
      );

      clipboardText = '39.853, -81.6045';
      expect(find.text('Paste from clipboard'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('coordinate-paste')));
      await tester.pump();

      expect(fieldText(tester, 'lat-degrees'), '39');
      expect(fieldText(tester, 'lat-minutes'), '51');
      expect(fieldText(tester, 'lat-decimals'), '180');
      expect(fieldText(tester, 'lon-degrees'), '081');
      expect(fieldText(tester, 'lon-minutes'), '36');
      expect(fieldText(tester, 'lon-decimals'), '270');
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('lat-hemisphere-toggle')),
          matching: find.text('N'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('lon-hemisphere-toggle')),
          matching: find.text('W'),
        ),
        findsOneWidget,
      );

      clipboardText = '5.5, -2.5';
      await tester.tap(find.byKey(const ValueKey('coordinate-paste')));
      await tester.pump();
      expect(fieldText(tester, 'lat-degrees'), '05');
      expect(fieldText(tester, 'lon-degrees'), '002');
    },
  );

  testWidgets('coordinate paste converts DMS and rejects bad clipboard text', (
    tester,
  ) async {
    await pump(tester);
    await openCoordinateDialog(tester);

    clipboardText = 'N 39° 51\' 12" W 081° 36\' 15"';
    await tester.tap(find.byKey(const ValueKey('coordinate-paste')));
    await tester.pump();

    expect(fieldText(tester, 'lat-degrees'), '39');
    expect(fieldText(tester, 'lat-minutes'), '51');
    expect(fieldText(tester, 'lat-decimals'), '200');
    expect(fieldText(tester, 'lon-degrees'), '081');
    expect(fieldText(tester, 'lon-minutes'), '36');
    expect(fieldText(tester, 'lon-decimals'), '250');

    clipboardText = 'not a coordinate';
    await tester.tap(find.byKey(const ValueKey('coordinate-paste')));
    await tester.pump();

    expect(
      find.text('Could not read a coordinate from the clipboard'),
      findsOneWidget,
    );
    expect(fieldText(tester, 'lat-degrees'), '39');
    expect(fieldText(tester, 'lat-decimals'), '200');
  });

  testWidgets('coordinate pop-up validates and shows on map', (tester) async {
    await pump(tester);
    await openCoordinateDialog(tester);

    await tester.enterText(find.byKey(const ValueKey('lat-degrees')), '53');
    await tester.enterText(find.byKey(const ValueKey('lat-minutes')), '20');
    await tester.enterText(find.byKey(const ValueKey('lat-decimals')), '930');
    await tester.enterText(find.byKey(const ValueKey('lon-degrees')), '2');
    await tester.enterText(find.byKey(const ValueKey('lon-minutes')), '37');
    await tester.enterText(find.byKey(const ValueKey('lon-decimals')), '561');
    await tester.tap(find.byKey(const ValueKey('coordinate-confirm')));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(shownCoordinate!.lat, closeTo(53.348833, 1e-5));
    expect(shownCoordinate!.lon, closeTo(-2.626017, 1e-5));
  });

  testWidgets('coordinate pop-up scrolls with the keyboard open', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    addTearDown(tester.view.reset);
    await pump(tester);
    await openCoordinateDialog(tester);

    expect(find.byKey(const ValueKey('coordinate-confirm')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('coordinate pop-up validates live with field-specific errors', (
    tester,
  ) async {
    await pump(tester);
    await openCoordinateDialog(tester);
    final confirm = find.byKey(const ValueKey('coordinate-confirm'));
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);

    await tester.enterText(find.byKey(const ValueKey('lat-degrees')), '91');
    await tester.pump();
    expect(find.text('Latitude degrees must be 0 to 90'), findsOneWidget);
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    expect(shownCoordinate, isNull);
    expect(find.byType(AlertDialog), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('lat-degrees')), '90');
    await tester.enterText(find.byKey(const ValueKey('lat-minutes')), '60');
    await tester.pump();
    expect(find.text('Latitude minutes must be 0 to 59'), findsOneWidget);
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);

    await tester.enterText(find.byKey(const ValueKey('lat-minutes')), '0');
    await tester.enterText(find.byKey(const ValueKey('lat-decimals')), '1234');
    await tester.pump();
    expect(
      find.text('Latitude decimals must be 0 to 3 digits'),
      findsOneWidget,
    );
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);

    await tester.enterText(find.byKey(const ValueKey('lat-decimals')), '0');
    await tester.enterText(find.byKey(const ValueKey('lon-degrees')), '0');
    await tester.enterText(find.byKey(const ValueKey('lon-minutes')), '0');
    await tester.enterText(find.byKey(const ValueKey('lon-decimals')), '0');
    await tester.pump();
    expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
    expect(find.textContaining('must be'), findsNothing);
  });
}
