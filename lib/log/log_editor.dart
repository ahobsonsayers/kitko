import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_quill/quill_delta.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:kitko/api/cache_page_parser.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:markdown_quill/markdown_quill.dart';

const _htmlTagNames =
    'a abbr acronym address applet area article aside audio b base basefont bdi '
    'bdo bgsound big blink blockquote body br button canvas caption center cite '
    'code col colgroup data datalist dd del details dfn dialog dir div dl dt em '
    'embed fieldset figcaption figure font footer form frame frameset h1 h2 h3 '
    'h4 h5 h6 head header hgroup hr html i iframe img input ins kbd label legend '
    'li link main map mark marquee math menu meta meter nav nobr noembed noframes '
    'noscript object ol optgroup option output p param picture plaintext pre '
    'progress q rb rp rt rtc ruby s samp script search section select slot small '
    'source spacer span strike strong style sub summary sup svg table tbody td '
    'template textarea tfoot th thead time title tr track tt u ul var video wbr '
    'xmp';

final _knownHtmlTags = _htmlTagNames.split(' ').toSet();

const _htmlBlockTags = {
  'address',
  'article',
  'aside',
  'center',
  'dd',
  'details',
  'dialog',
  'dir',
  'div',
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
  'pre',
  'search',
  'section',
  'summary',
  'table',
  'tbody',
  'tfoot',
  'thead',
  'tr',
};

final _htmlCandidate = RegExp(
  r'''</?[A-Za-z][A-Za-z0-9:_-]*(?:\s+[A-Za-z_:][-A-Za-z0-9_:.]*(?:\s*=\s*(?:"[^"]*"|'[^']*'|[^\s"'<>`]+))?)*\s*/?\s*>''',
  caseSensitive: false,
);
final _htmlSpecial = RegExp(r'<!--[\s\S]*?-->|<![^>]*>|<\?[\s\S]*?\?>');
final _htmlEntity = RegExp(r'&#?[a-zA-Z0-9]{1,10};');
final _selfClosing = RegExp(r'/\s*>$');
final _tagName = RegExp(r'^</?([A-Za-z][A-Za-z0-9:_-]*)');
final _attributeName = RegExp(
  r'''([A-Za-z_:][-A-Za-z0-9_:.]*)(?:\s*=\s*(?:"[^"]*"|'[^']*'|[^\s"'<>`]+))?''',
);
final _markdownHeading = RegExp(r'^#{1,6} .+ #{1,6}$');

const _booleanAttributes = {
  'disabled',
  'checked',
  'selected',
  'hidden',
  'readonly',
  'multiple',
  'required',
  'open',
  'nowrap',
  'noshade',
  'compact',
  'defer',
  'async',
  'controls',
  'autoplay',
  'loop',
  'muted',
  'playsinline',
  'reversed',
  'ismap',
  'novalidate',
  'formnovalidate',
  'itemscope',
  'default',
  'inert',
  'allowfullscreen',
  'autofocus',
  'nomodule',
  'download',
  'popover',
  'allowpaymentrequest',
  'disablepictureinpicture',
  'disableremoteplayback',
};

String _attributesOf(String raw, int nameEnd) => raw
    .substring(nameEnd, raw.length - 1)
    .replaceAll(RegExp(r'\s*/\s*$'), '')
    .trim();

bool _hasClosingTag(String text, String name) => RegExp(
  '</${RegExp.escape(name)}\\s*>',
  caseSensitive: false,
).hasMatch(text);

bool _hasOpeningTag(String text, String name) => text.contains(
  RegExp('<${RegExp.escape(name)}(?:\\s|/?>)', caseSensitive: false),
);

/// Whether [text] contains HTML that should become Markdown before editing.
bool _containsHtml(String text) {
  if (_htmlSpecial.hasMatch(text) || _htmlEntity.hasMatch(text)) return true;
  for (final match in _htmlCandidate.allMatches(text)) {
    final raw = match.group(0)!;
    final nameMatch = _tagName.firstMatch(raw);
    if (nameMatch == null) continue;
    final name = nameMatch.group(1)!.toLowerCase();
    if (raw.startsWith('</')) {
      if (_knownHtmlTags.contains(name) || _hasOpeningTag(text, name)) {
        return true;
      }
      continue;
    }
    if (name.contains(':') || _selfClosing.hasMatch(raw)) return true;
    final attributes = _attributesOf(raw, nameMatch.end);
    if (attributes.contains('=')) return true;
    if (_knownHtmlTags.contains(name)) {
      if (attributes.isEmpty || !_hasTextAttributes(attributes)) return true;
      continue;
    }
    if (_hasClosingTag(text, name)) return true;
  }
  return false;
}

