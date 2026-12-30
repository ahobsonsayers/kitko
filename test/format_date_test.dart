import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/format/date.dart';

void main() {
  test('a date is zero padded in the order it is asked for', () {
    expect(formatDate(DateTime(2001, 1, 1), dayFirst: true), '01/01/2001');
    expect(formatDate(DateTime(2026, 11, 20), dayFirst: true), '20/11/2026');
    expect(formatDate(DateTime(2026, 11, 20), dayFirst: false), '11/20/2026');
  });

  testWidgets('a GB device writes the day first', (tester) async {
    tester.binding.platformDispatcher.localeTestValue = const Locale(
      'en',
      'GB',
    );
    addTearDown(tester.binding.platformDispatcher.clearLocaleTestValue);

    expect(formatDate(DateTime(2026, 11, 20)), '20/11/2026');
    expect(formatSiteDate('11/20/2026'), '20/11/2026');
    expect(formatSiteDate('Nov 20, 2026'), '20/11/2026');
    expect(formatSiteDate('2001-01-01'), '01/01/2001');
    expect(formatSiteDate('03/05/2026', format: 'MM/dd/yyyy'), '05/03/2026');
    expect(formatSiteDate('05.03.2026', format: 'dd.MM.yyyy'), '05/03/2026');
  });

  testWidgets('a US device writes the month first', (tester) async {
    tester.binding.platformDispatcher.localeTestValue = const Locale(
      'en',
      'US',
    );
    addTearDown(tester.binding.platformDispatcher.clearLocaleTestValue);

    expect(formatDate(DateTime(2026, 11, 20)), '11/20/2026');
    expect(formatSiteDate('20/11/2026'), '11/20/2026');
  });

  test('text that is not a date is left alone', () {
    expect(formatSiteDate('not a date'), 'not a date');
    expect(formatSiteDate(''), '');
  });
}
