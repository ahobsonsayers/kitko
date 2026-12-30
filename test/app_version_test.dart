import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/app_version.dart';

void main() {
  test('a build version becomes the client token', () {
    const build = String.fromEnvironment('FLUTTER_BUILD_NAME');
    expect(clientUserAgent, clientUserAgentFor(build));
    expect(clientUserAgentFor('1.2.3'), 'kitko/1.2.3');
    expect(clientUserAgentFor('1.2.3-14-gabc1234'), 'kitko/1.2.3-14-gabc1234');
  });

  test('an empty build version falls back to develop', () {
    expect(clientUserAgentFor(''), 'kitko/develop');
    expect(clientUserAgentFor('   '), 'kitko/develop');
  });
}