bool _hasMarkupTag(String text) {
  for (final match in _htmlCandidate.allMatches(text)) {
    if (!_isTextTag(match.group(0)!, text)) return true;
  }
  return false;
}

/// Escapes tag-like text that only looks like HTML before the parser runs.
String _protectTextTags(String html) {
  return html.replaceAllMapped(_htmlCandidate, (match) {
    final raw = match.group(0)!;
    if (!_isTextTag(raw, html)) return raw;
    return const HtmlEscape().convert(raw);
  });
}

bool _isTextTag(String raw, String source) {
  if (raw.startsWith('</')) return false;
  final nameMatch = _tagName.firstMatch(raw);
  if (nameMatch == null) return false;
  final name = nameMatch.group(1)!.toLowerCase();
  if (name.contains(':') || _selfClosing.hasMatch(raw)) return false;
  final attributes = _attributesOf(raw, nameMatch.end);
  if (!_knownHtmlTags.contains(name)) {
    if (attributes.contains('=')) return false;
    return !_hasClosingTag(source, name);
  }
  if (attributes.isEmpty) return false;
  return _hasTextAttributes(attributes);
}

bool _hasTextAttributes(String attributes) {
  var cursor = 0;
  while (cursor < attributes.length) {
    if (attributes[cursor].trim().isEmpty) {
      cursor++;
      continue;
    }
    final match = _attributeName.matchAsPrefix(attributes, cursor);
    if (match == null) return true;
    final raw = match.group(0)!;
    if (!raw.contains('=')) {
      final name = match.group(1)!.toLowerCase();
      if (!_booleanAttributes.contains(name)) return true;
    }
    cursor = match.end;
  }
  return false;
}

/// The site's log HTML as geocaching Markdown, matching c:geo's dialect.
String logMarkdownFromHtml(String html) {
  if (!_containsHtml(html)) return html;
  final fragment = html_parser.parseFragment(_protectTextTags(html));
  final out = StringBuffer();
  _appendMarkdown(fragment.nodes, out);
  return out
      .toString()
      .replaceAll(RegExp(r'[ \t]+\n'), '\n')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();
}

void _appendMarkdown(Iterable<dom.Node> nodes, StringBuffer out) {
  for (final node in nodes) {
    if (node is dom.Text) {
      // Old logs can hold HTML once more encoded as text.
      if (_hasMarkupTag(node.data)) {
        final nested = html_parser.parseFragment(_protectTextTags(node.data));
        _appendMarkdown(nested.nodes, out);
      } else {
        out.write(node.data);
      }
    } else if (node is dom.Element) {
      _appendElement(node, out);
    }
  }
}

void _appendElement(dom.Element element, StringBuffer out) {
  final tag = element.localName?.toLowerCase();
  switch (tag) {
    case 'strong':
    case 'b':
      out.write('**');
      _appendMarkdown(element.nodes, out);
      out.write('**');
    case 'em':
    case 'i':
      out.write('*');
      _appendMarkdown(element.nodes, out);
      out.write('*');
    case 'a':
      final href = element.attributes['href'] ?? '';
      if (href.isEmpty) {
        _appendMarkdown(element.nodes, out);
        break;
      }
      out.write('[');
      _appendMarkdown(element.nodes, out);
      out.write(']($href)');
    case 'h1':
      _appendHeading(element, out, '#');
    case 'h2':
      _appendHeading(element, out, '##');
    case 'h3':
      _appendHeading(element, out, '###');
    case 'h4':
    case 'h5':
    case 'h6':
      out.write('\n\n');
      _appendMarkdown(element.nodes, out);
      out.write('\n\n');
    case 'hr':
      out.write('\n\n---\n\n');
    case 'br':
      out.write('\n');
    case 'blockquote':
      _appendBlockquote(element, out);
    case 'p':
      out.write('\n\n');
      _appendMarkdown(element.nodes, out);
      out.write('\n\n');
    case 'ul':
      _appendList(element, out, ordered: false);
    case 'ol':
      _appendList(element, out, ordered: true);
    case 'li':
      out.write('\n* ');
      _appendMarkdown(element.nodes, out);
    default:
      if (tag != null && _htmlBlockTags.contains(tag)) {
        out.write('\n\n');
        _appendMarkdown(element.nodes, out);
        out.write('\n\n');
      } else {
        _appendMarkdown(element.nodes, out);
      }
  }
}

