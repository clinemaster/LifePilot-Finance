import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../l10n/locale_providers.dart';
import '../../features/onboarding/data/credential_vault.dart';
import '../storage/credential_store.dart';

/// Everything that can go wrong between tapping Save and hearing back.
///
/// One sealed type, because the four cases need four different responses
/// from the user and the screen has to switch over them exhaustively:
/// there is nothing to do about a server bug, something to do about a
/// validation error, something different about an expired sign-in, and
/// "try again in a minute" about a network that is not there.
sealed class ApiFailure implements Exception {
  const ApiFailure(this.message);

  /// Safe to show. No status codes, no stack traces, no JSON.
  final String message;

  @override
  String toString() => '$runtimeType: $message';
}

/// The phone could not reach the server at all.
final class ApiUnreachable extends ApiFailure {
  const ApiUnreachable([
    super.message =
        'Could not reach LifePilot. Check your connection and try again.',
  ]);
}

/// The credential was missing, expired or refused.
final class ApiUnauthorized extends ApiFailure {
  const ApiUnauthorized([
    super.message = 'Your sign-in has expired. Sign in again to continue.',
  ]);
}

/// The server rejected the request, with reasons per field.
///
/// [errors] is keyed by the field name the server used, which matches the
/// names the write serializer accepts, so a form can put each message
/// beside the control that produced it instead of showing one lump at the
/// top and leaving the user to hunt.
final class ApiRejected extends ApiFailure {
  const ApiRejected(super.message, {this.errors = const {}});

  final Map<String, String> errors;

  String? forField(String field) => errors[field];
}

/// The record is not there.
final class ApiNotFound extends ApiFailure {
  const ApiNotFound([super.message = 'That record no longer exists.']);
}

/// Anything else: a 500, a proxy error page, a response that is not JSON.
final class ApiBroken extends ApiFailure {
  const ApiBroken([
    super.message = 'Something went wrong on the server. Please try again.',
  ]);
}

/// The one place that talks to the backend.
///
/// ## What it is for
///
/// Three things no caller should repeat: attaching the credential, turning
/// a status code into one of the failures above, and making sure a request
/// that will never answer gives up rather than leaving a spinner on screen
/// forever. Everything else — what the paths are, what the bodies mean —
/// belongs to the repositories above it.
///
/// ## Why the token is read per request
///
/// It lives in the keystore and is refreshed in the background at launch
/// (Phase 12), so a copy held in memory here would be the stale one by the
/// time it mattered. A keystore read is a few milliseconds against a
/// network round trip.
class ApiClient {
  ApiClient({
    required this.config,
    required this.vault,
    http.Client? client,
    this.timeout = const Duration(seconds: 15),
    String Function()? language,
  }) : _client = client ?? http.Client(),
       _language = language ?? _english;

  final ApiConfig config;
  final CredentialVault vault;
  final Duration timeout;
  final http.Client _client;

  /// The language tag to ask the server to answer in.
  ///
  /// A callback, not a value: the user can change language without the
  /// client being rebuilt, and asking at send time means the next
  /// request is in the new language rather than the one after a
  /// restart.
  final String Function() _language;

  static String _english() => 'en';

  Uri _url(String path, [Map<String, String?>? query]) {
    final base = Uri.parse(config.normalizedBaseUrl);
    final parameters = <String, String>{
      for (final entry in (query ?? {}).entries)
        if (entry.value != null && entry.value!.isNotEmpty)
          entry.key: entry.value!,
    };

    return base.replace(
      path: '${base.path}/api/v1$path',
      queryParameters: parameters.isEmpty ? null : parameters,
    );
  }

