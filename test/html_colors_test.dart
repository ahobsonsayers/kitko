import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/map/html_colors.dart';
import 'package:kitko/theme/app_theme.dart';

Color _parseHex(String hex) =>
    Color(int.parse('ff${hex.substring(1)}', radix: 16));

Color _textColor(String html) {
  final match = RegExp(
    r'(?<![-a-z])color\s*:\s*(#[0-9a-f]{6})',
    caseSensitive: false,
  ).firstMatch(html)!;
  return _parseHex(match[1]!);
}

List<Color> _allColors(String html) =>
    RegExp(r'#[0-9a-f]{6}')
        .allMatches(html)
        .map((match) => _parseHex(match[0]!))
        .toList();

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final light = la > lb ? la : lb;
  final dark = la > lb ? lb : la;
  return (light + 0.05) / (dark + 0.05);
}

void main() {
  final surface = appColorScheme(Brightness.dark).surface;

  test('dark author colours are lifted to a readable contrast', () {
    final authorColors = [
      ('<h2><font color="darkgreen">A</font></h2>', const Color(0xFF006400)),
      ('<p><span style="color: maroon">B</span></p>', const Color(0xFF800000)),
      ('<p style="color: rgb(128, 0, 0)">C</p>', const Color(0xFF800000)),
      (
        '<p style="color: hsl(0.5turn, 100%, 25%)">D</p>',
        HSLColor.fromAHSL(1, 180, 1, 0.25).toColor(),
      ),
    ];
    final authorHtml = authorColors.map((entry) => entry.$1).join();
    final html = adaptHtmlColorsForDark(
      '$authorHtml<p style="color:#e8e8e8">E</p>',
      surface,
    );
    final colors = _allColors(html);

    expect(colors, hasLength(5));
    for (var i = 0; i < authorColors.length; i++) {
      final authorHsl = HSLColor.fromColor(authorColors[i].$2);
      final adjustedHsl = HSLColor.fromColor(colors[i]);
      expect(adjustedHsl.hue, closeTo(authorHsl.hue, 1));
      expect(adjustedHsl.saturation, closeTo(authorHsl.saturation, 0.02));
      expect(_contrast(colors[i], surface), greaterThanOrEqualTo(4.5));
    }
    expect(html, contains('color:#e8e8e8'));
  });

  test('author backgrounds set the contrast direction', () {
    final darkText = adaptHtmlColorsForDark(
      '<div style="background:#fafafa;color:#000000">A</div>',
      surface,
    );
    expect(darkText, contains('color:#000000'));

    final redText = adaptHtmlColorsForDark(
      '<div style="background-color:#fafafa;color:#ff0000">A</div>',
      surface,
    );
    final color = _textColor(redText);
    expect(
      _contrast(color, const Color(0xFFFAFAFA)),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      color.computeLuminance(),
      lessThan(const Color(0xFFFF0000).computeLuminance()),
    );

    final inherited = adaptHtmlColorsForDark(
      '<div style="color:#800000"><span style="background:#fafafa">A</span>'
      '</div>',
      surface,
    );
    expect(inherited, contains('color: #800000'));

    final fourDigit = adaptHtmlColorsForDark(
      '<div style="background:#ffff;color:#000000">A</div>',
      surface,
    );
    expect(fourDigit, contains('color:#000000'));

    final translucent = adaptHtmlColorsForDark(
      '<span style="color: rgba(255, 255, 255, 0.2)">A</span>',
      surface,
    );
    expect(
      _contrast(_textColor(translucent), surface),
      greaterThanOrEqualTo(4.5),
    );
  });
}
