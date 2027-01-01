import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/cache.dart';
import '../api/trackable.dart';

/// A code entry dialog that validates a GC or TB code before popping.
///
/// The prefix may be typed or omitted. It stays visible in the field and
/// switches the toggle to match. Suffix-only input uses the toggle.
class CodeDialog extends StatefulWidget {
  const CodeDialog({super.key});

  @override
  State<CodeDialog> createState() => _CodeDialogState();
}

class _CodeDialogState extends State<CodeDialog> {
  final _controller = TextEditingController();
  bool _geocache = true;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String get _raw => _controller.text.trim().toUpperCase();

  ({String prefix, String suffix})? get _parts {
    final raw = _raw;
    if (raw.isEmpty) return null;
    final hasPrefix = raw.startsWith('GC') || raw.startsWith('TB');
    final prefix = hasPrefix ? raw.substring(0, 2) : (_geocache ? 'GC' : 'TB');
    final suffix = hasPrefix ? raw.substring(2) : raw;
    if (suffix.isEmpty) return null;
    final probe = '$prefix$suffix';
    final valid = prefix == 'GC' ? isGcCode(probe) : isTrackableCode(probe);
    if (!valid) return null;
    return (prefix: prefix, suffix: suffix);
  }

  bool get _valid => _parts != null;

  void _onChanged(String value) {
    final upper = value.trim().toUpperCase();
    setState(() {
      if (upper.startsWith('GC')) {
        _geocache = true;
      } else if (upper.startsWith('TB')) {
        _geocache = false;
      }
    });
  }

  void _toggle() {
    final raw = _controller.text.trim();
    final upper = raw.toUpperCase();
    final hasPrefix = upper.startsWith('GC') || upper.startsWith('TB');
    setState(() {
      _geocache = !_geocache;
      if (raw.isNotEmpty && hasPrefix) {
        final next = '${_geocache ? 'GC' : 'TB'}${raw.substring(2)}';
        _controller.value = TextEditingValue(
          text: next,
          selection: TextSelection.collapsed(offset: next.length),
        );
      }
    });
  }

  void _submit() {
    final parts = _parts;
    if (parts == null) return;
    Navigator.of(context).pop('${parts.prefix}${parts.suffix}');
  }

  Future<void> _paste() async {
    String? text;
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      text = data?.text;
    } on Object {
      text = null;
    }
    if (!mounted) return;
    final code = text?.trim().toUpperCase();
    if (code == null || code.isEmpty) return;
    _controller.value = TextEditingValue(
      text: code,
      selection: TextSelection.collapsed(offset: code.length),
    );
    _onChanged(code);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final showError = _raw.isNotEmpty && !_valid;
    final prefix = _geocache ? 'GC' : 'TB';
    return AlertDialog(
      title: const Text('Code'),
      content: SizedBox(
        width: 360,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Tooltip(
              message: 'Switch between GC and TB',
              excludeFromSemantics: true,
              child: OutlinedButton(
                key: const ValueKey('code-kind-toggle'),
                onPressed: _toggle,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 56),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  textStyle: theme.textTheme.titleMedium,
                ),
                child: Semantics(
                  label: 'Change code type, currently $prefix',
                  child: ExcludeSemantics(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(prefix),
                        const SizedBox(width: 4),
                        const Icon(Icons.swap_horiz, size: 16),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                key: const ValueKey('code-field'),
                controller: _controller,
                autofocus: true,
                textCapitalization: TextCapitalization.characters,
                textInputAction: TextInputAction.go,
                onChanged: _onChanged,
                onSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  labelText: 'GC or TB code',
                  helperText: showError ? null : 'Prefix optional',
                  errorText: showError ? 'Enter a valid GC or TB code' : null,
                  suffixIcon: IconButton(
                    key: const ValueKey('code-paste'),
                    tooltip: 'Paste from clipboard',
                    onPressed: _paste,
                    icon: const Icon(Icons.content_paste),
                  ),
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('code-confirm'),
          onPressed: _valid ? _submit : null,
          child: const Text('Find'),
        ),
      ],
    );
  }
}
