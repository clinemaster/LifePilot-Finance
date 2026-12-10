import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/l10n/locale_providers.dart';
import 'package:lifepilot_finance/core/time/clock.dart';
import 'package:lifepilot_finance/features/account/data/api_account_repository.dart';
import 'package:lifepilot_finance/features/account/data/mock_account_repository.dart';
import 'package:lifepilot_finance/features/account/presentation/providers/account_providers.dart';
import 'package:lifepilot_finance/features/meetings/data/mock_meetings_repository.dart';
import 'package:lifepilot_finance/features/meetings/presentation/providers/meetings_providers.dart';
import 'package:lifepilot_finance/features/wallet/data/mock_wallet_repository.dart';
import 'package:lifepilot_finance/features/wallet/presentation/providers/wallet_providers.dart';
import 'package:lifepilot_finance/l10n/generated/app_strings.dart';
import 'package:material_ui/material_ui.dart';

import '../api/fake_backend.dart';
import '../meetings/harness.dart';

/// The allowance, which belongs to the account and counts every feature
/// that stores bytes.
///
/// Phase 2 Stage 27, risk **R63**. `usage()` was on `WalletRepository`,
/// which the server stopped agreeing with in Stage 14: `quota.py` moved
/// out of `wallet/` because an account could hold 150 GB of meetings
/// against a 100 MB allowance while `GET /account/` reported two
/// megabytes (R51).
///
/// The app had the same shape of mistake one layer up, and one of these
/// tests is the behavioural half of it: **the mock meter counted
/// documents only**, so a reviewer could upload meetings all day and
/// watch the figure not move — Stage 14's whole point, unreviewable.
void main() {
  final strings = lookupAppStrings(const Locale('en'));
  final now = DateTime(2026, 12, 10, 9);

  group('off the wire', () {
    test('every figure is the server\'s, including the fraction', () async {
      final backend = FakeBackend()
        ..endpoint('account/', const {
          'email': 'owner@example.com',
          'storage': {
            'used_bytes': 1048576,
            'quota_bytes': 524288000,
            'remaining_bytes': 523239424,
            'portion_used': 0.002,
            'document_count': 5,
            'file_count': 7,
            'recording_count': 2,
          },
        });

      final usage = await ApiAccountRepository(
        client: backend.apiClient(),
      ).usage();

      expect(usage.usedBytes, 1048576);
      expect(usage.quotaBytes, 524288000);
      // Not divided here: a fraction the app worked out itself would be a
      // second copy of the quota rule.
      expect(usage.portionUsed, 0.002);
      expect(usage.fileCount, 7);
      // Sent since server Stage 14 and read since this one.
      expect(usage.recordingCount, 2);
    });

    test('a server too old to report it says nothing rather than zero', () async {
      final backend = FakeBackend()
        ..endpoint('account/', const {'email': 'owner@example.com'});

      final usage = await ApiAccountRepository(
        client: backend.apiClient(),
      ).usage();

      expect(usage.isKnown, isFalse);
    });
  });

  group('without a server', () {
    /// The three mocks wired as production wires them: the account asks
    /// each feature for its own bytes.
    ProviderContainer chain({
      List<HeldDocument>? documents,
      List<HeldRecording>? recordings,
    }) {
      final container = ProviderContainer(
        overrides: [
          clockProvider.overrideWithValue(() => now),
          appStringsProvider.overrideWithValue(strings),
          walletRepositoryProvider.overrideWith(
            (ref) => MockWalletRepository(
              now: () => now,
              strings: strings,
              delay: Duration.zero,
              seed: documents,
            ),
          ),
          meetingsRepositoryProvider.overrideWith(
            (ref) => MockMeetingsRepository(
              now: () => now,
              strings: strings,
              delay: Duration.zero,
              recordings: recordings,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    test('the figure counts recordings as well as documents', () async {
      // **The behavioural half of R63.** The wallet's own `usage()`
      // summed its scans and nothing else, so the meter in a mock build
      // understated by however much audio the account held.
      // An empty wallet, so the figure is the recording's alone. With
      // the wallet's own seeded scans in it the sum is larger, which is
      // what the next test is for.
      final container = chain(
        documents: const [],
        recordings: [meeting(id: '1')],
      );

      final usage = await container.read(storageUsageProvider.future);

      expect(usage.usedBytes, MockMeetingsRepository.storedBytesEach);
      expect(usage.recordingCount, 1);
      expect(usage.documentCount, 0);
    });

    test('and a document on top of a recording', () async {
      final container = chain(recordings: [meeting(id: '1')]);
      final wallet =
          container.read(walletRepositoryProvider) as MockWalletRepository;

      final before = await container.read(storageUsageProvider.future);
      expect(before.usedBytes, greaterThan(0));

      // The wallet's seeded wallet is not empty, so the sum is strictly
      // larger than either part.
      expect(before.usedBytes, greaterThan(wallet.bytesHeld() - 1));
      expect(
        before.usedBytes,
        wallet.bytesHeld() + MockMeetingsRepository.storedBytesEach,
      );
    });

    test('a deleted recording stops counting against it', () async {
      final container = chain(recordings: [meeting(id: '1')]);
      final meetings =
          container.read(meetingsRepositoryProvider) as MockMeetingsRepository;

      final before = await container.read(storageUsageProvider.future);
      await meetings.delete('1');
      container.invalidate(storageUsageProvider);
      final after = await container.read(storageUsageProvider.future);

      expect(
        before.usedBytes - after.usedBytes,
        MockMeetingsRepository.storedBytesEach,
      );
    });

    test('an allowance a test can fill without uploading anything', () async {
      final repository = MockAccountRepository(
        now: () => now,
        strings: strings,
        delay: Duration.zero,
        allowanceBytes: 1000,
        documentBytes: () => 900,
      );

      final usage = await repository.usage();

      expect(usage.isNearlyFull, isTrue);
      expect(usage.isFull, isFalse);
      expect(usage.remainingBytes, 100);
    });

    test('and one that is over it reads as full rather than negative', () async {
      final repository = MockAccountRepository(
        now: () => now,
        strings: strings,
        delay: Duration.zero,
        allowanceBytes: 1000,
        documentBytes: () => 1200,
      );

      final usage = await repository.usage();

      expect(usage.isFull, isTrue);
      expect(usage.remainingBytes, 0);
    });
  });
}
