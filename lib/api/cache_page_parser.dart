import 'dart:convert';

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

import 'cache_details.dart';
import 'log_code.dart';
import 'coordinate_parser.dart';

const _base = 'https://www.geocaching.com';

/// Reads the cache page's facts, description and attachments.
///
/// Throws [CacheDetailsException] for a Premium-only page and [FormatException]
/// when the body is not a cache page at all. Missing sections are simply empty.
CacheDetails parseCacheDetails(String html, {required String geocode}) =>
    parseCacheDetailsDocument(html_parser.parse(html), html, geocode: geocode);

/// The same read from a page already parsed, so a caller that needed the
/// document does not pay for a second parse. [html] is the raw body: one
/// script value is read from the text, not the tree.
CacheDetails parseCacheDetailsDocument(
  Document document,
  String html, {
  required String geocode,
}) {
  if (document.querySelector('.lock-icon') != null) {
    throw PremiumOnlyException();
  }
  final isCachePage =
      document.querySelector('#ctl00_ContentBody_CacheName') != null ||
      document.querySelector('#ctl00_ContentBody_LongDescription') != null ||
      document.querySelector('#ctl00_ContentBody_ShortDescription') != null ||
      document.querySelector('#ctl00_ContentBody_lblDifficulty') != null;
  if (!isCachePage) throw const FormatException('not a cache page');

  final pageUrl = Uri.parse('$_base/geocache/$geocode');
  final gallery = _galleryLink(document);
  final hint = htmlToPlainText(
    document.querySelector('#div_hint')?.innerHtml ?? '',
  );

  return CacheDetails(
    geocode: geocode,
    difficulty: _rating(document, 'difficulty'),
    terrain: _rating(document, 'terrain'),
    size: _size(document),
    favoritePoints: _favoritePoints(document),
    owner: _owner(document),
    placedDate: _placedDate(document),
    shortDescriptionHtml: _innerHtml(
      document,
      'ctl00_ContentBody_ShortDescription',
    ),
    descriptionHtml: _innerHtml(document, 'ctl00_ContentBody_LongDescription'),
    hint: hint.isEmpty ? null : hint,
    attributes: _attributes(document, pageUrl),
    waypoints: _waypoints(document),
    trackables: _trackables(document, pageUrl),
    galleryGuid: gallery.guid,
    galleryCount: gallery.count,
    logCount: _logCount(document),
    disabled:
        document.querySelector('#ctl00_ContentBody_uxDisabledMessageBody') !=
        null,
    archived:
        document.querySelector('#ctl00_ContentBody_archivedMessage') != null ||
        document.querySelector('#ctl00_ContentBody_lockedMessage') != null,
    userToken: RegExp(r"userToken\s*=\s*'([^']+)'").firstMatch(html)?.group(1),
  );
}

/// The rating is the star image's alt, "1.5 out of 5", in the page's order.
double? _rating(Document document, String label) {
  final rows = document.querySelectorAll('#ctl00_ContentBody_diffTerr dl');
  for (final row in rows) {
    final name = row.querySelector('dt')?.text.trim().toLowerCase() ?? '';
    if (!name.startsWith(label)) continue;
    final alt = row.querySelector('dd img')?.attributes['alt'] ?? '';
    final value = alt.trim().split(RegExp(r'\s+')).first;
    return double.tryParse(value.replaceAll(',', '.'));
  }
  return null;
}

String? _size(Document document) {
  final icon = document.querySelector('img[src*="/icons/container/"]');
  if (icon == null) return null;
  final alt = icon.attributes['alt']?.trim();
  if (alt != null && alt.isNotEmpty) return _sizeText(alt);
  final src = icon.attributes['src'] ?? '';
  final stem = src.split('/').last.split('.').first;
  if (stem.isEmpty) return null;
  return _sizeText(stem.replaceAll('_', ' '));
}

/// The site writes the alt as "Size: small"; the card's label already says Size.
String _sizeText(String raw) {
  final text = raw
      .replaceFirst(RegExp(r'^size\s*:\s*', caseSensitive: false), '')
      .toLowerCase();
  if (text.isEmpty) return text;
  return text[0].toUpperCase() + text.substring(1);
}

int? _favoritePoints(Document document) {
  final text = document.querySelector('.favorite-value')?.text ?? '';
  return int.tryParse(RegExp(r'\d+').firstMatch(text)?.group(0) ?? '');
}

String? _owner(Document document) {
  final link = document.querySelector('#ctl00_ContentBody_mcd1 a');
  final text = (link ?? document.querySelector('#ctl00_ContentBody_mcd1'))?.text
      .trim();
  return text == null || text.isEmpty ? null : text;
}

String? _placedDate(Document document) {
  final text = document.querySelector('#ctl00_ContentBody_mcd2')?.text.trim();
  if (text == null || text.isEmpty) return null;
  final colon = text.lastIndexOf(':');
  final date = (colon < 0 ? text : text.substring(colon + 1)).trim();
  return date.isEmpty ? null : date;
}

