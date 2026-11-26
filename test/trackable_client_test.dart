import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/api/geocaching_client.dart';
import 'package:geocache/api/trackable.dart';
import 'package:geocache/auth/session_store.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';

import 'support/in_memory_secure_storage.dart';
import 'support/mock_client.dart';

void main() {
  final page = File('test/fixtures/trackable_page.html').readAsStringSync();

  late List<Request> requests;

  Future<GeocachingClient> clientWith(
    Future<Response> Function(Request) handler,
  ) async {
    requests = [];
    final session = SessionStore(InMemorySecureStorage());
    await session.save({'gspkauth': 'tok'});
    return GeocachingClient(
      session,
      client: MockClient((request) async {
        requests.add(request);
        if (request.url.path.contains('oauth/token')) return tokenResponse();
        return handler(request);
      }),
    );
  }

  test('reads name, code, type, owner and last seen', () async {
    final client = await clientWith((_) async => Response(page, 200));

    final trackable = await client.lookupTrackable('tb7veqh');

    expect(requests.last.url.path, '/track/details.aspx');
    expect(requests.last.url.queryParameters['tracker'], 'TB7VEQH');
    expect(trackable.name, 'Test Bug');
    expect(trackable.code, 'TB7VEQH');
    expect(trackable.typeName, 'Travel Bug Dog Tag');
    expect(trackable.owner, 'OwnerName');
    expect(trackable.lastSeen, 'Riverside Walk');
  });

  test('a missing page says so', () async {
    final client = await clientWith((_) async => Response('no', 404));
    expect(
      () => client.lookupTrackable('TB7VEQH'),
      throwsA(
        isA<TrackableLookupException>().having(
          (error) => error.message,
          'message',
          'No trackable with code TB7VEQH',
        ),
      ),
    );
  });

  test('a page that reports the code does not exist says so', () async {
    final notFound = File('test/fixtures/trackable_not_found.html')
        .readAsStringSync();
    final client = await clientWith((_) async => Response(notFound, 200));
    expect(
      () => client.lookupTrackable('TBZZZZZ'),
      throwsA(
        isA<TrackableLookupException>().having(
          (error) => error.message,
          'message',
          'No trackable with code TBZZZZZ',
        ),
      ),
    );
  });

  test('an unreadable page says so', () async {
    final client = await clientWith(
      (_) async => Response('<html></html>', 200),
    );
    expect(
      () => client.lookupTrackable('TB7VEQH'),
      throwsA(isA<TrackableLookupException>()),
    );
  });

  test('an invalid code is rejected without a request', () async {
    final client = await clientWith((_) async => Response(page, 200));
    expect(
      () => client.lookupTrackable('not a code'),
      throwsA(isA<TrackableLookupException>()),
    );
    expect(requests, isEmpty);
  });
}
