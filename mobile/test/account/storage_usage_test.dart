import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/features/account/domain/storage_usage.dart';

/// The account's allowance, and the two thresholds screens draw from it.
///
/// Phase 2 Stage 27, risk **R63**. These tests were in
/// `test/wallet/domain_test.dart` because the type was in the wallet's
/// domain, which was right while the wallet was the only thing storing
/// bytes — and wrong from Stage 9, when the recorder started uploading
/// audio against the same allowance.
///
/// The figure is the account's, it arrives under `storage` on
/// `GET /account/`, and two screens read it: the wallet's meter and —
/// since this stage — the recorder's warning.
void main() {
  group('the allowance', () {
    test('warns at four fifths, matching the server', () {
      expect(usage(portionUsed: 0.79).isNearlyFull, isFalse);
      expect(usage(portionUsed: 0.8).isNearlyFull, isTrue);
    });

    test('is full when there is nothing left rather than at 100%', () {
      // A quota the server has already overshot — a ticket confirmed at
      // its ceiling — is still full.
      expect(usage(remainingBytes: 0).isFull, isTrue);
      expect(usage(remainingBytes: -10).isFull, isTrue);
      expect(usage(remainingBytes: 1).isFull, isFalse);
    });

    test('a server that reports no quota says nothing rather than zero', () {
      const unknown = StorageUsage.unknown();

      expect(unknown.isKnown, isFalse);
      // The distinction that matters: an unknown quota must not draw an
      // empty meter, which would claim the account is unused.
      expect(unknown.isNearlyFull, isFalse);
      expect(unknown.isFull, isFalse);
    });
  });
}

StorageUsage usage({double portionUsed = 0.1, int remainingBytes = 1000}) =>
    StorageUsage(
      usedBytes: 100,
      quotaBytes: 1100,
      remainingBytes: remainingBytes,
      portionUsed: portionUsed,
      documentCount: 1,
      fileCount: 1,
    );