void _appendHeading(dom.Element element, StringBuffer out, String hashes) {
  final inner = StringBuffer();
  _appendMarkdown(element.nodes, inner);
  out.write('\n\n$hashes ${inner.toString().trim()} $hashes\n\n');
}

void _appendBlockquote(dom.Element element, StringBuffer out) {
  final inner = StringBuffer();
  _appendMarkdown(element.nodes, inner);
  final quoted = inner
      .toString()
      .trim()
      .replaceAll(RegExp(r'\n{2,}'), '\n')
      .split('\n')
      .map((line) => '> $line')
      .join('\n');
  out.write('\n\n$quoted\n\n');
}

void _appendList(
  dom.Element element,
  StringBuffer out, {
  required bool ordered,
}) {
  out.write('\n\n');
  var index = 1;
  for (final child in element.children) {
    if (child.localName?.toLowerCase() != 'li') continue;
    out.write(ordered ? '$index. ' : '* ');
    _appendMarkdown(child.nodes, out);
    out.write('\n');
    index++;
  }
  out.write('\n');
}

/// A controller whose rich paste is normalised to supported log formatting.
QuillController logQuillController({Document? document}) => QuillController(
  document: document ?? Document(),
  selection: const TextSelection.collapsed(offset: 0),
  config: QuillControllerConfig(
    // ignore: experimental_member_use
    clipboardConfig: QuillClipboardConfig(
      // ignore: experimental_member_use
      onRichTextPaste: (delta, _) async => normaliseLogDelta(delta),
    ),
  ),
);

Map<String, dynamic>? _normaliseLogAttributes(
  Map<String, dynamic>? attributes,
) {
  if (attributes == null) return null;
  final clean = <String, dynamic>{};
  for (final entry in attributes.entries) {
    final value = entry.value;
    switch (entry.key) {
      case 'bold':
      case 'italic':
        if (value == true) clean[entry.key] = true;
      case 'link':
        if (value is String && value.isNotEmpty) clean[entry.key] = value;
      case 'header':
        if (value is int && value >= 1 && value <= 6) {
          clean[entry.key] = value;
        }
      case 'list':
        if (value == 'bullet' || value == 'ordered') clean[entry.key] = value;
      case 'blockquote':
        if (value == true) clean[entry.key] = true;
    }
  }
  return clean.isEmpty ? null : clean;
}

bool _isUnsupportedEmbed(Object? data) {
  if (data is! Map) return false;
  if (data.length != 1) return true;
  final key = data.keys.single;
  return key != 'divider' && key != 'image';
}

/// Keeps only the Quill attributes and embeds Geocaching Markdown supports.
Delta normaliseLogDelta(Delta delta) {
  final out = Delta();
  for (final op in delta.operations) {
    final attributes = _normaliseLogAttributes(op.attributes);
    if (!op.isInsert) {
      if (op.isRetain) {
        out.retain(op.length!, attributes);
      } else if (op.isDelete) {
        out.delete(op.length!);
      }
      continue;
    }
    if (_isUnsupportedEmbed(op.data)) continue;
    out.insert(op.data, attributes);
  }
  return out;
}

/// A log's HTML as one plain line, for lists and for matching.
String plainLogText(String html) =>
    htmlToPlainText(html).replaceAll(RegExp(r'\s+'), ' ').trim();

/// The site's log HTML as editor content, so an edit opens with its words.
List<Map<String, dynamic>> logDeltaJsonFromHtml(String html) =>
    logDeltaJsonFromMarkdown(logMarkdownFromHtml(html));

/// Geocaching Markdown as Quill Delta JSON, for editor content.
List<Map<String, dynamic>> logDeltaJsonFromMarkdown(String markdown) {
  // Keep literal image syntax as text so a draft cannot become a media embed.
  const marker = '\uE000';
  final delta = normaliseLogDelta(
    MarkdownToDelta(
      markdownDocument: md.Document(encodeHtml: false),
      softLineBreak: true,
    ).convert(markdown.replaceAll('![', marker)),
  );
  final json = delta.toJson();
  if (json.isEmpty) {
    return [
      {'insert': '\n'},
    ];
  }
  return json.map((op) {
    final insert = op['insert'];
    if (insert is String && insert.contains(marker)) {
      return {...op, 'insert': insert.replaceAll(marker, '![')};
    }
    return op;
  }).toList();
}