String _innerHtml(Document document, String id) =>
    document.querySelector('#$id')?.innerHtml.trim() ?? '';

/// The site serves each attribute as `name-yes.png` or `name-no.png`.
final _negativeIcon = RegExp(r'-no\.[a-z]+$');

List<CacheAttribute> _attributes(Document document, Uri pageUrl) {
  final attributes = <CacheAttribute>[];
  final seen = <String>{};
  for (final icon in document.querySelectorAll(
    'img[src*="/images/attributes/"]',
  )) {
    final label = icon.attributes['alt']?.trim();
    if (label == null || label.isEmpty) continue;
    // The site repeats "blank" spacers and can repeat a label; a duplicate
    // would collide on the chip's key.
    if (label.toLowerCase() == 'blank' || !seen.add(label)) continue;
    final src = icon.attributes['src'] ?? '';
    attributes.add(
      CacheAttribute(
        label: label,
        iconUrl: src.isEmpty ? null : pageUrl.resolve(src).toString(),
        negative: _negativeIcon.hasMatch(src),
      ),
    );
  }
  return attributes;
}

List<CacheWaypoint> _waypoints(Document document) {
  final waypoints = <CacheWaypoint>[];
  for (final row in document.querySelectorAll(
    '#ctl00_ContentBody_Waypoints tr',
  )) {
    final cells = row
        .querySelectorAll('td')
        .map((cell) => cell.text.trim())
        .toList();
    if (cells.isEmpty) continue;

    int? coordinateIndex;
    ({double lat, double lon})? point;
    for (var i = 0; i < cells.length; i++) {
      try {
        point = parseGcCoordinate(cells[i]);
        coordinateIndex = i;
        break;
      } on FormatException {
        continue;
      }
    }
    if (point == null || coordinateIndex == null) continue;

    final before = cells
        .take(coordinateIndex)
        .where((cell) => cell.isNotEmpty)
        .toList();
    final after = cells.skip(coordinateIndex + 1).toList();
    final note = after.isEmpty ? '' : after.last;
    final type = row.querySelector('img[alt]')?.attributes['alt']?.trim();
    waypoints.add(
      CacheWaypoint(
        name: before.isEmpty ? 'Waypoint' : before.last,
        type: type == null || type.isEmpty ? null : type,
        coordinatesText: cells[coordinateIndex],
        lat: point.lat,
        lon: point.lon,
        note: note.isEmpty ? null : htmlToPlainText(note),
      ),
    );
  }
  return waypoints;
}

List<CacheTrackable> _trackables(Document document, Uri pageUrl) {
  final inventory = document.querySelector(
    '#ctl00_ContentBody_uxTravelBugList_uxInventoryLabel',
  );
  if (inventory == null) return const [];

  final trackables = <CacheTrackable>[];
  for (final link in inventory.querySelectorAll(
    'a[href*="/track/details.aspx"]',
  )) {
    final name = link.text.trim();
    final href = link.attributes['href'];
    if (name.isEmpty || href == null || href.isEmpty) continue;
    final url = pageUrl.resolve(href);
    final tracker = url.queryParameters['tracker']?.toUpperCase();
    final code = tracker != null && tracker.startsWith('TB')
        ? tracker
        : RegExp(r'TB[0-9A-HJKMNP-TV-Z]{1,6}').firstMatch(name)?.group(0);
    trackables.add(
      CacheTrackable(
        name: code == null ? name : name.replaceAll(code, '').trim(),
        code: code,
        url: url.toString(),
      ),
    );
  }
  return trackables;
}

({String? guid, int? count}) _galleryLink(Document document) {
  final link = document.querySelector('a[href*="/seek/gallery.aspx?guid="]');
  if (link == null) return (guid: null, count: null);
  final href = link.attributes['href'] ?? '';
  return (
    guid: Uri.tryParse(href)?.queryParameters['guid'],
    count: int.tryParse(RegExp(r'\d+').firstMatch(link.text)?.group(0) ?? ''),
  );
}

int? _logCount(Document document) {
  final counts = document.querySelector('#ctl00_ContentBody_lblFindCounts');
  if (counts == null) return null;
  var total = 0;
  var found = false;
  for (final row in counts.querySelectorAll('li')) {
    final text = row.text.replaceAll(' ', '');
    final number = RegExp(r'[\d,]+').firstMatch(text)?.group(0);
    final value = int.tryParse((number ?? '').replaceAll(',', ''));
    if (value == null) continue;
    total += value;
    found = true;
  }
  return found ? total : null;
}

