import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the bundled dark style is a complete map style', () async {
    final raw = await rootBundle.loadString('assets/styles/dark.json');
    final style = jsonDecode(raw) as Map<String, Object?>;
    final layers = style['layers']! as List;

    expect(style['name'], isNot(isEmpty));
    expect(layers, hasLength(119));
    expect(
      layers.any((layer) => (layer as Map)['id'] == 'highway-motorway'),
      isTrue,
    );
    expect(
      (layers.first as Map)['paint'],
      containsPair('background-color', '#1a2a3e'),
    );
  });
}