  Future<Map<String, String>> _headers({bool withBody = false}) async {
    // The signed-in user's credential first. The development token is a
    // fallback for a build that has a server but no Google sign-in yet —
    // see ApiConfig.developmentToken — and never overrides a real one.
    final stored = await vault.readIdToken();
    final token = (stored == null || stored.isEmpty)
        ? config.developmentToken
        : stored;

    return {
      'Accept': 'application/json',
      // The language the answer should come back in. The server writes
      // notification wording and assistant answers, and a Kiswahili app
      // showing English sentences from the server is the half-translated
      // state that makes people distrust the rest.
      'Accept-Language': _language(),
      if (withBody) 'Content-Type': 'application/json',
      if (token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  Future<Map<String, dynamic>> get(
    String path, {
    Map<String, String?>? query,
  }) async => _send(() async =>
      _client.get(_url(path, query), headers: await _headers()));

  Future<Map<String, dynamic>> post(String path, Map<String, Object?> body) =>
      _send(() async => _client.post(
            _url(path),
            headers: await _headers(withBody: true),
            body: jsonEncode(body),
          ));

  Future<Map<String, dynamic>> patch(String path, Map<String, Object?> body) =>
      _send(() async => _client.patch(
            _url(path),
            headers: await _headers(withBody: true),
            body: jsonEncode(body),
          ));

  Future<void> delete(String path) async {
    await _send(
      () async => _client.delete(_url(path), headers: await _headers()),
    );
  }

  /// Runs one request and turns whatever comes back into data or a failure.
  Future<Map<String, dynamic>> _send(
    Future<http.Response> Function() request,
  ) async {
    final http.Response response;
    try {
      response = await request().timeout(timeout);
    } on TimeoutException {
      // A server that is reachable but not answering is, to the person
      // holding the phone, the same as one that is not there.
      throw const ApiUnreachable();
    } on Object {
      // Socket errors, DNS failures, a TLS handshake that fails: all of
      // them mean the same thing to the user and none of their messages
      // are fit to show.
      throw const ApiUnreachable();
    }

    final status = response.statusCode;

    if (status == 204 || response.body.isEmpty) {
      if (status >= 400) throw _failureFor(status, const {});
      return const {};
    }

    Map<String, dynamic> body;
    try {
      final decoded = jsonDecode(response.body);
      body = decoded is Map<String, dynamic> ? decoded : {'detail': decoded};
    } on FormatException {
      // A proxy error page, or a tunnel that returned HTML. Not something
      // the user can act on beyond trying again.
      throw status >= 400 ? _failureFor(status, const {}) : const ApiBroken();
    }

    if (status >= 400) throw _failureFor(status, body);
    return body;
  }

  ApiFailure _failureFor(int status, Map<String, dynamic> body) =>
      switch (status) {
        401 || 403 => const ApiUnauthorized(),
        404 => const ApiNotFound(),
        400 || 409 || 422 => _rejection(body),
        _ => const ApiBroken(),
      };

  /// Turns the server's field-keyed errors into something a form can use.
  ///
  /// The server speaks DRF's shape — `{"amount_minor": ["Amount must be
  /// greater than zero."]}` — and the first message per field is the one
  /// worth showing; a control can only carry one line.
  ApiRejected _rejection(Map<String, dynamic> body) {
    final errors = <String, String>{};

    for (final entry in body.entries) {
      final value = entry.value;
      final message = switch (value) {
        List<Object?> list when list.isNotEmpty => '${list.first}',
        String text => text,
        _ => null,
      };
      if (message != null && message.isNotEmpty) errors[entry.key] = message;
    }

    // Prefer a general message if the server sent one; otherwise lead with
    // whichever field failed, so a snackbar says something specific.
    final headline =
        errors['detail'] ?? errors['non_field_errors'] ?? errors.values.firstOrNull;

    return ApiRejected(
      headline ?? 'The server would not accept that.',
      errors: errors,
    );
  }

  void close() => _client.close();
}

/// The configured backend. Reading it does not open a connection.
final apiConfigProvider = Provider<ApiConfig>(
  (ref) => ApiConfig.fromEnvironment,
);

/// The client, or null when this build has no server to talk to.
///
/// Null rather than a client pointed at nothing: a caller has to decide
/// what to do without a backend, and a null that will not compile away is
/// a better reminder than a client whose every call fails.
final apiClientProvider = Provider<ApiClient?>((ref) {
  final config = ref.watch(apiConfigProvider);
  if (!config.isUsable) return null;

  final client = ApiClient(
    config: config,
    vault: CredentialVault(ref.watch(credentialStoreProvider)),
    // Read per request rather than watched: watching would rebuild the
    // client — and every repository holding it — on a language change,
    // for a header it can just as well look up when it sends.
    language: () => ref.read(effectiveLanguageProvider).code,
  );
  ref.onDispose(client.close);
  return client;
});
