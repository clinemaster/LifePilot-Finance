import 'package:material_ui/material_ui.dart';

import '../l10n/strings.dart';
import 'api_client.dart';

/// A failure, as one sentence the person holding the phone can act on.
///
/// ## Why this exists
///
/// Screens used to interpolate the exception itself — `'$error'` — which
/// renders as "ApiUnreachable: Could not reach LifePilot." A class name
/// in front of an apology is the clearest possible signal that nobody
/// read the screen before shipping it, and it was on nine of them.
///
/// `toString` keeps the type, because that is what a log wants. This is
/// what a person wants.
///
/// ## Where the words come from
///
/// A rejection carries the server's own sentence, and the server writes
/// it in the language the request asked for. Everything else is written
/// here, because a phone that cannot reach the server cannot be told by
/// the server what to say about it.
String apiMessage(AppStrings strings, Object? error) => switch (error) {
  // The server's words. It knows which field was wrong and it answers in
  // the language `Accept-Language` asked for.
  ApiRejected(:final message) => message,

  ApiUnreachable() => strings.apiUnreachable,
  ApiUnauthorized() => strings.sessionExpired,
  ApiNotFound() => strings.apiNotFound,
  ApiBroken() => strings.apiBroken,

  // Not an API failure at all: a parse that threw, a bug. There is one
  // useful thing to say about an unforeseen failure, and it is that it
  // is not the user's fault.
  _ => strings.apiUnknown,
};

/// The same, from a widget.
String apiMessageIn(BuildContext context, Object? error) =>
    apiMessage(context.strings, error);
