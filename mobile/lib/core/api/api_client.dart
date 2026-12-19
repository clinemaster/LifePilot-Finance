import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../l10n/locale_providers.dart';
import '../../features/onboarding/data/credential_vault.dart';
import '../../features/onboarding/domain/session_restore.dart';
import '../../features/onboarding/presentation/providers/auth_providers.dart';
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
///
/// [code] is the server's own name for the refusal, where it sent one.
/// Almost nothing needs it — the sentence is what a screen shows — but a
/// few refusals need a different **action** rather than a different
/// sentence, and reading prose to work out which is a second copy of the
/// refusal catalogue in Dart. See `backend/api/errors.py`.
final class ApiRejected extends ApiFailure {
  const ApiRejected(super.message, {this.errors = const {}, this.code = ''});

  final Map<String, String> errors;

  /// The refusal code, or empty for a refusal that did not carry one —
  /// which is every field-keyed 400, because those name a field instead.
  final String code;

  String? forField(String field) => errors[field];
}

/// The record is not there.
final class ApiNotFound extends ApiFailure {
  const ApiNotFound([
    super.message = 'That record no longer exists.',
    this.code = '',
  ]);

  final String code;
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
///
/// ## Why a 401 is retried once
///
/// A Google ID token lasts about an hour, and the app refreshes it at launch
/// and not again. For the request pattern this started with — short
/// idempotent reads — a 401 mapped to "your sign-in has expired" was an
/// honest answer and cost the user one tap.
///
/// It stops being honest once a request is expensive to lose. A credential
/// that expires part-way through a 10 MB upload on a weak connection takes
/// the whole transfer with it, and the user did nothing wrong and has no way
/// to tell. So on a 401 the client asks the provider for a fresh credential
/// without showing anybody anything, and if it gets one, sends the request
/// again — **once**. A second 401 is a real one.
///
/// Only a 401. A 403 is an answer about permission, and asking for a new
/// credential would not change it.
class ApiClient {
  ApiClient({
    required this.config,
    required this.vault,
    http.Client? client,
    this.timeout = const Duration(seconds: 15),
    String Function()? language,
    Future<bool> Function()? reissueCredential,
  }) : _client = client ?? http.Client(),
       _language = language ?? _english,
       _reissue = reissueCredential;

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

  /// Asks the sign-in provider for a fresh credential, silently.
  ///
  /// A callback rather than the auth repository itself, so this file stays
  /// free of anything Google-shaped and a test can describe a reissue that
  /// succeeds, one that fails, and a build that has none at all. True means
  /// a new credential is in the keystore and the request is worth repeating.
  ///
  /// Null for a client with no provider behind it — a build using the
  /// development token, and every test that does not ask for one.
  final Future<bool> Function()? _reissue;

  /// The reissue currently in flight, if any.
  ///
  /// The dashboard fires half a dozen requests at once, so one expired
  /// credential produces half a dozen simultaneous 401s. They need one
  /// reissue between them, not six: whoever arrives first starts it and the
  /// rest wait for the same answer.
  Future<bool>? _reissuing;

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

  /// For an endpoint that **replaces** rather than merges.
  ///
  /// One caller: a note's autosaved draft, which is a whole draft every
  /// time and not a patch to one. A `PATCH` there would invite a client to
  /// send half a draft and leave the server holding two halves typed at
  /// different moments.
  Future<Map<String, dynamic>> put(String path, Map<String, Object?> body) =>
      _send(() async => _client.put(
            _url(path),
            headers: await _headers(withBody: true),
            body: jsonEncode(body),
          ));

  Future<void> delete(String path) async {
    await _send(
      () async => _client.delete(_url(path), headers: await _headers()),
    );
  }

