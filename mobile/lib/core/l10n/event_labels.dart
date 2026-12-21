import 'strings.dart';

/// What an audit event says, in the reader's own language.
///
/// ## Why the app has these at all
///
/// Because the server's label is **English**, always. `audit.Event` is a
/// Django enum and `str(Event(value).label)` is what both activity
/// endpoints send — `"Number revealed"`, `"Share link opened"` — with no
/// `Accept-Language` anywhere near it, which the account endpoint's own
/// documentation says plainly: *`event` is the machine value and `label`
/// is the English, and the app writes the words from the first of those.*
///
/// The wallet's activity list did not. It showed `label`, under a comment
/// saying the sentence *"arrives from the server already written in the
/// reader's language"* — three files said so, and none of it was true, so
/// a Kiswahili reader has been reading an English history of their own
/// documents since Phase 2 Stage 4 (risk **R78**, closed in Stage 31).
///
/// ## Which wins
///
/// **This build's word, when it has one** — the opposite of
/// `DocumentKindLabels` and for the opposite reason. A document kind is
/// localised on the server, so the server is the authority on its own
/// set; an audit event is not localised anywhere but here, so a
/// translation that exists always beats a label that is only ever
/// English.
///
/// The server's label is the fallback, which is what makes a **newer
/// server's** event readable rather than blank: an event this build has
/// never heard of arrives as its own English sentence rather than as a
/// machine value or nothing. `tests/test_api_account.py` holds the other
/// side — every event `audit.Event` declares has a sentence here, so the
/// fallback is for a server ahead of the app and never for this one.
abstract final class EventLabels {
  const EventLabels._();

  /// The sentence for [event], preferring this build's own words.
  static String of(AppStrings strings, String event, {String fallback = ''}) {
    final known = EventLabels.known(strings, event);
    if (known != null) return known;

    final sent = fallback.trim();
    if (sent.isNotEmpty) return sent;

    // Neither side has words for it. The machine value is poor reading but
    // it is honest, and it is what the server itself falls back to.
    return event;
  }

  /// This build's own sentence for [event], or null for one it does not know.
  static String? known(AppStrings strings, String event) =>
      switch (event.trim().toLowerCase()) {
        // The account itself.
        'signed_in' => strings.eventSignedIn,
        'sign_in_refused' => strings.eventSignInRefused,
        'account_created' => strings.eventAccountCreated,
        // The wallet.
        'document_created' => strings.eventDocumentCreated,
        'document_updated' => strings.eventDocumentUpdated,
        'document_revealed' => strings.eventDocumentRevealed,
        'document_deleted' => strings.eventDocumentDeleted,
        'document_downloaded' => strings.eventDocumentDownloaded,
        'share_created' => strings.eventShareCreated,
        'share_resolved' => strings.eventShareResolved,
        'share_revoked' => strings.eventShareRevoked,
        // The notepad.
        'note_created' => strings.eventNoteCreated,
        'note_updated' => strings.eventNoteUpdated,
        'note_deleted' => strings.eventNoteDeleted,
        'note_restored' => strings.eventNoteRestored,
        'note_document_attached' => strings.eventNoteDocumentAttached,
        'note_document_detached' => strings.eventNoteDocumentDetached,
        'folder_created' => strings.eventFolderCreated,
        'folder_updated' => strings.eventFolderUpdated,
        'folder_deleted' => strings.eventFolderDeleted,
        // The recorder.
        'recording_created' => strings.eventRecordingCreated,
        'recording_updated' => strings.eventRecordingUpdated,
        'recording_deleted' => strings.eventRecordingDeleted,
        'recording_downloaded' => strings.eventRecordingDownloaded,
        'transcription_requested' => strings.eventTranscriptionRequested,
        'transcript_edited' => strings.eventTranscriptEdited,
        // Release 2 Phase M.
        'live_transcription_started' => strings.eventLiveTranscriptionStarted,
        'speaker_named' => strings.eventSpeakerNamed,
        'minutes_requested' => strings.eventMinutesRequested,
        'minutes_edited' => strings.eventMinutesEdited,
        'minutes_approved' => strings.eventMinutesApproved,
        'minutes_exported' => strings.eventMinutesExported,
        // The data rights.
        'export_requested' => strings.eventExportRequested,
        'export_downloaded' => strings.eventExportDownloaded,
        'deletion_requested' => strings.eventDeletionRequested,
        'deletion_cancelled' => strings.eventDeletionCancelled,
        // Release 2 Phase C. Six events about repeating money: three for
        // the schedule itself, three for what it does to the ledger.
        // Release 2 Phase I. Ten, because somebody checking their own
        // books needs to see that a figure changed and when — which is
        // what the audit history behind a financial position is for.
        'position_account_created' => strings.eventPositionAccountCreated,
        'position_account_updated' => strings.eventPositionAccountUpdated,
        'position_asset_created' => strings.eventPositionAssetCreated,
        'position_asset_updated' => strings.eventPositionAssetUpdated,
        'position_asset_revalued' => strings.eventPositionAssetRevalued,
        'position_liability_created' => strings.eventPositionLiabilityCreated,
        'position_liability_updated' => strings.eventPositionLiabilityUpdated,
        'position_liability_adjusted' => strings.eventPositionLiabilityAdjusted,
        'position_opening_recorded' => strings.eventPositionOpeningRecorded,
        'position_entry_reversed' => strings.eventPositionEntryReversed,
        'position_rate_recorded' => strings.eventPositionRateRecorded,
        'position_rate_removed' => strings.eventPositionRateRemoved,
        // Release 2 Phase L, §10.
        'position_exchanged' => strings.eventPositionExchanged,
        'statement_exported' => strings.eventStatementExported,
        'statement_saved' => strings.eventStatementSaved,
        'statement_removed' => strings.eventStatementRemoved,
        'recurring_created' => strings.eventRecurringCreated,
        'recurring_updated' => strings.eventRecurringUpdated,
        'recurring_cancelled' => strings.eventRecurringCancelled,
        'recurring_generated' => strings.eventRecurringGenerated,
        'transaction_confirmed' => strings.eventTransactionConfirmed,
        'transaction_unconfirmed' => strings.eventTransactionUnconfirmed,
        'category_refiled' => strings.eventCategoryRefiled,
        _ => null,
      };
}
