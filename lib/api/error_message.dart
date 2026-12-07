import 'dart:async';

import 'package:http/http.dart' as http;

import 'cache_details.dart';
import 'geocaching_client.dart';
import 'log_models.dart';

/// A user-facing message for a failed cache request.
String requestErrorMessage(
  Object error, {
  String fallback = 'Something went wrong — try again',
}) {
  if (error is RateLimitedException) {
    return 'Geocaching.com is busy — wait a moment and try again';
  }
  if (error is http.ClientException) {
    return 'No connection to geocaching.com — check your network';
  }
  if (error is SearchFailedException) {
    return error.statusCode < 0
        ? 'The website sent a reply we could not read — try again'
        : 'The site answered with an error (HTTP ${error.statusCode}) — try again';
  }
  if (error is TimeoutException) {
    return 'The request timed out after 20s — try again';
  }
  if (error is LogPostException) return error.message;
  if (error is CacheDetailsException) return error.message;
  return fallback;
}
