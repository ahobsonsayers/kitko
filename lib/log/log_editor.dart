import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_quill_delta_from_html/flutter_quill_delta_from_html.dart';
import 'package:vsc_quill_delta_to_html/vsc_quill_delta_to_html.dart';

/// A log's HTML as one plain line, for lists and for matching.
String plainLogText(String html) => html
    .replaceAll(RegExp('<[^>]*>'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// The site's HTML as editor content, so an edit opens with the original text.
///
/// A tag the converter cannot read falls back to the plain text, never to an
/// empty editor that would save over the log.
List<Map<String, dynamic>> logDeltaJsonFromHtml(String html) {
  final List<Map<String, dynamic>> json;
  try {
    json = HtmlToDelta().convert(html).toJson();
  } on Object {
    return [
      {'insert': '${plainLogText(html)}\n'},
    ];
  }
  // A log with no text is legal, and quill refuses an empty document.
  return json.isEmpty
      ? [
          {'insert': '\n'},
        ]
      : json;
}

/// The site's log text: the editor's Delta as HTML.
String logHtmlFrom(QuillController controller) {
  final ops = controller.document.toDelta().toJson();
  return QuillDeltaToHtmlConverter(
    List<Map<String, dynamic>>.from(ops),
    ConverterOptions.forEmail(),
  ).convert();
}

/// The log text as the site's editor offers it: a formatting row over an
/// outlined editor.
class LogEditor extends StatefulWidget {
  const LogEditor({
    super.key,
    required this.controller,
    this.enabled = true,
    this.onChanged,
    this.placeholder = 'Tell your story',
  });

  final QuillController controller;
  final bool enabled;
  final VoidCallback? onChanged;

  /// The quiet line an empty editor shows.
  final String placeholder;

  @override
  LogEditorState createState() => LogEditorState();
}

class LogEditorState extends State<LogEditor> with WidgetsBindingObserver {
  final _focus = FocusNode();

  bool get hasFocus => _focus.hasFocus;

  void requestFocus() => _focus.requestFocus();

  void _notify() => widget.onChanged?.call();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.controller.readOnly = !widget.enabled;
    widget.controller.addListener(_notify);
    _focus.addListener(_scheduleReveal);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _focus.removeListener(_scheduleReveal);
    widget.controller.removeListener(_notify);
    _focus.dispose();
    super.dispose();
  }

  @override
  void didChangeMetrics() => _scheduleReveal();

  /// Keeps the whole composer above the keyboard and its action bar.
  void _scheduleReveal() {
    if (!_focus.hasFocus) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_focus.hasFocus) return;
      unawaited(
        Scrollable.ensureVisible(
          context,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
        ),
      );
    });
  }

  @override
  void didUpdateWidget(covariant LogEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_notify);
      widget.controller.addListener(_notify);
    }
    widget.controller.readOnly = !widget.enabled;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final border = theme.colorScheme.outlineVariant;
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border.all(color: border),
        borderRadius: BorderRadius.circular(12),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final attribute in const [
                  Attribute.bold,
                  Attribute.italic,
                  Attribute.underline,
                  Attribute.strikeThrough,
                  Attribute.ul,
                  Attribute.ol,
                ])
                  QuillToolbarToggleStyleButton(
                    controller: widget.controller,
                    attribute: attribute,
                  ),
                QuillToolbarLinkStyleButton(controller: widget.controller),
              ],
            ),
          ),
          Divider(height: 1, color: border),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 180),
            child: Stack(
              children: [
                QuillEditor.basic(
                  controller: widget.controller,
                  focusNode: _focus,
                  config: const QuillEditorConfig(
                    padding: EdgeInsets.all(16),
                    scrollable: false,
                    expands: false,
                  ),
                ),
                AnimatedBuilder(
                  animation: widget.controller,
                  builder: (context, _) {
                    if (!widget.controller.document.isEmpty()) {
                      return const SizedBox.shrink();
                    }
                    return Padding(
                      padding: const EdgeInsets.all(16),
                      child: Align(
                        alignment: Alignment.topLeft,
                        child: IgnorePointer(
                          child: Text(
                            widget.placeholder,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