/// Resolves the page's relative links and image sources, drops scripts, and
/// drops inline text sizes so every cache reads at the card's own scale.
String resolveHtmlLinks(String html, Uri pageUrl) {
  final fragment = html_parser.parseFragment(html);
  for (final node in fragment.querySelectorAll('script, style')) {
    node.remove();
  }
  for (final node in fragment.querySelectorAll('[style]')) {
    final kept = node.attributes['style']!
        .replaceAll(RegExp(r'font-size\s*:[^;]*;?', caseSensitive: false), '')
        .trim();
    if (kept.isEmpty) {
      node.attributes.remove('style');
    } else {
      node.attributes['style'] = kept;
    }
  }
  for (final image in fragment.querySelectorAll('img')) {
    var src = image.attributes['src'];
    if (src == null || src.isEmpty) src = image.attributes['data-src'];
    if (src != null && src.isNotEmpty) {
      image.attributes['src'] = pageUrl.resolve(src).toString();
    }
  }
  for (final link in fragment.querySelectorAll('a')) {
    final href = link.attributes['href'];
    if (href != null && href.isNotEmpty) {
      link.attributes['href'] = pageUrl.resolve(href).toString();
    }
  }
  return fragment.outerHtml;
}

/// The text of [html] with line breaks kept and tags removed.
String htmlToPlainText(String html) {
  final fragment = html_parser.parseFragment(html);
  for (final br in fragment.querySelectorAll('br')) {
    br.replaceWith(Text('\n'));
  }
  for (final block in fragment.querySelectorAll('p, div, li')) {
    block.append(Text('\n'));
  }
  final text = (fragment.text ?? '')
      .replaceAll('\u00a0', ' ')
      .replaceAll(RegExp(r'[ \t]+'), ' ')
      .replaceAll(RegExp(r' *\n *'), '\n')
      .replaceAll(RegExp(r'\n{2,}'), '\n');
  return text.trim();
}

/// Reads the logbook endpoint's JSON, newest first as the site sends it.
List<CacheLog> parseCacheLogs(String body) {
  final Object? json;
  try {
    json = jsonDecode(body);
  } on FormatException {
    throw CacheDetailsException('The site did not return the logs');
  }
  if (json is! Map<String, dynamic> || json['status'] != 'success') {
    throw CacheDetailsException('The site did not return the logs');
  }
  final rawLogs = json['data'];
  final entries = rawLogs is List ? rawLogs : const [];
  final logs = <CacheLog>[];
  for (final entry in entries) {
    if (entry is! Map<String, dynamic>) continue;
    final type = entry['LogType'];
    final visited = entry['Visited'];
    if (type is! String ||
        type.isEmpty ||
        visited is! String ||
        visited.isEmpty) {
      continue;
    }
    final images = <CacheImage>[];
    final imageGuids = <String>[];
    final rawImages = entry['Images'];
    if (rawImages is List) {
      for (final image in rawImages) {
        if (image is! Map<String, dynamic>) continue;
        final guid = image['ImageGuid'];
        final imageGuid = guid is String && guid.isNotEmpty ? guid : null;
        if (imageGuid != null) imageGuids.add(imageGuid);
        final file = image['FileName'];
        if (file is! String || file.isEmpty) continue;
        final name = image['Name'];
        final description = image['Descr'];
        images.add(
          CacheImage(
            url: 'https://imgcdn.geocaching.com/cache/log/large/$file',
            caption: name is String && name.isNotEmpty ? name : null,
            guid: imageGuid,
            description: description is String && description.isNotEmpty
                ? description
                : null,
          ),
        );
      }
    }
    final author = entry['UserName'];
    final text = entry['LogText'];
    final latLon = entry['LatLonString'];
    final locatedText =
        '${latLon is String && latLon.isNotEmpty ? '$latLon<br/><br/>' : ''}'
        '${text is String ? text : ''}';
    final rawId = entry['LogID'];
    logs.add(
      CacheLog(
        type: type,
        author: author is String ? author : '',
        date: visited,
        text: locatedText,
        images: images,
        code: rawId is num ? logCodeFor(rawId.toInt()) : '',
        favorite: entry['FavoritePointUsed'] == true,
        imageGuids: imageGuids,
      ),
    );
  }
  return logs;
}

/// Reads the gallery page's links: the anchor is the full picture, its alt the
/// caption.
List<CacheImage> parseGallery(String html) {
  final document = html_parser.parse(html);
  final photos = <CacheImage>[];
  for (final link in document.querySelectorAll(
    'a[href*="imgcdn.geocaching.com"], a[href*="img.geocaching.com"]',
  )) {
    final href = link.attributes['href'];
    if (href == null || href.isEmpty) continue;
    final image = link.querySelector('img');
    final alt = image?.attributes['alt']?.trim();
    final caption = alt != null && alt.isNotEmpty ? alt : link.text.trim();
    photos.add(
      CacheImage(url: href, caption: caption.isEmpty ? null : caption),
    );
  }
  return photos;
}
