import 'dart:math' as math;

import 'package:csslib/parser.dart' as css;
import 'package:csslib/visitor.dart' as css;
import 'package:flutter/painting.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

const _minContrast = 4.5;

/// Rewrites author text colours in [html] so each one meets WCAG AA contrast
/// against the surface behind it.
String adaptHtmlColorsForDark(String html, Color surface) {
  final fragment = html_parser.parseFragment(html);
  adaptHtmlFragmentColors(fragment, surface);
  return fragment.outerHtml;
}

void adaptHtmlFragmentColors(dom.Node root, Color surface) {
  for (final child in root.children) {
    _adaptElement(child, surface, null);
  }
}

void _adaptElement(
  dom.Element element,
  Color inheritedBackground,
  Color? inheritedForeground,
) {
  var background = inheritedBackground;
  Color? declaredForeground;
  for (final declaration in element.styles) {
    switch (declaration.property.toLowerCase()) {
      case 'background-color':
        final color = _parseColor(declaration.value);
        if (color != null) background = Color.alphaBlend(color, background);
      case 'background':
        for (final value in declaration.values) {
          final color = _parseColor(value);
          if (color != null) {
            background = Color.alphaBlend(color, background);
            break;
          }
        }
      case 'color':
        declaredForeground = _parseColor(declaration.value);
    }
  }

  final style = element.attributes['style'];
  if (style != null && declaredForeground != null) {
    final adjusted = _readable(declaredForeground, background);
    if (adjusted != declaredForeground) {
      element.attributes['style'] = _replaceColor(style, adjusted);
    }
  }

  Color? fontForeground;
  if (element.localName == 'font') {
    final parsed = _parseColorString(element.attributes['color']);
    if (parsed != null) {
      fontForeground = parsed;
      final adjusted = _readable(parsed, background);
      if (adjusted != parsed) {
        element.attributes['color'] = _format(adjusted);
      }
    }
  }

  final foreground =
      declaredForeground ?? fontForeground ?? inheritedForeground;
  if (declaredForeground == null &&
      fontForeground == null &&
      inheritedForeground != null &&
      background != inheritedBackground) {
    final adjusted = _readable(inheritedForeground, background);
    element.attributes['style'] = _setColor(style, adjusted);
  }

  for (final child in element.children) {
    _adaptElement(child, background, foreground);
  }
}

String _setColor(String? style, Color color) {
  final entry = 'color: ${_format(color)}';
  if (style == null || style.trim().isEmpty) return entry;
  final trimmed = style.trimRight();
  return trimmed.endsWith(';') ? '$trimmed $entry' : '$trimmed; $entry';
}

String _replaceColor(String style, Color color) {
  final replacement = _format(color);
  return style.replaceAllMapped(
    RegExp(r'((?:^|;)\s*color\s*:\s*)([^;]*)', caseSensitive: false),
    (match) {
      final important = match[2]!.toLowerCase().contains('!important')
          ? ' !important'
          : '';
      return '${match[1]}$replacement$important';
    },
  );
}

Color _readable(Color color, Color background) {
  if (color.a == 0) return color;
  final flat = Color.alphaBlend(color, background);
  if (_contrast(flat, background) >= _minContrast) return color;

  final hsl = HSLColor.fromColor(flat);
  final lighten =
      _contrast(const Color(0xFFFFFFFF), background) >=
      _contrast(const Color(0xFF000000), background);
  var low = lighten ? hsl.lightness : 0.0;
  var high = lighten ? 1.0 : hsl.lightness;
  for (var i = 0; i < 12; i++) {
    final mid = (low + high) / 2;
    final candidate = hsl.withLightness(mid).toColor();
    final passes = _contrast(candidate, background) >= _minContrast;
    if (passes == lighten) {
      high = mid;
    } else {
      low = mid;
    }
  }
  return hsl.withLightness(lighten ? high : low).toColor();
}

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final light = la > lb ? la : lb;
  final dark = la > lb ? lb : la;
  return (light + 0.05) / (dark + 0.05);
}

