import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_quill_delta_from_html/flutter_quill_delta_from_html.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:kitko/api/cache_page_parser.dart';
import 'package:markdown_quill/markdown_quill.dart';

const _htmlTags = [
  'a',
  'abbr',
  'acronym',
  'address',
  'applet',
  'area',
  'article',
  'aside',
  'audio',
  'b',
  'base',
  'basefont',
  'bdi',
  'bdo',
  'bgsound',
  'big',
  'blink',
  'blockquote',
  'body',
  'br',
  'button',
  'canvas',
  'caption',
  'center',
  'cite',
  'code',
  'col',
  'colgroup',
  'data',
  'datalist',
  'dd',
  'del',
  'details',
  'dfn',
  'dialog',
  'dir',
  'div',
  'dl',
  'dt',
  'em',
  'embed',
  'fieldset',
  'figcaption',
  'figure',
  'font',
  'footer',
  'form',
  'frame',
  'frameset',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'head',
  'header',
  'hgroup',
  'hr',
  'html',
  'i',
  'iframe',
  'img',
  'input',
  'ins',
  'kbd',
  'label',
  'legend',
  'li',
  'link',
  'main',
  'map',
  'mark',
  'marquee',
  'math',
  'menu',
  'meta',
  'meter',
  'nav',
  'nobr',
  'noembed',
  'noframes',
  'noscript',
  'object',
  'ol',
  'optgroup',
  'option',
  'output',
  'p',
  'param',
  'picture',
  'plaintext',
  'pre',
  'progress',
  'q',
  'rb',
  'rp',
  'rt',
  'rtc',
  'ruby',
  's',
  'samp',
  'script',
  'search',
  'section',
  'select',
  'slot',
  'small',
  'source',
  'spacer',
  'span',
  'strike',
  'strong',
  'style',
  'sub',
  'summary',
  'sup',
  'svg',
  'table',
  'tbody',
  'td',
  'template',
  'textarea',
  'tfoot',
  'th',
  'thead',
  'time',
  'title',
  'tr',
  'track',
  'tt',
  'u',
  'ul',
  'var',
  'video',
  'wbr',
  'xmp',
];

final _knownHtmlTags = _htmlTags.toSet();

const _blockTags = {'p', 'div', 'li', 'ul', 'ol', 'blockquote', 'pre', 'code'};

const _blockContainers = {
  'address',
  'article',
  'aside',
  'center',
  'dd',
  'details',
  'dialog',
  'dir',
  'dl',
  'dt',
  'fieldset',
  'figcaption',
  'figure',
  'footer',
  'form',
  'header',
  'hgroup',
  'main',
  'menu',
  'nav',
  'search',
  'section',
  'summary',
};

final _headingTag = RegExp(r'^h[1-6]$');

final _htmlComment = RegExp(r'<!--[\s\S]*?-->');
final _htmlDeclaration = RegExp(r'<![^>]*>');
final _htmlTag = RegExp(
  r'''</?[A-Za-z][A-Za-z0-9:-]*(?:\s+(?:(?:[A-Za-z_:][-A-Za-z0-9_:.]*\s*=\s*(?:"[^"]*"|'[^']*'|[^\s"'=<>`]+))|(?:disabled|checked|selected|hidden|readonly|multiple|required|open|nowrap|noshade|compact|defer|async|controls|autoplay|loop|muted|playsinline|reversed|ismap|novalidate|formnovalidate|itemscope|default|inert|allowfullscreen|autofocus|nomodule|download|popover|allowpaymentrequest|disablepictureinpicture|disableremoteplayback)))*\s*/?>''',
  caseSensitive: false,
);

/// Drops real markup while keeping codes and comparisons that look like tags.
String _stripHtmlTags(String text) {
  final cleaned = text
      .replaceAll(_htmlComment, '')
      .replaceAll(_htmlDeclaration, '');
  final matches = _htmlTag.allMatches(cleaned).toList();
  if (matches.isEmpty) return cleaned;
  final output = StringBuffer();
  var last = 0;
  for (final match in matches) {
    final raw = match.group(0)!;
    if (!_isHtmlMarkup(raw, cleaned)) continue;
    output.write(cleaned.substring(last, match.start));
    last = match.end;
  }
  output.write(cleaned.substring(last));
  return output.toString();
}

