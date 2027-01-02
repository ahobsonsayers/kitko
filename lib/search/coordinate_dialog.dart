import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/coordinate_parser.dart';

/// Enters coordinates in DDM fields, with hemisphere toggles and clipboard paste.
class CoordinateDialog extends StatefulWidget {
  const CoordinateDialog({super.key, this.initialCentre});

  final ({double lat, double lon})? initialCentre;

  @override
  State<CoordinateDialog> createState() => _CoordinateDialogState();
}

class _CoordinateDialogState extends State<CoordinateDialog> {
  final _latDegrees = TextEditingController();
  final _latMinutes = TextEditingController();
  final _latDecimals = TextEditingController();
  final _lonDegrees = TextEditingController();
  final _lonMinutes = TextEditingController();
  final _lonDecimals = TextEditingController();
  bool _north = true;
  bool _east = false;
  String? _pasteError;

  @override
  void initState() {
    super.initState();
    final centre = widget.initialCentre;
    if (centre != null) {
      _north = centre.lat >= 0;
      _east = centre.lon >= 0;
    }
  }

  @override
  void dispose() {
    _latDegrees.dispose();
    _latMinutes.dispose();
    _latDecimals.dispose();
    _lonDegrees.dispose();
    _lonMinutes.dispose();
    _lonDecimals.dispose();
    super.dispose();
  }

  void _setDdm(
    TextEditingController degrees,
    TextEditingController minutes,
    TextEditingController decimals,
    ({String hemisphere, int degrees, double minutes}) value,
    int degreeWidth,
  ) {
    final wholeMinutes = value.minutes.floor();
    final fraction = ((value.minutes - wholeMinutes) * 1000).round();
    degrees.text = '${value.degrees}'.padLeft(degreeWidth, '0');
    minutes.text = '$wholeMinutes';
    decimals.text = fraction.toString().padLeft(3, '0');
  }

  void _fill(double lat, double lon) {
    final latDdm = toDdm(lat, latitude: true);
    final lonDdm = toDdm(lon, latitude: false);
    _setDdm(_latDegrees, _latMinutes, _latDecimals, latDdm, 2);
    _setDdm(_lonDegrees, _lonMinutes, _lonDecimals, lonDdm, 3);
    _north = latDdm.hemisphere == 'N';
    _east = lonDdm.hemisphere == 'E';
  }

