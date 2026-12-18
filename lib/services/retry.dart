import 'dart:async';
import 'dart:math';

import 'package:http/http.dart' as http;

/// Bounded retry with exponential backoff + jitter for transient network
/// failures.
///
/// IDEMPOTENT OPERATIONS ONLY. This helper is for reads that can safely run
/// more than once — HTTP GETs such as the music search and the shared music
/// library. NEVER wrap a non-idempotent mutation in it: economy calls
/// (sendGift, claims, purchases), the room-music upload POST and the push
/// POST must run at most once, because a retry after a timeout can apply
/// the mutation twice (the first attempt may have reached the server even
/// though the client never saw the answer). Those call sites get a timeout
/// only, no retry.
///
/// A failure is retried only when it is plausibly transient:
///   * [TimeoutException] — the attempt ran past its deadline;
///   * [http.ClientException] — connection/DNS/socket failure (package:http
///     wraps the platform error in this type on both IO and web);
///   * [HttpStatusException] with a 5xx status — the server (or a proxy in
///     front of it) failed, a later attempt may succeed.
///
/// Everything else — 4xx answers, parse errors, programming errors — is
/// rethrown immediately: retrying cannot change the outcome.

/// An HTTP response whose status code the caller treats as a failure.
///
/// Thrown inside a retry operation so [isTransientError] can tell a
/// retryable 5xx from a final 4xx. Callers that prefer to inspect the
/// response themselves should use [retryingHttpGet], which already does
/// this for 5xx and returns every other response untouched.
class HttpStatusException implements Exception {
  const HttpStatusException(this.statusCode, [this.message = '']);

  final int statusCode;
  final String message;

  /// True for 500–599: the only statuses worth retrying.
  bool get isServerError => statusCode >= 500 && statusCode <= 599;

  @override
  String toString() => message.isEmpty
      ? 'HttpStatusException($statusCode)'
      : 'HttpStatusException($statusCode): $message';
}

/// Whether [error] is a transient network failure worth another attempt.
/// See the library doc for the exact set; anything else returns false.
bool isTransientError(Object error) {
  if (error is TimeoutException) return true;
  if (error is http.ClientException) return true;
  if (error is HttpStatusException) return error.isServerError;
  return false;
}

/// Runs [operation] up to [maxAttempts] times (default 3: the first try
/// plus two retries), waiting between attempts with exponential backoff
/// and jitter.
///
/// The wait before retry `n` (1-based) is
/// `min(initialDelay * 2^(n-1), maxDelay) * (0.5 + random)`, so it lands
/// between 0.5x and 1.5x of the capped exponential delay — clients that
/// failed together do not all retry in lockstep.
///
/// Only errors accepted by [retryIf] (default [isTransientError]) are
/// retried; any other error, and the error of the final attempt, is
/// rethrown as-is. [sleep] and [random] are injectable for tests.
Future<T> retryWithBackoff<T>(
  Future<T> Function() operation, {
  int maxAttempts = 3,
  Duration initialDelay = const Duration(milliseconds: 400),
  Duration maxDelay = const Duration(seconds: 4),
  bool Function(Object error)? retryIf,
  Future<void> Function(Duration delay)? sleep,
  Random? random,
}) async {
  if (maxAttempts < 1) {
    throw ArgumentError.value(maxAttempts, 'maxAttempts', 'must be >= 1');
  }
  final shouldRetry = retryIf ?? isTransientError;
  final wait = sleep ?? Future<void>.delayed;
  final rng = random ?? Random();

  var attempt = 0;
  while (true) {
    attempt++;
    try {
      return await operation();
    } catch (error) {
      if (attempt >= maxAttempts || !shouldRetry(error)) rethrow;
      // Exponential backoff for the retry that follows this attempt:
      // initialDelay, 2x, 4x, ... capped at maxDelay, then jittered.
      final exponentialMicros =
          initialDelay.inMicroseconds * (1 << (attempt - 1));
      final cappedMicros = min(exponentialMicros, maxDelay.inMicroseconds);
      final jitteredMicros = (cappedMicros * (0.5 + rng.nextDouble())).round();
      await wait(Duration(microseconds: jitteredMicros));
    }
  }
}

/// GETs [uri] with a per-attempt [timeout], retrying transient failures
/// (timeout, connection error, 5xx) via [retryWithBackoff].
///
/// A 5xx answer is thrown as [HttpStatusException] inside the retry loop,
/// so after the final attempt the caller sees that exception rather than
/// a response. Every other response — including 4xx — is returned for the
/// caller to judge, exactly like a plain `http.get`.
///
/// [client] is injectable for tests and is NOT closed here; when omitted,
/// each attempt uses the top-level `http.get` (which owns its client).
Future<http.Response> retryingHttpGet(
  Uri uri, {
  Map<String, String>? headers,
  Duration timeout = const Duration(seconds: 10),
  int maxAttempts = 3,
  http.Client? client,
  Future<void> Function(Duration delay)? sleep,
  Random? random,
}) {
  return retryWithBackoff<http.Response>(
    () async {
      final request = client != null
          ? client.get(uri, headers: headers)
          : http.get(uri, headers: headers);
      final response = await request.timeout(timeout);
      if (response.statusCode >= 500 && response.statusCode <= 599) {
        throw HttpStatusException(response.statusCode, 'GET $uri');
      }
      return response;
    },
    maxAttempts: maxAttempts,
    sleep: sleep,
    random: random,
  );
}
