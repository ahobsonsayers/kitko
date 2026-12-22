import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/api/cache_details.dart';
import 'package:geocache/api/error_message.dart';
import 'package:geocache/api/geocaching_client.dart';
import 'package:geocache/api/log_models.dart';
import 'package:geocache/auth/session_store.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';

import 'support/in_memory_secure_storage.dart';
import 'support/mock_client.dart';

void main() {
  final logPage = File('test/fixtures/log_page.html').readAsStringSync();
  final logbookJson = File('test/fixtures/logbook.json').readAsStringSync();
  late List<Request> requests;
  late SessionStore session;

  setUp(() async {
    requests = [];
    session = SessionStore(InMemorySecureStorage());
    await session.save({'gspkauth': 'tok123'});
    await session.saveUserAgent('TestUA/1.0');
  });

  GeocachingClient clientWith(FutureOr<Response> Function(Request) answer) =>
      GeocachingClient(
        session,
        client: MockClient((request) async {
          requests.add(request);
          if (request.url.path.contains('oauth/token')) return tokenResponse();
          return answer(request);
        }),
      );

  test('the log form reads the page', () async {
    final client = clientWith((_) async => Response(logPage, 200));

    final info = await client.loadLogForm('GC12345');

    expect(info.logTypes, [2, 3, 4, 45, 47]);
    expect(info.totalTrackables, 21);
    expect(info.trackables.single.referenceCode, 'TB123');
    final page = requests.singleWhere(
      (r) => r.url.path == '/live/geocache/GC12345/log',
    );
    expect(page.headers['Authorization'], 'Bearer at-1');
  });

  test('a page we cannot read falls back to the local types', () async {
    final client = clientWith(
      (_) async => Response('<html>sign in</html>', 200),
    );

    final info = await client.loadLogForm('GC12345');

    expect(info.logTypes, [2, 3, 4, 45]);
    expect(info.trackables, isEmpty);
  });

  test('a sign-in page means the session is gone', () async {
    final client = clientWith(
      (_) async => Response(
        '<html><form action="/account/signin">'
        '<input name="UsernameOrEmail"></form></html>',
        200,
      ),
    );

    expect(
      client.loadLogForm('GC12345'),
      throwsA(isA<SessionExpiredException>()),
    );
  });

  test('the favourite balance is an integer', () async {
    var body = '3';
    final client = clientWith((_) async => Response(body, 200));

    expect(await client.loadFavoritePoints('PR12345'), 3);
    body = '"three"';
    expect(await client.loadFavoritePoints('PR12345'), isNull);
    expect(
      requests.last.url.path,
      '/api/proxy/web/v1/users/PR12345/availablefavoritepoints',
    );
  });

  test('the inventory is a bare array', () async {
    final client = clientWith(
      (_) async =>
          Response('[{"name":"Red Bug","referenceCode":"TB123"}]', 200),
    );

    final inventory = await client.loadTrackableInventory();

    expect(inventory.single.referenceCode, 'TB123');
    expect(inventory.single.name, 'Red Bug');
    final request = requests.singleWhere(
      (r) => r.url.path == '/api/proxy/trackables',
    );
    expect(request.url.queryParameters['inInventory'], 'true');
  });

  LogDraft draft({
    bool favorite = false,
    List<TrackableAction> trackables = const [],
    List<String> imageGuids = const [],
  }) => LogDraft(
    geocode: 'GC12345',
    typeId: 2,
    date: DateTime(2026, 12, 7, 14, 5),
    html: '<p>TFTC</p>',
    favorite: favorite,
    trackables: trackables,
    imageGuids: imageGuids,
  );

  GeocachingClient writeClient({
    required FutureOr<Response> Function(Request request) create,
    FutureOr<Response> Function()? csrf,
  }) => clientWith((request) async {
    if (request.url.path == '/api/auth/csrf') {
      return Response(
        '{"csrfToken":"${csrf == null ? 'csrf-1' : (await csrf()).body}"}',
        200,
      );
    }
    if (request.url.path.contains('createGeocacheLog')) return create(request);
    return Response('', 404);
  });

  test('createLog sends the CSRF header, the bearer and the body', () async {
    final client = writeClient(
      create: (_) async =>
          Response('[{"result":{"data":{"logReferenceCode":"GL123"}}}]', 200),
    );

    expect(await client.createLog(draft()), 'GL123');

    final create = requests.singleWhere(
      (r) => r.url.path.contains('createGeocacheLog'),
    );
    expect(create.url.queryParameters['batch'], '1');
    expect(create.headers['CSRF-Token'], 'csrf-1');
    expect(create.headers['Authorization'], 'Bearer at-1');
    final entry =
        (jsonDecode(create.body) as Map<String, dynamic>)['0']
            as Map<String, dynamic>;
    expect(entry['referenceCode'], 'GC12345');
    final body = entry['body'] as Map<String, dynamic>;
    expect(body['logType'], 2);
    expect(body['logDate'], '2026-12-07T14:05:00');
    expect(body['logText'], '<p>TFTC</p>');
    expect(body['trackables'], isEmpty);
    expect(body.containsKey('usedFavoritePoint'), isFalse);
  });

  test('a favourite and trackable actions reach the body', () async {
    final client = writeClient(
      create: (_) async =>
          Response('[{"result":{"data":{"logReferenceCode":"GL123"}}}]', 200),
    );

    await client.createLog(
      draft(
        favorite: true,
        trackables: const [
          TrackableAction('TB123', TrackableActionKind.visit),
          TrackableAction('TB456', TrackableActionKind.drop),
          TrackableAction('TB789', TrackableActionKind.none),
        ],
      ),
    );

    final create = requests.singleWhere(
      (r) => r.url.path.contains('createGeocacheLog'),
    );
    final entry =
        (jsonDecode(create.body) as Map<String, dynamic>)['0']
            as Map<String, dynamic>;
    final body = entry['body'] as Map<String, dynamic>;
    expect(body['usedFavoritePoint'], isTrue);
    expect(body['trackables'], [
      {'trackableCode': 'TB123', 'trackableLogTypeId': 75},
      {'trackableCode': 'TB456', 'trackableLogTypeId': 14},
    ]);
  });

  test('a sign-in page from the CSRF call is a dead session', () async {
    final client = clientWith((request) async {
      if (request.url.path == '/api/auth/csrf') {
        return Response(
          '<html><form action="/account/signin"></form></html>',
          200,
        );
      }
      return Response('', 200);
    });

    await expectLater(
      client.createLog(draft()),
      throwsA(isA<SessionExpiredException>()),
    );
  });

  test('an id-only sign-in page is a dead session too', () async {
    final client = clientWith((request) async {
      if (request.url.path == '/api/auth/csrf') {
        return Response('<html><input id="UsernameOrEmail"></html>', 200);
      }
      return Response('', 200);
    });

    await expectLater(
      client.createLog(draft()),
      throwsA(isA<SessionExpiredException>()),
    );
  });

  test('a sign-in page instead of a log reply is a dead session', () async {
    final client = writeClient(
      create: (_) async =>
          Response('<html><form action="/account/signin"></form></html>', 200),
    );

    await expectLater(
      client.createLog(draft()),
      throwsA(isA<SessionExpiredException>()),
    );
  });

  test('a 403 refreshes the CSRF once and retries', () async {
    var creates = 0;
    var csrfCalls = 0;
    final client = writeClient(
      csrf: () {
        csrfCalls++;
        return Response('csrf-$csrfCalls', 200);
      },
      create: (_) async {
        creates++;
        if (creates == 1) return Response('', 403);
        return Response(
          '[{"result":{"data":{"logReferenceCode":"GL123"}}}]',
          200,
        );
      },
    );

    expect(await client.createLog(draft()), 'GL123');
    expect(csrfCalls, 2);
    expect(creates, 2);
    final second = requests
        .where((r) => r.url.path.contains('createGeocacheLog'))
        .last;
    expect(second.headers['CSRF-Token'], 'csrf-2');
  });

  test('a second 403 is a session expiry', () async {
    var creates = 0;
    final client = writeClient(
      create: (_) async {
        creates++;
        return Response('', 403);
      },
    );

    await expectLater(
      client.createLog(draft()),
      throwsA(isA<SessionExpiredException>()),
    );
    expect(creates, 2);
  });

  test('a tRPC error message is shown', () async {
    final client = writeClient(
      create: (_) async => Response(
        '[{"error":{"json":{"message":"You already logged this cache."}}}]',
        400,
      ),
    );

    expect(
      client.createLog(draft()),
      throwsA(
        isA<LogPostException>().having(
          (error) => error.message,
          'message',
          'You already logged this cache.',
        ),
      ),
    );
  });

  test('uploadLogPhoto posts one jpeg part', () async {
    final picture = clientWith((request) async {
      if (request.url.path == '/api/auth/csrf') {
        return Response('{"csrfToken":"csrf-1"}', 200);
      }
      if (request.url.path == '/api/live/v1/logs/GL123/images') {
        return Response('{"guid":"g1","url":"https://img.example/1.jpg"}', 200);
      }
      return Response('', 404);
    });

    final guid = await picture.uploadLogPhoto(
      'GL123',
      Uint8List.fromList([1, 2, 3]),
    );

    expect(guid, 'g1');
    final upload = requests.singleWhere(
      (r) => r.url.path == '/api/live/v1/logs/GL123/images',
    );
    expect(upload.headers['CSRF-Token'], 'csrf-1');
    final raw = String.fromCharCodes(upload.bodyBytes);
    expect(raw, contains('name="image"'));
    expect(raw, contains('filename="log.jpg"'));
    expect(raw, contains('content-type: image/jpeg'));
  });

  test('an upload after create reuses the CSRF token', () async {
    var csrfCalls = 0;
    final client = clientWith((request) async {
      if (request.url.path == '/api/auth/csrf') {
        csrfCalls++;
        return Response('{"csrfToken":"csrf-1"}', 200);
      }
      if (request.url.path.contains('createGeocacheLog')) {
        return Response(
          '[{"result":{"data":{"logReferenceCode":"GL1"}}}]',
          200,
        );
      }
      if (request.url.path == '/api/live/v1/logs/GL1/images') {
        return Response('{"guid":"g1","url":"u"}', 200);
      }
      return Response('', 404);
    });

    await client.createLog(draft());
    await client.uploadLogPhoto('GL1', Uint8List.fromList([1]));

    expect(csrfCalls, 1);
  });

  test('describeLogPhoto sends the name and description', () async {
    final client = clientWith((request) async {
      if (request.url.path == '/api/auth/csrf') {
        return Response('{"csrfToken":"csrf-1"}', 200);
      }
      if (request.url.path == '/api/live/v1/images/GL123/g1/replace') {
        return Response('{"url":"https://img.example/1.jpg"}', 200);
      }
      return Response('', 404);
    });

    await client.describeLogPhoto(
      'GL123',
      'g1',
      name: 'Red Bug',
      description: 'On the trail',
    );

    final put = requests.singleWhere(
      (r) => r.url.path == '/api/live/v1/images/GL123/g1/replace',
    );
    expect(put.headers['CSRF-Token'], 'csrf-1');
    expect(put.body, contains('name=Red+Bug'));
    expect(put.body, contains('description=On+the+trail'));
  });

  test('a 403 on the upload refreshes the CSRF once and retries', () async {
    var uploads = 0;
    var csrfCalls = 0;
    final client = clientWith((request) async {
      if (request.url.path == '/api/auth/csrf') {
        csrfCalls++;
        return Response('{"csrfToken":"csrf-$csrfCalls"}', 200);
      }
      if (request.url.path == '/api/live/v1/logs/GL123/images') {
        uploads++;
        if (uploads == 1) return Response('', 403);
        return Response('{"guid":"g1","url":"https://img.example/1.jpg"}', 200);
      }
      return Response('', 404);
    });

    expect(await client.uploadLogPhoto('GL123', Uint8List.fromList([1])), 'g1');
    expect(uploads, 2);
    expect(csrfCalls, 2);
    final second = requests
        .where((r) => r.url.path == '/api/live/v1/logs/GL123/images')
        .last;
    expect(second.headers['CSRF-Token'], 'csrf-2');
  });

  test('a second 403 on the upload is a session expiry', () async {
    var csrfCalls = 0;
    final client = clientWith((request) async {
      if (request.url.path == '/api/auth/csrf') {
        csrfCalls++;
        return Response('{"csrfToken":"csrf-$csrfCalls"}', 200);
      }
      if (request.url.path == '/api/live/v1/logs/GL123/images') {
        return Response('', 403);
      }
      return Response('', 404);
    });

    await expectLater(
      client.uploadLogPhoto('GL123', Uint8List.fromList([1])),
      throwsA(isA<SessionExpiredException>()),
    );
    expect(csrfCalls, 2);
  });

  test('a 403 on the replace refreshes the CSRF once and retries', () async {
    var puts = 0;
    var csrfCalls = 0;
    final client = clientWith((request) async {
      if (request.url.path == '/api/auth/csrf') {
        csrfCalls++;
        return Response('{"csrfToken":"csrf-$csrfCalls"}', 200);
      }
      if (request.url.path == '/api/live/v1/images/GL123/g1/replace') {
        puts++;
        if (puts == 1) return Response('', 403);
        return Response('{"url":"https://img.example/1.jpg"}', 200);
      }
      return Response('', 404);
    });

    await client.describeLogPhoto(
      'GL123',
      'g1',
      name: 'Red Bug',
      description: '',
    );
    expect(puts, 2);
    expect(csrfCalls, 2);
  });

  test('my logs ask for the own-log filter', () async {
    const details = CacheDetails(geocode: 'GC1', userToken: 'tkn-1');
    final client = clientWith((_) async => Response(logbookJson, 200));

    final logs = await client.fetchMyLogs(details, logPage: 2);

    expect(logs, hasLength(10));
    final call = requests.singleWhere(
      (r) => r.url.path == '/seek/geocache.logbook',
    );
    expect(call.url.queryParameters['sp'], 'true');
    expect(call.url.queryParameters['idx'], '2');
    expect(call.url.queryParameters['num'], '25');
    expect(call.url.queryParameters['tkn'], 'tkn-1');
  });

  test('an update posts the log code, the images and the favourite', () async {
    final client = clientWith((request) async {
      if (request.url.path == '/api/auth/csrf') {
        return Response('{"csrfToken":"csrf-1"}', 200);
      }
      if (request.url.path.contains('updateGeocacheLog')) {
        return Response('', 200);
      }
      return Response('', 404);
    });

    await client.updateLog(
      'GL1',
      draft(favorite: true, imageGuids: const ['img-1-0']),
    );

    final call = requests.singleWhere(
      (r) => r.url.path.contains('updateGeocacheLog'),
    );
    final entry =
        (jsonDecode(call.body) as Map<String, dynamic>)['0']
            as Map<String, dynamic>;
    expect(entry['referenceCode'], 'GL1');
    final body = entry['body'] as Map<String, dynamic>;
    expect(body['images'], ['img-1-0']);
    expect(body['usedFavoritePoint'], isTrue);
    expect(body['trackables'], isEmpty);
  });

  test('an update without a favourite sends false, not nothing', () async {
    final client = clientWith((request) async {
      if (request.url.path == '/api/auth/csrf') {
        return Response('{"csrfToken":"csrf-1"}', 200);
      }
      if (request.url.path.contains('updateGeocacheLog')) {
        return Response('', 200);
      }
      return Response('', 404);
    });

    await client.updateLog('GL1', draft());

    final call = requests.singleWhere(
      (r) => r.url.path.contains('updateGeocacheLog'),
    );
    final body =
        ((jsonDecode(call.body) as Map<String, dynamic>)['0']
                as Map<String, dynamic>)['body']
            as Map<String, dynamic>;
    expect(body['usedFavoritePoint'], isFalse);
  });

  test('a delete posts the code and a reason', () async {
    final client = clientWith((request) async {
      if (request.url.path == '/api/auth/csrf') {
        return Response('{"csrfToken":"csrf-1"}', 200);
      }
      if (request.url.path.contains('deleteGeocacheLog')) {
        return Response('', 200);
      }
      return Response('', 404);
    });

    await client.deleteLog('GL1');

    final call = requests.singleWhere(
      (r) => r.url.path.contains('deleteGeocacheLog'),
    );
    final entry =
        (jsonDecode(call.body) as Map<String, dynamic>)['0']
            as Map<String, dynamic>;
    expect(entry['referenceCode'], 'GL1');
    expect(entry['reasonText'], isNotEmpty);
  });

  test('a 403 on a delete refreshes the CSRF once and retries', () async {
    var deletes = 0;
    var csrfCalls = 0;
    final client = clientWith((request) async {
      if (request.url.path == '/api/auth/csrf') {
        csrfCalls++;
        return Response('{"csrfToken":"csrf-$csrfCalls"}', 200);
      }
      if (request.url.path.contains('deleteGeocacheLog')) {
        deletes++;
        if (deletes == 1) return Response('', 403);
        return Response('', 200);
      }
      return Response('', 404);
    });

    await client.deleteLog('GL1');

    expect(deletes, 2);
    expect(csrfCalls, 2);
  });

  test('a second 403 on an update is a session expiry', () async {
    final client = clientWith((request) async {
      if (request.url.path == '/api/auth/csrf') {
        return Response('{"csrfToken":"csrf-1"}', 200);
      }
      if (request.url.path.contains('updateGeocacheLog')) {
        return Response('', 403);
      }
      return Response('', 404);
    });

    await expectLater(
      client.updateLog('GL1', draft()),
      throwsA(isA<SessionExpiredException>()),
    );
  });

  test('a sign-in page instead of a delete answer is a dead session', () async {
    final client = clientWith((request) async {
      if (request.url.path == '/api/auth/csrf') {
        return Response('{"csrfToken":"csrf-1"}', 200);
      }
      if (request.url.path.contains('deleteGeocacheLog')) {
        return Response(
          '<html><form action="/account/signin"></form></html>',
          200,
        );
      }
      return Response('', 404);
    });

    await expectLater(
      client.deleteLog('GL1'),
      throwsA(isA<SessionExpiredException>()),
    );
  });

  test('a delete refusal keeps the site message', () async {
    final client = clientWith((request) async {
      if (request.url.path == '/api/auth/csrf') {
        return Response('{"csrfToken":"csrf-1"}', 200);
      }
      if (request.url.path.contains('deleteGeocacheLog')) {
        return Response(
          '[{"error":{"json":{"message":"This log cannot be deleted."}}}]',
          400,
        );
      }
      return Response('', 404);
    });

    await expectLater(
      client.deleteLog('GL1'),
      throwsA(
        isA<LogPostException>().having(
          (error) => error.message,
          'message',
          'This log cannot be deleted.',
        ),
      ),
    );
  });

  test(
    'a sign-in page instead of an upload answer is a dead session',
    () async {
      final client = clientWith((request) async {
        if (request.url.path == '/api/auth/csrf') {
          return Response('{"csrfToken":"csrf-1"}', 200);
        }
        if (request.url.path == '/api/live/v1/logs/GL123/images') {
          return Response(
            '<html><form action="/account/signin"></form></html>',
            200,
          );
        }
        return Response('', 404);
      });

      await expectLater(
        client.uploadLogPhoto('GL123', Uint8List.fromList([1])),
        throwsA(isA<SessionExpiredException>()),
      );
    },
  );

  test(
    'a sign-in page instead of a replace answer is a dead session',
    () async {
      final client = clientWith((request) async {
        if (request.url.path == '/api/auth/csrf') {
          return Response('{"csrfToken":"csrf-1"}', 200);
        }
        if (request.url.path == '/api/live/v1/images/GL123/g1/replace') {
          return Response(
            '<html><form action="/account/signin"></form></html>',
            200,
          );
        }
        return Response('', 404);
      });

      await expectLater(
        client.describeLogPhoto(
          'GL123',
          'g1',
          name: 'Red Bug',
          description: '',
        ),
        throwsA(isA<SessionExpiredException>()),
      );
    },
  );

  test('requestErrorMessage returns the site message', () {
    expect(
      requestErrorMessage(const LogPostException('You already logged this.')),
      'You already logged this.',
    );
  });
}
