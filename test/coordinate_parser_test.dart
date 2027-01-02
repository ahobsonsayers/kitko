import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/api/coordinate_parser.dart';

void main() {
  const epsilon = 1e-6;

  void expectPoint(String text, {required double lat, required double lon}) {
    final point = tryParseCoordinate(text);
    expect(point, isNotNull, reason: text);
    expect(point!.lat, closeTo(lat, epsilon), reason: text);
    expect(point.lon, closeTo(lon, epsilon), reason: text);
  }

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

  test('accepts flexible coordinate forms', () {
    expectPoint('39.853, -81.6045', lat: 39.853, lon: -81.6045);
    expectPoint('39.853 -81.6045', lat: 39.853, lon: -81.6045);
    expectPoint('N 39.853 W 81.6045', lat: 39.853, lon: -81.6045);
    expectPoint('39.853N 81.6045W', lat: 39.853, lon: -81.6045);
    expectPoint('N 39 51.180 W 081 36.270', lat: 39.853, lon: -81.6045);
    expectPoint("N39°51.180' W081°36.270'", lat: 39.853, lon: -81.6045);
    expectPoint(
      'N 39° 51\' 10" W 081° 36\' 16"',
      lat: 39 + 51 / 60 + 10 / 3600,
      lon: -(81 + 36 / 60 + 16 / 3600),
    );
    expectPoint(
      '39 51 10 N 81 36 16 W',
      lat: 39 + 51 / 60 + 10 / 3600,
      lon: -(81 + 36 / 60 + 16 / 3600),
    );
    expectPoint('S 33 51.5 151 12.9 E', lat: -33.858333, lon: 151.215);
    expectPoint('39 51.180 -81 36.270', lat: 39.853, lon: -81.6045);
    expectPoint(
      '39 51 10 -81 36 16',
      lat: 39 + 51 / 60 + 10 / 3600,
      lon: -(81 + 36 / 60 + 16 / 3600),
    );
    expectPoint(
      'N 53 20.5 7 2 E 002 37.7 9 4',
      lat: 53 + 20.572 / 60,
      lon: 2 + 37.794 / 60,
    );
    expectPoint(
      'N 53 20 . 5 7 2 E 002 37 . 7 9 4',
      lat: 53 + 20.572 / 60,
      lon: 2 + 37.794 / 60,
    );
    expectPoint(
      'N 53 20.572 W 002 37. 79 4',
      lat: 53 + 20.572 / 60,
      lon: -(2 + 37.794 / 60),
    );
    expectPoint(
      'N 53 20.572 W 002 37 . 79 4',
      lat: 53 + 20.572 / 60,
      lon: -(2 + 37.794 / 60),
    );
    expectPoint('39 51.180 - 81 36.270', lat: 39.853, lon: -81.6045);
  });

  test('rejects text that is not a coordinate', () {
    for (final text in [
      'somewhere near the tree',
      '51 Main Street',
      'N 91 00.000 W 000 00.000',
      'N 39 60.000 W 000 00.000',
      'N 39 51 60 W 081 36 16',
      'N 39° 51\' 10.8" W 081° 36\' 16.2"',
      'N 39 51 10.8 W 081 36 16.2',
      'N -39.853 W 81.6045',
      'N 39.853 N 81.6045',
      '39.853',
    ]) {
      expect(tryParseCoordinate(text), isNull, reason: text);
    }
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

  test('converts decimal degrees to DDM', () {
    expect(toDdm(51.45451, latitude: true), (
      hemisphere: 'N',
      degrees: 51,
      minutes: 27.271,
    ));
    expect(toDdm(-2.58791, latitude: false), (
      hemisphere: 'W',
      degrees: 2,
      minutes: 35.275,
    ));
    expect(toDdm(51.9999999, latitude: true), (
      hemisphere: 'N',
      degrees: 52,
      minutes: 0.0,
    ));
    expect(toDdm(0.0, latitude: true), (
      hemisphere: 'N',
      degrees: 0,
      minutes: 0.0,
    ));
    expect(toDdm(-0.0, latitude: true), (
      hemisphere: 'S',
      degrees: 0,
      minutes: 0.0,
    ));
    expect(toDdm(-0.0, latitude: false), (
      hemisphere: 'W',
      degrees: 0,
      minutes: 0.0,
    ));
  });
}
