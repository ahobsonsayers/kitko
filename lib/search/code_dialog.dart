import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/cache.dart';
import '../api/trackable.dart';

final _whitespace = RegExp(r'\s+');

/// A code entry dialog that validates a GC or TB code before popping.
///
/// The type dropdown picks Geocache (GC) or Trackable (TB). The matching
/// prefix is part of the code text and cannot be removed.
class CodeDialog extends StatefulWidget {
  const CodeDialog({super.key});

  @override
  State<CodeDialog> createState() => _CodeDialogState();
}

class _CodeDialogState extends State<CodeDialog> {
  final _controller = TextEditingController.fromValue(
    const TextEditingValue(
      text: 'GC',
      selection: TextSelection.collapsed(offset: 2),
    ),
  );
  bool _geocache = true;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String get _prefix => _geocache ? 'GC' : 'TB';

  String get _suffix {
    final text = _controller.text;
    final suffix = text.startsWith(_prefix)
        ? text.substring(_prefix.length)
        : text;
    return suffix.trim().toUpperCase();
  }

  bool get _valid {
    final suffix = _suffix;
    if (suffix.isEmpty) return false;
    final code = '$_prefix$suffix';
    return _geocache ? isGcCode(code) : isTrackableCode(code);
  }

  void _selectKind(String kind) {
    final geocache = kind == 'GC';
    if (geocache == _geocache) return;
    final text = _controller.text;
    final suffix = text.startsWith(_prefix) ? text.substring(2) : text;
    _setCode(geocache, suffix);
  }

  void _setCode(bool geocache, String suffix) {
    final next = '${geocache ? 'GC' : 'TB'}$suffix';
    setState(() {
      _geocache = geocache;
      _controller.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: next.length),
      );
    });
  }

  void _submit() {
    if (!_valid) return;
    Navigator.of(context).pop('$_prefix$_suffix');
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
    final code = text?.toUpperCase().replaceAll(_whitespace, '');
    if (code == null || code.isEmpty) return;
    var geocache = _geocache;
    var suffix = code;
    if (code.startsWith('GC')) {
      geocache = true;
      suffix = code.substring(2);
    } else if (code.startsWith('TB')) {
      geocache = false;
      suffix = code.substring(2);
    }
    _setCode(geocache, suffix);
  }

  void _syncKind() {
    final text = _controller.text;
    setState(() {
      if (text.startsWith('GC')) {
        _geocache = true;
      } else if (text.startsWith('TB')) {
        _geocache = false;
      }
    });
  }

  Widget _kindPicker(ThemeData theme) {
    return LayoutBuilder(
      builder: (context, constraints) => InputDecorator(
        key: const ValueKey('code-kind-toggle'),
        decoration: const InputDecoration(
          labelText: 'Type',
          border: OutlineInputBorder(),
          contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        ),
        child: MenuAnchor(
          style: MenuStyle(
            alignment: AlignmentDirectional.bottomStart,
            fixedSize: WidgetStatePropertyAll(
              Size.fromWidth(constraints.maxWidth),
            ),
          ),
          menuChildren: [
            MenuItemButton(
              onPressed: () => _selectKind('GC'),
              child: const Text('Geocache'),
            ),
            MenuItemButton(
              onPressed: () => _selectKind('TB'),
              child: const Text('Trackable'),
            ),
          ],
          builder: (context, controller, _) => InkWell(
            onTap: () {
              if (controller.isOpen) {
                controller.close();
              } else {
                controller.open();
              }
            },
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _geocache ? 'Geocache' : 'Trackable',
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                ),
                const Icon(Icons.arrow_drop_down, size: 22),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final prefix = _prefix;
    final showError = _suffix.isNotEmpty && !_valid;
    return AlertDialog(
      title: const Text('Code'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _kindPicker(theme),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('code-field'),
              controller: _controller,
              autofocus: true,
              inputFormatters: [_LockedPrefixFormatter(prefix)],
              textCapitalization: TextCapitalization.characters,
              textInputAction: TextInputAction.go,
              onChanged: (_) => _syncKind(),
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                labelText: 'Code',
                floatingLabelBehavior: FloatingLabelBehavior.always,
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

/// Keeps the GC/TB prefix in the text as protected leading characters.
class _LockedPrefixFormatter extends TextInputFormatter {
  const _LockedPrefixFormatter(this.prefix);

  final String prefix;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final old = oldValue.text.startsWith(prefix)
        ? oldValue
        : TextEditingValue(
            text: prefix,
            selection: TextSelection.collapsed(offset: prefix.length),
          );
    var incoming = newValue;
    final compact = incoming.text.replaceAll(_whitespace, '');
    if (compact != incoming.text) {
      final end = incoming.selection.isValid
          ? incoming.selection.end.clamp(0, incoming.text.length)
          : incoming.text.length;
      final offset = incoming.text
          .substring(0, end)
          .replaceAll(_whitespace, '')
          .length;
      incoming = TextEditingValue(
        text: compact,
        selection: TextSelection.collapsed(offset: offset),
      );
    }
    final selection = old.selection;
    if (selection.isValid) {
      final selectedLength = selection.end - selection.start;
      final insertedLength =
          incoming.text.length - old.text.length + selectedLength;
      if (insertedLength > 1) {
        final start = selection.start.clamp(0, incoming.text.length);
        final end = (start + insertedLength).clamp(start, incoming.text.length);
        final inserted = incoming.text.substring(start, end).toUpperCase();
        final pastedPrefix = inserted.startsWith('GC')
            ? 'GC'
            : inserted.startsWith('TB')
            ? 'TB'
            : null;
        final targetPrefix = pastedPrefix ?? prefix;
        final suffix = pastedPrefix == null ? inserted : inserted.substring(2);
        final beforePrefix = start < prefix.length;
        final before = beforePrefix
            ? ''
            : old.text.substring(
                prefix.length,
                start.clamp(prefix.length, old.text.length),
              );
        final tailStart = selection.end.clamp(prefix.length, old.text.length);
        final tail = old.text.substring(tailStart);
        final text = '$targetPrefix$before$suffix$tail';
        final offset = targetPrefix.length + before.length + suffix.length;
        return TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(
            offset: offset.clamp(0, text.length),
          ),
        );
      }
    }
    if (incoming.text.startsWith(prefix)) return incoming;
    if (selection.isValid &&
        selection.start == 0 &&
        selection.end >= prefix.length) {
      final text = '$prefix${incoming.text}';
      return TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }
    return old;
  }
}
