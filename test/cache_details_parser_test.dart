import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/api/cache_details.dart';
import 'package:kitko/api/cache_page_parser.dart';

const _pageUrl = 'https://www.geocaching.com/geocache/GC9XKQ1';

String _fixture(String name) => File('test/fixtures/$name').readAsStringSync();

void main() {
  final page = _fixture('cache_details_page.html');

  CacheDetails parse(String html, {String geocode = 'GC9XKQ1'}) =>
      parseCacheDetails(html, geocode: geocode);

  test('parses the facts the card shows', () {
    final details = parse(page);

    expect(details.difficulty, 2.0);
    expect(details.terrain, 3.5);
    expect(details.size, 'Small');
    expect(details.favoritePoints, 42);
    expect(details.owner, 'MapFan');
    expect(details.placedDate, '05/03/2019');
    expect(details.logCount, 143);
    expect(details.geocode, 'GC9XKQ1');
    expect(details.disabled, isFalse);
    expect(details.archived, isFalse);
  });

  test('parses description, hint and attributes', () {
    final details = parse(page);

    expect(details.shortDescriptionHtml, contains('A quick walk by the river'));
    expect(details.descriptionHtml, contains('<b>walk</b>'));
    expect(details.hint, 'Under the bench\nby the gate');
    expect(details.attributes.map((a) => a.label), [
      'Dogs allowed',
      'Wheelchair accessible',
    ]);
    expect(
      details.attributes.first.iconUrl,
      startsWith('https://www.geocaching.com/images/attributes/'),
    );
  });

  test('skips blank and repeated attribute labels', () {
    final details = parse('''
      <h1 id="ctl00_ContentBody_CacheName">C</h1>
      <img src="/images/attributes/blank.png" alt="blank">
      <img src="/images/attributes/dogs.png" alt="Dogs allowed">
      <img src="/images/attributes/dogs2.png" alt="Dogs allowed">
      <img src="/images/attributes/night.png" alt="Available at night">
    ''');

    expect(details.attributes.map((a) => a.label), [
      'Dogs allowed',
      'Available at night',
    ]);
  });

  test('an attribute says which side of the toggle it is on', () {
    final details = parse('''
      <h1 id="ctl00_ContentBody_CacheName">C</h1>
      <img src="/images/attributes/dogs-yes.png" alt="Dogs allowed">
      <img src="/images/attributes/wheelchair-no.png"
           alt="Not wheelchair accessible">
    ''');

    expect(details.attributes.map((a) => a.negative), [false, true]);
  });

  test('a size reads from its alt text or icon file in sentence case', () {
    for (final (image, size) in [
      (
        '<img src="/images/icons/container/small.png" alt="Size: small">',
        'Small',
      ),
      ('<img src="/images/icons/container/not_chosen.png">', 'Not chosen'),
    ]) {
      final details = parse(
        '<h1 id="ctl00_ContentBody_CacheName">C</h1>$image',
      );

      expect(details.size, size, reason: image);
    }
  });

  test('parses waypoints and trackables', () {
    final details = parse(page);

    expect(details.waypoints, hasLength(2));
    final parking = details.waypoints.first;
    expect(parking.name, 'Parking');
    expect(parking.coordinatesText, contains('N 51'));
    expect(parking.lat, closeTo(51.4517, 0.001));
    expect(parking.lon, closeTo(-2.5867, 0.001));
    expect(parking.note, 'Free on Sundays');
    expect(details.waypoints.last.name, 'Final');
    expect(details.waypoints.last.note, isNull);

    expect(details.trackables, hasLength(2));
    expect(details.trackables.first.name, 'Blue Bug');
    expect(details.trackables.first.code, 'TB1ABC');
    expect(
      details.trackables.first.url,
      'https://www.geocaching.com/track/details.aspx?tracker=TB1ABC',
    );
    expect(details.trackables.last.name, 'Coin');
    expect(details.trackables.last.code, isNull);
    expect(
      details.trackables.last.url,
      'https://www.geocaching.com/track/details.aspx?guid=abc-123',
    );
  });

  test('parses the gallery link and the user token', () {
    final details = parse(page);

    expect(details.galleryGuid, 'gal-9');
    expect(details.galleryCount, 12);
    expect(details.userToken, 'tok-1');
  });

  test('marks disabled and archived pages', () {
    final disabled = parse('''
      <h1 id="ctl00_ContentBody_CacheName">C</h1>
      <div id="ctl00_ContentBody_uxDisabledMessageBody">Disabled</div>
    ''');
    expect(disabled.disabled, isTrue);
    expect(disabled.archived, isFalse);

    final archived = parse('''
      <h1 id="ctl00_ContentBody_CacheName">C</h1>
      <div id="ctl00_ContentBody_archivedMessage">Archived</div>
    ''');
    expect(archived.archived, isTrue);
  });

  test('resolves relative links and image sources against the page', () {
    final html = resolveHtmlLinks(
      '<script>alert(1)</script><p><a href="../seek/x">x</a>'
      '<img src="/images/y.jpg"><img data-src="z.jpg"></p>',
      Uri.parse(_pageUrl),
    );

    expect(html, contains('https://www.geocaching.com/seek/x'));
    expect(html, contains('https://www.geocaching.com/images/y.jpg'));
    expect(html, contains('https://www.geocaching.com/geocache/z.jpg'));
    expect(html, isNot(contains('script')));
  });

  test('an inline text size falls back to the card', () {
    final html = resolveHtmlLinks(
      '<p><span style="font-size: 10px; color: red;">a</span>'
      '<span style="font-size: 24px">b</span></p>',
      Uri.parse(_pageUrl),
    );

    expect(html, isNot(contains('font-size')));
    expect(html, contains('color: red'));
    expect(html, contains('<span>b</span>'));
  });

  test('a page without a description still parses its facts', () {
    final details = parse('''
      <h1 id="ctl00_ContentBody_CacheName">C</h1>
      <div id="ctl00_ContentBody_diffTerr">
        <dl>
          <dt>Difficulty:</dt>
          <dd><img src="/images/stars/stars1_5.gif" alt="1.5 out of 5"></dd>
        </dl>
      </div>
    ''');

    expect(details.difficulty, 1.5);
    expect(details.descriptionHtml, isEmpty);
    expect(details.hint, isNull);
  });

  test('a locked page is reported, not parsed as empty', () {
    expect(
      () =>
          parse(_fixture('cache_details_page_locked.html'), geocode: 'GC9XKQ2'),
      throwsA(
        isA<CacheDetailsException>().having(
          (e) => e.message,
          'message',
          contains('Premium'),
        ),
      ),
    );
  });

  test('parses logs, raw dates and images', () {
    final logs = parseCacheLogs(_fixture('logbook.json'));

    expect(logs, hasLength(10));
    final first = logs.first;
    expect(first.type, 'Found it');
    expect(first.author, 'Finder1');
    expect(first.date, '05/03/2026');
    expect(first.text, 'Nice walk<br/>thanks');
    final picture = first.images.first;
    expect(picture.url, 'https://imgcdn.geocaching.com/cache/log/large/a.jpg');
    expect(picture.caption, 'the gate');
    expect(picture.guid, 'img-1-0');
    expect(picture.description, 'by the path');
  });

  test('a log carries its coordinates in the log text', () {
    final logs = parseCacheLogs(_fixture('logbook.json'));

    expect(logs[1].text, 'N 51 27.100 W 002 35.200<br/><br/>Quick find.');
  });

  test('a log carries its code, its favourite and its image ids', () {
    final logs = parseCacheLogs(_fixture('logbook.json'));

    expect(logs.first.code, 'GL1');
    expect(logs.first.favorite, isTrue);
    expect(logs.first.imageGuids, ['img-1-0']);
    expect(logs[1].code, 'GL2');
    expect(logs[1].favorite, isFalse);
    expect(logs[3].imageGuids, isEmpty);
  });

  test('a guid-only log image is kept for edit without a display tile', () {
    final logs = parseCacheLogs('''
      {"status":"success","data":[
        {"LogID":1,"LogType":"Found it","UserName":"A","Visited":"01/01/2026",
         "LogText":"x","Images":[{"ImageGuid":"img-only","ImageID":0}]}
      ]}
    ''');

    expect(logs.single.images, isEmpty);
    expect(logs.single.imageGuids, ['img-only']);
  });

  test('a non-success logbook answer is an error', () {
    expect(
      () => parseCacheLogs('{"status":"fail","data":[]}'),
      throwsA(isA<CacheDetailsException>()),
    );
  });

  test('missing log fields and images do not crash', () {
    final logs = parseCacheLogs('''
      {"status":"success","data":[
        {"LogID":1,"Images":[]},
        {"LogID":2,"LogType":"Found it","UserName":"A","Visited":"01/01/2026"}
      ]}
    ''');

    expect(logs, hasLength(1));
    expect(logs.single.images, isEmpty);
  });

  test('refuses a page that is not a cache page at all', () {
    expect(
      () => parse('<html><body><h1>Sign in</h1></body></html>'),
      throwsFormatException,
    );
  });

  test('parses gallery photos with captions', () {
    final photos = parseGallery(_fixture('gallery.html'));

    expect(photos, hasLength(4));
    expect(photos.first.url, 'https://imgcdn.geocaching.com/cache/x1.jpg');
    expect(photos.first.caption, 'The gate');
  });
}