  Future<void> _paste() async {
    String? text;
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      text = data?.text;
    } on Object {
      text = null;
    }
    final point = text == null ? null : tryParseCoordinate(text);
    if (!mounted) return;
    if (point == null) {
      setState(
        () => _pasteError = 'Text in clipboard is not valid coordinates',
      );
      return;
    }
    setState(() {
      _fill(point.lat, point.lon);
      _pasteError = null;
    });
  }

  static final _decimalsPattern = RegExp(r'^\d{1,3}$');

  ({String? error, double? value}) _parseComponent(
    String degreeText,
    String minuteText,
    String decimalText, {
    required bool latitude,
  }) {
    final name = latitude ? 'Latitude' : 'Longitude';
    final limit = latitude ? 90 : 180;
    final minute = minuteText.trim();
    final decimal = decimalText.trim();
    int? minutes;
    if (minute.isNotEmpty) {
      minutes = int.tryParse(minute);
      if (minutes == null || minutes < 0 || minutes > 59) {
        return (error: '$name minutes must be 0 to 59', value: null);
      }
    }
    double? decimals;
    if (decimal.isNotEmpty) {
      if (!_decimalsPattern.hasMatch(decimal)) {
        return (error: '$name decimals must be 0 to 3 digits', value: null);
      }
      decimals = int.parse(decimal.padRight(3, '0')) / 1000;
    }
    final degree = degreeText.trim();
    if (degree.isEmpty) return (error: null, value: null);
    final degrees = int.tryParse(degree);
    if (degrees == null || degrees < 0 || degrees > limit) {
      return (error: '$name degrees must be 0 to $limit', value: null);
    }
    final value = degrees + ((minutes ?? 0) + (decimals ?? 0)) / 60;
    if (value > limit) {
      return (error: '$name degrees must be 0 to $limit', value: null);
    }
    return (error: null, value: value);
  }

  String? get _validationError =>
      _parseComponent(
        _latDegrees.text,
        _latMinutes.text,
        _latDecimals.text,
        latitude: true,
      ).error ??
      _parseComponent(
        _lonDegrees.text,
        _lonMinutes.text,
        _lonDecimals.text,
        latitude: false,
      ).error;

  String? get _error => _pasteError ?? _validationError;

  ({double lat, double lon})? get _point {
    final lat = _parseComponent(
      _latDegrees.text,
      _latMinutes.text,
      _latDecimals.text,
      latitude: true,
    ).value;
    final lon = _parseComponent(
      _lonDegrees.text,
      _lonMinutes.text,
      _lonDecimals.text,
      latitude: false,
    ).value;
    if (lat == null || lon == null) return null;
    return (lat: _north ? lat : -lat, lon: _east ? lon : -lon);
  }

  bool get _valid => _point != null;

  void _edited() {
    setState(() => _pasteError = null);
  }

  void _submit() {
    final point = _point;
    if (point == null) return;
    Navigator.of(context).pop(point);
  }

  Widget _ddmField({
    required Key key,
    required TextEditingController controller,
    required String label,
    ValueChanged<String>? onSubmitted,
  }) {
    final theme = Theme.of(context);
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(4),
      borderSide: BorderSide(color: theme.colorScheme.outlineVariant),
    );
    return Expanded(
      child: TextField(
        key: key,
        controller: controller,
        textAlign: TextAlign.center,
        keyboardType: TextInputType.number,
        textInputAction: TextInputAction.next,
        onChanged: (_) => _edited(),
        onSubmitted: onSubmitted,
        decoration: InputDecoration(
          labelText: label,
          labelStyle: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
          floatingLabelStyle: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
          floatingLabelBehavior: FloatingLabelBehavior.always,
          isDense: true,
          border: border,
          enabledBorder: border,
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(4),
            borderSide: BorderSide(
              color: theme.colorScheme.primary,
              width: 1.5,
            ),
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 4,
            vertical: 10,
          ),
        ),
      ),
    );
  }

  Widget _symbolGap(String? value, ThemeData theme) {
    Widget? child;
    if (value != null) {
      child = Transform.translate(
        offset: value == '.' ? const Offset(0, 2) : const Offset(0, -6),
        child: Text(value, style: theme.textTheme.titleMedium),
      );
    }
    return SizedBox(
      width: 12,
      child: child == null ? null : Center(child: child),
    );
  }

  Widget _row({
    required bool latitude,
    required Key toggleKey,
    required String hemisphere,
    required VoidCallback onToggle,
    required Key degreesKey,
    required TextEditingController degrees,
    required Key minutesKey,
    required TextEditingController minutes,
    required Key decimalsKey,
    required TextEditingController decimals,
  }) {
    final name = latitude ? 'latitude' : 'longitude';
    final theme = Theme.of(context);
    return Row(
      children: [
        Tooltip(
          message: 'Switch $name hemisphere',
          excludeFromSemantics: true,
          child: SizedBox(
            width: 56,
            height: 56,
            child: OutlinedButton(
              key: toggleKey,
              onPressed: onToggle,
              style: OutlinedButton.styleFrom(
                padding: EdgeInsets.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: Semantics(
                label: 'Switch $name hemisphere, currently $hemisphere',
                child: ExcludeSemantics(child: Text(hemisphere)),
              ),
            ),
          ),
        ),
        _symbolGap(null, theme),
        _ddmField(key: degreesKey, controller: degrees, label: 'Degrees'),
        _symbolGap('°', theme),
        _ddmField(key: minutesKey, controller: minutes, label: 'Minutes'),
        _symbolGap('.', theme),
        _ddmField(
          key: decimalsKey,
          controller: decimals,
          label: 'Decimals',
          onSubmitted: (_) => _submit(),
        ),
        _symbolGap("'", theme),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      title: const Text('Coordinates'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Latitude', style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            _row(
              latitude: true,
              toggleKey: const ValueKey('lat-hemisphere-toggle'),
              hemisphere: _north ? 'N' : 'S',
              onToggle: () => setState(() => _north = !_north),
              degreesKey: const ValueKey('lat-degrees'),
              degrees: _latDegrees,
              minutesKey: const ValueKey('lat-minutes'),
              minutes: _latMinutes,
              decimalsKey: const ValueKey('lat-decimals'),
              decimals: _latDecimals,
            ),
            const SizedBox(height: 10),
            Text('Longitude', style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            _row(
              latitude: false,
              toggleKey: const ValueKey('lon-hemisphere-toggle'),
              hemisphere: _east ? 'E' : 'W',
              onToggle: () => setState(() => _east = !_east),
              degreesKey: const ValueKey('lon-degrees'),
              degrees: _lonDegrees,
              minutesKey: const ValueKey('lon-minutes'),
              minutes: _lonMinutes,
              decimalsKey: const ValueKey('lon-decimals'),
              decimals: _lonDecimals,
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              key: const ValueKey('coordinate-paste'),
              onPressed: _paste,
              icon: const Icon(Icons.content_paste),
              label: const Text('Paste from clipboard'),
            ),
            if (_error case final error?) ...[
              const SizedBox(height: 8),
              Text(
                error,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('coordinate-confirm'),
          onPressed: _valid ? _submit : null,
          child: const Text('Show on map'),
        ),
      ],
    );
  }
}
