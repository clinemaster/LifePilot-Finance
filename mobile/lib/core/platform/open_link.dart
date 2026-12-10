import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/strings.dart';
import '../widgets/widgets.dart';
import 'link_opener.dart';

/// Hand a link to the phone, and say what happened if nothing took it.
///
/// Phase 2 Stage 21. One function for the three screens that give
/// somebody a signed expiring URL — a copy of their data, a scan, a
/// meeting's audio — because three screens inventing three answers to
/// *"what if there is no browser?"* is how one of them ends up doing
/// nothing at all.
///
/// ## Open, and copy if nothing opens
///
/// The fallback is the behaviour the wallet already had: the link goes to
/// the clipboard and a sentence says so. That path was written when this
/// app carried no plugin that could open a URL, and the comment above it
/// said exactly that. It is a worse answer than a browser and a much
/// better one than a button that silently fails, so it stays — as the
/// fallback it always should have been.
///
/// A phone with no browser is not hypothetical: a stripped-down Android
/// build, or a work profile with no handler for `https`.
Future<void> openLink(BuildContext context, WidgetRef ref, String url) async {
  final strings = context.strings;
  final opened = await ref.read(linkOpenerProvider).open(url);

  if (!context.mounted) return;

  if (opened) {
    // Nothing is said. The browser arriving on top of the app is the
    // feedback, and a snackbar underneath it would be talking to nobody.
    return;
  }

  // **Guarded**, because a clipboard write can fail too — a device with
  // no clipboard service, a platform that refuses it — and an unguarded
  // one leaves the whole fallback silent. That is what happened the
  // first time this was written: the open failed, the copy threw into an
  // async gap, and the person got no answer at all.
  var copied = false;
  try {
    await Clipboard.setData(ClipboardData(text: url));
    copied = true;
  } on Object {
    copied = false;
  }

  if (!context.mounted) return;

  // Two different sentences, because *we put it on your clipboard* and
  // *this phone cannot open it* ask for two different next steps.
  if (copied) {
    AppSnackbar.success(context, strings.linkCopiedInstead);
  } else {
    AppSnackbar.error(context, strings.linkCannotOpen);
  }
}
