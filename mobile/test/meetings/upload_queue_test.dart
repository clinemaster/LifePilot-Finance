import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/l10n/locale_providers.dart';
import 'package:lifepilot_finance/core/storage/credential_store.dart';
import 'package:lifepilot_finance/core/storage/key_value_store.dart';
import 'package:lifepilot_finance/core/time/clock.dart';
import 'package:lifepilot_finance/features/meetings/data/audio_vault.dart';
import 'package:lifepilot_finance/features/meetings/data/mock_meetings_repository.dart';
import 'package:lifepilot_finance/features/meetings/domain/language_hint.dart';
import 'package:lifepilot_finance/features/meetings/presentation/providers/meeting_uploads.dart';
import 'package:lifepilot_finance/features/meetings/presentation/providers/meetings_providers.dart';
import 'package:lifepilot_finance/l10n/generated/app_strings.dart';

/// A meeting survives an outage, a restart, and both at once.
///
/// Release 2 Phase P, §7 and §11: *test upload retries, offline behaviour
/// and network interruption.* This is the file that holds the sentence the
/// directive cares most about — **a user must not lose a meeting because
/// of internet interruptions** — and it holds it against the real cipher.
///
/// ## The vault is real here, not faked
///
/// `AudioVault` takes a directory, so these tests hand it a temporary one
/// and let it seal with the actual AES-GCM key out of an in-memory
/// keystore. A fake vault would have been easier and would have tested a
/// second implementation of the thing that matters: that what reaches the
/// disk is not the audio.
///
/// Only the two platform edges are replaced — `path_provider`, by the
/// injected directory, and the keystore, by `InMemoryCredentialStore`.
void main() {
  late Directory folder;
  late InMemoryCredentialStore keys;
  late InMemoryKeyValueStore preferences;
  MockMeetingsRepository? repository;
  late DeviceAudioVault vault;

  final audio = Uint8List.fromList(List<int>.generate(4096, (at) => at % 251));
  var reachableNow = true;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('lifepilot_vault');
    keys = InMemoryCredentialStore();
    preferences = InMemoryKeyValueStore();
    repository = null;
    vault = DeviceAudioVault(keys: keys, folder: folder);
  });

  tearDown(() {
    if (folder.existsSync()) folder.deleteSync(recursive: true);
  });

  ProviderContainer containerWith({bool reachable = true}) {
    // Held here rather than set on the mock: `readsFail` is final
    // there on purpose — a callback so the answer can change without
    // the repository being rebuilt and losing its rows.
    reachableNow = reachable;
    final strings = lookupAppStrings(const Locale('en'));

    // **One repository across containers**, because a second container is
    // the *next run of the app* and not a second server. Rebuilding it
    // would make every across-restart test register against a server that
    // had never heard of the meeting it was about to be asked about.
    repository ??= MockMeetingsRepository(
      now: () => DateTime(2026, 12, 22, 9, 0),
      strings: strings,
      delay: Duration.zero,
      recordings: const [],
      // Both halves, because *no connection* is not a kind of read
      // failure: the queue's first request is a write.
      readsFail: () => !reachableNow,
      writesFail: () => !reachableNow,
    );

    return ProviderContainer(
      overrides: [
        meetingsRepositoryProvider.overrideWithValue(repository!),
        audioVaultProvider.overrideWithValue(vault),
        keyValueStoreProvider.overrideWithValue(preferences),
        appStringsProvider.overrideWithValue(strings),
        clockProvider.overrideWithValue(() => DateTime(2026, 12, 22, 9, 0)),
      ],
    );
  }

  Future<String> queued(ProviderContainer container) async {
    final id = await container
        .read(meetingUploadsProvider.notifier)
        .add(
          bytes: audio,
          contentType: 'audio/wav',
          durationMs: 61000,
          title: 'Board meeting',
          languageHint: LanguageHint.mixed,
        );
    expect(id, isNotNull, reason: 'the vault refused to keep the audio');
    return id!;
  }

  // --- the vault ----------------------------------------------------------

  group('the vault', () {
    test('what reaches the disk is not the audio', () async {
      await vault.keep('m1', audio);

      final written = File('${folder.path}${Platform.pathSeparator}m1.sealed')
          .readAsBytesSync();

      expect(written, isNot(equals(audio)));
      // Longer by the nonce and the tag, which is what says it is sealed
      // rather than merely different.
      expect(written.length, audio.length + 12 + 16);
      // And the plaintext is nowhere inside it. A cipher that had been
      // wired up to copy would pass the two assertions above.
      expect(
        _contains(written, audio.sublist(100, 200)),
        isFalse,
        reason: 'a run of the plaintext is on the disk',
      );
    });

    test('and it comes back exactly', () async {
      await vault.keep('m1', audio);
      expect(await vault.recover('m1'), equals(audio));
    });

    test('a meeting nobody kept recovers as null, not as an error', () async {
      expect(await vault.recover('never'), isNull);
    });

    test('the details round-trip, sealed beside the audio', () async {
      await vault.keepNote('m1', {'title': 'Disciplinary hearing'});

      final written = File('${folder.path}${Platform.pathSeparator}m1.note')
          .readAsBytesSync();
      expect(
        utf8.decode(written, allowMalformed: true),
        isNot(contains('Disciplinary')),
        reason: 'a meeting title is not written in the clear',
      );

      expect((await vault.note('m1'))?['title'], 'Disciplinary hearing');
    });

    test('forgetting takes the audio and the details together', () async {
      await vault.keepNote('m1', {'title': 'Board meeting'});
      await vault.keep('m1', audio);

      await vault.forget('m1');

      expect(await vault.recover('m1'), isNull);
      expect(await vault.note('m1'), isNull);
      expect(folder.listSync(), isEmpty);
    });

    test('held() reads the folder rather than a list', () async {
      await vault.keep('m1', audio);
      await vault.keep('m2', audio);

      expect(await vault.held(), {'m1', 'm2'});
    });

    test('a file whose key has gone is not kept for ever', () async {
      // An app reinstalled, or a keystore cleared. The bytes are
      // unreadable and keeping them would mean keeping an unopenable copy
      // of somebody's meeting indefinitely.
      await vault.keep('m1', audio);
      keys.delete('meetings.audio.vault.key');

      expect(await vault.recover('m1'), isNull);
      expect(await vault.held(), isEmpty);
    });
  });

  // --- the queue ----------------------------------------------------------

  group('queueing a meeting', () {
    test('seals the audio before anything is sent', () async {
      final container = containerWith();
      addTearDown(container.dispose);

      final id = await queued(container);

      // Nothing has been pumped, so nothing has been registered — and the
      // bytes are already safe. That order is the whole of §7.
      expect(await vault.held(), {id});
      expect(container.read(meetingUploadsProvider).single.recordingId, isNull);
    });

    test('and sends it when there is a connection', () async {
      final container = containerWith();
      addTearDown(container.dispose);

      final id = await queued(container);
      await container.read(meetingUploadsProvider.notifier).pump();

      final entry = container.read(meetingUploadsProvider).single;
      expect(entry.state, UploadState.done);
      expect(entry.recordingId, isNotNull);

      // §7: the local copy goes once the server confirms, and not before.
      expect(await vault.held(), isEmpty, reason: 'the vault still holds it');
      expect(id, entry.localId);
    });

    test('the server has the meeting the queue registered', () async {
      final container = containerWith();
      addTearDown(container.dispose);

      await queued(container);
      await container.read(meetingUploadsProvider.notifier).pump();

      final id = container.read(meetingUploadsProvider).single.recordingId!;
      final stored = await repository!.recording(id);

      expect(stored.title, 'Board meeting');
      expect(stored.isStored, isTrue);
    });
  });

  group('with no connection', () {
    test('the meeting is kept and the audio is untouched', () async {
      final container = containerWith(reachable: false);
      addTearDown(container.dispose);

      final id = await queued(container);
      await container.read(meetingUploadsProvider.notifier).pump();

      final entry = container.read(meetingUploadsProvider).single;
      expect(entry.state, UploadState.failed);
      expect(entry.attempts, 1);
      expect(entry.recordingId, isNull, reason: 'nothing could be registered');

      // The point of the whole phase.
      expect(await vault.recover(id), equals(audio));
    });

    test('and it goes as soon as there is one', () async {
      final offline = containerWith(reachable: false);
      await queued(offline);
      await offline.read(meetingUploadsProvider.notifier).pump();
      expect(offline.read(meetingUploadsProvider).single.state,
          UploadState.failed);
      offline.dispose();

      // A fresh container over the **same** vault and preferences, which
      // is what the next run of the app is.
      final back = containerWith();
      addTearDown(back.dispose);

      await back.read(meetingUploadsProvider.notifier).restore();

      expect(back.read(meetingUploadsProvider).single.state, UploadState.done);
      expect(await vault.held(), isEmpty);
    });

    test('a retry the owner asked for sends it', () async {
      final container = containerWith(reachable: false);
      addTearDown(container.dispose);

      final id = await queued(container);
      await container.read(meetingUploadsProvider.notifier).pump();

      reachableNow = true;
      container.read(meetingUploadsProvider.notifier).retry(id);
      await _settle();

      expect(
        container.read(meetingUploadsProvider).single.state,
        UploadState.done,
      );
    });
  });

  group('across a restart', () {
    test('the queue is rebuilt from the folder, not the preferences',
        () async {
      // A crash between sealing the bytes and writing the queue. The
      // vault is the authority precisely so this strands nothing.
      await vault.keepNote('orphan', {
        'title': 'Finance committee',
        'content_type': 'audio/wav',
        'duration_ms': 61000,
        'language_hint': 'sw',
      });
      await vault.keep('orphan', audio);
      expect(preferences.getString('meetings.uploads.pending'), isNull);

      final container = containerWith();
      addTearDown(container.dispose);

      await container.read(meetingUploadsProvider.notifier).restore();

      final id = container.read(meetingUploadsProvider).single.recordingId!;
      expect((await repository!.recording(id)).title, 'Finance committee');
    });

    test('an entry whose audio is gone is dropped rather than retried',
        () async {
      preferences.setString(
        'meetings.uploads.pending',
        jsonEncode([
          {'local_id': 'gone', 'recording_id': null, 'attempts': 2},
        ]),
      );

      final container = containerWith();
      addTearDown(container.dispose);

      await container.read(meetingUploadsProvider.notifier).restore();

      expect(
        container.read(meetingUploadsProvider),
        isEmpty,
        reason: 'an entry with no audio offers a retry that cannot work',
      );
    });

    test('a meeting the server already has is dropped without re-sending',
        () async {
      // The across-runs half of duplicate prevention: a crash between the
      // confirm landing and the queue being written.
      final first = containerWith();
      await queued(first);
      await first.read(meetingUploadsProvider.notifier).pump();
      final recordingId =
          first.read(meetingUploadsProvider).single.recordingId!;
      first.dispose();

      // Put the entry back, audio and all, as though the queue had never
      // been told the upload finished.
      await vault.keepNote('again', {
        'title': 'Board meeting',
        'content_type': 'audio/wav',
        'duration_ms': 61000,
      });
      await vault.keep('again', audio);
      preferences.setString(
        'meetings.uploads.pending',
        jsonEncode([
          {'local_id': 'again', 'recording_id': recordingId, 'attempts': 0},
        ]),
      );

      final back = containerWith();
      addTearDown(back.dispose);
      final sentBefore = _uploads(repository!);

      await back.read(meetingUploadsProvider.notifier).restore();

      expect(back.read(meetingUploadsProvider).single.state, UploadState.done);
      expect(
        _uploads(repository!),
        sentBefore,
        reason: 'the bytes were sent a second time',
      );
      expect(await vault.held(), isEmpty);
    });
  });

  group('giving up on one', () {
    test('is the only path that deletes audio the server has not confirmed',
        () async {
      final container = containerWith(reachable: false);
      addTearDown(container.dispose);

      final id = await queued(container);
      await container.read(meetingUploadsProvider.notifier).abandon(id);

      expect(container.read(meetingUploadsProvider), isEmpty);
      expect(await vault.held(), isEmpty);
    });
  });

  group('what the preferences hold', () {
    test('an id and a count, and not a single word of the meeting', () async {
      final container = containerWith(reachable: false);
      addTearDown(container.dispose);

      await queued(container);
      await container.read(meetingUploadsProvider.notifier).pump();

      final written = preferences.getString('meetings.uploads.pending')!;

      expect(written, isNot(contains('Board meeting')));
      expect(written, contains('attempts'));
      // And the title is still known, because it is in the vault.
      expect(
        container.read(meetingUploadsProvider).single.title,
        'Board meeting',
      );
    });

    test('and a finished upload is not written at all', () async {
      final container = containerWith();
      addTearDown(container.dispose);

      await queued(container);
      await container.read(meetingUploadsProvider.notifier).pump();

      expect(preferences.getString('meetings.uploads.pending'), '[]');
    });
  });

  group('the backoff', () {
    test('doubles and then stops doubling', () {
      // A phone out of coverage for an hour should not have spent the hour
      // retrying, and one that has just come back should not wait five
      // minutes to notice.
      expect(kUploadBackoff.first, const Duration(seconds: 5));
      expect(kUploadBackoff.last, const Duration(minutes: 5));
      for (var at = 1; at < kUploadBackoff.length; at++) {
        expect(
          kUploadBackoff[at] > kUploadBackoff[at - 1],
          isTrue,
          reason: 'the wait must never shorten with attempts',
        );
      }
    });
  });
}

Future<void> _settle([int times = 40]) async {
  for (var i = 0; i < times; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

/// How many times bytes have actually been sent.
///
/// From the mock's own `asked` list, which records every call it took.
/// The across-runs duplicate check is about this number not moving.
int _uploads(MockMeetingsRepository repository) =>
    repository.asked.where((one) => one.startsWith('upload:')).length;

/// Whether [haystack] holds [needle] anywhere in it.
bool _contains(List<int> haystack, List<int> needle) {
  for (var at = 0; at + needle.length <= haystack.length; at++) {
    var same = true;
    for (var i = 0; i < needle.length; i++) {
      if (haystack[at + i] != needle[i]) {
        same = false;
        break;
      }
    }
    if (same) return true;
  }
  return false;
}