bool _isHtmlMarkup(String raw, String source) {
  final nameMatch = RegExp(r'^</?([A-Za-z][A-Za-z0-9:-]*)').firstMatch(raw);
  if (nameMatch == null) return false;
  final name = nameMatch.group(1)!;
  final lower = name.toLowerCase();
  if (name.contains(':') || _knownHtmlTags.contains(lower)) return true;
  final escaped = RegExp.escape(name);
  if (raw.startsWith('</')) {
    return RegExp(
      '<$escaped(?:\\s|/?>)',
      caseSensitive: false,
    ).hasMatch(source);
  }
  if (raw.endsWith('/>')) return true;
  if (raw.contains('=')) return true;
  return RegExp('</$escaped\\s*>', caseSensitive: false).hasMatch(source);
}

/// Turns unsupported block wrappers into blocks the editor converter reads.
String _normaliseForEditor(String html) {
  final fragment = html_parser.parseFragment(html);
  for (final rule in fragment.querySelectorAll('hr')) {
    rule.replaceWith(dom.Element.tag('p')..text = '---');
  }
  final containers = fragment
      .querySelectorAll('*')
      .where((element) => _blockContainers.contains(element.localName))
      .toList()
      .reversed;
  for (final element in containers) {
    element.replaceWith(dom.Element.tag('div')..innerHtml = element.innerHtml);
  }
  return fragment.outerHtml;
}

/// A log's HTML as one plain line, for lists and for matching.
String plainLogText(String html) =>
    htmlToPlainText(html).replaceAll(RegExp(r'\s+'), ' ').trim();

bool _isBlockElement(String? name) =>
    name != null && (_blockTags.contains(name) || _headingTag.hasMatch(name));

/// Wraps top-level inline and text runs so every block is separated.
String _wrapInlineHtml(String html) {
  final fragment = html_parser.parseFragment(html);
  final output = StringBuffer();
  final inline = StringBuffer();

  void flushInline() {
    final content = inline.toString().trim();
    if (content.isNotEmpty) output.write('<p>$content</p>');
    inline.clear();
  }

  for (final node in fragment.nodes) {
    if (node is dom.Element && _isBlockElement(node.localName)) {
      flushInline();
      output.write(node.outerHtml);
      continue;
    }
    if (node is dom.Text) {
      inline.write(const HtmlEscape().convert(node.data));
    } else if (node is dom.Element) {
      inline.write(node.outerHtml);
    }
  }
  flushInline();
  return output.toString();
}

/// The site's HTML as editor content, so an edit opens with the original text.
///
/// A tag the converter cannot read falls back to the plain text, never to an
/// empty editor that would save over the log.
List<Map<String, dynamic>> logDeltaJsonFromHtml(String html) {
  final blocks = _wrapInlineHtml(_normaliseForEditor(html));
  // HtmlToDelta joins lines without a space, so keep word breaks first.
  final singleLine = blocks
      .replaceAll(RegExp(r'>\s*\n\s*<'), '><')
      .replaceAll(RegExp(r'\s*\n\s*'), ' ');
  final List<Map<String, dynamic>> json;
  try {
    json = HtmlToDelta(isBlockValidator: _isBlockElement)
        .convert(singleLine)
        .toJson();
  } on Object {
    return [
      {'insert': '${plainLogText(singleLine)}\n'},
    ];
  }
  // A log with no text is legal, and quill refuses an empty document.
  return json.isEmpty
      ? [
          {'insert': '\n'},
        ]
      : json;
}

/// The site's log text: the editor's Delta as geocaching Markdown.
String logMarkdownFrom(QuillController controller) =>
    _markdownFromDocument(controller.document);

/// The site's log HTML as the same geocaching Markdown, for edit matching.
String logMarkdownFromHtml(String html) =>
    _markdownFromDocument(Document.fromJson(logDeltaJsonFromHtml(html)));

String _markdownFromDocument(Document document) {
  final markdown = DeltaToMarkdown(
    customContentHandler: (text, out) => out.write(text.value),
    customTextAttrsHandlers: {
      Attribute.italic.key: CustomAttributeHandler(
        beforeContent: (attribute, node, out) {
          if (node.previous?.style.attributes.containsKey(attribute.key) !=
              true) {
            out.write('*');
          }
        },
        afterContent: (attribute, node, out) {
          if (node.next?.style.attributes.containsKey(attribute.key) != true) {
            out.write('*');
          }
        },
      ),
      Attribute.strikeThrough.key: CustomAttributeHandler(),
    },
  ).convert(document.toDelta());
  return _stripHtmlTags(
    markdown
        .trim()
        .replaceAll(RegExp(r'^(\s*)- ', multiLine: true), r'$1* ')
        .replaceAllMapped(RegExp(r'^(#{1,6}) (.+)$', multiLine: true), (match) {
          final hashes = match[1]!;
          final text = match[2]!.trim();
          if (text.endsWith(' $hashes')) return '$hashes $text';
          return '$hashes $text $hashes';
        }),
  );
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
