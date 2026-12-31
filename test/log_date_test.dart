import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/format/log_date.dart';

void main() {
  test('an ISO day parses', () {
    expect(parseLogVisited('2026-03-05', dayFirst: true), DateTime(2026, 3, 5));
  });

  test('slashes follow the day-first flag when ambiguous', () {
    expect(parseLogVisited('05/03/2026', dayFirst: true), DateTime(2026, 3, 5));
    expect(
      parseLogVisited('05/03/2026', dayFirst: false),
      DateTime(2026, 5, 3),
    );
  });

  test('the account format decides an ambiguous or dotted date', () {
    expect(
      parseLogVisited('03/05/2026', dayFirst: true, format: 'MM/dd/yyyy'),
      DateTime(2026, 3, 5),
    );
    expect(
      parseLogVisited('03/05/2026', dayFirst: false, format: 'dd/MM/yyyy'),
      DateTime(2026, 5, 3),
    );
    expect(
      parseLogVisited('05.03.2026', dayFirst: false, format: 'dd.MM.yyyy'),
      DateTime(2026, 3, 5),
    );
  });

  test('a day above twelve decides on its own', () {
    expect(
      parseLogVisited('28/02/2026', dayFirst: false),
      DateTime(2026, 2, 28),
    );
    expect(
      parseLogVisited('02/28/2026', dayFirst: true),
      DateTime(2026, 2, 28),
    );
  });

  test('a month word parses in either order', () {
    expect(parseLogVisited('5 Mar 2026', dayFirst: true), DateTime(2026, 3, 5));
    expect(
      parseLogVisited('5 March 2026', dayFirst: true),
      DateTime(2026, 3, 5),
    );
    expect(
      parseLogVisited('Mar 5, 2026', dayFirst: false),
      DateTime(2026, 3, 5),
    );
  });

  test('a month word too short to name a month is null', () {
    expect(parseLogVisited('5 Ma 2026', dayFirst: true), isNull);
  });

  test('nonsense is null', () {
    expect(parseLogVisited('not a date', dayFirst: true), isNull);
    expect(parseLogVisited('', dayFirst: true), isNull);
    expect(parseLogVisited('31/02/2026', dayFirst: true), isNull);
  });
}
