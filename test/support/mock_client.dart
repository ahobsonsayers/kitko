import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart';
import 'package:http/testing.dart';

/// The bearer-token response the website returns for a valid session.
Response tokenResponse([String token = 'at-1']) => Response(
  jsonEncode({
    'access_token': token,
    'token_type': 'Bearer',
    'expires_in': 3600,
  }),
  200,
);

/// A mock client that answers the token request and the search request.
///
/// The search request is answered with [body]; every request is recorded in
/// [requests].
MockClient mockClient({
  required String body,
  int searchStatus = 200,
  List<Request>? requests,
  String token = 'at-1',
}) => MockClient((request) async {
  requests?.add(request);
  if (request.url.path.contains('oauth/token')) return tokenResponse(token);
  return Response(body, searchStatus);
});

/// A mock client that answers the token request and lets [search] answer
/// every search request, so a test can change the answer between searches.
/// Every request is recorded in [requests].
MockClient mockSearchClient(
  FutureOr<Response> Function(Request request) search, {
  List<Request>? requests,
  String token = 'at-1',
}) => MockClient((request) async {
  requests?.add(request);
  if (request.url.path.contains('oauth/token')) return tokenResponse(token);
  return search(request);
});

/// A server that accepts the connection but never answers the search.
MockClient stallingClient({List<Request>? requests}) =>
    mockSearchClient((_) => Completer<Response>().future, requests: requests);
