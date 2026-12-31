import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/api/cache_details.dart';
import 'package:kitko/api/error_message.dart';
import 'package:kitko/api/geocaching_client.dart';
import 'package:kitko/api/log_models.dart';
import 'package:kitko/auth/session_store.dart';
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

  GeocachingClient clientWith(
    FutureOr<Response> Function(Request) answer, {
    FutureOr<Response> Function(Request)? token,
    DateTime Function()? now,
  }) => GeocachingClient(
    session,
    client: MockClient((request) async {
      requests.add(request);
      if (request.url.path.contains('oauth/token')) {
        return token == null ? tokenResponse() : token(request);
      }
      return answer(request);
    }),
    now: now ?? DateTime.now,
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

  test('an edit reads the log edit page', () async {
    final client = clientWith((_) async => Response(logPage, 200));

    await client.loadLogForm('GC12345', logCode: 'GL1');

    final page = requests.singleWhere(
      (r) => r.url.path == '/live/geocache/GC12345/log/GL1/edit',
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

  for (final (name, path, body, call)
      in <(String, String, String, Future<Object?> Function(GeocachingClient))>[
        (
          'log form',
          '/live/geocache/GC12345/log',
          logPage,
          (client) => client.loadLogForm('GC12345'),
        ),
        (
          'favourite points',
          '/api/proxy/web/v1/users/PR1/availablefavoritepoints',
          '3',
          (client) => client.loadFavoritePoints('PR1'),
        ),
        (
          'trackable inventory',
          '/api/proxy/trackables',
          '[]',
          (client) => client.loadTrackableInventory(),
        ),
      ]) {
    test('a stale bearer token on the $name is refreshed once', () async {
      var tokens = 0;
      final client = clientWith(
        (request) async {
          if (request.url.path == path) {
            if (request.headers['Authorization'] == 'Bearer at-1') {
              return Response('', 403);
            }
            return Response(body, 200);
          }
          return Response('', 404);
        },
        token: (_) {
          tokens++;
          return tokenResponse('at-$tokens');
        },
      );

      await call(client);

      expect(tokens, 2);
    });
  }

  test('a rejected refreshed token is not kept for the next call', () async {
    var tokens = 0;
    final client = clientWith(
      (_) async => Response('', 403),
      token: (_) {
        tokens++;
        return tokenResponse('at-$tokens');
      },
    );

    await expectLater(
      client.loadLogForm('GC12345'),
      throwsA(isA<SessionExpiredException>()),
    );
    expect(tokens, 2);

    await expectLater(
      client.loadLogForm('GC12345'),
      throwsA(isA<SessionExpiredException>()),
    );
    expect(tokens, 4);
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

  test('an expired login cookie is removed from the session', () async {
    final client = clientWith(
      (_) async => Response(
        '[]',
        200,
        headers: {'set-cookie': 'gspkauth=; Max-Age=0; Path=/'},
      ),
    );

    await client.loadTrackableInventory();

    expect(await session.cookies(), isNot(contains('gspkauth')));
  });

  LogDraft draft({
    bool favorite = false,
    bool? includeFavorite,
    List<TrackableAction> trackables = const [],
    List<String> imageGuids = const [],
  }) => LogDraft(
    geocode: 'GC12345',
    typeId: 2,
    date: DateTime(2026, 12, 7, 14, 5),
    markdown: 'TFTC',
    favorite: favorite,
    includeFavorite: includeFavorite ?? favorite,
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
    expect(body['logText'], 'TFTC');
    expect(body['trackables'], isEmpty);
    expect(body.containsKey('usedFavoritePoint'), isFalse);
  });

  test('the token refreshes at 80% of its lifetime', () async {
    var clock = DateTime(2026, 1, 1);
    var tokens = 0;
    final client = clientWith(
      (_) async => Response('3', 200),
      now: () => clock,
      token: (_) {
        tokens++;
        return Response(
          jsonEncode({
            'access_token': 'at-$tokens',
            'token_type': 'Bearer',
            'expires_in': 100,
          }),
          200,
        );
      },
    );

    await client.loadFavoritePoints('PR1');
    clock = clock.add(const Duration(seconds: 79));
    await client.loadFavoritePoints('PR1');
    expect(tokens, 1);

    clock = clock.add(const Duration(seconds: 2));
    await client.loadFavoritePoints('PR1');
    expect(tokens, 2);
  });

  test('the CSRF cookie from the token reply is sent with the write', () async {
    final client = clientWith((request) async {
      if (request.url.path == '/api/auth/csrf') {
        return Response(
          '{"csrfToken":"csrf-1"}',
          200,
          headers: {
            'set-cookie':
                '__Host-next-auth.csrf-token=csrf-1%7Chash; Path=/; Secure; '
                'HttpOnly; SameSite=Lax,'
                '__Secure-next-auth.callback-url=https%3A%2F%2Fwww.geocaching.com; '
                'Path=/; HttpOnly; Secure; SameSite=Lax',
          },
        );
      }
      if (request.url.path.contains('createGeocacheLog')) {
        return Response(
          '[{"result":{"data":{"logReferenceCode":"GL123"}}}]',
          200,
        );
      }
      return Response('', 404);
    });

    expect(await client.createLog(draft()), 'GL123');
    final create = requests.singleWhere(
      (r) => r.url.path.contains('createGeocacheLog'),
    );
    expect(
      create.headers['Cookie'],
      contains('__Host-next-auth.csrf-token=csrf-1%7Chash'),
    );
  });

  test('a failed cookie save keeps the response', () async {
    final storage = RecordingSecureStorage();
    final failingSession = SessionStore(storage);
    await failingSession.save({'gspkauth': 'tok123'});
    storage.failing = true;
    final client = GeocachingClient(
      failingSession,
      client: MockClient((request) async {
        if (request.url.path.contains('oauth/token')) return tokenResponse();
        if (request.url.path == '/api/auth/csrf') {
          return Response(
            '{"csrfToken":"csrf-1"}',
            200,
            headers: {'set-cookie': 'csrf=1; Path=/'},
          );
        }
        if (request.url.path.contains('createGeocacheLog')) {
          return Response(
            '[{"result":{"data":{"logReferenceCode":"GL123"}}}]',
            200,
          );
        }
        return Response('', 404);
      }),
    );

    expect(await client.createLog(draft()), 'GL123');
  });

  test('parallel cookie replies keep every cookie', () async {
    final storage = RecordingSecureStorage();
    final sharedSession = SessionStore(storage);
    await sharedSession.save({'gspkauth': 'tok123'});
    storage.gate = Completer<void>();
    final client = GeocachingClient(
      sharedSession,
      client: MockClient((request) async {
        if (request.url.path.contains('oauth/token')) return tokenResponse();
        if (request.url.path.contains('users/PR1/')) {
          return Response('3', 200, headers: {'set-cookie': 'first=one'});
        }
        if (request.url.path.contains('users/PR2/')) {
          return Response('3', 200, headers: {'set-cookie': 'second=two'});
        }
        return Response('', 404);
      }),
    );

    final first = client.loadFavoritePoints('PR1');
    final second = client.loadFavoritePoints('PR2');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    storage.gate!.complete();
    await Future.wait([first, second]);

    final cookies = await sharedSession.cookies();
    expect(cookies['first'], 'one');
    expect(cookies['second'], 'two');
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

  for (final (name, body) in [
    ('form', '<html><form action="/account/signin"></form></html>'),
    ('id', '<html><input id="UsernameOrEmail"></html>'),
  ]) {
    test('a $name sign-in page from the CSRF call is a dead session', () async {
      final client = clientWith((request) async {
        if (request.url.path == '/api/auth/csrf') return Response(body, 200);
        return Response('', 200);
      });

      await expectLater(
        client.createLog(draft()),
        throwsA(isA<SessionExpiredException>()),
      );
    });
  }

  for (final (name, pattern, action)
      in <(String, String, Future<Object?> Function(GeocachingClient))>[
        (
          'a log reply',
          'createGeocacheLog',
          (client) => client.createLog(draft()),
        ),
        (
          'a delete answer',
          'deleteGeocacheLog',
          (client) => client.deleteLog('GL1'),
        ),
        (
          'an upload answer',
          '/api/live/v1/logs/GL123/images',
          (client) => client.uploadLogPhoto('GL123', Uint8List.fromList([1])),
        ),
        (
          'a replace answer',
          '/api/live/v1/images/GL123/g1/replace',
          (client) => client.describeLogPhoto(
            'GL123',
            'g1',
            name: 'Red Bug',
            description: '',
          ),
        ),
      ]) {
    test('a sign-in page instead of $name is a dead session', () async {
      final client = clientWith((request) async {
        if (request.url.path == '/api/auth/csrf') {
          return Response('{"csrfToken":"csrf-1"}', 200);
        }
        if (request.url.path.contains(pattern)) {
          return Response(
            '<html><form action="/account/signin"></form></html>',
            200,
          );
        }
        return Response('', 404);
      });

      await expectLater(
        action(client),
        throwsA(isA<SessionExpiredException>()),
      );
    });
  }

  test('a 403 on the CSRF fetch refreshes the token and retries', () async {
    var tokens = 0;
    var csrfCalls = 0;
    final client = clientWith(
      (request) async {
        if (request.url.path == '/api/auth/csrf') {
          csrfCalls++;
          if (request.headers['Authorization'] != 'Bearer at-2') {
            return Response('', 403);
          }
          return Response('{"csrfToken":"csrf-$csrfCalls"}', 200);
        }
        if (request.url.path.contains('createGeocacheLog')) {
          return Response(
            '[{"result":{"data":{"logReferenceCode":"GL123"}}}]',
            200,
          );
        }
        return Response('', 404);
      },
      token: (_) {
        tokens++;
        return tokenResponse('at-$tokens');
      },
    );

    expect(await client.createLog(draft()), 'GL123');
    expect(tokens, 2);
    expect(csrfCalls, 2);
    final create = requests.singleWhere(
      (r) => r.url.path.contains('createGeocacheLog'),
    );
    expect(create.headers['Authorization'], 'Bearer at-2');
    expect(create.headers['CSRF-Token'], 'csrf-2');
  });

  test('a 403 refreshes the token and CSRF once and retries', () async {
    var tokens = 0;
    var creates = 0;
    var csrfCalls = 0;
    final client = clientWith(
      (request) async {
        if (request.url.path == '/api/auth/csrf') {
          csrfCalls++;
          return Response('{"csrfToken":"csrf-$csrfCalls"}', 200);
        }
        if (request.url.path.contains('createGeocacheLog')) {
          creates++;
          if (creates == 1) return Response('', 403);
          return Response(
            '[{"result":{"data":{"logReferenceCode":"GL123"}}}]',
            200,
          );
        }
        return Response('', 404);
      },
      token: (_) {
        tokens++;
        return tokenResponse('at-$tokens');
      },
    );

    expect(await client.createLog(draft()), 'GL123');
    expect(tokens, 2);
    expect(csrfCalls, 2);
    expect(creates, 2);
    final secondCsrf = requests
        .where((r) => r.url.path == '/api/auth/csrf')
        .last;
    expect(secondCsrf.headers['Authorization'], 'Bearer at-2');
    final second = requests
        .where((r) => r.url.path.contains('createGeocacheLog'))
        .last;
    expect(second.headers['Authorization'], 'Bearer at-2');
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

  for (final (name, pattern, status, message, action)
      in <
        (
          String,
          String,
          int,
          String,
          Future<Object?> Function(GeocachingClient),
        )
      >[
        (
          'a create',
          'createGeocacheLog',
          400,
          'You already logged this cache.',
          (client) => client.createLog(draft()),
        ),
        (
          'an update',
          'updateGeocacheLog',
          200,
          'This log cannot be updated.',
          (client) => client.updateLog('GL1', draft()),
        ),
        (
          'a 200 delete',
          'deleteGeocacheLog',
          200,
          'This log cannot be deleted.',
          (client) => client.deleteLog('GL1'),
        ),
        (
          'a 400 delete',
          'deleteGeocacheLog',
          400,
          'This log cannot be deleted.',
          (client) => client.deleteLog('GL1'),
        ),
      ]) {
    test('$name refusal keeps the site message', () async {
      final client = clientWith((request) async {
        if (request.url.path == '/api/auth/csrf') {
          return Response('{"csrfToken":"csrf-1"}', 200);
        }
        if (request.url.path.contains(pattern)) {
          return Response(
            '[{"error":{"json":{"message":"$message"}}}]',
            status,
          );
        }
        return Response('', 404);
      });

      await expectLater(
        action(client),
        throwsA(
          isA<LogPostException>().having(
            (error) => error.message,
            'message',
            message,
          ),
        ),
      );
    });
  }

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
    expect(upload.headers['Accept'], contains('application/json'));
    final raw = String.fromCharCodes(upload.bodyBytes);
    expect(raw, contains('name="image"'));
    expect(raw, contains('filename="log.jpg"'));
    expect(raw, contains('content-type: image/jpeg'));
  });

  test('an upload answered with any 2xx success returns the guid', () async {
    final picture = clientWith((request) async {
      if (request.url.path == '/api/auth/csrf') {
        return Response('{"csrfToken":"csrf-1"}', 200);
      }
      if (request.url.path == '/api/live/v1/logs/GL123/images') {
        return Response('{"guid":"g1","url":"https://img.example/1.jpg"}', 201);
      }
      return Response('', 404);
    });

    expect(
      await picture.uploadLogPhoto('GL123', Uint8List.fromList([1])),
      'g1',
    );
  });

  test('an upload with a guid and a non-null url succeeds', () async {
    final picture = clientWith((request) async {
      if (request.url.path == '/api/auth/csrf') {
        return Response('{"csrfToken":"csrf-1"}', 200);
      }
      if (request.url.path == '/api/live/v1/logs/GL123/images') {
        return Response('{"guid":"g1","url":"","success":true}', 200);
      }
      return Response('', 404);
    });

    expect(
      await picture.uploadLogPhoto('GL123', Uint8List.fromList([1])),
      'g1',
    );
  });

  test('an upload fetches its own CSRF token', () async {
    var csrfCalls = 0;
    final client = clientWith((request) async {
      if (request.url.path == '/api/auth/csrf') {
        csrfCalls++;
        return Response('{"csrfToken":"csrf-$csrfCalls"}', 200);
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

    expect(csrfCalls, 2);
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
    expect(put.headers['Accept'], contains('application/json'));
    expect(put.headers['content-type'], contains('multipart/form-data'));
    final raw = String.fromCharCodes(put.bodyBytes);
    expect(raw, contains('name="name"'));
    expect(raw, contains('Red Bug'));
    expect(raw, contains('name="description"'));
    expect(raw, contains('On the trail'));
  });

  test('a replace answered with 201 succeeds', () async {
    final client = clientWith((request) async {
      if (request.url.path == '/api/auth/csrf') {
        return Response('{"csrfToken":"csrf-1"}', 200);
      }
      if (request.url.path == '/api/live/v1/images/GL123/g1/replace') {
        return Response('{"url":"https://img.example/1.jpg"}', 201);
      }
      return Response('', 404);
    });

    await client.describeLogPhoto(
      'GL123',
      'g1',
      name: 'Red Bug',
      description: '',
    );

    final put = requests.singleWhere(
      (r) => r.url.path == '/api/live/v1/images/GL123/g1/replace',
    );
    expect(put.method, 'PUT');
    expect(put.headers['CSRF-Token'], 'csrf-1');
    expect(put.headers['content-type'], contains('multipart/form-data'));
    final raw = String.fromCharCodes(put.bodyBytes);
    expect(raw, contains('name="name"'));
    expect(raw, contains('Red Bug'));
    expect(raw, isNot(contains('name="description"')));
  });

  test('deleteLogPhoto sends the log code and guid', () async {
    final client = clientWith((request) async {
      if (request.url.path == '/api/auth/csrf') {
        return Response('{"csrfToken":"csrf-1"}', 200);
      }
      if (request.url.path == '/api/live/v1/trpc/web.images.delete') {
        return Response('[{"result":{"data":{}}}]', 200);
      }
      return Response('', 404);
    });

    await client.deleteLogPhoto('GL123', 'g1');

    final delete = requests.singleWhere(
      (r) => r.url.path == '/api/live/v1/trpc/web.images.delete',
    );
    expect(delete.headers['CSRF-Token'], 'csrf-1');
    expect(delete.url.queryParameters['batch'], '1');
    final body = jsonDecode(delete.body) as Map<String, dynamic>;
    expect(body, {
      '0': {'refCode': 'GL123', 'guid': 'g1'},
    });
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
        return Response(
          '[{"result":{"data":{"logReferenceCode":"GL1"}}}]',
          200,
        );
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

  for (final (name, pattern, action, favorite, includeFavorite, expected)
      in <
        (
          String,
          String,
          Future<void> Function(GeocachingClient, LogDraft),
          bool,
          bool,
          bool?,
        )
      >[
        (
          'a basic account edit omits usedFavoritePoint',
          'updateGeocacheLog',
          (client, draft) => client.updateLog('GL1', draft),
          false,
          false,
          null,
        ),
        (
          'a basic account create omits usedFavoritePoint',
          'createGeocacheLog',
          (client, draft) async {
            await client.createLog(draft);
          },
          false,
          false,
          null,
        ),
        (
          'a premium edit without a favourite sends false',
          'updateGeocacheLog',
          (client, draft) => client.updateLog('GL1', draft),
          false,
          true,
          false,
        ),
      ]) {
    test(name, () async {
      final client = clientWith((request) async {
        if (request.url.path == '/api/auth/csrf') {
          return Response('{"csrfToken":"csrf-1"}', 200);
        }
        if (request.url.path.contains(pattern)) {
          return Response(
            '[{"result":{"data":{"logReferenceCode":"GL1"}}}]',
            200,
          );
        }
        return Response('', 404);
      });

      await action(
        client,
        draft(favorite: favorite, includeFavorite: includeFavorite),
      );

      final call = requests.singleWhere((r) => r.url.path.contains(pattern));
      final body =
          ((jsonDecode(call.body) as Map<String, dynamic>)['0']
                  as Map<String, dynamic>)['body']
              as Map<String, dynamic>;
      if (expected == null) {
        expect(body.containsKey('usedFavoritePoint'), isFalse);
      } else {
        expect(body['usedFavoritePoint'], expected);
      }
    });
  }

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

  test('requestErrorMessage returns the site message', () {
    expect(
      requestErrorMessage(const LogPostException('You already logged this.')),
      'You already logged this.',
    );
  });
}
