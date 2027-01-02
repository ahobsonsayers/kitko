import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/format/coordinates.dart';

void main() {
  test('formats a coordinate pair as degrees and decimal minutes', () {
    expect(formatCoordinates(51.45451, -2.58791), 'N 51° 27.271 W 002° 35.275');
  });

  test('pads latitude to two digits and longitude to three', () {
    expect(formatCoordinates(5.5, -2.5), 'N 05° 30.000 W 002° 30.000');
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
