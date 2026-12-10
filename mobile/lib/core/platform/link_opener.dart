import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart' as plugin;

import '../config/api_config.dart';

/// Handing a link to whatever on this phone opens links.
///
/// Phase 2 Stage 21, closing risk **R56**. Four screens in this app give
/// somebody a signed expiring URL — a copy of their data, a document's
/// scan, a meeting's audio, a set of minutes — and all four showed it as
/// **selectable text**. The only way to use one was to read it off the
/// screen or long-press it, and then find a browser, inside the five
/// minutes before the capability expires.
///
/// For the data export that is not a rough edge: strategy §7 promises
/// somebody a copy of everything they own, and a promise that can only
/// be collected by transcribing a signed URL by hand is one most people
/// cannot collect at all.
///
/// ## It does not reverse the decision it extends
///
/// Stage 11 chose to **show** these links rather than open them, for a
/// reason worth keeping: *"a signed expiring URL is a capability, and
/// handing it to a browser is the user's decision"*. A capability in a
/// browser is a capability in that browser's history.
///
/// So the link stays on screen and this is offered **beside** it. A
/// button somebody presses *is* the user's decision — what was missing
/// was a way to make it in one tap rather than by copying a token out of
/// a `SelectableText`.
///
/// ## It is a seam, like the microphone and the player
///
/// `url_launcher` is a platform plugin and cannot run in `flutter test`,
/// so the sixth seam has the same shape as the other five: an interface,
/// a device half, a fake. What is worth testing is the app's half — that
/// a tap offers the link rather than opening it unasked, that a phone
/// with nothing to open it says so, and that the link on screen and the
/// link opened are the same one.
abstract interface class LinkOpener {
  /// Hand [url] to the platform. False when nothing could take it.
  ///
  /// Returns rather than throws: *no browser on this phone* is an
  /// ordinary answer on a stripped-down device, and the caller's
  /// response to it is a sentence rather than an error state.
  Future<bool> open(String url);
}

/// The phone's own browser, through `url_launcher`.
class DeviceLinkOpener implements LinkOpener {
  const DeviceLinkOpener();

  @override
  Future<bool> open(String url) async {
    final target = Uri.tryParse(url);
    if (target == null) return false;

    try {
      // `externalApplication`: the browser, not a web view inside this
      // app. A web view would put somebody's identity document inside
      // the app's own process and screenshots, and the point of handing
      // the link over is that the thing that saves files does the
      // saving.
      return await plugin.launchUrl(
        target,
        mode: plugin.LaunchMode.externalApplication,
      );
    } on Object {
      // A platform that refuses, or no handler registered. Either way
      // the answer to the caller is the same.
      return false;
    }
  }
}

/// An opener that opens nothing.
///
/// Stands in [LinkOpener] for tests and for a mock build. [opened] is the
/// record a test asserts on: these links are capabilities, and *which*
/// link was handed over is the thing worth being sure about.
class FakeLinkOpener implements LinkOpener {
  FakeLinkOpener({this.succeeds = true});

  /// Set false for a phone with nothing that opens links.
  bool succeeds;

  /// Every URL this was asked to open, in order.
  final List<String> opened = <String>[];

  @override
  Future<bool> open(String url) async {
    opened.add(url);
    return succeeds;
  }
}

/// Swaps the opener out, the same way `AUDIO_PLAYER` does the player.
///
/// ```
/// flutter run --dart-define=LINK_OPENER=fake
/// ```
const String kLinkOpener = String.fromEnvironment('LINK_OPENER');

/// Whatever opens links on this phone.
///
/// A **mock build uses the fake**, for the reason the player does: the
/// links a mock repository hands back name nothing, and opening a browser
/// on them would show a reviewer an error page from their own browser
/// rather than anything about this app.
final linkOpenerProvider = Provider<LinkOpener>((ref) {
  if (kLinkOpener == 'fake' || !ApiConfig.fromEnvironment.isConfigured) {
    return FakeLinkOpener();
  }
  return const DeviceLinkOpener();
});
