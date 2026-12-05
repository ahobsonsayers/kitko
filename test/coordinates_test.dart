import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/format/coordinates.dart';

void main() {
  test('formats a decimal pair at five places by default', () {
    expect(formatCoordinates(51.45451, -2.58791), '51.45451, -2.58791');
  });

  test('formats a waypoint pair at six places', () {
    expect(
      formatCoordinates(51.451667, -2.586667, decimals: 6),
      '51.451667, -2.586667',
    );
  });

  test('builds a geo link labelled with the cache name', () {
    expect(
      coordinatesLink(51.45451, -2.58791, 'Riverside Walk').toString(),
      'geo:51.45451,-2.58791?q=51.45451,-2.58791(Riverside%20Walk)',
    );
  });

  test('a label with parentheses stays inside its own label', () {
    expect(
      coordinatesLink(51.45451, -2.58791, 'Cache (old)').toString(),
      'geo:51.45451,-2.58791?q=51.45451,-2.58791(Cache%20%28old%29)',
    );
  });

  test('the link carries the precision it is given', () {
    expect(
      coordinatesLink(51.451667, -2.586667, 'Parking', decimals: 6).toString(),
      'geo:51.451667,-2.586667?q=51.451667,-2.586667(Parking)',
    );
  });
}