String _format(Color color) {
  final argb = color.toARGB32();
  final r = (argb >> 16) & 0xff;
  final g = (argb >> 8) & 0xff;
  final b = argb & 0xff;
  final a = (argb >> 24) & 0xff;
  String two(int value) => value.toRadixString(16).padLeft(2, '0');
  if (a == 0xff) return '#${two(r)}${two(g)}${two(b)}';
  return 'rgba($r,$g,$b,${(a / 255).toStringAsFixed(3)})';
}

Color? _parseColorString(String? value) {
  if (value == null) return null;
  final declarations = css.parse('*{color: $value;}').collectDeclarations();
  if (declarations.isEmpty) return null;
  return _parseColor(declarations.first.value);
}

Color? _parseColor(css.Expression? expression) {
  if (expression is css.HexColorTerm) return _parseHex(expression.text);
  if (expression is css.FunctionTerm) return _parseFunction(expression);
  return null;
}

Color? _parseHex(String raw) {
  var hex = raw.trim().toLowerCase();
  if (hex.startsWith('#')) hex = hex.substring(1);
  if (hex.length == 2) {
    hex = hex.split('').map((char) => '$char$char$char$char').join();
  } else if (hex.length == 3 || hex.length == 4) {
    hex = hex.split('').map((char) => '$char$char').join();
  }
  if (hex.length == 6) {
    hex = 'ff$hex';
  } else if (hex.length == 8) {
    // CSS puts alpha last; Flutter's ARGB value puts it first.
    hex = '${hex.substring(6)}${hex.substring(0, 6)}';
  }
  final value = int.tryParse(hex, radix: 16);
  return value == null ? null : Color(value);
}

Color? _parseFunction(css.FunctionTerm function) {
  final params = function.params;
  if (params.length < 3) return null;

  switch (function.text.toLowerCase()) {
    case 'rgb':
    case 'rgba':
      int? channel(css.Expression value) {
        final scaled = _scaled(value);
        return scaled?.round().clamp(0, 255);
      }

      final r = channel(params[0]);
      final g = channel(params[1]);
      final b = channel(params[2]);
      final a = params.length >= 4 ? _unit(params[3]) : 1.0;
      if (r == null || g == null || b == null || a == null) return null;
      return Color.fromARGB((a.clamp(0, 1) * 255).round(), r, g, b);
    case 'hsl':
    case 'hsla':
      double? hue(css.Expression value) {
        if (value is! css.AngleTerm) return _unit(value);
        final angle = value.angle.toDouble();
        return switch (value.unit) {
          css.TokenKind.UNIT_ANGLE_RAD => angle * 180 / math.pi,
          css.TokenKind.UNIT_ANGLE_GRAD => angle * 0.9,
          css.TokenKind.UNIT_ANGLE_TURN => angle * 360,
          _ => angle,
        };
      }

      final h = hue(params[0]);
      final s = _unit(params[1]);
      final l = _unit(params[2]);
      final a = params.length >= 4 ? _unit(params[3]) : 1.0;
      if (h == null || s == null || l == null || a == null) return null;
      return HSLColor.fromAHSL(
        a.clamp(0, 1),
        ((h % 360) + 360) % 360,
        s.clamp(0, 1),
        l.clamp(0, 1),
      ).toColor();
  }
  return null;
}

/// A number as written, or a percentage of 255.
double? _scaled(css.Expression value) {
  if (value is css.PercentageTerm) return value.valueAsDouble * 255;
  return _unit(value);
}

/// A number as written, or a percentage as its 0..1 fraction.
double? _unit(css.Expression value) {
  if (value is css.NumberTerm) return value.number.toDouble();
  if (value is css.PercentageTerm) return value.valueAsDouble;
  return null;
}
