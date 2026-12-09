import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/l10n/strings.dart';
import 'package:lifepilot_finance/core/storage/key_value_store.dart';
import 'package:lifepilot_finance/core/time/clock.dart';
import 'package:lifepilot_finance/features/wallet/data/fake_document_picker.dart';
import 'package:lifepilot_finance/features/wallet/data/mock_wallet_repository.dart';
import 'package:lifepilot_finance/features/wallet/data/upload_store.dart';
import 'package:lifepilot_finance/features/wallet/domain/document_picker.dart';
import 'package:lifepilot_finance/features/wallet/domain/queued_upload.dart';
import 'package:lifepilot_finance/features/wallet/presentation/providers/upload_queue.dart';
import 'package:lifepilot_finance/features/wallet/presentation/providers/wallet_providers.dart';

final AppStrings en = lookupAppStrings(const Locale('en'));
final DateTime now = DateTime(2026, 12, 9, 11, 30);

PickedDocument aScan() => PickedDocument(
  bytes: FakeDocumentPicker.aSmallJpeg(),
  contentType: 'image/jpeg',
  name: 'scan.jpg',
);

PickedDocument aGif() => PickedDocument(
  bytes: FakeDocumentPicker.aGif(),
  contentType: 'image/gif',
  name: 'animation.gif',
);

/// A container wired as the app wires it, with an in-memory store.
({ProviderContainer container, InMemoryKeyValueStore store, MockWalletRepository wallet})
harness({
  MockWalletScenario scenario = MockWalletScenario.normal,
  InMemoryKeyValueStore? store,
}) {
  final wallet = MockWalletRepository(
    now: () => now,
    strings: en,
    scenario: scenario,
    delay: Duration.zero,
    seed: [
      HeldDocument(id: '1', kind: 'nida', title: 'National ID'),
    ],
  );

  final keyValues = store ?? InMemoryKeyValueStore();
  final container = ProviderContainer(
    overrides: [
      clockProvider.overrideWithValue(() => now),
      keyValueStoreProvider.overrideWithValue(keyValues),
      walletRepositoryProvider.overrideWithValue(wallet),
    ],
  );
  addTearDown(container.dispose);

  return (container: container, store: keyValues, wallet: wallet);
}

/// Lets the queue's microtasks run.
Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 5));

