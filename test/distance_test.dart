import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/format/distance.dart';

void main() {
  test('shows metres below a kilometre', () {
    expect(formatDistance(0), '0 m');
    expect(formatDistance(999), '999 m');
    expect(formatDistance(150.4), '150 m');
  });

  test('shows kilometres with one decimal', () {
    expect(formatDistance(1000), '1.0 km');
    expect(formatDistance(1549), '1.5 km');
  });
}
