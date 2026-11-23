import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/api/coordinate_parser.dart';

void main() {
  const epsilon = 1e-6;

  test('parses north/west degrees and decimal minutes', () {
    final point = parseGcCoordinate('N 39° 51.180 W 081° 36.270');

    expect(point.lat, closeTo(39.853, epsilon));
    expect(point.lon, closeTo(-81.6045, epsilon));
  });

  test('parses south/east with primes', () {
    final point = parseGcCoordinate("S 33° 51.500' E 151° 12.900'");

    expect(point.lat, closeTo(-33.858333, epsilon));
    expect(point.lon, closeTo(151.215, epsilon));
  });

  test('parses decimal degrees', () {
    final point = parseGcCoordinate('39.853, -81.6045');

    expect(point.lat, closeTo(39.853, epsilon));
    expect(point.lon, closeTo(-81.6045, epsilon));
  });

  test('rejects text that is not a coordinate', () {
    expect(
      () => parseGcCoordinate('somewhere near the tree'),
      throwsFormatException,
    );
  });

  test('rejects out-of-range values', () {
    expect(
      () => parseGcCoordinate('N 91° 00.000 W 000° 00.000'),
      throwsFormatException,
    );
    expect(
      () => parseGcCoordinate('N 39° 60.000 W 000° 00.000'),
      throwsFormatException,
    );
  });
}