  /// A `DELETE` whose answer is a payload rather than an empty 204.
  ///
  /// Two callers. `DELETE /account/` asks to be deleted and comes back
  /// with the account and the date its grace window closes; `DELETE
  /// /categories/custom/{id}/` comes back with how many records it moved
  /// and where. Every other delete in this product answers 204, which is
  /// why the method above throws the body away.
  ///
  /// [query] exists for the second of those: the destination a re-file
  /// moves records to. A DELETE may legally carry a body and this client
  /// does not send one, so the parameter goes on the URL — which the
  /// server reads from either place.
  Future<Map<String, dynamic>> deleteJson(
    String path, {
    Map<String, String?>? query,
  }) => _send(
    () async => _client.delete(_url(path, query), headers: await _headers()),
  );

  /// Fetches a response that is **not JSON**, as text.
  ///
  /// One caller: a meeting's exported minutes, which the server answers as
  /// `text/markdown` or `text/plain` with a `Content-Disposition` — a file
  /// rather than a payload. Every other method here decodes JSON and would
  /// turn a Markdown body into `ApiBroken`, which is a true statement about
  /// the parse and a useless one about the request.
  ///
  /// A failing status is still turned into the same failures as everything
  /// else, because an error body **is** JSON: the server refuses in the
  /// usual shape and only succeeds in the unusual one.
  Future<String> getText(
    String path, {
    Map<String, String?>? query,
  }) async {
    final response = await _attempt(
      () async => _client.get(_url(path, query), headers: await _headers()),
    );

    if (response.statusCode >= 400) {
      // Re-use the JSON path for the refusal, which is what the server
      // sends when it is refusing rather than exporting.
      _resultOf(response);
    }

    // `bodyBytes` and not `body`: `http` falls back to latin-1 when a
    // response has no charset, and a transcript is full of Kiswahili.
    // The server does send one; this does not depend on it.
    return utf8.decode(response.bodyBytes, allowMalformed: true);
  }

  /// Sends raw bytes to a path the **server** gave us, and carries no
  /// credential while doing it.
  ///
  /// ## Why the path is not prefixed
  ///
  /// Every other method here builds a URL under `/api/v1`. This one is
  /// handed a complete path by an upload ticket — the server decides where
  /// bytes go, and in production that will be an object store rather than
  /// this service. Prefixing it would mean the app second-guessing an
  /// address it was given.
  ///
  /// ## Why it deliberately sends no `Authorization`
  ///
  /// This is the important half. The ticket's URL may point at somewhere
  /// that is **not LifePilot** — an S3-compatible store, reached directly,
  /// which is the whole point of the two-step upload. Attaching the usual
  /// bearer header would send the user's Google ID token to a third party
  /// that has no business holding it, for no benefit: the signed token in
  /// the path *is* the authorisation, which is why the receiving endpoint
  /// takes no credential.
  ///
  /// So the only header is the content type, and the only secret in the
  /// request is the one that belongs there.
  Future<Map<String, dynamic>> putBytes(
    String serverPath, {
    required List<int> bytes,
    required String contentType,
  }) => _send(() async {
    final base = Uri.parse(config.normalizedBaseUrl);

    return _client.put(
      base.replace(path: '${base.path}$serverPath'),
      headers: {'Accept': 'application/json', 'Content-Type': contentType},
      body: bytes,
    );
  });

