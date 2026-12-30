import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/log/log_editor.dart';

void main() {
  test('the delta becomes the site markdown', () {
    final controller = QuillController(
      document: Document.fromJson([
        {'insert': 'Found it '},
        {
          'insert': 'today',
          'attributes': {'bold': true},
        },
        {'insert': '\n'},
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
      ]),
      selection: const TextSelection.collapsed(offset: 0),
    );
    final markdown = logMarkdownFrom(controller);
    expect(markdown, contains('**today**'));
    expect(markdown, contains('* One'));
    expect(markdown, isNot(contains('<')));
    controller.dispose();
  });

  test('formatting uses the geocaching markdown dialect', () {
    final controller = QuillController(
      document: Document.fromJson([
        {'insert': 'Found '},
        {
          'insert': 'today',
          'attributes': {'italic': true},
        },
        {'insert': ' and '},
        {
          'insert': 'gone',
          'attributes': {'strike': true},
        },
        {'insert': '\n'},
        {'insert': 'Title'},
        {
          'insert': '\n',
          'attributes': {'header': 1},
        },
      ]),
      selection: const TextSelection.collapsed(offset: 0),
    );

    final markdown = logMarkdownFrom(controller);
    expect(markdown, contains('*today*'));
    expect(markdown, contains('gone'));
    expect(markdown, isNot(contains('~~')));
    expect(markdown, contains('# Title #'));
    controller.dispose();
  });

  test('a typed heading keeps its closing hashes', () {
    final controller = QuillController.basic();
    controller.replaceText(
      0,
      0,
      '# Title #',
      const TextSelection.collapsed(offset: 9),
    );

    expect(logMarkdownFrom(controller), '# Title #');
    controller.dispose();
  });

  test('typed html tags are not written', () {
    for (final (text, expected) in [
      ('<p>Found <strong>it</strong></p>', 'Found it'),
      ('<mark>Found</mark> <section>it</section>', 'Found it'),
    ]) {
      final controller = QuillController.basic();
      controller.replaceText(
        0,
        0,
        text,
        TextSelection.collapsed(offset: text.length),
      );
      expect(logMarkdownFrom(controller), expected, reason: text);
      controller.dispose();
    }
  });

  test('angle-bracket text is not mistaken for a tag', () {
    for (final text in [
      'The clue says <look up> and <GC1234>',
      'a <b and c> d',
    ]) {
      final controller = QuillController.basic();
      controller.replaceText(
        0,
        0,
        text,
        TextSelection.collapsed(offset: text.length),
      );
      expect(logMarkdownFrom(controller), text);
      controller.dispose();
    }
  });

  test('unknown tags, comments and declarations are stripped on write', () {
    for (final (text, expected) in [
      ('<svg><path d="M0 0"/></svg>', ''),
      ('<svg><path/></svg>', ''),
      ('<foo />Found</foo>', 'Found'),
      ('<custom src="x">Found', 'Found'),
      ('<a download>here</a>', 'here'),
      ('<o:p>Found</o:p>', 'Found'),
      ('<!-- hidden -->Found', 'Found'),
      ('<!DOCTYPE html>Found', 'Found'),
      ('<custom-tag>Found</custom-tag>', 'Found'),
    ]) {
      final controller = QuillController.basic();
      controller.replaceText(
        0,
        0,
        text,
        TextSelection.collapsed(offset: text.length),
      );
      expect(logMarkdownFrom(controller), expected, reason: text);
      controller.dispose();
    }
  });

  test('plain log text decodes HTML entities and drops tags', () {
    expect(plainLogText('<p>Tom &amp; Jerry &lt;3</p>'), 'Tom & Jerry <3');
  });

  test('plain log text is sent without escaping or tags', () {
    final controller = QuillController.basic();
    controller.replaceText(
      0,
      0,
      'Found it! TFTC.',
      const TextSelection.collapsed(offset: 16),
    );

    expect(logMarkdownFrom(controller), 'Found it! TFTC.');

    controller.dispose();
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

  test('site html comes back as rich text', () {
    final json = logDeltaJsonFromHtml(
      '<p>Nice <strong>walk</strong></p><p>thanks</p>',
    );
    final text = Document.fromJson(json).toPlainText();

    expect(json.toString(), contains('bold: true'));
    expect(text, contains('Nice walk'));
    expect(text, contains('thanks'));
  });

  test('site paragraphs stay separate in the editor', () {
    final json = logDeltaJsonFromHtml('<p>Found it</p><p>TFTC</p>');
    final text = Document.fromJson(json).toPlainText().trim();

    expect(text, 'Found it\nTFTC');
  });

  test('site blocks do not add blank paragraphs', () {
    for (final (html, expected) in [
      ('<p>Intro</p><ul><li>One</li></ul>', 'Intro\nOne'),
      ('<p>A</p><div>B</div>', 'A\nB'),
      ('<div>A</div><div>B</div>', 'A\nB'),
      ('<p>Found it</p>\nTFTC', 'Found it\nTFTC'),
      ('<p>Found</p><span>more</span>', 'Found\nmore'),
      ('<div>A</div>\nB', 'A\nB'),
    ]) {
      final json = logDeltaJsonFromHtml(html);
      final text = Document.fromJson(json).toPlainText().trim();
      expect(text, expected, reason: html);
    }
  });

  test('site horizontal rules and unknown blocks keep their content', () {
    final rule = Document.fromJson(
      logDeltaJsonFromHtml('<p>Before</p><hr><p>After</p>'),
    ).toPlainText().trim();
    expect(rule, 'Before\n---\nAfter');

    for (final html in [
      '<details><summary>More</summary>Keep this</details>',
      '<section>Keep this</section>',
      '<figure>Keep this</figure>',
      '<center>Keep this</center>',
    ]) {
      final text = Document.fromJson(logDeltaJsonFromHtml(html))
          .toPlainText()
          .trim();
      expect(text, contains('Keep this'), reason: html);
    }
  });

  test('newlines between site tags do not add spaces', () {
    for (final (html, expected) in [
      ('<p>A</p>\n<p>B</p>', 'A\nB'),
      ('<p>A</p>\n<ul><li>B</li></ul>', 'A\nB'),
    ]) {
      final json = logDeltaJsonFromHtml(html);
      final text = Document.fromJson(json).toPlainText().trim();
      expect(text, expected, reason: html);
    }
  });

  test('an empty log still makes a document', () {
    final json = logDeltaJsonFromHtml('');
    expect(json, isNotEmpty);
    expect(Document.fromJson(json).toPlainText(), '\n');
  });
}
