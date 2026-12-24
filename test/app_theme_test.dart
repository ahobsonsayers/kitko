import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/main.dart';
import 'package:kitko/theme/app_theme.dart';

import 'support/in_memory_secure_storage.dart';

void main() {
  testWidgets('the app applies the typography theme', (tester) async {
    await tester.pumpWidget(KitkoApp(sessionGateway: InMemorySecureStorage()));
    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.theme?.textTheme.bodySmall?.fontSize, 14);
  });

  for (final brightness in Brightness.values) {
    testWidgets(
      'the ${brightness.name} theme keeps labels compact and body readable',
      (tester) async {
        late TextTheme textTheme;
        await tester.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(brightness),
            home: Builder(
              builder: (context) {
                textTheme = Theme.of(context).textTheme;
                return const SizedBox();
              },
            ),
          ),
        );

        expect(textTheme.labelMedium?.fontSize, 12);
        expect(textTheme.labelLarge?.fontSize, 14);
        expect(textTheme.bodyMedium?.fontSize, 14);
        expect(textTheme.bodySmall?.fontSize, 14);
        expect(
          textTheme.bodySmall?.height,
          closeTo(textTheme.bodyMedium!.height!, 0.01),
        );
        expect(textTheme.titleMedium?.fontSize, 16);
      },
    );
  }
}