/// The editor's Delta as geocaching Markdown for the site.
String logMarkdownFrom(QuillController controller) =>
    logMarkdownFromHtml(_markdownFromDocument(controller.document));

String _markdownFromDocument(Document document) {
  final markdown = DeltaToMarkdown(
    customEmbedHandlers: {'divider': (embed, out) => out.write('\n\n---\n\n')},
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
  final lines = markdown
      .trim()
      .replaceAllMapped(
        RegExp(r'^(\s*)- ', multiLine: true),
        (match) => '${match[1]}* ',
      )
      .replaceAllMapped(RegExp(r'^(#{1,6}) (.+)$', multiLine: true), (match) {
        final hashes = match[1]!;
        final text = match[2]!.trim();
        if (text.endsWith(' $hashes')) return '$hashes $text';
        return '$hashes $text $hashes';
      })
      .split('\n');
  final spaced = <String>[];
  for (final line in lines) {
    if (!_markdownHeading.hasMatch(line)) {
      spaced.add(line);
      continue;
    }
    if (spaced.isNotEmpty && spaced.last.isNotEmpty) spaced.add('');
    spaced.add(line);
    spaced.add('');
  }
  return spaced
      .join('\n')
      .replaceAll(RegExp(r'[ \t]+\n'), '\n')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();
}

class _DividerEmbedBuilder extends EmbedBuilder {
  const _DividerEmbedBuilder();

  @override
  String get key => 'divider';

  @override
  String toPlainText(Embed node) => '---';

  @override
  Widget build(BuildContext context, EmbedContext embedContext) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 4),
      child: SizedBox(width: 80, child: Divider(height: 1)),
    );
  }
}

class _ImageEmbedBuilder extends EmbedBuilder {
  const _ImageEmbedBuilder();

  @override
  String get key => 'image';

  @override
  String toPlainText(Embed node) => '![](${node.value.data})';

  @override
  Widget build(BuildContext context, EmbedContext embedContext) {
    return const Text('[image]');
  }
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
  late String _lastDelta;
  bool _normalising = false;

  bool get hasFocus => _focus.hasFocus;

  void requestFocus() => _focus.requestFocus();

  String get _delta =>
      jsonEncode(widget.controller.document.toDelta().toJson());

  void _notify() {
    if (_normalising) return;
    _stripUnsupportedFormatting();
    final delta = _delta;
    if (delta == _lastDelta) return;
    _lastDelta = delta;
    if (mounted) setState(() {});
    widget.onChanged?.call();
  }

  /// Removes attributes and embeds the site does not support.
  void _stripUnsupportedFormatting() {
    final controller = widget.controller;
    final change = _cleanupDelta(controller.document.toDelta());
    if (change.isEmpty) return;
    _normalising = true;
    try {
      final history = controller.document.history;
      final ignoreChange = history.ignoreChange;
      history.ignoreChange = true;
      try {
        controller.compose(change, controller.selection, ChangeSource.remote);
        history.transform(change);
      } finally {
        history.ignoreChange = ignoreChange;
      }
    } finally {
      _normalising = false;
    }
  }

  Delta _cleanupDelta(Delta before) {
    final change = Delta();
    for (final op in before.operations) {
      if (!op.isInsert) continue;
      if (_isUnsupportedEmbed(op.data)) {
        change.delete(op.length!);
        continue;
      }
      final oldAttrs = op.attributes;
      final kept = _normaliseLogAttributes(oldAttrs);
      final removed = <String, dynamic>{
        if (oldAttrs != null)
          for (final key in oldAttrs.keys)
            if (kept == null || !kept.containsKey(key)) key: null,
      };
      change.retain(op.length!, removed.isEmpty ? null : removed);
    }
    change.trim();
    return change;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.controller.readOnly = !widget.enabled;
    _lastDelta = _delta;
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
      _lastDelta = _delta;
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
                    embedBuilders: [
                      _DividerEmbedBuilder(),
                      _ImageEmbedBuilder(),
                    ],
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