void main() {
  group('a scan that goes', () {
    test('is queued and then stored, without the screen waiting', () async {
      final h = harness();
      final queue = h.container.read(uploadQueueProvider.notifier);

      final queued = queue.add(aScan(), documentId: '1', documentTitle: 'ID');
      // Returned at once, and honest about it: these bytes are not on the
      // server yet.
      expect(queued.state, UploadState.waiting);

      await settle();

      final upload = h.container.read(uploadQueueProvider).single;
      expect(upload.state, UploadState.stored);
      expect(h.wallet.all.first.files, hasLength(1));
    });

    test('drops the bytes the moment they are somebody elses problem', () async {
      final h = harness();
      h.container
          .read(uploadQueueProvider.notifier)
          .add(aScan(), documentId: '1', documentTitle: 'ID');

      await settle();

      // Holding a photograph of an identity document in memory after it is
      // stored is holding it for no reason.
      expect(h.container.read(uploadQueueProvider).single.hasBytes, isFalse);
    });

    test('goes one at a time, not four at once on a mobile connection', () async {
      final h = harness();
      final queue = h.container.read(uploadQueueProvider.notifier);

      for (var i = 0; i < 4; i++) {
        queue.add(aScan(), documentId: '1', documentTitle: 'ID');
      }

      // At most one is in flight at any moment.
      expect(
        h.container.read(uploadQueueProvider)
            .where((u) => u.state == UploadState.sending)
            .length,
        lessThanOrEqualTo(1),
      );

      await settle();

      final states = h.container
          .read(uploadQueueProvider)
          .map((u) => u.state)
          .toSet();
      expect(states, {UploadState.stored});
      expect(h.wallet.all.first.files, hasLength(4));
    });
  });

  group('a scan the server refuses', () {
    test('is not retried, and keeps the sentence the server used', () async {
      final h = harness();
      h.container
          .read(uploadQueueProvider.notifier)
          .add(aGif(), documentId: '1', documentTitle: 'ID');

      await settle();

      final upload = h.container.read(uploadQueueProvider).single;
      expect(upload.state, UploadState.refused);
      expect(upload.message, isNotEmpty);
      // Asking twice about a file the server has already judged is how an
      // app looks broken.
      expect(upload.state.canRetry, isFalse);
      expect(upload.hasBytes, isFalse);
      expect(upload.attempts, 0);
    });

    test('a full account refuses rather than failing', () async {
      final h = harness(scenario: MockWalletScenario.quotaFull);
      h.container
          .read(uploadQueueProvider.notifier)
          .add(aScan(), documentId: '1', documentTitle: 'ID');

      await settle();

      expect(
        h.container.read(uploadQueueProvider).single.state,
        UploadState.refused,
      );
    });
  });

  group('a scan that fails on the way', () {
    test('is tried again on its own, up to three times', () async {
      final h = harness(scenario: MockWalletScenario.uploadFails);
      h.container
          .read(uploadQueueProvider.notifier)
          .add(aScan(), documentId: '1', documentTitle: 'ID');

      await settle();

      final upload = h.container.read(uploadQueueProvider).single;
      expect(upload.state, UploadState.failed);
      expect(upload.attempts, 1);
      // The bytes are still held, so the retry the timer schedules — and
      // the one a person can press — costs nothing.
      expect(upload.hasBytes, isTrue);
      expect(upload.state.canRetry, isTrue);
      expect(UploadQueueController.maxAttempts, 3);
    });

    test('a person pressing try again gets the same patience as the first go', () async {
      final h = harness(scenario: MockWalletScenario.uploadFails);
      final queue = h.container.read(uploadQueueProvider.notifier);
      queue.add(aScan(), documentId: '1', documentTitle: 'ID');
      await settle();

      final id = h.container.read(uploadQueueProvider).single.id;
      h.wallet.scenario = MockWalletScenario.normal;
      queue.retry(id);
      await settle();

      expect(
        h.container.read(uploadQueueProvider).single.state,
        UploadState.stored,
      );
    });

    test('two bad scans each keep their own retry', () async {
      final h = harness(scenario: MockWalletScenario.uploadFails);
      final queue = h.container.read(uploadQueueProvider.notifier);
      queue.add(aScan(), documentId: '1', documentTitle: 'First');
      await settle();
      queue.add(aScan(), documentId: '1', documentTitle: 'Second');
      await settle();

      // Both are waiting on a timer of their own. With one shared timer the
      // first scan would sit at `failed` for ever, having never said it
      // needed a button pressed.
      final attempts = {
        for (final upload in h.container.read(uploadQueueProvider))
          upload.documentTitle: upload.attempts,
      };
      expect(attempts, {'First': 1, 'Second': 1});

      h.wallet.scenario = MockWalletScenario.normal;
      await Future<void>.delayed(
        UploadQueueController.backoff.first + const Duration(milliseconds: 50),
      );

      expect(
        h.container.read(uploadQueueProvider).map((u) => u.state).toSet(),
        {UploadState.stored},
      );
    });

    test('retrying something with no bytes left does nothing', () async {
      final store = InMemoryKeyValueStore();
      await UploadStore(store).write([
        QueuedUpload(
          id: 'u1',
          documentId: '1',
          documentTitle: 'ID',
          name: 'scan.jpg',
          contentType: 'image/jpeg',
          byteSize: 22,
          queuedAt: now,
          state: UploadState.sending,
        ),
      ]);

      final h = harness(store: store);
      final queue = h.container.read(uploadQueueProvider.notifier);
      queue.retry('u1');
      await settle();

      // It cannot be sent and must not pretend otherwise.
      expect(
        h.container.read(uploadQueueProvider).single.state,
        UploadState.interrupted,
      );
      expect(h.wallet.all.first.files, isEmpty);
    });
  });

  group('what is written down', () {
    test('is the record, never the image', () async {
      final h = harness();
      h.container
          .read(uploadQueueProvider.notifier)
          .add(aScan(), documentId: '1', documentTitle: 'Driving licence');

      await settle();

      final raw = h.store.getString('wallet.uploads')!;
      expect(raw, contains('Driving licence'));
      expect(raw, isNot(contains('bytes')));

      // And nothing in it is big enough to be an image.
      final rows = jsonDecode(raw) as List<dynamic>;
      expect(rows.single, isNot(contains('bytes')));
      expect(raw.length, lessThan(500));
    });

    test('comes back after a restart as an interruption', () async {
      final store = InMemoryKeyValueStore();
      final first = harness(store: store);
      first.container
          .read(uploadQueueProvider.notifier)
          .add(aScan(), documentId: '1', documentTitle: 'ID');
      // Killed mid-flight: nothing settles.

      final second = harness(store: store);
      final restored = second.container.read(uploadQueueProvider).single;

      // Not a queue entry that can never be sent, and not a silent
      // disappearance either — the person is told to take it again.
      expect(restored.state, UploadState.interrupted);
      expect(restored.documentTitle, 'ID');
      expect(restored.hasBytes, isFalse);
    });

    test('keeps a working list rather than a history', () async {
      final h = harness();
      final queue = h.container.read(uploadQueueProvider.notifier);

      for (var i = 0; i < UploadStore.keep + 5; i++) {
        queue.add(aScan(), documentId: '1', documentTitle: 'ID $i');
        await settle();
      }

      final rows = jsonDecode(h.store.getString('wallet.uploads')!) as List;
      expect(rows, hasLength(UploadStore.keep));
    });

    test('unreadable state is treated as none rather than crashing', () async {
      final store = InMemoryKeyValueStore();
      await store.setString('wallet.uploads', 'not json at all');

      final h = harness(store: store);

      expect(h.container.read(uploadQueueProvider), isEmpty);
    });
  });

  group('clearing', () {
    test('a person can take one off the list', () async {
      final h = harness();
      final queue = h.container.read(uploadQueueProvider.notifier);
      final queued = queue.add(aScan(), documentId: '1', documentTitle: 'ID');
      await settle();

      queue.remove(queued.id);

      expect(h.container.read(uploadQueueProvider), isEmpty);
      expect(h.store.getString('wallet.uploads'), '[]');
    });

    test('clearing finished leaves what is still going', () async {
      final h = harness(scenario: MockWalletScenario.uploadFails);
      final queue = h.container.read(uploadQueueProvider.notifier);
      queue.add(aGif(), documentId: '1', documentTitle: 'Refused');
      await settle();
      queue.add(aScan(), documentId: '1', documentTitle: 'Failed');
      await settle();

      queue.clearFinished();

      final left = h.container.read(uploadQueueProvider);
      // The refusal is over; the failure is not — it has a retry pending.
      expect(left.map((u) => u.documentTitle), ['Failed']);
    });
  });
}
