import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/api/log_code.dart';

void main() {
  test('log ids become the site codes cgeo lists', () {
    expect(logCodeFor(1), 'GL1');
    expect(logCodeFor(67), 'GL43');
    expect(logCodeFor(393), 'GL189');
    expect(logCodeFor(1315), 'GL523');
    expect(logCodeFor(9634), 'GL25A2');
    expect(logCodeFor(13210), 'GL339A');
    expect(logCodeFor(13211), 'GL339B');
    expect(logCodeFor(79340989), 'GL2RB1MN');
    expect(logCodeFor(382548524), 'GLDBMW5X');
  });

  test('a zero id has no code', () {
    expect(logCodeFor(0), '');
  });
}