  /// Fetches the bytes a signed link points at, carrying no credential.
  ///
  /// The read half of [putBytes], and the same argument applies in the same
  /// direction: a download link is a **capability** - signed, expiring,
  /// naming one key - and in production it points at an object store that
  /// has never heard of a LifePilot session. Attaching the bearer header
  /// would send somebody's ID token to a third party for no benefit.
  ///
  /// It takes whatever the server put in `url`, which is why both shapes
  /// are handled: the `local` storage provider answers with a path under
  /// this service (`/api/v1/files/{token}/`) and `s3` answers with an
  /// absolute presigned URL. Second-guessing either would be the app
  /// rewriting an address it was given.
  ///
  /// ## Why the app fetches rather than handing the URL to an `Image`
  ///
  /// `Image.network` would make the same request. What it would not do is
  /// turn a 404 on an expired link into this project's failures, so a link
  /// that aged out would render as a broken-image glyph with nothing to say
  /// about it - and a mock build, which has no server at all, could not
  /// draw a document at any point.
  ///
  /// The bytes are returned and **never written down**: a scan of an
  /// identity document lives in memory for as long as a screen is showing
  /// it, which is decision D123 applied to reading rather than to
  /// uploading.
  Future<Uint8List> getBytes(String url) async {
    final target = Uri.parse(url);
    final address = target.hasScheme
        ? target
        : () {
            final base = Uri.parse(config.normalizedBaseUrl);
            return base.replace(
              path: '${base.path}$url',
              query: target.query.isEmpty ? null : target.query,
            );
          }();

    final response = await _attempt(
      () async => _client.get(address, headers: const {}),
    );

    if (response.statusCode >= 400) {
      // The refusal body is JSON in the usual shape - an expired or
      // tampered link is a 404 with a code - so the shared path words it.
      _resultOf(response);
    }
    return response.bodyBytes;
  }

  /// Runs one request and turns whatever comes back into data or a failure.
  ///
  /// The request is a closure rather than a built request because it may be
  /// sent twice — and because it re-reads the credential each time it runs,
  /// which is what makes the second attempt carry the new one.
  Future<Map<String, dynamic>> _send(
    Future<http.Response> Function() request,
  ) async {
    var response = await _attempt(request);

    if (response.statusCode == 401 && await _reissued()) {
      response = await _attempt(request);
    }

    return _resultOf(response);
  }

  /// Asks for a fresh credential, at most one ask at a time.
  Future<bool> _reissued() {
    final reissue = _reissue;
    if (reissue == null) return Future.value(false);
    return _reissuing ??= _runReissue(reissue);
  }

  Future<bool> _runReissue(Future<bool> Function() reissue) async {
    try {
      return await reissue();
    } on Object {
      // A reissue that throws leaves the original 401 standing, which is
      // the right outcome: the user is told their sign-in expired, which
      // is true, instead of seeing a crash from a background refresh they
      // never asked for.
      return false;
    } finally {
      _reissuing = null;
    }
  }

  /// Sends the request once, or fails the way an unreachable host does.
  Future<http.Response> _attempt(
    Future<http.Response> Function() request,
  ) async {
    try {
      return await request().timeout(timeout);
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
  }

  /// Turns one answered request into data, or throws the right failure.
  Map<String, dynamic> _resultOf(http.Response response) {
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
        404 => _missing(body),
        400 || 409 || 422 => _rejection(body),
        _ => const ApiBroken(),
      };

  /// A 404, keeping the server's sentence and code where it sent them.
  ///
  /// The default message stays for a 404 with no body — a proxy's, or an
  /// endpoint that does not exist — because *"that record no longer
  /// exists"* is the honest reading of an unrouted path too.
  ApiNotFound _missing(Map<String, dynamic> body) {
    final said = body['detail'];
    final code = body['code'];

    if (said is! String || said.isEmpty) return const ApiNotFound();
    return ApiNotFound(said, code is String ? code : '');
  }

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

    // `code` is the server's name for the refusal, not a field that
    // failed, so it does not belong among the per-field messages a form
    // draws beside its controls.
    final code = errors.remove('code') ?? '';

    // Prefer a general message if the server sent one; otherwise lead with
    // whichever field failed, so a snackbar says something specific.
    final headline =
        errors['detail'] ?? errors['non_field_errors'] ?? errors.values.firstOrNull;

    return ApiRejected(
      headline ?? 'The server would not accept that.',
      errors: errors,
      code: code,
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
    // What to do about an expired credential. Read lazily — inside the
    // callback, not here — so a build that never sees a 401 never
    // constructs the sign-in provider, and the mock build's repository
    // answers `needsUser`, which is a refusal to retry rather than a
    // pretence that it refreshed something.
    reissueCredential: () async =>
        await ref.read(authRepositoryProvider).restoreSession() ==
        SessionRestore.refreshed,
  );
  ref.onDispose(client.close);
  return client;
});
