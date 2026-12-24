import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/l10n/strings.dart';
import 'package:lifepilot_finance/core/storage/key_value_store.dart';
import 'package:lifepilot_finance/features/wallet/data/fake_document_picker.dart';
import 'package:lifepilot_finance/features/wallet/data/mock_wallet_repository.dart';
import 'package:lifepilot_finance/features/wallet/data/wallet_store.dart';
import 'package:lifepilot_finance/features/wallet/domain/document_share.dart';
import 'package:lifepilot_finance/features/wallet/domain/wallet_repository.dart';
import 'package:lifepilot_finance/features/wallet/domain/document_file.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

/// A demo wallet that survives the app being closed.
///
/// ## The report this file exists for
///
/// *"I have attempted to upload the document, but it does not appear in the
/// system after the upload is completed."* It was reproduced on a phone and
/// it was not an upload defect: the scan appeared immediately and was gone
/// after a restart, because `MockWalletRepository` deliberately kept nothing.
///
/// The in-session half was already covered by the wallet's other tests,
/// which is exactly why nothing caught this — **every test builds its own
/// repository and never restarts one.** That is the gap these tests close:
/// each builds a second repository over the *same* store, which is what a
/// relaunch is.
void main() {
  final AppStrings en = lookupAppStrings(const Locale('en'));

  MockWalletRepository walletOver(
    InMemoryKeyValueStore store, {
    List<HeldDocument>? seed,
  }) => MockWalletRepository(
    now: () => WalletHarness.now,
    strings: en,
    delay: Duration.zero,
    seed: seed,
    store: WalletStore(store),
  );

  group('a scan survives the app being closed', () {
    test('which is the defect that was reported', () async {
      final store = InMemoryKeyValueStore();
      final first = walletOver(store, seed: [document(id: '1', kind: 'nida')]);

      await first.upload(
        '1',
        bytes: FakeDocumentPicker.aSmallJpeg(),
        contentType: 'image/jpeg',
        side: ScanSide.back,
      );

      // A new repository over the same store is what relaunching is.
      final second = walletOver(store);
      final files = await second.files('1');

      expect(files, hasLength(1));
      expect(files.single.side, ScanSide.back, reason: 'Phase R, kept too');
    });

    test('and so does a document somebody created', () async {
      final store = InMemoryKeyValueStore();
      final first = walletOver(store, seed: const []);

      await first.create(
        const DocumentDraft(
          kind: 'nida',
          title: 'My National ID',
          issuingAuthority: 'NIDA',
        ),
      );

      final listed = await walletOver(store).documents();

      expect(listed.documents, hasLength(1));
      expect(listed.documents.single.title, 'My National ID');
    });

    test('and a deletion is not undone by reopening', () async {
      // The reason `read` tells null from empty: a wallet somebody emptied
      // must not refill itself with demo documents on the next launch.
      final store = InMemoryKeyValueStore();
      final first = walletOver(store, seed: [document(id: '1')]);

      await first.delete('1');

      final listed = await walletOver(store).documents();

      expect(listed.documents, isEmpty);
    });
  });

  group('what it refuses to write down', () {
    test('a document number is never persisted', () async {
      // The one field this product encrypts at rest, and the whole reason
      // the mock used to keep nothing at all. A demo build that wrote it
      // would put a real NIDA number in `shared_preferences` in the clear.
      final store = InMemoryKeyValueStore();
      final wallet = walletOver(store, seed: const []);

      await wallet.create(
        const DocumentDraft(
          kind: 'nida',
          title: 'National ID',
          documentNumber: '19900101-12345-00001-22',
        ),
      );

      expect(store.getString('wallet.documents'), isNot(contains('19900101')));
      expect(store.getString('wallet.documents'), contains('National ID'));
    });

    test('and neither is the text read off a scan', () async {
      // On the same list and for the stated reason: the text of a card
      // contains the number (D112).
      final store = InMemoryKeyValueStore();
      final wallet = walletOver(
        store,
        seed: [
          document(
            id: '1',
            files: [scan(id: 'f1')],
            texts: {'f1': 'TANZANIA  No. 4001123456'},
          ),
        ],
      );

      await wallet.update(
        '1',
        const DocumentDraft(kind: 'nida', title: 'National ID'),
      );

      expect(store.getString('wallet.documents'), isNot(contains('4001123456')));
    });

    test('and a share token is not either', () async {
      // It is the capability. The server stores one hashed and shows it
      // once; a restored link can be seen and revoked, never re-copied.
      final store = InMemoryKeyValueStore();
      final wallet = walletOver(
        store,
        seed: [
          document(id: '1', files: [scan(id: 'f1')]),
        ],
      );

      final made = await wallet.share('1', duration: ShareDuration.aDay);

      expect(made.token, isNotNull, reason: 'shown once, at creation');
      expect(store.getString('wallet.documents'), isNot(contains(made.token!)));
    });
  });

  group('a build with no store', () {
    test('keeps nothing, which is what every other test gets', () async {
      final wallet = MockWalletRepository(
        now: () => WalletHarness.now,
        strings: en,
        delay: Duration.zero,
        seed: [document(id: '1', kind: 'nida')],
      );

      await wallet.upload(
        '1',
        bytes: FakeDocumentPicker.aSmallJpeg(),
        contentType: 'image/jpeg',
      );

      // Nothing to assert against a store, so the property is that asking
      // for one does not throw and the repository still works in memory.
      expect(await wallet.files('1'), hasLength(1));
      expect(wallet.store, isNull);
    });
  });

  group('unreadable state', () {
    test('seeds a working demo rather than opening to an error', () {
      // A crash on launch is worse than a reviewer losing demo documents,
      // and the shape of this file changes whenever a field is added.
      final store = InMemoryKeyValueStore();
      store.setString('wallet.documents', 'not json at all');

      expect(WalletStore(store).read(), isNull);
    });
  });
}
