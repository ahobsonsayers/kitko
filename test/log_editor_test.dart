import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_quill/quill_delta.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/log/log_editor.dart';

void main() {
  test('site html converts to geocaching markdown', () {
    for (final (html, expected) in [
      ('<h1>Test</h1>', '# Test #'),
      ('<h1>H1</h1><h1>H2</h1><h1>H3</h1>', '# H1 #\n\n# H2 #\n\n# H3 #'),
      (
        '<h1>H1</h1><p>test</p><h1>H2</h1><p>test</p><h1>H3</h1>',
        '# H1 #\n\ntest\n\n# H2 #\n\ntest\n\n# H3 #',
      ),
      ('<h2>H2</h2><h3>H3</h3>', '## H2 ##\n\n### H3 ###'),
      ('<p><strong>b</strong> and <em>i</em></p>', '**b** and *i*'),
      (
        '<p><a href="https://coord.info/GC1">link</a></p>',
        '[link](https://coord.info/GC1)',
      ),
      ('<p>See <a name="x">here</a></p>', 'See here'),
      ('<h1><strong>Bold</strong> title</h1>', '# **Bold** title #'),
      ('<ul><li>a</li><li>b</li></ul>', '* a\n* b'),
      ('<p>above</p><hr /><p>below</p>', 'above\n\n---\n\nbelow'),
      ('<ol><li>a</li><li>b</li></ol>', '1. a\n2. b'),
      ('<p>line1<br />line2</p>', 'line1\nline2'),
      ('<blockquote><p>quote</p></blockquote>', '> quote'),
      ('<blockquote><p>l1</p><p>l2</p></blockquote>', '> l1\n> l2'),
      ('<p>nice \uD83D\uDE42 cache</p>', 'nice \uD83D\uDE42 cache'),
      (
        '<h1>Title</h1><p><strong>bold</strong> <em>italic</em> '
            '<a href="https://coord.info/GC1">link</a> \uD83D\uDE42</p>'
            '<blockquote><p>quote</p></blockquote><hr />',
        '# Title #\n\n**bold** *italic* '
            '[link](https://coord.info/GC1) \uD83D\uDE42\n\n'
            '> quote\n\n---',
      ),
      ('<p>Tom &amp; Jerry &lt;3</p>', 'Tom & Jerry <3'),
      ('<p>Wet</p>\n', 'Wet'),
      ('<section>Keep this</section>', 'Keep this'),
      ('<div>One</div><div>Two</div>', 'One\n\nTwo'),
      ('<section>One</section><section>Two</section>', 'One\n\nTwo'),
      ('<h4>One</h4><h4>Two</h4>', 'One\n\nTwo'),
      ('<svg><path d="M0 0"/></svg>', ''),
      ('<svg><path/></svg>', ''),
      ('<foo />Found</foo>', 'Found'),
      ('<custom src="x">Found', 'Found'),
      ('<a download>here</a>', 'here'),
      ('<o:p>Found</o:p>', 'Found'),
      ('<!-- hidden -->Found', 'Found'),
      ('<!DOCTYPE html>Found', 'Found'),
      ('<custom-tag>Found</custom-tag>', 'Found'),
      ('<input disabled>', ''),
      ('<p hidden>Found', 'Found'),
    ]) {
      expect(logMarkdownFromHtml(html), expected, reason: html);
    }
  });

  test('escaped html tags in old logs become markdown', () {
    for (final (html, expected) in [
      ('&lt;p&gt;One&lt;br /&gt;Two&lt;/p&gt;', 'One\nTwo'),
      ('&lt;div&gt;One&lt;/div&gt;&lt;div&gt;Two&lt;/div&gt;', 'One\n\nTwo'),
      ('&lt;p&gt;Found &lt;GC1234&gt;&lt;/p&gt;', 'Found <GC1234>'),
      (
        '&lt;p&gt;Found &lt;strong&gt;it&lt;/strong&gt;&lt;/p&gt;',
        'Found **it**',
      ),
    ]) {
      expect(logMarkdownFromHtml(html), expected, reason: html);
    }
    final document = Document.fromJson(
      logDeltaJsonFromHtml('&lt;p&gt;One&lt;br /&gt;Two&lt;/p&gt;'),
    );
    expect(document.toPlainText().trim(), 'One\nTwo');
  });

  test('angle bracket text survives beside site html', () {
    expect(logMarkdownFromHtml('<p>Found <GC1234></p>'), 'Found <GC1234>');
    expect(logMarkdownFromHtml('<p>a <b and c> d</p>'), 'a <b and c> d');
    expect(logMarkdownFromHtml('a<b and c=d> e'), 'a<b and c=d> e');
    expect(logMarkdownFromHtml('<p>One</p><p>Two</p>'), 'One\n\nTwo');
    expect(logMarkdownFromHtml('<p>One<br>Two</p>'), 'One\nTwo');
  });

  test('unknown tags convert regardless of case', () {
    expect(logMarkdownFromHtml('<Foo>x</Foo>'), 'x');
    expect(logMarkdownFromHtml('<FOO>x</FOO>'), 'x');
  });

  test('plain text is kept as written', () {
    for (final text in [
      'TFTC',
      'The clue says <look up> and <GC1234>',
      'a <b and c> d',
      '5 < 6 and 7 > 2',
    ]) {
      expect(logMarkdownFromHtml(text), text, reason: text);
    }
  });

  test('plain log text decodes HTML entities and drops tags', () {
    expect(plainLogText('<p>Tom &amp; Jerry &lt;3</p>'), 'Tom & Jerry <3');
  });

  test('normaliseLogDelta keeps supported attributes and strips others', () {
    final keep = Delta()
      ..insert('Bold', {'bold': true, 'color': '#000000'})
      ..insert('Italic', {'italic': true, 'background': '#ffffff'})
      ..insert('Link', {'link': 'https://coord.info/GC1', 'underline': true})
      ..insert('\n', {'header': 2, 'align': 'center'})
      ..insert('Item')
      ..insert('\n', {'list': 'bullet', 'indent': 1})
      ..insert('Ordered')
      ..insert('\n', {'list': 'ordered', 'direction': 'rtl'})
      ..insert('Quote')
      ..insert('\n', {'blockquote': true, 'code-block': true})
      ..insert('Strike', {'strike': true, 'code': true})
      ..insert('\n', {'list': 'checked', 'blockquote': true});
    final normalized = normaliseLogDelta(keep);

    expect(normalized.toJson(), [
      {
        'insert': 'Bold',
        'attributes': {'bold': true},
      },
      {
        'insert': 'Italic',
        'attributes': {'italic': true},
      },
      {
        'insert': 'Link',
        'attributes': {'link': 'https://coord.info/GC1'},
      },
      {
        'insert': '\n',
        'attributes': {'header': 2},
      },
      {'insert': 'Item'},
      {
        'insert': '\n',
        'attributes': {'list': 'bullet'},
      },
      {'insert': 'Ordered'},
      {
        'insert': '\n',
        'attributes': {'list': 'ordered'},
      },
      {'insert': 'Quote'},
      {
        'insert': '\n',
        'attributes': {'blockquote': true},
      },
      {'insert': 'Strike'},
      {
        'insert': '\n',
        'attributes': {'blockquote': true},
      },
    ]);
  });

  test('normaliseLogDelta keeps divider and image embeds only', () {
    final delta = Delta()
      ..insert({'divider': true})
      ..insert({'image': 'https://example.com/a.jpg'})
      ..insert({'video': 'https://example.com/a.mp4'})
      ..insert('Text\n');

    expect(normaliseLogDelta(delta).toJson(), [
      {
        'insert': {'divider': true},
      },
      {
        'insert': {'image': 'https://example.com/a.jpg'},
      },
      {'insert': 'Text\n'},
    ]);
  });

  test(
    'logQuillController cleans external rich paste before insertion',
    () async {
      final controller = logQuillController();
      // ignore: experimental_member_use
      final config = controller.config.clipboardConfig!;
      final pasted = Delta()
        ..insert('Keep', {
          'color': '#000000',
          'background': '#ffffff',
          'font': 'Roboto',
          'size': '18px',
        })
        ..insert('bold', {'bold': true, 'color': '#000000'});

      // ignore: experimental_member_use
      final cleaned = await config.onRichTextPaste!(pasted, true);

      expect(cleaned!.toJson(), [
        {'insert': 'Keep'},
        {
          'insert': 'bold',
          'attributes': {'bold': true},
        },
      ]);
      controller.dispose();
    },
  );

  test('markdown load strips unsupported formatting', () {
    final document = Document.fromJson(
      logDeltaJsonFromMarkdown('**bold** `x`'),
    );

    expect(document.toDelta().toJson(), [
      {
        'insert': 'bold',
        'attributes': {'bold': true},
      },
      {'insert': ' x\n'},
    ]);
  });

  late QuillController controller;

  setUp(() {
    controller = QuillController.basic();
  });

  tearDown(() {
    controller.dispose();
  });

  Widget host(GlobalKey<LogEditorState> key, {String? placeholder}) =>
      MaterialApp(
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
          FlutterQuillLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en')],
        home: Scaffold(
          body: LogEditor(
            key: key,
            controller: controller,
            placeholder: placeholder ?? 'Tell your story',
          ),
        ),
      );

  Future<void> openEditor(WidgetTester tester) async {
    controller.dispose();
    controller = logQuillController();
    await tester.pumpWidget(host(GlobalKey<LogEditorState>()));
  }

  test('bold and italic save as geocaching markdown', () {
    final editor = QuillController(
      document: Document.fromJson([
        {'insert': 'Found '},
        {
          'insert': 'today',
          'attributes': {'bold': true},
        },
        {'insert': ' and '},
        {
          'insert': 'now',
          'attributes': {'italic': true},
        },
        {'insert': '\n'},
      ]),
      selection: const TextSelection.collapsed(offset: 0),
    );

    expect(logMarkdownFrom(editor), 'Found **today** and *now*');
    editor.dispose();
  });

  test('line breaks and blocks save as written', () {
    for (final (json, expected) in [
      (
        <Map<String, dynamic>>[
          {'insert': 'One\nTwo\n'},
        ],
        'One\nTwo',
      ),
      (
        <Map<String, dynamic>>[
          {'insert': 'One\n\nTwo\n'},
        ],
        'One\n\nTwo',
      ),
      (
        <Map<String, dynamic>>[
          {'insert': 'Steps:\n1. Park\n2. Walk\n'},
        ],
        'Steps:\n1\\. Park\n2\\. Walk',
      ),
      (
        <Map<String, dynamic>>[
          {'insert': '# One\nTwo\n'},
        ],
        '\\# One\nTwo',
      ),
      (
        <Map<String, dynamic>>[
          {'insert': '- item\n'},
        ],
        '\\- item',
      ),
      (
        <Map<String, dynamic>>[
          {'insert': 'Before\n'},
          {
            'insert': 'One\n',
            'attributes': {'list': 'bullet'},
          },
          {
            'insert': 'Two\n',
            'attributes': {'list': 'bullet'},
          },
          {'insert': 'After\n'},
        ],
        'Before\n\n* One\n* Two\n\nAfter',
      ),
      (
        <Map<String, dynamic>>[
          {'insert': 'Before\n'},
          {
            'insert': 'Park\n',
            'attributes': {'list': 'ordered'},
          },
          {
            'insert': 'Walk\n',
            'attributes': {'list': 'ordered'},
          },
          {'insert': 'After\n'},
        ],
        'Before\n\n1. Park\n2. Walk\n\nAfter',
      ),
      (
        <Map<String, dynamic>>[
          {
            'insert': 'Quote 1\nQuote 2\n',
            'attributes': {'blockquote': true},
          },
          {'insert': 'After\n'},
        ],
        '> Quote 1\n> Quote 2\n\nAfter',
      ),
    ]) {
      final editor = QuillController(
        document: Document.fromJson(json),
        selection: const TextSelection.collapsed(offset: 0),
      );

      expect(logMarkdownFrom(editor), expected);
      editor.dispose();
    }
  });

  test('lists and headings save as geocaching markdown', () {
    final editor = QuillController(
      document: Document.fromJson([
        {'insert': 'One'},
        {
          'insert': '\n',
          'attributes': {'list': 'bullet'},
        },
        {'insert': 'Two'},
        {
          'insert': '\n',
          'attributes': {'list': 'bullet'},
        },
        {'insert': 'Title'},
        {
          'insert': '\n',
          'attributes': {'header': 1},
        },
      ]),
      selection: const TextSelection.collapsed(offset: 0),
    );

    expect(logMarkdownFrom(editor), '* One\n* Two\n\n# Title #');
    editor.dispose();
  });

  test('markdown syntax in plain text stays literal', () {
    for (final text in [
      '# One\nTwo',
      '- item',
      '1. Park\n2. Walk',
      '> quote',
      '*star* and **bold**',
      '[link](https://example.com)',
      '![photo](https://example.com/photo.jpg)',
      'Tom &amp; Jerry',
    ]) {
      final editor = QuillController(
        document: Document.fromJson([
          {'insert': '$text\n'},
        ]),
        selection: const TextSelection.collapsed(offset: 0),
      );
      final markdown = logMarkdownFrom(editor);
      final loaded = Document.fromJson(logDeltaJsonFromMarkdown(markdown));
      expect(loaded.toPlainText().trim(), text, reason: text);
      final again = QuillController(
        document: loaded,
        selection: const TextSelection.collapsed(offset: 0),
      );
      expect(logMarkdownFrom(again), markdown, reason: text);
      editor.dispose();
      again.dispose();
    }
  });

  test('old html markdown-like text stays literal', () {
    for (final (html, text) in [
      ('<p>- item</p>', '- item'),
      ('<p># note</p>', '# note'),
      ('<p>1. Park<br>2. Walk</p>', '1. Park\n2. Walk'),
      ('<p>**not bold**</p>', '**not bold**'),
      ('<p>*star*</p>', '*star*'),
      ('<p>Tom &amp;amp; Jerry</p>', 'Tom &amp; Jerry'),
    ]) {
      final editor = QuillController(
        document: Document.fromJson(logDeltaJsonFromHtml(html)),
        selection: const TextSelection.collapsed(offset: 0),
      );
      expect(editor.document.toPlainText().trim(), text, reason: html);
      final loaded = Document.fromJson(
        logDeltaJsonFromMarkdown(logMarkdownFrom(editor)),
      );
      expect(loaded.toPlainText().trim(), text, reason: html);
      editor.dispose();
    }
  });

  test('paragraphs keep their blank lines through an edit', () {
    for (final html in ['<p>One</p><p>Two</p>', '<p>One<br><br>Two</p>']) {
      final editor = QuillController(
        document: Document.fromJson(logDeltaJsonFromHtml(html)),
        selection: const TextSelection.collapsed(offset: 0),
      );

      expect(editor.document.toPlainText().trim(), 'One\n\nTwo');
      expect(logMarkdownFrom(editor), 'One\n\nTwo');
      editor.dispose();
    }
    final editor = QuillController(
      document: Document.fromJson(logDeltaJsonFromMarkdown('One\n\nTwo')),
      selection: const TextSelection.collapsed(offset: 0),
    );
    expect(editor.document.toPlainText().trim(), 'One\n\nTwo');
    expect(logMarkdownFrom(editor), 'One\n\nTwo');
    editor.dispose();
  });

  test('site html images keep their markdown', () {
    const html =
        '<p>Before</p><p><img src="https://example.com/a.jpg"></p><p>After</p>';
    const markdown = 'Before\n\n![](https://example.com/a.jpg)\n\nAfter';
    expect(logMarkdownFromHtml(html), markdown);

    final json = logDeltaJsonFromHtml(html);
    expect(json.toString(), contains('image'));
    final editor = QuillController(
      document: Document.fromJson(json),
      selection: const TextSelection.collapsed(offset: 0),
    );
    expect(logMarkdownFrom(editor), markdown);
    editor.dispose();
  });

  test('typed html entities stay literal', () {
    for (final text in ['Tom &amp; Jerry', '&copy; 2026']) {
      final editor = QuillController(
        document: Document.fromJson([
          {'insert': '$text\n'},
        ]),
        selection: const TextSelection.collapsed(offset: 0),
      );
      final markdown = logMarkdownFrom(editor);
      final loaded = Document.fromJson(logDeltaJsonFromMarkdown(markdown));
      expect(loaded.toPlainText().trim(), text, reason: text);
      editor.dispose();
    }
  });

  test('typed html tags become markdown on save', () {
    controller.replaceText(
      0,
      0,
      '<p>Found <strong>it</strong></p>',
      const TextSelection.collapsed(offset: 27),
    );

    expect(logMarkdownFrom(controller), 'Found **it**');
  });

  test('angle bracket text saves as written', () {
    const text = 'The clue says <look up> and <GC1234>';
    controller.replaceText(
      0,
      0,
      text,
      const TextSelection.collapsed(offset: text.length),
    );

    expect(logMarkdownFrom(controller), text);
  });

  test('site html opens as rich text', () {
    final json = logDeltaJsonFromHtml(
      '<p>Nice <strong>walk</strong></p><p>thanks</p>',
    );
    final text = Document.fromJson(json).toPlainText();

    expect(json.toString(), contains('bold: true'));
    expect(text, contains('Nice walk'));
    expect(text, contains('thanks'));
  });

  test('site codes stay text in the editor', () {
    final document = Document.fromJson(
      logDeltaJsonFromHtml('<p>Found <GC1234> and <b and c></p>'),
    );

    expect(document.toPlainText(), contains('<GC1234>'));
    expect(document.toPlainText(), contains('<b and c>'));
  });

  testWidgets('horizontal rules open from site html and draft markdown', (
    tester,
  ) async {
    for (final json in [
      logDeltaJsonFromHtml('<p>Before</p><hr><p>After</p>'),
      logDeltaJsonFromMarkdown('Before\n\n---\n\nAfter'),
    ]) {
      controller.document = Document.fromJson(json);
      await tester.pumpWidget(host(GlobalKey<LogEditorState>()));
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(controller.document.toPlainText(), contains('Before'));
      expect(controller.document.toPlainText(), contains('After'));
      expect(
        find.descendant(
          of: find.byType(QuillEditor),
          matching: find.byType(Divider),
        ),
        findsOneWidget,
      );
      expect(logMarkdownFrom(controller), 'Before\n\n---\n\nAfter');
    }
  });

  testWidgets('markdown image syntax stays text instead of becoming an embed', (
    tester,
  ) async {
    const markdown = '![photo](https://example.com/photo.jpg)';
    final json = logDeltaJsonFromMarkdown(markdown);
    expect(json.toString(), isNot(contains('image')));
    controller.document = Document.fromJson(json);
    await tester.pumpWidget(host(GlobalKey<LogEditorState>()));
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(controller.document.toPlainText().trim(), markdown);
    expect(
      logMarkdownFrom(controller),
      r'!\[photo\](https://example.com/photo.jpg)',
    );
  });

  testWidgets('pasted image embeds render and save as markdown', (
    tester,
  ) async {
    controller.document = Document.fromJson([
      {
        'insert': {'image': 'https://example.com/photo.jpg'},
      },
      {'insert': '\n'},
    ]);
    await tester.pumpWidget(host(GlobalKey<LogEditorState>()));
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('[image]'), findsOneWidget);
    expect(logMarkdownFrom(controller), '![](https://example.com/photo.jpg)');
  });

  testWidgets('the editor shows its placeholder', (tester) async {
    await tester.pumpWidget(host(GlobalKey<LogEditorState>()));

    expect(find.text('Tell your story'), findsOneWidget);
  });

  testWidgets('a passed placeholder replaces the default', (tester) async {
    await tester.pumpWidget(
      host(GlobalKey<LogEditorState>(), placeholder: 'A hint'),
    );

    expect(find.text('A hint'), findsOneWidget);
    expect(find.text('Tell your story'), findsNothing);
  });

  testWidgets('the toolbar carries the five controls', (tester) async {
    await tester.pumpWidget(host(GlobalKey<LogEditorState>()));

    expect(find.byType(QuillToolbarToggleStyleButton), findsNWidgets(4));
    expect(find.byType(QuillToolbarLinkStyleButton), findsOneWidget);
  });

  testWidgets('every formatting control is a 48 dp target', (tester) async {
    await tester.pumpWidget(host(GlobalKey<LogEditorState>()));

    for (final button in [
      ...tester.widgetList(find.byType(QuillToolbarToggleStyleButton)),
      ...tester.widgetList(find.byType(QuillToolbarLinkStyleButton)),
    ]) {
      final size = tester.getSize(find.byWidget(button));
      expect(size.width, greaterThanOrEqualTo(48), reason: '$button');
      expect(size.height, greaterThanOrEqualTo(48), reason: '$button');
    }
  });

  testWidgets('bold formats the selection visually without asterisks', (
    tester,
  ) async {
    await tester.pumpWidget(host(GlobalKey<LogEditorState>()));
    controller.replaceText(
      0,
      0,
      'today',
      const TextSelection.collapsed(offset: 5),
    );
    controller.updateSelection(
      const TextSelection(baseOffset: 0, extentOffset: 5),
      ChangeSource.local,
    );
    await tester.pump();

    final bold = tester
        .widgetList<QuillToolbarToggleStyleButton>(
          find.byType(QuillToolbarToggleStyleButton),
        )
        .firstWhere((button) => button.attribute == Attribute.bold);
    await tester.tap(find.byWidget(bold));
    await tester.pump();

    expect(controller.document.toPlainText().trim(), 'today');
    expect(
      controller.document.toDelta().toJson().toString(),
      contains('bold: true'),
    );
  });

  testWidgets('the document drives the editor and clears the placeholder', (
    tester,
  ) async {
    await tester.pumpWidget(host(GlobalKey<LogEditorState>()));
    expect(find.text('Tell your story'), findsOneWidget);

    controller.replaceText(
      0,
      0,
      'TFTC',
      const TextSelection.collapsed(offset: 4),
    );
    await tester.pump();

    expect(find.text('Tell your story'), findsNothing);
    expect(controller.document.toPlainText(), contains('TFTC'));
  });

  testWidgets('requestFocus asks for the editor focus', (tester) async {
    final key = GlobalKey<LogEditorState>();
    await tester.pumpWidget(host(key));

    key.currentState!.requestFocus();
    await tester.pump();

    expect(key.currentState!.hasFocus, isTrue);
  });

  testWidgets('formatting applied while typing is normalised in place', (
    tester,
  ) async {
    await openEditor(tester);
    controller.replaceText(
      0,
      0,
      'Hello',
      const TextSelection.collapsed(offset: 5),
    );
    controller.updateSelection(
      const TextSelection(baseOffset: 0, extentOffset: 5),
      ChangeSource.local,
    );
    controller.formatText(0, 5, Attribute.fromKeyValue('color', '#000000')!);
    controller.formatText(0, 5, Attribute.fromKeyValue('underline', true)!);
    await tester.pump();

    expect(controller.document.toDelta().toJson(), [
      {'insert': 'Hello\n'},
    ]);
    expect(
      controller.selection,
      const TextSelection(baseOffset: 0, extentOffset: 5),
    );
  });

  testWidgets('formatting part of a line keeps the document history for undo', (
    tester,
  ) async {
    await openEditor(tester);
    controller.replaceText(
      0,
      0,
      'Hello',
      const TextSelection.collapsed(offset: 5),
    );
    controller.updateSelection(
      const TextSelection(baseOffset: 0, extentOffset: 3),
      ChangeSource.local,
    );
    final document = controller.document;
    controller.formatText(0, 3, Attribute.fromKeyValue('color', '#000000')!);
    await tester.pump();

    expect(controller.document, same(document));
    expect(controller.document.toDelta().toJson(), [
      {'insert': 'Hello\n'},
    ]);
    expect(
      controller.selection,
      const TextSelection(baseOffset: 0, extentOffset: 3),
    );
    controller.undo();
    await tester.pump();
    expect(controller.document.toPlainText().trim(), isEmpty);
  });

  testWidgets('undo and redo stay usable after stripped formatting', (
    tester,
  ) async {
    await openEditor(tester);
    controller.replaceText(
      0,
      0,
      'Hello',
      const TextSelection.collapsed(offset: 5),
    );
    controller.document.history.lastRecorded = 0;
    controller.updateSelection(
      const TextSelection(baseOffset: 0, extentOffset: 5),
      ChangeSource.local,
    );
    controller.formatText(0, 5, Attribute.fromKeyValue('underline', true)!);
    await tester.pump();

    controller.undo();
    await tester.pump();
    controller.redo();
    await tester.pump();
    expect(controller.document.toDelta().toJson(), [
      {'insert': 'Hello\n'},
    ]);

    controller.undo();
    await tester.pump();
    controller.undo();
    await tester.pump();
    expect(controller.document.toPlainText().trim(), isEmpty);
  });

  testWidgets(
    'dropping a live unsupported embed keeps the cursor in the text',
    (tester) async {
      await openEditor(tester);
      controller.replaceText(
        0,
        0,
        'abc',
        const TextSelection.collapsed(offset: 3),
      );
      controller.updateSelection(
        const TextSelection.collapsed(offset: 2),
        ChangeSource.local,
      );
      controller.replaceText(
        0,
        0,
        Delta()..insert({'formula': 'x^2'}),
        const TextSelection.collapsed(offset: 3),
      );
      await tester.pump();

      expect(controller.document.toDelta().toJson(), [
        {'insert': 'abc\n'},
      ]);
      expect(controller.selection.baseOffset, 2);
    },
  );

  testWidgets(
    'rich pasted delta keeps supported styles and drops Keep styles',
    (tester) async {
      await openEditor(tester);
      controller.replaceText(
        0,
        0,
        Delta()
          ..insert('Keep ', {'color': '#000000', 'font': 'Roboto'})
          ..insert('bold', {'bold': true, 'color': '#000000'})
          ..insert('\n', {'align': 'center'}),
        const TextSelection.collapsed(offset: 9),
      );
      controller.updateSelection(
        const TextSelection.collapsed(offset: 9),
        ChangeSource.local,
      );
      await tester.pump();

      expect(controller.document.toDelta().toJson(), [
        {'insert': 'Keep '},
        {
          'insert': 'bold',
          'attributes': {'bold': true},
        },
        {'insert': '\n\n'},
      ]);
      expect(logMarkdownFrom(controller), 'Keep **bold**');
      expect(controller.selection.baseOffset, 9);
    },
  );
}
