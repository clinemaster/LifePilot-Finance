// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_strings.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppStringsEn extends AppStrings {
  AppStringsEn([String locale = 'en']) : super(locale);

  @override
  String get organizeMeetings => 'Meetings';

  @override
  String get organizeMeetingsWhy =>
      'Record a meeting, read what was said, keep what was decided.';

  @override
  String meetCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count meetings',
      one: '1 meeting',
      zero: 'No meetings yet',
    );
    return '$_temp0';
  }

  @override
  String get meetTitle => 'Meetings';

  @override
  String get meetOneTitle => 'Meeting';

  @override
  String get meetSearchHint => 'Search meetings';

  @override
  String get meetStatsTotal => 'Meetings';

  @override
  String get meetStatsRecorded => 'Recorded';

  @override
  String get meetStatsAwaiting => 'To transcribe';

  @override
  String get meetStatsTranscribed => 'Transcribed';

  @override
  String get meetFilterButton => 'Filter';

  @override
  String get meetFilterTitle => 'Narrow the list';

  @override
  String get meetFilterStatus => 'What state it is in';

  @override
  String get meetFilterWhen => 'When it happened';

  @override
  String get meetFilterAnyStatus => 'Any state';

  @override
  String get meetFilterAnyDate => 'Any date';

  @override
  String get meetFilterClear => 'Clear';

  @override
  String get meetFilterWhenNote => 'Dates are when the meeting happened.';

  @override
  String get meetWaitingTitle => 'Waiting to be sent';

  @override
  String meetWaitingCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count meetings waiting to be sent',
      one: '1 meeting waiting to be sent',
    );
    return '$_temp0';
  }

  @override
  String get meetWaitingWhy =>
      'These are kept on this phone, encrypted, until the server has them.';

  @override
  String get meetWaitingSending => 'Sending now';

  @override
  String get meetWaitingQueued => 'Waiting for a connection';

  @override
  String get meetWaitingFailed => 'Could not be sent';

  @override
  String meetWaitingAttempts(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Tried $count times',
      one: 'Tried once',
    );
    return '$_temp0';
  }

  @override
  String get meetWaitingRetry => 'Try now';

  @override
  String get meetWaitingDelete => 'Delete the recording';

  @override
  String get meetWaitingDeleteSure =>
      'Delete this recording? It is on this phone only, so it cannot be recovered.';

  @override
  String get meetWaitingUntitled => 'Untitled meeting';

  @override
  String get meetKeptNotSent =>
      'Kept on this phone. It will be sent when there is a connection.';

  @override
  String get liveLinkOpening => 'Connecting…';

  @override
  String get liveLinkOpen => 'Connected';

  @override
  String get liveLinkLost => 'Connection lost';

  @override
  String get livePause => 'Pause';

  @override
  String get liveResume => 'Resume';

  @override
  String get livePausedNote =>
      'Paused. Nothing is being sent while this says so.';

  @override
  String get transcriptSearchHint => 'Search this transcript';

  @override
  String transcriptSearchCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count lines match',
      one: '1 line matches',
    );
    return '$_temp0';
  }

  @override
  String get meetRecordMeeting => 'Record a meeting';

  @override
  String get meetBackToRecording => 'Back to the recording';

  @override
  String get meetNoneYet => 'No meetings yet';

  @override
  String get meetNoneYetWhy =>
      'Record one and LifePilot can transcribe it and draft the minutes.';

  @override
  String get meetNoneFound => 'No meetings match';

  @override
  String get meetNoneFoundWhy =>
      'Only the names are searched, not what was said.';

  @override
  String get meetLoadFailed => 'We could not load your meetings just now.';

  @override
  String get meetLoadOneFailed => 'We could not load this meeting.';

  @override
  String get meetRecorderTitle => 'Record a meeting';

  @override
  String get meetStorageTight =>
      'Storage is nearly full, so a long meeting may not fit.';

  @override
  String get meetStorageFull =>
      'There is no space left, so a recording cannot be saved. Remove a recording or a scan first.';

  @override
  String get meetBeforeYouStart => 'Before you start';

  @override
  String get meetBeforeYouStartWhy =>
      'Recording a meeting means recording the people in it. LifePilot will ask you to confirm that everyone has been told.';

  @override
  String get meetWhatIsItAbout => 'What is it about?';

  @override
  String get meetTitleHint => 'Board meeting, site visit, NSSF call';

  @override
  String get meetWhichLanguage => 'Which language?';

  @override
  String get meetWhichLanguageWhy =>
      'This is what the transcriber is told. Pick both if the meeting switches.';

  @override
  String get meetStartRecording => 'Start recording';

  @override
  String get meetRecordingNow => 'Recording';

  @override
  String get meetPaused => 'Paused';

  @override
  String get meetPause => 'Pause';

  @override
  String get meetResume => 'Resume';

  @override
  String get meetStopAndSave => 'Stop and save';

  @override
  String get meetDiscard => 'Discard';

  @override
  String get meetDiscardTitle => 'Discard this recording?';

  @override
  String get meetDiscardWhy =>
      'The audio will not be kept and nothing will be saved.';

  @override
  String meetOfNinetyMinutes(int count) {
    return 'Up to $count minutes';
  }

  @override
  String get meetEveryoneCanSee =>
      'Keep the phone where everyone can see it is recording.';

  @override
  String get meetSaving => 'Saving the recording';

  @override
  String meetSavingWhy(String length) {
    return '$length of audio is on its way to LifePilot. Keep the app open.';
  }

  @override
  String get meetSaveFailed => 'The recording did not save';

  @override
  String get meetSaveFailedWhy => 'We could not reach LifePilot.';

  @override
  String get meetStillHeld =>
      'The recording is still here. Closing the app will lose it.';

  @override
  String get meetConsentTitle => 'Has everyone been told?';

  @override
  String get meetConsentLead =>
      'Before recording starts, tell the people in the meeting. Here is what happens to it:';

  @override
  String get meetConsentWhat =>
      'The whole meeting is recorded as audio, from now until you stop.';

  @override
  String get meetConsentWhere =>
      'It is uploaded to your LifePilot account and kept there.';

  @override
  String get meetConsentWho =>
      'Only you can hear it. Nobody else can open it unless you send it to them.';

  @override
  String get meetConsentDelete =>
      'You can delete it at any time, and the audio goes with it.';

  @override
  String get meetConsentAsk =>
      'Confirm that everyone in the meeting has been told it is being recorded.';

  @override
  String get meetConsentConfirm => 'Everyone has been told — start recording';

  @override
  String get meetConsentRequired =>
      'Everyone in the meeting has to be told it is being recorded. Confirm you have done that before recording starts.';

  @override
  String meetConsentRecordedAt(String date, String time) {
    return 'You confirmed everyone was told on $date at $time.';
  }

  @override
  String get meetMicDenied =>
      'LifePilot cannot use the microphone, so it cannot record.';

  @override
  String get meetMicAllow => 'Allow the microphone';

  @override
  String get meetMicBlocked =>
      'The microphone is blocked for LifePilot. You can allow it in Settings.';

  @override
  String get meetOpenSettings => 'Open Settings';

  @override
  String get meetNoMicrophone =>
      'This phone has no microphone LifePilot can use.';

  @override
  String get meetMicUnavailable => 'The microphone could not be started.';

  @override
  String get meetNothingRecorded => 'Nothing was recorded.';

  @override
  String get meetLanguageEnglish => 'English';

  @override
  String get meetLanguageEnglishWhy => 'The whole meeting is in English.';

  @override
  String get meetLanguageSwahili => 'Kiswahili';

  @override
  String get meetLanguageSwahiliWhy => 'The whole meeting is in Kiswahili.';

  @override
  String get meetLanguageMixed => 'Both';

  @override
  String get meetLanguageMixedWhy =>
      'The meeting moves between Kiswahili and English.';

  @override
  String get meetLanguageUnknown => 'Not sure';

  @override
  String get meetLanguageUnknownWhy => 'Let the transcriber work it out.';

  @override
  String get meetLanguageNotRecorded => 'not recorded';

  @override
  String get meetRecordedHere => 'Recorded here';

  @override
  String get meetUploaded => 'Uploaded';

  @override
  String get meetNotTranscribed => 'Not transcribed';

  @override
  String get meetNotTranscribedYet =>
      'This meeting has not been transcribed yet.';

  @override
  String get meetTranscribeWaiting => 'Waiting to transcribe';

  @override
  String get meetTranscribeRunning => 'Transcribing';

  @override
  String get meetTranscribed => 'Transcribed';

  @override
  String get meetTranscribeFailed => 'Could not transcribe';

  @override
  String get meetNothingSpoken => 'No speech found';

  @override
  String get meetTranscribeWhy =>
      'LifePilot can write down what was said. It takes a few minutes.';

  @override
  String get meetTranscribeWaitingWhy =>
      'This takes a few minutes for a long meeting.';

  @override
  String get meetTranscribeFailedWhy =>
      'Something went wrong. Trying again may work.';

  @override
  String get meetNothingSpokenWhy =>
      'There is no speech in this recording, so there is nothing to write down.';

  @override
  String get meetTranscribe => 'Transcribe';

  @override
  String get meetTranscribePending =>
      'This recording is still being transcribed.';

  @override
  String get meetTranscribeUnavailable =>
      'This server cannot transcribe recordings yet.';

  @override
  String meetTranscribeLimit(int count) {
    return 'You have transcribed $count recordings today, which is today\'s limit.';
  }

  @override
  String get meetWhatWasSaid => 'What was said';

  @override
  String get meetWhatWasDecided => 'What was decided';

  @override
  String get meetTheAudio => 'The audio';

  @override
  String get meetReadTranscript => 'Read the transcript';

  @override
  String meetTranscriptSummary(int count, String language) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count parts, in $language',
      one: '1 part, in $language',
    );
    return '$_temp0';
  }

  @override
  String get meetTranscriptTruncated =>
      'This transcript was cut short, so the end is missing.';

  @override
  String get meetAudioStored => 'Audio saved';

  @override
  String meetAudioSize(int megabytes) {
    return 'About $megabytes MB';
  }

  @override
  String get meetGetAudio => 'Get a link';

  @override
  String get meetPlay => 'Play';

  @override
  String get meetPlayAgain => 'Play again';

  @override
  String get meetListen => 'Listen to the recording';

  @override
  String get meetPlayExpired =>
      'The link to the audio ran out. Please try again.';

  @override
  String get meetPlayNotStored =>
      'There is no audio on the server for this meeting.';

  @override
  String get meetPlayUnsupported => 'This phone cannot play that recording.';

  @override
  String get meetPlayUnreachable =>
      'The audio could not be reached. Check your connection.';

  @override
  String get meetPlayFailed => 'The recording could not be played.';

  @override
  String get meetPlayTapSegment => 'Tap a line to hear it.';

  @override
  String get meetAudioLink => 'A link to the audio';

  @override
  String get meetAudioLinkWhy =>
      'This link works for a few minutes and only for you.';

  @override
  String get meetAudioMissing => 'The audio has not arrived';

  @override
  String get meetAudioMissingWhy =>
      'Nothing was uploaded for this meeting, so there is nothing to transcribe.';

  @override
  String get meetAudioAlreadyStored => 'This recording already has audio.';

  @override
  String get meetNothingCaptured =>
      'That was too short to keep — nothing was saved.';

  @override
  String get meetUploadFailed => 'The audio could not be uploaded.';

  @override
  String meetTooLong(int count) {
    return 'A recording can be $count minutes at most.';
  }

  @override
  String meetAudioTooBig(int megabytes) {
    return 'A recording can be $megabytes MB at most.';
  }

  @override
  String meetNotAudio(String kind) {
    return 'A recording has to be audio. $kind is not.';
  }

  @override
  String meetTooManyRecordings(int count) {
    return 'You already have $count recordings, which is the limit.';
  }

  @override
  String get meetRecordingMissing => 'That recording is not in your account.';

  @override
  String meetLengthHours(int hours, int minutes) {
    return '$hours h $minutes';
  }

  @override
  String meetLengthMinutes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count min',
      one: '1 min',
    );
    return '$_temp0';
  }

  @override
  String meetLengthSeconds(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sec',
      one: '1 sec',
    );
    return '$_temp0';
  }

  @override
  String get meetTranscript => 'Transcript';

  @override
  String get meetNoTranscript => 'No transcript';

  @override
  String get meetTranscriptLoadFailed => 'We could not load the transcript.';

  @override
  String get meetTapToCorrect => 'Tap any part to correct what it says.';

  @override
  String get meetCorrectThis => 'What was said';

  @override
  String get meetEdited => 'edited';

  @override
  String get meetMoreOfTranscript => 'Show more';

  @override
  String get meetSegmentEmpty => 'A part of a transcript cannot be left empty.';

  @override
  String meetSegmentTooLong(int count) {
    return 'One part can be $count characters at most.';
  }

  @override
  String get meetTranscriptMissing => 'That transcript is not in your account.';

  @override
  String get meetSegmentMissing =>
      'That part of the transcript does not exist.';

  @override
  String get meetMinutes => 'Minutes';

  @override
  String get meetMinutesLoadFailed => 'We could not load the minutes.';

  @override
  String get meetNoMinutesYet => 'No minutes yet';

  @override
  String get meetNoMinutesDrafted =>
      'No minutes have been drafted for this recording yet.';

  @override
  String get meetDraftWhy =>
      'LifePilot can pick out the decisions, the actions and the open questions, and show you where each one was said.';

  @override
  String get meetDraftMinutes => 'Draft the minutes';

  @override
  String get meetOpenMinutes => 'Open the minutes';

  @override
  String get meetDrafting => 'Drafting the minutes';

  @override
  String get meetDraftingWhy => 'This takes a moment.';

  @override
  String get meetNeedsTranscriptFirst =>
      'Transcribe the recording first — the minutes come from the transcript.';

  @override
  String get meetNeedsTranscriptTitle => 'Transcribe it first';

  @override
  String get meetOpenRecording => 'Back to the meeting';

  @override
  String get meetNothingToDraft =>
      'Nothing in this recording reads as a decision or an action.';

  @override
  String meetMinutesLimit(int count) {
    return 'You have drafted minutes for $count recordings today, which is today\'s limit.';
  }

  @override
  String get meetMinutesMissing => 'Those minutes are not in your account.';

  @override
  String get meetDraftTitle => 'A draft';

  @override
  String get meetDraftNote =>
      'LifePilot picked these out of the transcript. Read them, fix what is wrong, and add anything it missed to the summary.';

  @override
  String get meetSummary => 'Summary';

  @override
  String get meetSummaryLabel => 'What was this meeting about?';

  @override
  String get meetSummaryHint => 'In your own words';

  @override
  String get meetSummarySaved => 'Summary saved';

  @override
  String get meetNoSummary => 'No summary was written.';

  @override
  String get meetKindDecision => 'Decision';

  @override
  String get meetKindTopic => 'Topic';

  @override
  String get meetKindPoint => 'Point';

  @override
  String get meetReviewPending => 'Not checked';

  @override
  String get meetReviewConfirmed => 'Confirmed';

  @override
  String get meetReviewRejected => 'Rejected';

  @override
  String get meetPriorityLow => 'Low';

  @override
  String get meetPriorityNormal => 'Normal';

  @override
  String get meetPriorityHigh => 'High';

  @override
  String get meetPriority => 'Priority';

  @override
  String get meetTopics => 'Topics discussed';

  @override
  String get meetPoints => 'Important points';

  @override
  String get meetKindAction => 'Action';

  @override
  String get meetKindRisk => 'Open question';

  @override
  String get meetDecisions => 'Decisions';

  @override
  String get meetActions => 'Action items';

  @override
  String get meetRisks => 'Open questions';

  @override
  String get meetStateOpen => 'Open';

  @override
  String get meetStateDone => 'Done';

  @override
  String get meetStateDropped => 'Dropped';

  @override
  String get meetItemText => 'What it says';

  @override
  String get meetWho => 'Who';

  @override
  String get meetWhoWhy =>
      'A name as it was said in the meeting. LifePilot does not look it up.';

  @override
  String meetWhoIs(String name) {
    return 'Who: $name';
  }

  @override
  String meetDueBy(String date) {
    return 'By $date';
  }

  @override
  String get meetItemEmpty => 'An item cannot be left empty.';

  @override
  String meetItemTooLong(int count) {
    return 'One item can be $count characters at most.';
  }

  @override
  String get meetItemMissing => 'That item is not in these minutes.';

  @override
  String get meetNoItems => 'Nothing was picked out of this transcript.';

  @override
  String meetMinutesSummary(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items',
      one: '1 item',
      zero: 'No items',
    );
    return '$_temp0';
  }

  @override
  String get meetMinutesApproved => 'Approved';

  @override
  String meetMinutesDraftWithOpen(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Draft · $count open',
      one: 'Draft · 1 open',
      zero: 'Draft',
    );
    return '$_temp0';
  }

  @override
  String get meetReviewDraft => 'Review the draft';

  @override
  String get meetReadApproved => 'Read the minutes';

  @override
  String get meetApprove => 'Approve';

  @override
  String get meetApproveTitle => 'Approve these minutes?';

  @override
  String meetApproveWhy(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'The $count items and your summary will be saved to your notes, and these minutes can no longer be changed.',
      one: 'The 1 item and your summary will be saved to your notes, and these minutes can no longer be changed.',
    );
    return '$_temp0';
  }

  @override
  String get meetApproved => 'Approved';

  @override
  String meetApprovedOn(String date) {
    return 'Approved on $date';
  }

  @override
  String get meetApproveFailed => 'We could not approve these minutes.';

  @override
  String get meetAlreadyApproved =>
      'These minutes have already been approved and cannot be changed.';

  @override
  String get meetOpenNote => 'Open in Notes';

  @override
  String get meetExport => 'Export';

  @override
  String get meetExportFormat => 'As';

  @override
  String get meetExportMarkdown => 'Markdown';

  @override
  String get meetExportText => 'Plain text';

  @override
  String get meetIncludeTranscript => 'Include the whole transcript';

  @override
  String get meetIncludeTranscriptWhy =>
      'Off by default: an export is easy to forward, and a transcript holds everything everyone said.';

  @override
  String get meetExportReady => 'Here is the record of the meeting.';

  @override
  String get meetExportCopyWhy => 'Press and hold to select and copy.';

  @override
  String get meetExportFailed => 'We could not build the export.';

  @override
  String get meetHeld => 'Held';

  @override
  String get meetNothingDrafted =>
      'Nothing was drafted from this recording yet.';

  @override
  String get meetRename => 'Rename';

  @override
  String get meetChangeLanguage => 'Change the language';

  @override
  String get meetChangeLanguageWhy =>
      'This is what the next transcription is told. Change it and transcribe again if the words came back wrong.';

  @override
  String get meetDeleteRecording => 'Delete the recording';

  @override
  String get meetDeleteWhy =>
      'The meeting, its transcript and its minutes go to the bin. The audio is deleted with them.';

  @override
  String get appTitle => 'LifePilot Finance';

  @override
  String get appTagline => 'Your money, made simple';

  @override
  String get actionSave => 'Save';

  @override
  String get actionCancel => 'Cancel';

  @override
  String get actionDone => 'Done';

  @override
  String get actionRetry => 'Try again';

  @override
  String get actionClose => 'Close';

  @override
  String get actionSaveChanges => 'Save changes';

  @override
  String get actionConfirm => 'Confirm';

  @override
  String get actionGotIt => 'Got it';

  @override
  String get actionDelete => 'Delete';

  @override
  String get actionEdit => 'Edit';

  @override
  String get actionBack => 'Back';

  @override
  String get actionContinue => 'Continue';

  @override
  String get actionClear => 'Clear';

  @override
  String get stateLoading => 'Loading';

  @override
  String get stateErrorTitle => 'Something went wrong';

  @override
  String get stateWorking => 'Working';

  @override
  String get chartShowTable => 'Table';

  @override
  String get chartShowChart => 'Chart';

  @override
  String get chartShowTableHint => 'Show values as a table';

  @override
  String get chartShowChartHint => 'Show chart instead of table';

  @override
  String get searchHint => 'Search';

  @override
  String get searchClear => 'Clear search';

  @override
  String get datePickHint => 'Select a date';

  @override
  String get currencyLabel => 'Currency';

  @override
  String get currencyNameTZS => 'Tanzanian Shilling';

  @override
  String get currencyNameKES => 'Kenyan Shilling';

  @override
  String get currencyNameUSD => 'US Dollar';

  @override
  String get currencyNameEUR => 'Euro';

  @override
  String get currencyNameGBP => 'British Pound';

  @override
  String get budgetStatusOnTrack => 'On track';

  @override
  String get budgetStatusCloseToLimit => 'Close to limit';

  @override
  String get budgetStatusOverBudget => 'Over budget';

  @override
  String get navHome => 'Home';

  @override
  String get navActivity => 'Activity';

  @override
  String get navBudgets => 'Budgets';

  @override
  String get navGoals => 'Goals';

  @override
  String get navAssistant => 'Assistant';

  @override
  String a11yBudgetCard(
    String category,
    String spent,
    String limit,
    int percent,
    String status,
  ) {
    return '$category budget. $spent spent of $limit. $percent percent used. $status.';
  }

  @override
  String a11yBudgetUsed(String category) {
    return '$category budget used';
  }

  @override
  String a11yAmountRemaining(String amount) {
    return '$amount remaining.';
  }

  @override
  String a11yAmountOver(String amount) {
    return '$amount over.';
  }

  @override
  String get dateToday => 'Today';

  @override
  String get dateYesterday => 'Yesterday';

  @override
  String get dateAny => 'Any date';

  @override
  String dateFrom(String date) {
    return 'From $date';
  }

  @override
  String dateUntil(String date) {
    return 'Until $date';
  }

  @override
  String get greetingMorning => 'Good morning';

  @override
  String get greetingAfternoon => 'Good afternoon';

  @override
  String get greetingEvening => 'Good evening';

  @override
  String get greetingNameFallback => 'there';

  @override
  String greetingLine(String greeting, String name) {
    return '$greeting, $name';
  }

  @override
  String get dashboardSubtitle => 'Here\'s your financial overview.';

  @override
  String get periodThisMonth => 'This month';

  @override
  String get periodThisYear => 'This year';

  @override
  String get periodCustom => 'Custom';

  @override
  String get periodCustomRange => 'Custom range';

  @override
  String get navReports => 'Reports';

  @override
  String get navNotifications => 'Notifications';

  @override
  String navNotificationsUnread(int count) {
    return 'Notifications, $count unread';
  }

  @override
  String get navProfileAndSettings => 'Profile and settings';

  @override
  String get dashNetThisMonth => 'Net this month';

  @override
  String get dashNetThisYear => 'Net this year';

  @override
  String get dashNetThisPeriod => 'Net this period';

  @override
  String get dashHideAmounts => 'Hide amounts';

  @override
  String get dashRevealAmounts => 'Show amounts';

  @override
  String get dashAmountsHidden => '••••••';

  @override
  String get dashNetCaption => 'Income minus expenses · not an account balance';

  @override
  String get dashMoneyIn => 'Money in';

  @override
  String get dashMoneyOut => 'Money out';

  @override
  String get dashSummaryPeriod => 'Summary period';

  @override
  String get dashPickPeriod => 'Select a period';

  @override
  String get dashAddExpense => 'Add expense';

  @override
  String get dashAddIncome => 'Add income';

  @override
  String get dashEmptyTitle => 'Your money journey starts here.';

  @override
  String get dashEmptyBody =>
      'Record your first income or expense to see your financial overview.';

  @override
  String get dashEmptyPrimary => 'Add your first expense';

  @override
  String get dashEmptySecondary => 'Add income instead';

  @override
  String get dashRecentTitle => 'Recent activity';

  @override
  String get dashViewAll => 'View all';

  @override
  String get dashNothingRecorded => 'Nothing recorded yet.';

  @override
  String get dashTrendTitle => 'Income and spending';

  @override
  String get dashSeriesIncome => 'Income';

  @override
  String get dashSeriesSpending => 'Spending';

  @override
  String dashTrendSemantics(String period, String income, String spending) {
    return 'Income and spending for $period. Income $income, spending $spending.';
  }

  @override
  String get dashTablePeriod => 'Period';

  @override
  String get dashTableIn => 'In';

  @override
  String get dashTableOut => 'Out';

  @override
  String get dashBudgetTitle => 'Budget';

  @override
  String get dashNoBudgetTitle => 'No budget set';

  @override
  String get dashNoBudgetBody =>
      'Set a monthly limit and this card will show how much of it is left.';

  @override
  String get dashMonthlyBudget => 'Monthly budget';

  @override
  String dashOfAmount(String amount) {
    return 'of $amount';
  }

  @override
  String dashAmountOver(String amount) {
    return '$amount over';
  }

  @override
  String dashAmountLeft(String amount) {
    return '$amount left';
  }

  @override
  String budgetPercentUsed(String percent) {
    return '$percent% used';
  }

  @override
  String dashAcrossCategories(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Across $count categories',
      one: 'Across 1 category',
    );
    return '$_temp0';
  }

  @override
  String a11ySpentOf(String spent, String limit) {
    return '$spent spent of $limit';
  }

  @override
  String a11yAmountIn(String label, String currency) {
    return '$label in $currency';
  }

  @override
  String get dashSavingsTitle => 'Savings goals';

  @override
  String get dashNoGoalsTitle => 'No goals yet';

  @override
  String get dashNoGoalsBody =>
      'Name something you are saving for and track it here.';

  @override
  String get dashSetAside => 'Set aside';

  @override
  String dashGoalCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count goals',
      one: '1 goal',
    );
    return '$_temp0';
  }

  @override
  String dashOfTarget(String amount) {
    return 'of $amount target';
  }

  @override
  String a11yGoalProgress(String name, String saved, String target) {
    return '$name: $saved saved of $target';
  }

  @override
  String a11yPercent(String percent) {
    return '$percent percent';
  }

  @override
  String a11yGoalRow(String name, String saved, String target, String status) {
    return '$name, $saved of $target, $status';
  }

  @override
  String a11ySavedOf(String saved, String target) {
    return '$saved saved of $target';
  }

  @override
  String dashSavedOf(String saved, String target) {
    return '$saved of $target';
  }

  @override
  String get goalTimingDatePassed => 'Date passed';

  @override
  String get goalTimingTomorrow => 'Tomorrow';

  @override
  String goalTimingDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count days to go',
      one: '1 day to go',
    );
    return '$_temp0';
  }

  @override
  String reportsDayCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count days',
      one: '1 day',
    );
    return '$_temp0';
  }

  @override
  String get goalTimingAboutAMonth => 'About a month to go';

  @override
  String goalTimingMonths(int count) {
    return '$count months to go';
  }

  @override
  String get goalTimingAboutAYear => 'About a year to go';

  @override
  String goalTimingYears(int count) {
    return '$count years to go';
  }

  @override
  String goalTimingTarget(String month) {
    return 'Target: $month';
  }

  @override
  String goalTimingStarted(String month) {
    return 'Started in $month';
  }

  @override
  String get categoryFood => 'Food';

  @override
  String get categoryMore => 'More';

  @override
  String get categoryAllTitle => 'All categories';

  @override
  String get categoriesTitle => 'My categories';

  @override
  String get categoriesAdd => 'Add a category';

  @override
  String get categoriesRemove => 'Remove';

  @override
  String get categoriesName => 'Name';

  @override
  String get categoriesNameHint => 'Shule, Mradi, Kilimo';

  @override
  String get categoriesWhy =>
      'Your own categories appear in every picker, beside the ones LifePilot ships.';

  @override
  String get categoriesEmptyTitle => 'No categories of your own';

  @override
  String get categoriesEmptyBody =>
      'LifePilot ships thirty-five. Add your own for anything they do not cover.';

  @override
  String get categoriesMoveTitle => 'Move these records';

  @override
  String categoriesRemoved(String label) {
    return '$label removed';
  }

  @override
  String categoriesRefiled(int count, String label) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count records moved, and $label removed',
      one: '1 record moved, and $label removed',
    );
    return '$_temp0';
  }

  @override
  String get categoryClothing => 'Clothing';

  @override
  String get categorySubscriptions => 'Subscriptions';

  @override
  String get categoryTravel => 'Travel';

  @override
  String get categoryUtilities => 'Power and water';

  @override
  String get categoryInternet => 'Internet';

  @override
  String get categoryHousehold => 'Repairs';

  @override
  String get categoryFamily => 'Family';

  @override
  String get categoryReligious => 'Giving';

  @override
  String get categoryLoans => 'Loans';

  @override
  String get categoryInsurance => 'Insurance';

  @override
  String get categoryTaxes => 'Taxes';

  @override
  String get categoryTrade => 'Business costs';

  @override
  String get categoryCommission => 'Commission';

  @override
  String get categoryRental => 'Rent received';

  @override
  String get categoryAgriculture => 'Farming';

  @override
  String get categoryDividends => 'Dividends';

  @override
  String get categoryPension => 'Pension';

  @override
  String get categoryAllowance => 'Allowance';

  @override
  String get categoryRefund => 'Refund';

  @override
  String get categoryTransport => 'Transport';

  @override
  String get categoryShopping => 'Shopping';

  @override
  String get categoryHousing => 'Housing';

  @override
  String get categoryBills => 'Bills';

  @override
  String get categoryHealth => 'Health';

  @override
  String get categoryEducation => 'Education';

  @override
  String get categoryEntertainment => 'Entertainment';

  @override
  String get categorySalary => 'Salary';

  @override
  String get categoryBusiness => 'Business';

  @override
  String get categoryFreelance => 'Freelance';

  @override
  String get categoryInvestment => 'Investment';

  @override
  String get categoryGift => 'Gift';

  @override
  String get categorySavings => 'Savings';

  @override
  String get categoryOther => 'Other';

  @override
  String get typeIncome => 'Income';

  @override
  String get typeExpense => 'Expense';

  @override
  String get txnTitle => 'Transactions';

  @override
  String get txnOne => 'Transaction';

  @override
  String get txnFilter => 'Filter';

  @override
  String txnFilterActive(int count) {
    return 'Filter ($count active)';
  }

  @override
  String get txnAdd => 'Add transaction';

  @override
  String get txnSearchHint => 'Search description or category';

  @override
  String get txnIncomes => 'Income';

  @override
  String get txnExpenses => 'Expenses';

  @override
  String get txnEmptyTitle => 'No transactions yet';

  @override
  String get txnEmptyBody =>
      'Record what you spend and earn, and your history builds from here.';

  @override
  String get txnEmptyAction => 'Add your first one';

  @override
  String get txnNoMatchTitle => 'Nothing matches';

  @override
  String get txnNoMatchBody =>
      'No transactions match what you are looking for. Try different words, or widen the filters.';

  @override
  String get txnClearSearch => 'Clear search';

  @override
  String get txnClearFilters => 'Clear filters';

  @override
  String txnMixedCurrencies(String currency, String others) {
    return 'Totals cover $currency. Also here: $others — currencies are never added together.';
  }

  @override
  String get txnDemoNotice =>
      'Demo data: these records are invented and are kept on this phone. Nothing here is your money.';

  @override
  String get txnCategory => 'Category';

  @override
  String get txnDescription => 'Description';

  @override
  String get txnDate => 'Date';

  @override
  String get txnReference => 'Reference';

  @override
  String get txnNone => 'None';

  @override
  String get txnDeleteTitle => 'Delete this transaction?';

  @override
  String get txnDeleted => 'Transaction deleted';

  @override
  String get txnSaved => 'Transaction saved';

  @override
  String get txnUpdated => 'Transaction updated';

  @override
  String get txnFilterSheetTitle => 'Filter transactions';

  @override
  String get txnFilterType => 'Type';

  @override
  String get txnFilterAll => 'All';

  @override
  String get txnFilterCategories => 'Categories';

  @override
  String get txnFilterDateRange => 'Date range';

  @override
  String get txnFilterClearAll => 'Clear all filters';

  @override
  String get txnFilterNote =>
      'Filters change the list and the totals above it.';

  @override
  String get txnFilterByDate => 'Filter by date';

  @override
  String get txnStripOut => 'Out';

  @override
  String get txnStripNet => 'Net';

  @override
  String txnStripCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count transactions',
      one: '1 transaction',
    );
    return '$_temp0';
  }

  @override
  String get txnEditTitle => 'Edit transaction';

  @override
  String get txnNewTitle => 'New transaction';

  @override
  String get txnOpening => 'Opening transaction';

  @override
  String get txnGoneTitle => 'That transaction is gone';

  @override
  String get txnGoneBody =>
      'It may have been deleted. Go back to see your current list.';

  @override
  String get txnGoneAction => 'Back to transactions';

  @override
  String get txnAmount => 'Amount';

  @override
  String get txnAmountHelperIn => 'How much came in';

  @override
  String get txnAmountHelperOut => 'How much went out';

  @override
  String get txnDescriptionHintIn => 'Salary, sale, gift';

  @override
  String get txnDescriptionHintOut => 'Lunch, bus fare, airtime';

  @override
  String get txnDescriptionHelper => 'Optional. Helps you find it later.';

  @override
  String get txnSayItInstead => 'Say it instead';

  @override
  String get txnDeviceOnlyNotice =>
      'Saved on this device only. Nothing is sent anywhere in this phase.';

  @override
  String get txnSaveNew => 'Save transaction';

  @override
  String get validateAmountRequired => 'Enter an amount';

  @override
  String get validateAmountPositive => 'Enter an amount greater than zero';

  @override
  String get validateAmountTooLarge =>
      'That amount looks too large — check the figure';

  @override
  String get validateCategoryRequired => 'Choose a category';

  @override
  String get validateDateRequired => 'Choose a date';

  @override
  String get validateDateNotFuture => 'Pick today or a day in the past';

  @override
  String validateTooLong(int max) {
    return 'Keep it under $max characters';
  }

  @override
  String txnFiltersApplied(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count filters applied',
      one: '1 filter applied',
    );
    return '$_temp0';
  }

  @override
  String txnDeleteBodyNamed(String summary) {
    return 'This transaction will be removed from your transaction history. $summary';
  }

  @override
  String get budgetsTitle => 'Budgets';

  @override
  String get budgetCreate => 'Create budget';

  @override
  String get budgetNewTitle => 'New budget';

  @override
  String get budgetEditTitle => 'Edit budget';

  @override
  String get budgetOpening => 'Opening budget';

  @override
  String get budgetGoneTitle => 'That budget is gone';

  @override
  String get budgetGoneBody =>
      'It may have been deleted. Go back to see your current list.';

  @override
  String get budgetGoneAction => 'Back to budgets';

  @override
  String get budgetByCategory => 'By category';

  @override
  String get budgetAttentionFirst => 'The ones needing attention first';

  @override
  String get budgetNoCategoryTitle => 'No category budgets yet';

  @override
  String get budgetNoCategoryBody =>
      'Set a limit for the things you spend most on, and this list will show how each is going.';

  @override
  String get budgetAddCategory => 'Add a category budget';

  @override
  String get budgetNoOverallTitle => 'No overall budget';

  @override
  String get budgetNoOverallBody =>
      'Set one limit for the whole month to see at a glance how much is left.';

  @override
  String get budgetSetMonthly => 'Set a monthly budget';

  @override
  String get budgetEmptyTitle => 'Start planning your spending.';

  @override
  String get budgetEmptyCurrent =>
      'Create a budget to see how your money is being used.';

  @override
  String get budgetEmptyPast =>
      'No budgets were set for this month. Step forward to this month to plan ahead.';

  @override
  String get budgetAmount => 'Budget amount';

  @override
  String get budgetAmountHelperOverall =>
      'The most you plan to spend all month';

  @override
  String get budgetAmountHelperCategory =>
      'The most you plan to spend in this category';

  @override
  String get budgetNote => 'Note';

  @override
  String get budgetNoteHint => 'Rent and service charge';

  @override
  String get budgetNoteHelper => 'Optional.';

  @override
  String get budgetCreated => 'Budget created';

  @override
  String get budgetUpdated => 'Budget updated';

  @override
  String get budgetCoversQuestion => 'What does this cover?';

  @override
  String get budgetWholeMonth => 'Whole month';

  @override
  String get budgetOneCategory => 'One category';

  @override
  String get budgetPeriod => 'Period';

  @override
  String get budgetMonthly => 'Monthly';

  @override
  String get budgetOverBy => 'Over by';

  @override
  String get budgetLeftToSpend => 'Left to spend';

  @override
  String get budgetRemaining => 'Remaining';

  @override
  String get budgetBudgeted => 'Budgeted';

  @override
  String get budgetSpent => 'Spent';

  @override
  String get budgetUsed => 'Used';

  @override
  String get budgetType => 'Type';

  @override
  String get budgetOverall => 'Overall';

  @override
  String get budgetNoSpendingYet => 'No spending yet';

  @override
  String budgetSeeTransactions(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'See the $count transactions',
      one: 'See the 1 transaction',
    );
    return '$_temp0';
  }

  @override
  String get budgetDeleteTitle => 'Delete this budget?';

  @override
  String budgetDeleteBody(String amount, String name, String month) {
    return 'The $amount budget for $name in $month will be removed. Your transactions are not affected.';
  }

  @override
  String get budgetDeleted => 'Budget deleted';

  @override
  String get budgetPreviousMonth => 'Previous month';

  @override
  String get budgetNextMonth => 'Next month';

  @override
  String get budgetKindOverallLabel => 'Overall monthly budget';

  @override
  String get budgetKindCategoryLabel => 'Category budget';

  @override
  String get budgetNameOverall => 'Overall budget';

  @override
  String get budgetNameFallback => 'Budget';

  @override
  String get budgetStatusApproaching => 'Approaching limit';

  @override
  String get budgetStatusNearLimit => 'Near limit';

  @override
  String get budgetStatusOnTrackWhy =>
      'Spending is within the plan for this month.';

  @override
  String get budgetStatusApproachingWhy =>
      'Most of this budget is still available, but it is going quickly.';

  @override
  String get budgetStatusNearLimitWhy =>
      'Almost all of this budget is used. What is left will not go far.';

  @override
  String get budgetStatusOverWhy =>
      'Spending has passed the limit set for this month.';

  @override
  String get budgetDuplicateOverall =>
      'This month already has an overall budget. Edit that one instead.';

  @override
  String budgetDuplicateCategory(String category) {
    return '$category already has a budget this month. Edit that one instead.';
  }

  @override
  String a11yBudgetRow(String name, String spent, String limit, String status) {
    return '$name, $spent of $limit, $status';
  }

  @override
  String get budgetThisMonth => 'this month';

  @override
  String budgetUnbudgeted(String amount) {
    return '$amount went on things with no budget set.';
  }

  @override
  String get voiceTitle => 'Say it';

  @override
  String get voicePrompt => 'What did you spend or earn?';

  @override
  String get voiceTapToStart => 'Tap to start';

  @override
  String get voiceTapToStop => 'Tap to stop when you are done';

  @override
  String get voiceEnterManually => 'Enter transaction manually';

  @override
  String voiceRecordingLabel(String elapsed) {
    return 'Recording, $elapsed';
  }

  @override
  String get voiceStopAndContinue => 'Stop and continue';

  @override
  String get voicePreparingMic => 'Getting the microphone ready…';

  @override
  String get voiceStartRecording => 'Start recording';

  @override
  String get voiceStopRecording => 'Stop recording';

  @override
  String get voiceNeedsMicTitle => 'LifePilot needs the microphone';

  @override
  String get voiceNeedsMicBody =>
      'To record a transaction by speaking, the app needs permission to use the microphone. Nothing is recorded until you tap the button, and the audio is not kept.';

  @override
  String get voiceMicBlockedTitle => 'Microphone access is turned off';

  @override
  String get voiceMicBlockedBody =>
      'Android is set to refuse this app the microphone. You can turn it back on in Settings — or just type the transaction instead.';

  @override
  String get voiceNoRecogniserTitle => 'This phone cannot do speech';

  @override
  String get voiceNoRecogniserBody =>
      'There is no speech recogniser installed, so LifePilot cannot listen on this device. Typing a transaction works exactly the same way.';

  @override
  String get voiceLanguageMissingTitle => 'That language is not installed';

  @override
  String get voiceLanguageMissingNone =>
      'This phone has no speech language LifePilot can use. You can type the transaction instead.';

  @override
  String voiceLanguageMissingSome(String wanted, String available) {
    return 'This phone cannot hear $wanted. It can hear $available — or you can type the transaction instead.';
  }

  @override
  String get voiceUnavailableTitle => 'Speech is not available';

  @override
  String get voiceUnavailableBody => 'You can type the transaction instead.';

  @override
  String get voiceAllowMic => 'Allow microphone';

  @override
  String get voiceOpenSettings => 'Open Settings';

  @override
  String voiceSpeakInstead(String language) {
    return 'Speak $language instead';
  }

  @override
  String get voiceUnderstanding => 'Understanding your transaction…';

  @override
  String get voiceWhatYouSaid => 'What you said';

  @override
  String get voiceEditHelper =>
      'Fix a word we got wrong and we will read it again.';

  @override
  String get voiceDiscard => 'Discard';

  @override
  String get voiceUseThis => 'Use this';

  @override
  String get voiceEditText => 'Edit text';

  @override
  String get voiceNothingSavedYet =>
      'Nothing is saved yet. The next screen shows what we understood, for you to check.';

  @override
  String get voiceWhatWeHeard => 'What we heard';

  @override
  String get voiceYourCorrection => 'Your correction';

  @override
  String get voiceTrySaying => 'Try saying';

  @override
  String get voiceNotHeard => 'Not heard';

  @override
  String a11yVoiceNeedsReview(String label, String question) {
    return '$label, needs review. $question';
  }

  @override
  String a11yVoiceField(String label, String value) {
    return '$label, $value';
  }

  @override
  String get voiceReviewNote =>
      'Please review your transaction before saving. These are suggestions from what you said.';

  @override
  String get voiceMoney => 'Money';

  @override
  String get voiceMoneyIn => 'In';

  @override
  String get voiceMoneyOut => 'Out';

  @override
  String get voiceBackToTranscript => 'Back to what you said';

  @override
  String get voiceConfirmAndSave => 'Confirm & save';

  @override
  String get voiceAddMissing => 'Add the missing details';

  @override
  String get voiceEditDetails => 'Edit details';

  @override
  String get voiceNotCaughtTitle => 'We did not catch that';

  @override
  String get voiceNotCaughtBody =>
      'Please try again, or enter the transaction yourself.';

  @override
  String get voiceFieldType => 'Money in or out';

  @override
  String get voiceQuestionType =>
      'We couldn\'t tell whether that was money in or money out. Please choose.';

  @override
  String get voiceQuestionAmount =>
      'We couldn\'t confidently identify the amount. Please enter it.';

  @override
  String get voiceQuestionCategory =>
      'We couldn\'t work out a category for this. Please choose one.';

  @override
  String get voiceQuestionDate =>
      'We couldn\'t tell which day you meant. Please check the date.';

  @override
  String get voiceQuestionCurrency => 'Please check which currency you meant.';

  @override
  String get voiceQuestionDescription => 'Add a note if this needs one.';

  @override
  String get voiceQuestionName => 'Please check what this goal is called.';

  @override
  String get voiceQuestionTarget =>
      'We couldn\'t confidently identify how much you are saving towards. Please enter it.';

  @override
  String get voiceQuestionDeadline =>
      'We couldn\'t tell when you want this by. Please check the date.';

  @override
  String get voiceQuestionMonth =>
      'Please check which month this budget is for.';

  @override
  String get voiceBudgetTitle => 'Say a budget';

  @override
  String get voiceBudgetPrompt => 'What do you want to set a limit on?';

  @override
  String get voiceBudgetPromptHint =>
      'Say the category and the amount. We\'ll help organise it.';

  @override
  String get voiceBudgetReviewNote =>
      'Please review this budget before saving. These are suggestions from what you said.';

  @override
  String get voiceGoalTitle => 'Say a goal';

  @override
  String get voiceGoalPrompt => 'What are you saving for?';

  @override
  String get voiceGoalPromptHint =>
      'Say what it is for and how much. A deadline is optional.';

  @override
  String get voiceGoalReviewNote =>
      'Please review this goal before saving. These are suggestions from what you said.';

  @override
  String get voiceBudgetKindLabel => 'Covers';

  @override
  String get voiceBudgetStandingNote =>
      'You said every month. This app keeps one budget per month, so we will set it for the month shown.';

  @override
  String get voiceNoDeadline => 'No date — when you can';

  @override
  String get voiceSayItInstead => 'Say it instead';

  @override
  String get voiceNamePlacedHint =>
      'We took this name from what you said. Check it reads the way you want.';

  @override
  String get voiceLangAutomatic => 'Automatic';

  @override
  String get voiceLangHintAutomatic =>
      'We will work out which language you used. Mixing the two is fine.';

  @override
  String get voiceLangHintEnglish =>
      'Say it in English, the way you would to a friend.';

  @override
  String get voiceListening => 'Listening…';

  @override
  String get reportsTitle => 'Reports';

  @override
  String get reportAnnualTitle => 'Annual report';

  @override
  String get reportCompareYears => 'Compare years';

  @override
  String get reportStillRunning => 'still running';

  @override
  String reportNothingInYear(int year) {
    return 'Nothing recorded in $year';
  }

  @override
  String get reportNothingInYearBody =>
      'Step back to a year with records, or add transactions for this one.';

  @override
  String reportYearInProgress(int year) {
    return '$year is still running. Averages here are over the months so far, not twelve.';
  }

  @override
  String reportPeriodInProgress(String period) {
    return '$period is still running, so these figures cover it only up to today.';
  }

  @override
  String get reportMonthByMonth => 'Month by month';

  @override
  String reportYearByMonth(int year) {
    return '$year, by month';
  }

  @override
  String get reportTableHint =>
      'Open the table to see each month, and tap one for its own report.';

  @override
  String reportWhereItWentInYear(int year) {
    return 'Where it went in $year';
  }

  @override
  String get reportCompareWithYear => 'Compare with another year';

  @override
  String get reportPeriodPicker => 'Report period';

  @override
  String get reportWhereItWent => 'Where it went';

  @override
  String get reportWhereItWentHint =>
      'Tap a category to see the transactions behind it';

  @override
  String reportNothingInPeriod(String period) {
    return 'Nothing in $period';
  }

  @override
  String get reportNothingInPeriodBody =>
      'No transactions were recorded in this period. Step back to an earlier one, or pick a wider window.';

  @override
  String get reportBucketDay => 'the day';

  @override
  String get reportBucketDayByDay => 'day by day';

  @override
  String get reportBucketWeekByWeek => 'week by week';

  @override
  String get reportBucketMonthByMonth => 'month by month';

  @override
  String get reportBucketRange => 'across the range';

  @override
  String get reportKindDay => 'Day';

  @override
  String get reportKindWeek => 'Week';

  @override
  String get reportKindMonth => 'Month';

  @override
  String get reportKindYear => 'Year';

  @override
  String get reportNetMovement => 'Net movement';

  @override
  String get reportPreviousPeriod => 'Previous period';

  @override
  String get reportNextPeriod => 'Next period';

  @override
  String get reportNoSpending => 'No spending in this period.';

  @override
  String get reportNoTrendForOneDay =>
      'A single day has no trend to show. Pick a week or longer.';

  @override
  String get reportNothingRecordedHere => 'Nothing recorded in this period.';

  @override
  String reportTrendSemantics(String buckets) {
    return 'Income and spending across $buckets.';
  }

  @override
  String a11yCategorySlice(String name, String amount, int percent, int rank) {
    return '$name, $amount, $percent percent of spending, rank $rank';
  }

  @override
  String reportSliceMeta(int percent, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count entries',
      one: '1 entry',
    );
    return '$percent% · $_temp0';
  }

  @override
  String get metricTransactions => 'Transactions';

  @override
  String get metricInThisPeriod => 'in this period';

  @override
  String get metricAverageMonth => 'Average month';

  @override
  String get metricAverageDay => 'Average day';

  @override
  String get metricSpending => 'spending';

  @override
  String get metricIncome => 'income';

  @override
  String get metricBiggestCategory => 'Biggest category';

  @override
  String get metricBiggestMonth => 'Biggest month';

  @override
  String metricShareOfSpending(int percent) {
    return '$percent% of spending';
  }

  @override
  String get compareNotEnoughTitle => 'Not enough history yet';

  @override
  String get compareNotEnoughBody =>
      'A comparison needs records in two different years. Come back once you have them.';

  @override
  String get compareLookingAtHistory => 'Looking at your history';

  @override
  String get compareEarlier => 'Earlier';

  @override
  String get compareLater => 'Later';

  @override
  String get compareComparing => 'Comparing';

  @override
  String get comparePickTwo => 'Pick two different years to see a comparison.';

  @override
  String get compareUnequalNote =>
      'One of these years is incomplete, so the percentages below compare unequal stretches of time. Read them as a direction, not a measurement.';

  @override
  String get compareByCategory => 'By category';

  @override
  String get compareNoChange => 'No change';

  @override
  String get compareNew => 'New';

  @override
  String get compareSame => 'Same';

  @override
  String get goalsTitle => 'Goals';

  @override
  String get goalOne => 'Goal';

  @override
  String get goalCreate => 'Create goal';

  @override
  String get goalNewTitle => 'New goal';

  @override
  String get goalEditTitle => 'Edit goal';

  @override
  String get goalGoneTitle => 'That goal is gone';

  @override
  String get goalGoneBody =>
      'It may have been deleted. Go back to see your current list.';

  @override
  String get goalGoneAction => 'Back to goals';

  @override
  String get goalOpening => 'Opening goal';

  @override
  String get goalSaved => 'Saved';

  @override
  String get goalSavedSoFar => 'Saved so far';

  @override
  String get goalTarget => 'Target';

  @override
  String get goalRemaining => 'Remaining';

  @override
  String get goalPutIn => 'Put in';

  @override
  String get goalTakenOut => 'Taken out';

  @override
  String get goalTargetDate => 'Target date';

  @override
  String get goalNoDateSet => 'No date set';

  @override
  String get goalTimeLeft => 'Time left';

  @override
  String get goalStarted => 'Started';

  @override
  String get goalNote => 'Note';

  @override
  String get goalHistory => 'History';

  @override
  String assistantQuestionCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count questions',
      one: '1 question',
    );
    return '$_temp0';
  }

  @override
  String goalMovementCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count movements',
      one: '1 movement',
    );
    return '$_temp0';
  }

  @override
  String get goalNoHistoryTitle => 'Nothing recorded yet';

  @override
  String get goalNoHistoryBody =>
      'Add what you put aside and it will appear here, newest first.';

  @override
  String get goalAddMoney => 'Add money';

  @override
  String get goalTakeOut => 'Take out';

  @override
  String get goalTakeMoneyOut => 'Take money out';

  @override
  String get goalDeleteTitle => 'Delete this goal?';

  @override
  String goalDeleteBodyWithHistory(String name, int count, String amount) {
    return '$name and its $count recorded movements will be removed. The $amount set aside is not a real account, so no money moves.';
  }

  @override
  String goalDeleteBody(String name) {
    return '$name will be removed from your goals.';
  }

  @override
  String get goalDeleted => 'Goal deleted';

  @override
  String goalTargetReachedNote(String amount) {
    return 'Target reached. You saved $amount for this.';
  }

  @override
  String get goalTargetReached => 'Target reached';

  @override
  String goalAmountToGo(String amount) {
    return '$amount to go';
  }

  @override
  String goalAmountAvailable(String amount) {
    return '$amount available';
  }

  @override
  String goalSavedOfTarget(String saved, String target) {
    return '$saved of $target saved';
  }

  @override
  String get goalComplete => 'Complete';

  @override
  String get goalCreated => 'Goal created';

  @override
  String get goalUpdated => 'Goal updated';

  @override
  String get goalName => 'Goal name';

  @override
  String get goalNameHint => 'Emergency fund';

  @override
  String get goalTargetAmount => 'Target amount';

  @override
  String get goalTargetHelper => 'How much you want to have put aside';

  @override
  String get goalAlreadySaved => 'Already saved';

  @override
  String get goalAlreadySavedHelper =>
      'Optional. What you have put aside for this already.';

  @override
  String get goalOptional => 'Optional';

  @override
  String get goalClearDate => 'Clear date';

  @override
  String get goalNoteHint => 'Three months of essentials';

  @override
  String get goalCompletionWarning =>
      'You have already saved this much. Saving this target will mark the goal complete. Your history is kept.';

  @override
  String goalAddedTo(String name) {
    return 'Added to $name';
  }

  @override
  String goalTakenOutOf(String name) {
    return 'Taken out of $name';
  }

  @override
  String get goalAmountToAdd => 'Amount to add';

  @override
  String get goalAmountToTakeOut => 'Amount to take out';

  @override
  String get goalAddHelper => 'Money you have set aside for this goal';

  @override
  String get goalTakeOutHelper => 'Cannot be more than this goal holds';

  @override
  String get goalAddNoteHint => 'Payday';

  @override
  String get goalTakeOutNoteHint => 'Emergency repair';

  @override
  String get goalWithdrawalNote =>
      'Taking money out lowers what this goal holds. The movement stays in the history, so the goal still shows what happened.';

  @override
  String get goalAddToGoal => 'Add to goal';

  @override
  String get goalsSavingToward => 'Saving toward';

  @override
  String get goalsClosestFirst => 'The closest to done first';

  @override
  String get goalsNoneInProgressTitle => 'Nothing in progress';

  @override
  String get goalsAllDoneBody =>
      'Every goal you set has been reached. Start another when you are ready.';

  @override
  String get goalsNoneBody => 'Create a goal to start putting money aside.';

  @override
  String get goalsReached => 'Reached';

  @override
  String goalsFinishedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count goals you finished',
      one: 'One goal you finished',
    );
    return '$_temp0';
  }

  @override
  String get goalsEmptyTitle => 'No savings goals yet.';

  @override
  String get goalsEmptyBody =>
      'Start saving toward something that matters to you. Set a target, put money aside when you can, and watch it add up.';

  @override
  String goalsOfTargetAcross(String amount) {
    return 'of $amount across active goals';
  }

  @override
  String goalsPercentToward(String percent) {
    return '$percent% of what you are saving toward';
  }

  @override
  String get goalPicture => 'Picture';

  @override
  String get movementContribution => 'Contribution';

  @override
  String get movementWithdrawal => 'Withdrawal';

  @override
  String get goalIconSavings => 'Savings';

  @override
  String get goalIconEducation => 'Education';

  @override
  String get goalIconTravel => 'Travel';

  @override
  String get goalIconHome => 'Home';

  @override
  String get goalIconVehicle => 'Vehicle';

  @override
  String get goalIconBusiness => 'Business';

  @override
  String get goalIconDevice => 'Device';

  @override
  String get validateGoalName => 'Give this goal a name';

  @override
  String validateGoalNameLong(int max) {
    return 'Keep the name under $max characters';
  }

  @override
  String get validateTargetRequired => 'Enter a target amount';

  @override
  String get validateMoreThanTarget => 'That is more than the target';

  @override
  String get validateDateFuture => 'Choose a date in the future';

  @override
  String get validateDateTooFar =>
      'That is further ahead than this app plans for';

  @override
  String get validateGoalEmpty => 'There is nothing in this goal to take out';

  @override
  String get validateMoreThanGoalHolds => 'That is more than this goal holds';

  @override
  String get validateDateTodayOrPast => 'Choose today or a past date';

  @override
  String get noticeInboxEmptyTitle => 'Nothing to read';

  @override
  String get noticeInboxEmptyBody =>
      'When a budget gets close to its limit, a savings goal reaches a milestone or a document is about to expire, it will appear here.';

  @override
  String get noticeMarkAllRead => 'Mark all read';

  @override
  String get noticeSettingsTooltip => 'Notification settings';

  @override
  String get noticeDismiss => 'Dismiss';

  @override
  String get noticeAllTitle => 'All notifications';

  @override
  String get noticeAllSubtitle => 'One switch for everything below.';

  @override
  String noticeOnCount(int on, int total) {
    return '$on of $total on';
  }

  @override
  String get noticeAllOff => 'Off — nothing will be sent';

  @override
  String get noticeGroupMoney => 'Your money';

  @override
  String get noticeGroupMoneySubtitle =>
      'Things that need you to do something about them.';

  @override
  String get noticeGroupReminders => 'Reminders';

  @override
  String get noticeGroupRemindersSubtitle =>
      'Nudges you asked for, at a time you choose.';

  @override
  String get noticeGroupSummaries => 'Summaries';

  @override
  String get noticeGroupSummariesSubtitle =>
      'A look back, once the month is done.';

  @override
  String get noticeWhen => 'When';

  @override
  String get noticeTime => 'Time';

  @override
  String get noticeDays => 'Days';

  @override
  String get noticeEveryDay => 'Every day';

  @override
  String get noticeWhichDays => 'Which days';

  @override
  String get noticeWhichDaysHint => 'Choose none for every day.';

  @override
  String get noticePrivacy => 'Privacy';

  @override
  String get noticePrivacySubtitle =>
      'What a notification shows before you unlock.';

  @override
  String get noticeHideAmounts => 'Hide amounts';

  @override
  String get noticeHideAmountsOn => '“Your budget update is ready.”';

  @override
  String get noticeHideAmountsOff => '“You have used 90% of your Food budget.”';

  @override
  String get noticeChannelBudgetAlerts => 'Budget alerts';

  @override
  String get noticeChannelBudgetAlertsWhy =>
      'When a budget is close to its limit, or past it.';

  @override
  String get noticeChannelSavingsMilestones => 'Savings milestones';

  @override
  String get noticeChannelSavingsMilestonesWhy =>
      'When a goal reaches a quarter, half, three quarters or the whole thing.';

  @override
  String get noticeChannelSavingsReminders => 'Savings reminders';

  @override
  String get noticeChannelSavingsRemindersWhy =>
      'A nudge to put something aside. Never a demand.';

  @override
  String get noticeChannelTransactionReminders => 'Record your spending';

  @override
  String get noticeChannelTransactionRemindersWhy =>
      'A daily prompt to record what you spent.';

  @override
  String get noticeChannelMonthlySummary => 'Monthly summary';

  @override
  String get noticeChannelMonthlySummaryWhy =>
      'What came in and what went out, once the month is over.';

  @override
  String get noticeBlockedDenied =>
      'Your phone is not showing LifePilot notifications. Your choices here are saved either way.';

  @override
  String get noticeAllowAction => 'Allow notifications';

  @override
  String get noticeBlockedPermanently =>
      'Android is set to block LifePilot notifications. You can turn them back on in Settings.';

  @override
  String get noticeUnsupported =>
      'This phone cannot show notifications. Everything else works as usual.';

  @override
  String get noticeBlockedUnknown =>
      'We could not check whether this phone will show notifications. Try allowing them, or open your phone\'s settings.';

  @override
  String get noticeLoadFailed =>
      'We could not load your notifications just now.';

  @override
  String get noticeOfflineCatchUp =>
      'We could not reach LifePilot. Your notifications will catch up when you are back online.';

  @override
  String get noticeSyncFailed => 'We could not check for new notifications.';

  @override
  String get noticeSaveFailed => 'We could not save that. Please try again.';

  @override
  String get sessionExpired => 'Your session has expired. Sign in again.';

  @override
  String get noticeAndroidChannelAlerts => 'Budgets and goals';

  @override
  String get noticeAndroidChannelAlertsWhy =>
      'When a budget is close to its limit, or a savings goal reaches a milestone.';

  @override
  String get noticeAndroidChannelReminders => 'Reminders';

  @override
  String get noticeAndroidChannelRemindersWhy =>
      'Reminders you asked for, at the time you chose.';

  @override
  String get reminderTransactionTitle => 'Today in a minute';

  @override
  String get reminderTransactionBody => 'Have you recorded today\'s spending?';

  @override
  String get reminderSavingsTitle => 'A little aside';

  @override
  String get reminderSavingsBody =>
      'Anything you put toward a goal today counts.';

  @override
  String get settingsTitle => 'Profile & settings';

  @override
  String get settingsPreferences => 'Preferences';

  @override
  String get settingsRegionRow => 'Language, currency and region';

  @override
  String get settingsAppearance => 'Appearance';

  @override
  String get themeSystem => 'Match system';

  @override
  String get themeLight => 'Light';

  @override
  String get themeDark => 'Dark';

  @override
  String get themeSwitchToDark => 'Switch to the dark theme';

  @override
  String get themeSwitchToLight => 'Switch to the light theme';

  @override
  String get settingsAlertsRow => 'Alerts and reminders';

  @override
  String get settingsSecurityPrivacy => 'Security & privacy';

  @override
  String get settingsSecurity => 'Security';

  @override
  String get settingsSecuritySubtitle =>
      'How you sign in, and what protects this app.';

  @override
  String get settingsYourData => 'Your data';

  @override
  String get settingsYourDataSubtitle =>
      'What is kept, where it goes, and how to leave.';

  @override
  String get settingsSubscription => 'Subscription';

  @override
  String get settingsYourPlan => 'Your plan';

  @override
  String get settingsPlanPremium => 'Premium, switched on for review';

  @override
  String get settingsPlanFree => 'Free — see what Premium adds';

  @override
  String get settingsHelpSupport => 'Help & support';

  @override
  String get settingsHelpRow => 'Help, contact and legal';

  @override
  String get settingsReviewControls => 'Review controls';

  @override
  String get settingsReviewControlsSubtitle =>
      'Development aids. These go away with the mock data.';

  @override
  String get settingsEmptyDashboard => 'Show the empty dashboard';

  @override
  String get settingsEmptyDashboardSubtitle =>
      'Reports an account with nothing recorded yet.';

  @override
  String get settingsBreakReads => 'Break every read';

  @override
  String get settingsBreakReadsSubtitle =>
      'Every list fails to load, so its error state can be looked at. Takes effect the next time a screen loads.';

  @override
  String get settingsFailAssistant => 'Make the assistant fail';

  @override
  String get settingsFailAssistantSubtitle =>
      'The next question comes back as an error, so the retry path can be seen.';

  @override
  String get settingsRecentFailures => 'Recent failures';

  @override
  String settingsRecentFailuresCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count noticed this session',
      one: '1 noticed this session',
      zero: 'Nothing has gone wrong',
    );
    return '$_temp0';
  }

  @override
  String get settingsRecentFailuresNone =>
      'Nothing has gone wrong since the app started.';

  @override
  String get settingsShowcase => 'Design system showcase';

  @override
  String get settingsAccount => 'Account';

  @override
  String get settingsSignOut => 'Sign out';

  @override
  String get settingsSignOutQuestion => 'Sign out?';

  @override
  String get settingsSignOutBody =>
      'Your transactions, budgets and goals stay on this device. You will set up again the next time you sign in.';

  @override
  String get settingsDeleteAccount => 'Delete account';

  @override
  String get settingsDeleteAccountSubtitle =>
      'Removes your account and everything in it.';

  @override
  String get prefLanguage => 'Language';

  @override
  String get prefLanguageNote =>
      'Every screen is written in both English and Kiswahili. Changing this changes the app straight away.';

  @override
  String get prefCountry => 'Country';

  @override
  String get prefCountryNote =>
      'Changing country suggests its currency. You can set the currency to anything you like below.';

  @override
  String get prefCurrencyNote =>
      'Amounts already recorded keep the currency they were recorded in. Nothing is converted.';

  @override
  String get prefTimezone => 'Timezone';

  @override
  String get prefTimezoneNote =>
      'Decides when your day ends, which is what \"today\" and \"this month\" are measured against.';

  @override
  String get planFree => 'Free';

  @override
  String get planPremium => 'Premium';

  @override
  String get planFreeBody =>
      'Everything you need to run your money. Premium adds higher limits and deeper reports.';

  @override
  String get planPremiumBody =>
      'Every limit lifted, and the deeper reports unlocked.';

  @override
  String get secSigningIn => 'Signing in';

  @override
  String get secSigningInMock => 'LifePilot will use your Google account.';

  @override
  String get secSigningInReal => 'LifePilot uses your Google account.';

  @override
  String get secSignedInAs => 'Signed in as';

  @override
  String get secNotSignedIn => 'Not signed in';

  @override
  String get secDemo => 'Demo';

  @override
  String get secNoPasswordTitle => 'No password to remember';

  @override
  String get secNoPasswordBody =>
      'There is no LifePilot password — Google handles who you are, so there is nothing here to lose or reuse.';

  @override
  String get secKeystoreTitle => 'Your sign-in is kept in the phone keystore';

  @override
  String get secKeystoreBody =>
      'The proof that you signed in is encrypted by Android itself, not stored with your settings. It is deleted the moment you sign out.';

  @override
  String get secMockBuildNote =>
      'This build signs in with a stand-in rather than Google: the name and email are invented and no account is contacted. A build with Google credentials compiled into it uses the real thing.';

  @override
  String get secLockingTitle => 'Locking the app';

  @override
  String get secRequireUnlock => 'Require unlock to open';

  @override
  String get secRequireUnlockBody =>
      'A screen lock in front of your figures, for a shared phone.';

  @override
  String get secBiometrics => 'Use fingerprint or face';

  @override
  String get secBiometricsBody =>
      'Unlock with whatever this phone already uses.';

  @override
  String get secLockNote =>
      'Both of these are switched off and cannot be turned on yet — the lock itself arrives with the account service. They are here so the setting is where it will be.';

  @override
  String get secDataSubtitle => 'What LifePilot holds, and where it is.';

  @override
  String get secOnThisPhoneTitle => 'Everything stays on this phone';

  @override
  String get secOnThisPhoneBody =>
      'Transactions, budgets, goals and conversations are stored on this device. No server has them, because there is no server yet.';

  @override
  String get secPrivacyPolicy => 'Privacy policy';

  @override
  String get secPrivacyPolicyBody =>
      'The policy is written alongside the account service, and will open here when it exists.';

  @override
  String get secPrivacyTodayNote =>
      'What is true today: everything you record stays on this phone, nothing is uploaded, and no third party receives any of it.';

  @override
  String get secLeaving => 'Leaving';

  @override
  String get secDeleteNote =>
      'Deleting is permanent once the account service is live. In this build nothing is removed — the screen is here so the wording and the confirmation can be reviewed first.';

  @override
  String get helpGettingHelp => 'Getting help';

  @override
  String get helpCentre => 'Help centre';

  @override
  String get helpCentreSubtitle => 'Guides for everything in the app.';

  @override
  String get helpCentreBody =>
      'Written guides live on the web, and this opens them. They are written alongside the public release.';

  @override
  String get helpFaq => 'Common questions';

  @override
  String get helpFaqSubtitle => 'The things people ask first.';

  @override
  String get helpFaqBody =>
      'A short list of answers — how budgets are measured, why the net is not a balance, what the assistant can see. It arrives with the help centre.';

  @override
  String get helpGettingInTouch => 'Getting in touch';

  @override
  String get helpContact => 'Contact support';

  @override
  String get helpContactSubtitle =>
      'A person, for anything the guides do not cover.';

  @override
  String get helpContactBody =>
      'This opens a message to the support team with your app version attached — and nothing else, unless you add it. There is no inbox behind it yet.';

  @override
  String get helpFeedback => 'Send feedback';

  @override
  String get helpFeedbackSubtitle =>
      'Tell us what is wrong, or what is missing.';

  @override
  String get helpFeedbackBody =>
      'Somewhere to say what is not working without filing it as a support request. The route to the team is built with the backend.';

  @override
  String get helpLegal => 'Legal';

  @override
  String get helpTerms => 'Terms of service';

  @override
  String get helpTermsBody =>
      'The terms are written before the public release, and will open here.';

  @override
  String helpVersion(String version) {
    return 'Version $version';
  }

  @override
  String get helpNotWiredUp => 'Not wired up in this build.';

  @override
  String get subPlanTitle => 'Your plan';

  @override
  String get subNoBillingNote =>
      'Prices are not set and no payment can be taken: there is no billing in this build. Switching plans here only changes what this app shows you.';

  @override
  String get subYourSubscription => 'Your subscription';

  @override
  String get subWouldRenew => 'Would renew';

  @override
  String get subManage => 'Manage subscription';

  @override
  String get subManageSubtitle =>
      'Opens the store account that owns the purchase, once there is one.';

  @override
  String get subManageTitle => 'Managing a subscription';

  @override
  String get subManageBody =>
      'Changing or cancelling a plan happens in the app store that took the payment. There is no purchase to manage yet.';

  @override
  String get subWhatPremiumAdds => 'What Premium adds';

  @override
  String get subOnEveryPlan => 'On every plan';

  @override
  String get subSwitchBackToFree => 'Switch back to Free';

  @override
  String get subTryPremium => 'Try Premium (review only)';

  @override
  String get subRestore => 'Restore purchases';

  @override
  String get subRestoreTitle => 'Restoring purchases';

  @override
  String get subRestoreBody =>
      'This asks the app store what you have already bought and puts it back. With no store and no purchases, there is nothing to restore.';

  @override
  String get subProposalNote =>
      'The features listed are a proposal, not a commitment. Nothing in the app currently checks which plan you are on.';

  @override
  String get subSwitchQuestion => 'Switch to Premium?';

  @override
  String get subSwitchBody =>
      'No payment is taken and no account is charged. This changes a setting on this phone so the Premium screens can be reviewed.';

  @override
  String get subSwitch => 'Switch';

  @override
  String get subSwitchedOn => 'Premium switched on for review';

  @override
  String get subSwitchBackQuestion => 'Switch back to Free?';

  @override
  String get subSwitchBackBody =>
      'Nothing is refunded, because nothing was charged.';

  @override
  String get subSwitchBack => 'Switch back';

  @override
  String get subBackOnFree => 'Back on the free plan';

  @override
  String get subOnFree => 'You are on the free plan.';

  @override
  String get subOnPremium => 'You are on Premium.';

  @override
  String get subFeatureTransactions => 'Recording transactions';

  @override
  String get subFeatureBudgetsGoals => 'Budgets and savings goals';

  @override
  String get subFeatureReports => 'Monthly and yearly reports';

  @override
  String get subFeatureVoice => 'Speaking a transaction';

  @override
  String get subFeatureAssistant => 'Assistant questions';

  @override
  String get subFeatureComparisons => 'Year-on-year comparisons';

  @override
  String get subFeatureInsights => 'Spending insights';

  @override
  String get subFeatureExport => 'Exporting your data';

  @override
  String get subUnlimited => 'Unlimited';

  @override
  String get subIncluded => 'Included';

  @override
  String get subTenADay => '10 a day';

  @override
  String get subTwentyADay => '20 a day';

  @override
  String get subTwoHundredADay => '200 a day';

  @override
  String get subThisYearAndLast => 'This year and last';

  @override
  String get subEveryYear => 'Every year you have recorded';

  @override
  String get subCategoryBreakdown => 'Category breakdown';

  @override
  String get subTrendsAndOutliers => 'Trends, outliers and what changed';

  @override
  String get subCsv => 'CSV';

  @override
  String get subCsvAndPdf => 'CSV and PDF reports';

  @override
  String get profileTitle => 'Your profile';

  @override
  String get profileUpdated => 'Profile updated';

  @override
  String get profileInitialsNote => 'Your initials, for now';

  @override
  String get profilePhotoNote =>
      'Uploading a photo arrives with the account service. Until then everyone gets their initials, which need no upload, no storage and no moderation.';

  @override
  String get profileName => 'Name';

  @override
  String get profileNameHint => 'Amina Hassan';

  @override
  String get profileNameHelper => 'How the app greets you.';

  @override
  String get profilePhone => 'Phone';

  @override
  String get profilePhoneHelper =>
      'Optional. Nothing is sent to it in this phase.';

  @override
  String get profileCountryNote =>
      'Sets the dialling code and suggests a currency. Change the currency itself under Preferences.';

  @override
  String get onbTagline => 'Your money, made simple.';

  @override
  String get onbWelcomeBody =>
      'Take control of your money with a simple way to track spending, manage budgets and reach your savings goals.';

  @override
  String get onbContinueWithGoogle => 'Continue with Google';

  @override
  String get onbSigningInWithGoogle => 'Signing in with Google';

  @override
  String get onbSignInCancelled =>
      'Sign-in cancelled. Tap below whenever you are ready.';

  @override
  String get onbDemoSignInNote =>
      'Demo sign-in: no Google account is contacted and the details are invented.';

  @override
  String get onbMockOutcomeTitle => 'Mock sign-in outcome';

  @override
  String get onbMockOutcomeBody =>
      'Review only. Chooses what the mock provider returns next. No Google service is contacted in this phase.';

  @override
  String get onbMockSucceed => 'Succeed';

  @override
  String get onbMockFail => 'Fail';

  @override
  String get onbAgreePrefix => 'By continuing you agree to our';

  @override
  String get onbTerms => 'Terms of Service';

  @override
  String get onbTermsBody =>
      'The full terms will be published before launch. LifePilot Finance is in development and this build stores nothing on a server.';

  @override
  String get onbPrivacy => 'Privacy Policy';

  @override
  String get onbPrivacyMockBody =>
      'The full policy will be published before launch. This build signs in with a mock provider and contacts no Google service.';

  @override
  String get onbPrivacyRealBody =>
      'The full policy will be published before launch. Signing in asks Google who you are; your name and email come back to this phone and stay here.';

  @override
  String onbStepOf(int step, int total) {
    return 'Step $step of $total';
  }

  @override
  String get onbAboutYou => 'About you';

  @override
  String get onbAboutYouSubtitle =>
      'We have filled in what Google told us. Change anything that is not right.';

  @override
  String get onbLeaveSetupTooltip => 'Leave setup';

  @override
  String get onbLeaveSetupTitle => 'Leave setup?';

  @override
  String get onbLeaveSetupBody =>
      'You will be signed out and returned to the welcome screen. Nothing you have entered is saved yet.';

  @override
  String get onbLeave => 'Leave';

  @override
  String get onbKeepSettingUp => 'Keep setting up';

  @override
  String get onbYourName => 'Your name';

  @override
  String get onbYourNameHint => 'How should we greet you?';

  @override
  String get onbPhoneNumber => 'Phone number';

  @override
  String get onbPhoneHelper => 'Optional. For mobile money later.';

  @override
  String get onbEmail => 'Email';

  @override
  String onbEmailSemantics(String email) {
    return 'Email, $email, from your Google account and not editable';
  }

  @override
  String get onbFromGoogle => 'From your Google account';

  @override
  String get onbPreferencesTitle => 'Your preferences';

  @override
  String get onbPreferencesSubtitle =>
      'These shape how amounts and dates appear. You can change them later in Settings.';

  @override
  String get onbCountryNote =>
      'Sets your currency to match. Change it below if you budget in something else.';

  @override
  String get onbLanguageNote =>
      'Every screen is written in both languages. Choose one now and the app follows it straight away.';

  @override
  String onbAllSet(String name) {
    return 'You are all set, $name';
  }

  @override
  String get onbAllSetSubtitle =>
      'Here is what we have. Change anything that is not right.';

  @override
  String get onbStartUsing => 'Start using LifePilot';

  @override
  String get onbNotAdded => 'Not added';

  @override
  String onbEditField(String field) {
    return 'Edit $field';
  }

  @override
  String get validateNameRequired =>
      'Enter your name so we know what to call you';

  @override
  String validateNameShort(int min) {
    return 'That looks too short — use at least $min characters';
  }

  @override
  String validateNameLong(int max) {
    return 'Keep your name under $max characters';
  }

  @override
  String get validateNameLetters => 'A name needs at least one letter';

  @override
  String get validatePhoneDigits =>
      'Use digits only, optionally starting with +';

  @override
  String get validatePhoneShort => 'That number looks too short';

  @override
  String get validatePhoneLong => 'That number looks too long';

  @override
  String get authGenericFailure =>
      'Could not sign in with Google. Check your connection and try again.';

  @override
  String get authUnsupportedPlatform =>
      'Google sign-in cannot open on this device. Please try the Android app on a phone with Google Play services.';

  @override
  String get authKeystoreFailure =>
      'Signed in with Google, but this phone could not store the sign-in securely. Please try again.';

  @override
  String get authNoGoogleAccount =>
      'There is no Google account on this phone yet. Add one in the phone settings, then try again.';

  @override
  String get authInterrupted =>
      'Sign-in stopped before it finished. Please try again.';

  @override
  String get authUiUnavailable =>
      'Google could not open its sign-in screen. Please try again.';

  @override
  String get authMisconfigured =>
      'This build of LifePilot is missing its Google sign-in setup, so signing in cannot work yet. Nothing on this screen will fix it.';

  @override
  String get authPlayServices =>
      'Google sign-in is unavailable on this device. It needs an up to date Google Play services.';

  @override
  String get authUserMismatch =>
      'That is a different Google account from the one in use. Sign out first, then sign in with the account you want.';

  @override
  String get asstTitle => 'Assistant';

  @override
  String get asstNewConversation => 'New conversation';

  @override
  String get asstHistoryTooltip => 'Conversation history';

  @override
  String get asstGreeting => 'Hi! I\'m your LifePilot assistant.';

  @override
  String get asstIntro =>
      'I can help you understand your spending, follow your budgets and see how your savings are going — all from what you record here.';

  @override
  String get asstTryAsking => 'Try asking';

  @override
  String get asstComposerHint => 'Ask about your money';

  @override
  String get asstSend => 'Send';

  @override
  String get asstPrivacyNote =>
      'Answers come from what you record in LifePilot — nothing else. This is general guidance, not financial advice.';

  @override
  String get asstThinking => 'Thinking';

  @override
  String get asstThinkingEllipsis => 'Thinking…';

  @override
  String get asstNotSent => 'Not sent';

  @override
  String get asstYouAsked => 'You asked';

  @override
  String get asstAnswered => 'Assistant answered';

  @override
  String a11yChatTurn(String who, String text) {
    return '$who: $text';
  }

  @override
  String get asstConversations => 'Conversations';

  @override
  String get asstConversation => 'Conversation';

  @override
  String get asstOpen => 'Open';

  @override
  String get asstDeleteConversation => 'Delete conversation';

  @override
  String get asstDeleteTitle => 'Delete this conversation?';

  @override
  String asstDeleteBody(String title, int count) {
    return '\"$title\" and its $count messages will be removed. Your transactions, budgets and goals are not affected.';
  }

  @override
  String get asstDeleted => 'Conversation deleted';

  @override
  String get asstNoHistoryTitle => 'No conversations yet';

  @override
  String get asstNoHistoryBody =>
      'Ask the assistant something and it will be kept here, so you can pick the thread back up later.';

  @override
  String get asstNothingAsked => 'Nothing asked yet';

  @override
  String get asstUnreachable =>
      'I could not reach LifePilot to look at your finances. Check your connection and try again.';

  @override
  String get asstSessionExpired =>
      'Your session has expired. Sign in again and ask me once more.';

  @override
  String get asstGroupSpending => 'Spending';

  @override
  String get asstGroupIncome => 'Income';

  @override
  String get asstGroupBudgets => 'Budgets';

  @override
  String get asstGroupSavings => 'Savings';

  @override
  String get asstGroupOverview => 'Overview';

  @override
  String get askSpendThisMonth => 'How much did I spend this month?';

  @override
  String get askBiggestCategory => 'What is my biggest spending category?';

  @override
  String get askReduceExpenses => 'Where can I reduce my expenses?';

  @override
  String get askEarnThisMonth => 'How much did I earn this month?';

  @override
  String get askCompareIncome => 'Compare my income this year with last year.';

  @override
  String get askWithinBudget => 'Am I within my budget?';

  @override
  String get askBudgetNearLimit => 'Which budget is close to its limit?';

  @override
  String get askSavedThisYear => 'How much have I saved this year?';

  @override
  String get askReachGoalFaster => 'How can I reach my savings goal faster?';

  @override
  String get askSummary => 'Give me a summary of my finances this month.';

  @override
  String get askWhatChanged => 'What changed compared with last month?';

  @override
  String txnStripFiltered(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count matching · not your whole history',
      one: '1 matching · not your whole history',
    );
    return '$_temp0';
  }

  @override
  String get noticeBudgetOverallName => 'Overall';

  @override
  String noticeBudgetOverTitle(String name) {
    return '$name budget reached';
  }

  @override
  String noticeBudgetOverBody(String name) {
    return 'You have used all of your $name budget for this month.';
  }

  @override
  String noticeBudgetPastBody(String name) {
    return 'You have gone past your $name budget for this month.';
  }

  @override
  String noticeBudgetNearTitle(String name) {
    return '$name budget nearly used';
  }

  @override
  String noticeBudgetApproachingTitle(String name, int percent) {
    return '$name budget at $percent%';
  }

  @override
  String noticeBudgetUsedBody(int percent, String name) {
    return 'You have used $percent% of your $name budget.';
  }

  @override
  String noticeSavingsCompleteTitle(String goal) {
    return '$goal complete';
  }

  @override
  String noticeSavingsCompleteBody(String goal) {
    return 'You have reached your $goal goal. That is the whole thing saved.';
  }

  @override
  String noticeSavingsProgressTitle(String goal, int percent) {
    return '$goal is $percent% there';
  }

  @override
  String noticeSavingsProgressBody(int percent, String goal) {
    return 'Good progress — you have reached $percent% of your $goal goal.';
  }

  @override
  String noticeSummaryTitle(String month) {
    return 'Your $month summary is ready';
  }

  @override
  String noticeSummaryBody(String income, String expense) {
    return 'You received $income and spent $expense.';
  }

  @override
  String noticeSummaryTopSuffix(String category) {
    return ' Most of it went on $category.';
  }

  @override
  String noticePeriodBudgetsTitle(String month) {
    return 'Your $month budgets are ready';
  }

  @override
  String noticePeriodBudgetsBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count budgets are set for this month. Spending counts from today.',
      one: '1 budget is set for this month. Spending counts from today.',
    );
    return '$_temp0';
  }

  @override
  String get noticeQuietBudgetTitle => 'Budget update';

  @override
  String get noticeQuietBudgetBody =>
      'Open LifePilot to see how your budgets are going.';

  @override
  String get noticeQuietSavingsTitle => 'Savings update';

  @override
  String get noticeQuietSavingsBody =>
      'Open LifePilot to see how your goals are going.';

  @override
  String get noticeQuietSummaryBody =>
      'Open LifePilot to see how the month went.';

  @override
  String get noticeQuietPeriodBody => 'Open LifePilot to start the month.';

  @override
  String get noticeQuietGenericTitle => 'LifePilot update';

  @override
  String get noticeQuietGenericBody => 'Open LifePilot to see what is new.';

  @override
  String noticeDocumentExpiringTitle(String title) {
    return '$title expires soon';
  }

  @override
  String noticeDocumentExpiringTodayTitle(String title) {
    return '$title expires today';
  }

  @override
  String noticeDocumentExpiringBody(int days, String title) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'Your $title expires in $days days.',
      one: 'Your $title expires tomorrow.',
      zero: 'Your $title expires today.',
    );
    return '$_temp0';
  }

  @override
  String noticeDocumentExpiredTitle(String title) {
    return '$title has expired';
  }

  @override
  String noticeDocumentExpiredBody(int days, String title) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'Your $title expired $days days ago.',
      one: 'Your $title expired yesterday.',
    );
    return '$_temp0';
  }

  @override
  String get noticeNoteReminderBody =>
      'You asked to be reminded about this note.';

  @override
  String get noticeQuietDocumentTitle => 'A document needs renewing';

  @override
  String get noticeQuietDocumentBody => 'Open LifePilot to see which one.';

  @override
  String get noticeQuietNoteTitle => 'A note is waiting';

  @override
  String get noticeQuietNoteBody => 'Open LifePilot to read it.';

  @override
  String get noticeGroupThings => 'Documents and notes';

  @override
  String get noticeGroupThingsSubtitle =>
      'Dates you asked LifePilot to keep an eye on.';

  @override
  String get noticeChannelDocumentExpiry => 'Document expiry';

  @override
  String get noticeChannelDocumentExpiryWhy =>
      'Before a document runs out, and once it has.';

  @override
  String get noticeChannelNoteReminders => 'Note reminders';

  @override
  String get noticeChannelNoteRemindersWhy =>
      'When a note you set a reminder on comes due.';

  @override
  String get txnStripIn => 'In';

  @override
  String get mockNothingRecorded =>
      'You haven\'t recorded anything yet, so there is nothing for me to look at. Add a transaction — by typing or by voice — and ask me again.';

  @override
  String get mockNothingThisMonth =>
      'Nothing has been recorded this month yet, so your spending is still at zero.';

  @override
  String mockSpentThisMonth(String amount) {
    return 'You have spent $amount this month.';
  }

  @override
  String mockSpentThisMonthWithTop(
    String amount,
    String category,
    int percent,
  ) {
    return 'You have spent $amount this month. $category was your biggest category, about $percent% of it.';
  }

  @override
  String get mockSpendingThisMonth => 'Spending this month';

  @override
  String mockTransactionsRecorded(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count transactions recorded',
      one: '1 transaction recorded',
    );
    return '$_temp0';
  }

  @override
  String get mockNoBiggestCategory =>
      'Nothing has been recorded this month, so there is no biggest category yet.';

  @override
  String mockBiggestCategory(
    String category,
    String amount,
    int percent,
    int count,
  ) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count transactions',
      one: '1 transaction',
    );
    return '$category is your biggest spending category this month at $amount — about $percent% of everything you spent, across $_temp0.';
  }

  @override
  String get mockWhereItWentThisMonth => 'Where it went this month';

  @override
  String get mockNothingToLookThrough =>
      'There is nothing recorded this month for me to look through yet.';

  @override
  String mockThreeLargest(String list) {
    return 'Your three largest categories this month are $list.';
  }

  @override
  String mockEasiestChange(String category, int percent) {
    return 'The easiest change is usually the biggest one: $category is $percent% of your spending.';
  }

  @override
  String mockUnbudgetedAdvice(String amount) {
    return '$amount went on categories with no budget set. Setting a limit for those makes overspending visible before it happens.';
  }

  @override
  String get mockLargestCategories => 'Largest categories';

  @override
  String mockIncomeThisMonth(String income, String expenses, String net) {
    return 'You have recorded $income of income this month, against $expenses of spending. That leaves $net — income less spending, not a bank balance.';
  }

  @override
  String get mockThisMonth => 'This month';

  @override
  String get mockIncomeLessSpending => 'Income less spending';

  @override
  String mockIncomeNoLastYear(String amount) {
    return 'You have recorded $amount of income so far this year. There is nothing recorded for last year to compare it with.';
  }

  @override
  String get mockIncomeThisYear => 'Income this year';

  @override
  String mockYearSoFar(int year) {
    return '$year, so far';
  }

  @override
  String mockIncomeComparison(
    int year,
    String amount,
    int previousYear,
    String previousAmount,
    int percent,
    String direction,
  ) {
    return 'So far in $year you have recorded $amount of income. In $previousYear it was $previousAmount — about $percent% $direction. The year is not over, so this is a part-year comparison.';
  }

  @override
  String get mockMore => 'more';

  @override
  String get mockLess => 'less';

  @override
  String get mockIncomeByYear => 'Income by year';

  @override
  String get mockNoOverallBudget =>
      'You have not set an overall budget for this month, so there is no limit for me to measure against. You can set one on the Budgets screen.';

  @override
  String get mockOverBudgetVerdict =>
      'You are over your budget for this month.';

  @override
  String get mockWithinBudgetVerdict => 'Yes — you are within your budget.';

  @override
  String mockBudgetUsedOver(
    String verdict,
    int percent,
    String spent,
    String limit,
    String amount,
  ) {
    return '$verdict You have used $percent% of it: $spent of $limit, with $amount over.';
  }

  @override
  String mockBudgetUsedLeft(
    String verdict,
    int percent,
    String spent,
    String limit,
    String amount,
  ) {
    return '$verdict You have used $percent% of it: $spent of $limit, with $amount remaining.';
  }

  @override
  String get mockOverTheLimit => 'Over the limit';

  @override
  String get mockBudgetRow => 'Budget';

  @override
  String get mockNoCategoryBudgets =>
      'You have no category budgets set for this month, so there is nothing close to a limit. Setting one for your biggest category is usually the place to start.';

  @override
  String mockNoBudgetNeedsAttention(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'None of your $count category budgets need attention right now — they are all comfortably within their limits.',
      one: 'Your one category budget does not need attention right now — it is comfortably within its limit.',
    );
    return '$_temp0';
  }

  @override
  String get mockCategoryBudgets => 'Category budgets';

  @override
  String mockPercentUsed(int percent) {
    return '$percent% used';
  }

  @override
  String mockBudgetsNeedAttentionOver(
    int count,
    String name,
    int percent,
    String amount,
  ) {
    return '$count of your budgets need attention. $name is the most pressing at $percent% — $amount over its limit.';
  }

  @override
  String mockBudgetsNeedAttentionLeft(
    int count,
    String name,
    int percent,
    String amount,
  ) {
    return '$count of your budgets need attention. $name is the most pressing at $percent% — only $amount left.';
  }

  @override
  String get mockNeedsAttention => 'Needs attention';

  @override
  String get mockNoGoals =>
      'You have not set any savings goals yet. Creating one — even a small one — is what turns money left over into money set aside.';

  @override
  String get mockAllGoalsComplete =>
      'All of your goals are complete. Nothing is in progress right now.';

  @override
  String mockSavingsTotal(
    int count,
    String saved,
    String target,
    String name,
    int percent,
    String remaining,
  ) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'You have $saved set aside across $count active goals, out of $target. $name is furthest along at $percent%, with $remaining to go.',
      one:
          'You have $saved set aside across 1 active goal, out of $target. $name is furthest along at $percent%, with $remaining to go.',
    );
    return '$_temp0';
  }

  @override
  String get mockAcrossActiveGoals => 'Across active goals';

  @override
  String get mockNoGoalInProgress =>
      'There is no goal in progress at the moment. Setting one gives the money somewhere to go.';

  @override
  String mockGoalNeedsMore(String name, String amount, String target) {
    return '$name needs $amount more to reach $target.';
  }

  @override
  String get mockNoDateGuess =>
      'I will not guess a date for you — that depends on what you put in. What I can see is where the money is going now:';

  @override
  String mockUnbudgetedBullet(String amount) {
    return '• $amount went on categories with no budget this month. A limit there is the most direct way to free something up.';
  }

  @override
  String mockTopCategoryBullet(String category, String amount) {
    return '• $category is your largest category at $amount. Even a tenth of that each month adds up against this goal.';
  }

  @override
  String get mockStillToGo => 'Still to go';

  @override
  String get mockSummaryOpening => 'Here is this month so far.';

  @override
  String mockSummaryFlow(String income, String expenses, String net) {
    return '• In: $income, out: $expenses, leaving $net.';
  }

  @override
  String mockSummaryTop(String category, String amount, int percent) {
    return '• Biggest category: $category at $amount ($percent%).';
  }

  @override
  String mockSummaryBudgetOver(int percent, String amount) {
    return '• Budget: $percent% used, $amount over.';
  }

  @override
  String mockSummaryBudgetLeft(int percent, String amount) {
    return '• Budget: $percent% used, $amount left.';
  }

  @override
  String mockSummarySavings(int count, String amount) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '• Savings: $amount set aside across $count goals.',
      one: '• Savings: $amount set aside across 1 goal.',
    );
    return '$_temp0';
  }

  @override
  String get mockBudgetUsedRow => 'Budget used';

  @override
  String mockNoLastMonth(String amount) {
    return 'There is nothing recorded for last month, so I have nothing to compare this month with. So far this month you have spent $amount.';
  }

  @override
  String mockMonthComparison(
    String amount,
    String previous,
    String difference,
    String direction,
    int percent,
  ) {
    return 'You have spent $amount this month against $previous last month — $difference $direction, about $percent%. Bear in mind this month is not finished yet.';
  }

  @override
  String get mockSpendingMonthOnMonth => 'Spending, month on month';

  @override
  String get mockLastMonth => 'Last month';

  @override
  String get mockHelp =>
      'I can answer questions about the money you have recorded in LifePilot — what you spent, what came in, how your budgets are doing and how your savings goals are coming along.\n\nI do not give investment or tax advice, and I only see what is in this app.';

  @override
  String get mockWhatCanYouHelpWith => 'What can you help me with?';

  @override
  String get mockSpentLastMonth => 'How much did I spend last month?';

  @override
  String get apiUnreachable =>
      'We could not reach LifePilot. Check your connection and try again.';

  @override
  String get apiNotFound => 'That record no longer exists.';

  @override
  String get apiBroken =>
      'Something went wrong on the server. Please try again.';

  @override
  String get apiUnknown => 'Something went wrong. Please try again.';

  @override
  String get budgetLoadFailedTitle => 'We could not load your budgets';

  @override
  String get budgetOpenFailedTitle => 'We could not open that budget';

  @override
  String get dashLoadFailedTitle => 'We could not load your overview';

  @override
  String get reportBuildFailedTitle => 'We could not build that report';

  @override
  String get compareYearsFailedTitle => 'We could not load your years';

  @override
  String get compareFailedTitle => 'We could not compare those years';

  @override
  String get goalsLoadFailedTitle => 'We could not load your goals';

  @override
  String get goalOpenFailedTitle => 'We could not open that goal';

  @override
  String get goalHistoryFailedTitle => 'We could not load this history';

  @override
  String get txnOpenFailedTitle => 'We could not open that transaction';

  @override
  String get txnLoadFailedTitle => 'We could not load your transactions';

  @override
  String get voiceErrorNotCaught =>
      'We didn\'t catch that. Try again, a little closer to the microphone.';

  @override
  String get voiceErrorNetwork =>
      'Speech needs a connection on this phone, and it could not reach one. You can type the transaction instead.';

  @override
  String get voiceErrorAudio =>
      'The microphone had trouble. Try again, or type it instead.';

  @override
  String get voiceErrorBusy =>
      'Something else is using the microphone. Close it and try again.';

  @override
  String get voiceErrorPermission =>
      'LifePilot needs permission to use the microphone.';

  @override
  String get voiceErrorUnknown =>
      'We couldn\'t hear that. Try again, or type it instead.';

  @override
  String get voiceErrorMicStart =>
      'The microphone would not start. Try again, or type it instead.';

  @override
  String get voiceErrorTooShort =>
      'That was too short for us to hear anything. Hold on a moment while you speak — or type it instead.';

  @override
  String get voiceErrorGeneric =>
      'Something went wrong. Please try again, or type it instead.';

  @override
  String get voiceErrorUnreachable =>
      'We could not reach LifePilot to read that. Check your connection, or type the transaction instead.';

  @override
  String get assistantFailedGeneric =>
      'Something went wrong. Please try again.';

  @override
  String get reportsRangeStartAfterEnd =>
      'The start date must come before the end date';

  @override
  String get reportsRangeEndInFuture => 'Pick an end date of today or earlier';

  @override
  String get reportsRangeTooLong => 'Ranges are limited to five years';

  @override
  String get noticeLoadFailedTitle => 'We could not load your notifications';

  @override
  String get voiceErrorNothingHeard =>
      'We didn\'t catch anything. Try again, a little closer to the microphone — or type it instead.';

  @override
  String get voicePromptHint =>
      'Just say it naturally. We\'ll help organise it.';

  @override
  String get profileBadgeDemo => 'Demo account';

  @override
  String get profileBadgeGoogle => 'From Google';

  @override
  String get categoryUncategorized => 'Uncategorized';

  @override
  String get periodLastMonth => 'Last month';

  @override
  String get periodLastYear => 'Last year';

  @override
  String get periodThisWeek => 'This week';

  @override
  String get periodLastWeek => 'Last week';

  @override
  String get periodDayBefore => 'The day before yesterday';

  @override
  String mockSpentInPeriod(String period, String amount) {
    return 'Spending for $period: $amount.';
  }

  @override
  String mockSpentInPeriodWithTop(
    String period,
    String amount,
    String category,
    int percent,
  ) {
    return 'Spending for $period: $amount. $category was the biggest category, about $percent% of it.';
  }

  @override
  String mockNothingInPeriod(String period) {
    return 'Nothing is recorded for $period.';
  }

  @override
  String mockSpendingInPeriod(String period) {
    return 'Spending, $period';
  }

  @override
  String mockWhereItWentInPeriod(String period) {
    return 'Where it went, $period';
  }

  @override
  String mockIncomeInPeriod(
    String period,
    String income,
    String expenses,
    String net,
  ) {
    return 'Income for $period: $income, against $expenses of spending. That leaves $net — income less spending, not a bank balance.';
  }

  @override
  String mockNoIncomeInPeriod(String period) {
    return 'No income is recorded for $period.';
  }

  @override
  String mockBiggestCategoryInPeriod(
    String category,
    String period,
    String amount,
    int percent,
    int count,
  ) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count transactions',
      one: '1 transaction',
    );
    return '$category was the biggest spending category for $period at $amount — about $percent% of everything you spent, across $_temp0.';
  }

  @override
  String get settingsAbout => 'About';

  @override
  String get settingsVersionRow => 'Version';

  @override
  String get settingsVersionSubtitle => 'The build running on this phone';

  @override
  String get settingsAccent => 'Accent colour';

  @override
  String get settingsAccentSubtitle =>
      'The colour of buttons, links and anything selected';

  @override
  String get accentBlue => 'Ocean Blue';

  @override
  String get accentGreen => 'Emerald Green';

  @override
  String get accentOrange => 'Sunset Orange';

  @override
  String get accentTeal => 'Teal';

  @override
  String get accentPink => 'Rose Pink';

  @override
  String get accentPurple => 'Royal Purple';

  @override
  String accentSelected(String colour) {
    return '$colour, selected';
  }

  @override
  String appVersionDisplay(String version, String build) {
    return '$version (build $build)';
  }

  @override
  String txnServerNotice(String host) {
    return 'Saved to your LifePilot server at $host.';
  }

  @override
  String secOnServerBody(String host) {
    return 'Transactions, budgets, goals and conversations are sent to your LifePilot server at $host and kept there. This phone does not hold a second copy.';
  }

  @override
  String get settingsSignOutServerBody =>
      'Your transactions, budgets and goals stay on your LifePilot server. You will set up again the next time you sign in.';

  @override
  String get onbPrivacyStorageDevice =>
      'Everything you record — transactions, budgets, goals — is stored on this device only.';

  @override
  String get onbPrivacyStorageServer =>
      'Everything you record — transactions, budgets, goals — is sent to your own LifePilot server and kept there.';

  @override
  String get walletTitle => 'My Wallet';

  @override
  String get walletExpiryNone => 'No expiry';

  @override
  String get walletExpiryValid => 'Valid';

  @override
  String get walletExpirySoon => 'Renew soon';

  @override
  String get walletExpiryExpired => 'Expired';

  @override
  String get walletExpiryNoDate => 'No expiry date recorded';

  @override
  String walletExpiresIn(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Expires in $count days',
      one: 'Expires in 1 day',
    );
    return '$_temp0';
  }

  @override
  String walletExpiredAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Expired $count days ago',
      one: 'Expired 1 day ago',
    );
    return '$_temp0';
  }

  @override
  String get walletOcrNotRead => 'Not read';

  @override
  String get walletOcrQueued => 'Waiting to read';

  @override
  String get walletOcrRunning => 'Reading';

  @override
  String get walletOcrDone => 'Text read';

  @override
  String get walletOcrFailed => 'Could not read';

  @override
  String get walletOcrUnsupported => 'Nothing to read';

  @override
  String get walletOcrTitle => 'Text in this document';

  @override
  String get walletOcrRead => 'Read the text';

  @override
  String get walletOcrReadAgain => 'Try reading again';

  @override
  String get walletOcrExplain =>
      'LifePilot can pull the words out of a scan so you can search and copy them.';

  @override
  String get walletOcrPending => 'This is being read. Come back in a moment.';

  @override
  String walletOcrLanguageNote(String language) {
    return 'Read as $language';
  }

  @override
  String get walletEmptyTitle => 'No documents yet';

  @override
  String get walletEmptyBody =>
      'Add your ID, licence or certificates and they are with you wherever you go.';

  @override
  String get walletNoMatchesTitle => 'Nothing matches';

  @override
  String get walletNoMatchesBody =>
      'Try a different word, or show all documents.';

  @override
  String get walletSearchHint => 'Search documents';

  @override
  String get walletShowAll => 'Show all';

  @override
  String get walletFilterAll => 'All';

  @override
  String get walletFilterExpiring => 'Needs renewing';

  @override
  String get walletLoadFailedTitle => 'Could not load your documents';

  @override
  String walletFileCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files',
      one: '1 file',
      zero: 'No files',
    );
    return '$_temp0';
  }

  @override
  String get walletAdd => 'Add a document';

  @override
  String get walletEdit => 'Edit document';

  @override
  String get walletDelete => 'Delete document';

  @override
  String get walletDeleteConfirm =>
      'Delete this document? You can get it back from the bin.';

  @override
  String get walletDeleted => 'Document deleted';

  @override
  String get walletNumberLabel => 'Document number';

  @override
  String get walletNumberReveal => 'Show';

  @override
  String get walletNumberHide => 'Hide';

  @override
  String get walletNumberRecorded =>
      'Showing this is recorded in your activity.';

  @override
  String get walletNumberNone => 'None recorded';

  @override
  String get walletAuthorityLabel => 'Issued by';

  @override
  String get walletIssuedLabel => 'Issued on';

  @override
  String get walletExpiresLabel => 'Expires on';

  @override
  String get walletNotesLabel => 'Your notes';

  @override
  String get walletFilesTitle => 'Scans';

  @override
  String get walletOpenFile => 'Open';

  @override
  String get walletRemoveFile => 'Remove scan';

  @override
  String get walletRemoveFileConfirm =>
      'Remove this scan? This cannot be undone.';

  @override
  String get walletKindLabel => 'What is it?';

  @override
  String get walletTitleLabel => 'Name it';

  @override
  String get walletTitleHint => 'Driving licence';

  @override
  String get walletTitleRequired => 'Give it a name you will recognise';

  @override
  String get walletRemindLabel => 'Remind me before it expires';

  @override
  String walletRemindDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count days before',
      one: '1 day before',
    );
    return '$_temp0';
  }

  @override
  String get walletSave => 'Save';

  @override
  String get walletSaved => 'Document saved';

  @override
  String get walletAddScan => 'Add a scan';

  @override
  String get walletFromCamera => 'Take a photo';

  @override
  String get walletFromGallery => 'Choose a photo';

  @override
  String get walletFromFiles => 'Choose a file';

  @override
  String get walletCaptureCancelled => 'Nothing was chosen';

  @override
  String get walletCaptureBlocked =>
      'LifePilot needs permission to use the camera. You can allow it in settings.';

  @override
  String get walletUploading => 'Sending';

  @override
  String get walletUploadQueued => 'Waiting to send';

  @override
  String get walletUploadFailed => 'Did not send';

  @override
  String get walletUploadRetry => 'Send again';

  @override
  String get walletUploadDiscard => 'Discard';

  @override
  String walletUploadPending(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count scans waiting to send',
      one: '1 scan waiting to send',
    );
    return '$_temp0';
  }

  @override
  String get walletUploadKeptNote =>
      'A scan is sent from this phone. If the app closes before it goes, take it again.';

  @override
  String get walletStorageTitle => 'Space used';

  @override
  String walletStorageUsed(String used, String total) {
    return '$used of $total';
  }

  @override
  String get walletStorageNearlyFull =>
      'Nearly full. Remove a scan you no longer need before adding more.';

  @override
  String get walletStorageFull =>
      'There is no space left. Remove a scan to add another.';

  @override
  String get walletShareForAnHour => 'An hour';

  @override
  String get walletShareForADay => 'A day';

  @override
  String get walletShareForThreeDays => 'Three days';

  @override
  String get walletShareForAWeek => 'A week';

  @override
  String get walletShareActive => 'Active';

  @override
  String get walletShareExpired => 'Expired';

  @override
  String get walletShareRevoked => 'Stopped';

  @override
  String get walletShareExhausted => 'Used up';

  @override
  String get walletScanNotUploaded => 'Not uploaded';

  @override
  String get walletEducationLevel => 'Level of education';

  @override
  String get walletEducationLevelNone => 'Not stated';

  @override
  String get walletLevelPrimary => 'Primary school (PSLE)';

  @override
  String get walletLevelSecondary => 'Secondary, Form IV (CSEE)';

  @override
  String get walletLevelAdvanced => 'Advanced, Form VI (ACSEE)';

  @override
  String get walletLevelDiploma => 'Diploma';

  @override
  String get walletLevelBachelor => 'Bachelor degree';

  @override
  String get walletLevelMasters => 'Masters degree';

  @override
  String get walletLevelDoctorate => 'Doctorate (PhD)';

  @override
  String get walletKindNida => 'National ID (NIDA)';

  @override
  String get walletKindNssf => 'NSSF card';

  @override
  String get walletKindPassport => 'Passport';

  @override
  String get walletKindDrivingLicence => 'Driving licence';

  @override
  String get walletKindStaffId => 'Staff ID';

  @override
  String get walletKindAcademicCertificate => 'Academic certificate';

  @override
  String get walletKindProfessionalCertificate => 'Professional certificate';

  @override
  String get walletKindInsurance => 'Insurance document';

  @override
  String get walletKindOther => 'Other document';

  @override
  String get walletUploadStored => 'Sent';

  @override
  String get walletUploadRefused => 'Not accepted';

  @override
  String get walletUploadInterrupted => 'Interrupted';

  @override
  String walletBytes(int count) {
    return '$count B';
  }

  @override
  String walletKilobytes(int count) {
    return '$count KB';
  }

  @override
  String walletMegabytes(String size) {
    return '$size MB';
  }

  @override
  String get walletUploadsTitle => 'Scans being sent';

  @override
  String get walletUploadNothingWaiting => 'Nothing is waiting to send.';

  @override
  String get walletUploadClearFinished => 'Clear finished';

  @override
  String get walletGoneTitle => 'This document is no longer here';

  @override
  String get walletGoneBody => 'It may have been deleted on another device.';

  @override
  String get walletNoScansTitle => 'No scans yet';

  @override
  String get walletNoScansBody =>
      'Add a photograph of this document and it will show here.';

  @override
  String get walletNumberKeep => 'Leave blank to keep the stored number';

  @override
  String get walletNumberHelper =>
      'Only the last four digits are shown after saving.';

  @override
  String get walletNumberClear => 'Remove the stored number';

  @override
  String get walletNumberWillClear =>
      'The stored number will be removed when you save.';

  @override
  String get walletCaptureNoCamera =>
      'This phone has no camera. Choose a photo or a file instead.';

  @override
  String get walletCaptureUnreadable =>
      'That file could not be read. Try another one.';

  @override
  String get walletCaptureFailed => 'That did not work. Please try again.';

  @override
  String get walletPreviewUnavailable =>
      'The scan opens outside LifePilot. Use Open to get a link to it.';

  @override
  String get walletSideFront => 'Front';

  @override
  String get walletSideBack => 'Back';

  @override
  String get walletSideUnstated => 'Side not set';

  @override
  String get walletShowScan => 'Show';

  @override
  String walletScanCounter(int at, int count) {
    return '$at of $count';
  }

  @override
  String walletPdfPage(int at, int count) {
    return 'Page $at of $count';
  }

  @override
  String get walletPdfPreviousPage => 'Previous page';

  @override
  String get walletPdfNextPage => 'Next page';

  @override
  String get walletFrontMissing => 'The front has not been added yet.';

  @override
  String get walletBackMissing => 'The back has not been added yet.';

  @override
  String get walletBothSidesMissing => 'Neither side has been added yet.';

  @override
  String get walletScanUnreadable => 'This scan could not be opened.';

  @override
  String get walletWhichSide => 'Which side is this?';

  @override
  String get linkOpen => 'Open';

  @override
  String get linkCannotOpen => 'Nothing on this phone could open that link.';

  @override
  String get linkCopiedInstead =>
      'Nothing here could open that link, so we copied it instead.';

  @override
  String get walletOcrCopy => 'Copy text';

  @override
  String get walletOcrCopied => 'Text copied';

  @override
  String get settingsWalletScenario => 'My Wallet behaviour';

  @override
  String get settingsWalletScenarioNormal => 'Everything works';

  @override
  String get settingsWalletScenarioQuotaFull => 'No space left';

  @override
  String get settingsWalletScenarioUploadFails => 'Uploads fail';

  @override
  String get settingsWalletScenarioOcrFails => 'Reading fails once';

  @override
  String get walletActivityTitle => 'Activity';

  @override
  String get walletActivityEmpty =>
      'Nothing has happened to this document yet.';

  @override
  String get eventSignedIn => 'You signed in';

  @override
  String get eventSignInRefused => 'A sign-in was refused';

  @override
  String get eventAccountCreated => 'Account created';

  @override
  String get eventDocumentCreated => 'Document added';

  @override
  String get eventDocumentUpdated => 'Document changed';

  @override
  String get eventDocumentRevealed => 'Number revealed';

  @override
  String get eventDocumentDeleted => 'Document deleted';

  @override
  String get eventDocumentDownloaded => 'Scan link issued';

  @override
  String get eventShareCreated => 'Share link created';

  @override
  String get eventShareResolved => 'Share link opened';

  @override
  String get eventShareRevoked => 'Share link revoked';

  @override
  String get eventNoteCreated => 'Note created';

  @override
  String get eventNoteUpdated => 'Note changed';

  @override
  String get eventNoteDeleted => 'Note deleted';

  @override
  String get eventNoteRestored => 'Note restored';

  @override
  String get eventNoteDocumentAttached => 'Document attached to a note';

  @override
  String get eventNoteDocumentDetached => 'Document removed from a note';

  @override
  String get eventFolderCreated => 'Folder created';

  @override
  String get eventFolderUpdated => 'Folder changed';

  @override
  String get eventFolderDeleted => 'Folder deleted';

  @override
  String get eventRecordingCreated => 'Recording saved';

  @override
  String get eventRecordingUpdated => 'Recording changed';

  @override
  String get eventRecordingDeleted => 'Recording deleted';

  @override
  String get eventRecordingDownloaded => 'Audio link issued';

  @override
  String get eventTranscriptionRequested => 'Transcript requested';

  @override
  String get eventTranscriptEdited => 'Transcript corrected';

  @override
  String get eventMinutesRequested => 'Minutes requested';

  @override
  String get eventMinutesEdited => 'Minutes edited';

  @override
  String get eventMinutesApproved => 'Minutes approved';

  @override
  String get eventMinutesExported => 'Meeting record exported';

  @override
  String get eventExportRequested => 'Copy of your data requested';

  @override
  String get eventExportDownloaded => 'Copy of your data downloaded';

  @override
  String get eventDeletionRequested => 'Account deletion requested';

  @override
  String get eventDeletionCancelled => 'Account deletion cancelled';

  @override
  String get recurringTitle => 'Repeating money';

  @override
  String get txnUnconfirmedBadge => 'Not confirmed';

  @override
  String get txnUnconfirmedWhy =>
      'A schedule recorded this for you. It is not counted in your reports or budgets until you confirm the money actually moved.';

  @override
  String get txnConfirmAction => 'Confirm it moved';

  @override
  String get txnUnconfirmAction => 'Mark as not confirmed';

  @override
  String get txnConfirmed => 'Confirmed. It now counts in your reports.';

  @override
  String get txnUnconfirmed =>
      'Marked as not confirmed. It no longer counts in your reports.';

  @override
  String get noticeRecurringUnnamed => 'A repeating entry';

  @override
  String get noticeQuietRecurringTitle => 'Something was recorded for you';

  @override
  String get noticeQuietRecurringBody => 'Open LifePilot to see what.';

  @override
  String get noticeChannelRecurringGenerated => 'Repeating entries recorded';

  @override
  String get noticeChannelRecurringGeneratedWhy =>
      'When a schedule records income or a bill for you';

  @override
  String noticeRecurringRecordedBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count entries were recorded for you',
      one: '1 entry was recorded for you',
    );
    return '$_temp0';
  }

  @override
  String noticeRecurringToConfirmBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count entries are waiting for you to confirm the money moved',
      one: '1 entry is waiting for you to confirm the money moved',
    );
    return '$_temp0';
  }

  @override
  String get recurringHubWhy => 'Income and bills that arrive on a schedule';

  @override
  String get recurringWhy =>
      'Each of these records itself on the day it falls due.';

  @override
  String get recurringAdd => 'New repeating entry';

  @override
  String get recurringCreate => 'Set it up';

  @override
  String get recurringEditTitle => 'Edit repeating entry';

  @override
  String get recurringDetailTitle => 'Repeating entry';

  @override
  String get recurringEmptyTitle => 'Nothing repeating yet';

  @override
  String get recurringEmptyBody =>
      'Set up your salary, your rent or a subscription and it will record itself each time it is due.';

  @override
  String get recurringErrorTitle => 'Could not load your repeating entries';

  @override
  String get recurringErrorBody => 'Check your connection and try again.';

  @override
  String get recurringGoneTitle => 'That entry is gone';

  @override
  String get recurringGoneBody => 'It may have been removed on another device.';

  @override
  String get recurringNoNextOccurrence => 'No more due';

  @override
  String get recurringNextLabel => 'Next due';

  @override
  String get recurringGenerateNow => 'Record what is due';

  @override
  String get recurringGenerateFailed =>
      'Could not record what is due. Nothing was added.';

  @override
  String get recurringNothingOwed => 'Nothing is due yet';

  @override
  String get recurringMoreOwed =>
      'More are still due — record again to catch up.';

  @override
  String get recurringNameLabel => 'Name';

  @override
  String get recurringNameHint => 'Salary, House rent, Internet';

  @override
  String get recurringNameRequired => 'Give this a name';

  @override
  String get recurringTypeLabel => 'Money in or out';

  @override
  String get recurringCategoryHint => 'Choose a category';

  @override
  String get recurringCategoryRequired => 'Choose a category';

  @override
  String get recurringAmountLabel => 'Expected amount';

  @override
  String get recurringAmountRequired => 'Enter the amount you expect';

  @override
  String get recurringFrequencyLabel => 'How often';

  @override
  String get recurringFrequencyDaily => 'Every day';

  @override
  String get recurringFrequencyWeekly => 'Every week';

  @override
  String get recurringFrequencyMonthly => 'Every month';

  @override
  String get recurringFrequencyQuarterly => 'Every three months';

  @override
  String get recurringFrequencyAnnually => 'Every year';

  @override
  String get recurringFrequencyCustom => 'Every so many days';

  @override
  String get recurringStatusActive => 'Active';

  @override
  String get recurringStatusPaused => 'Paused';

  @override
  String get recurringStatusCancelled => 'Cancelled';

  @override
  String get recurringStartLabel => 'Starting from';

  @override
  String get recurringEndLabel => 'Until';

  @override
  String get recurringEndHint => 'Keep going';

  @override
  String get recurringOpenEnded => 'No end date';

  @override
  String get recurringIntervalLabel => 'Days between';

  @override
  String get recurringIntervalHelper => 'For example 14 for every fortnight.';

  @override
  String get recurringIntervalRequired => 'How many days apart?';

  @override
  String get recurringDayOfMonthLabel => 'Day of the month';

  @override
  String get recurringDayOfWeekLabel => 'Day of the week';

  @override
  String get recurringDayFromStart => 'Same as the start date';

  @override
  String get recurringLastDayOfMonth => 'Last day';

  @override
  String get recurringAutoconfirmLabel => 'Record it as already paid';

  @override
  String get recurringAutoconfirmWhy =>
      'Leave this off and each entry waits for you to confirm the money actually moved. Turn it on for a salary or a standing order you can rely on.';

  @override
  String get recurringAutoconfirmOn => 'Yes';

  @override
  String get recurringAutoconfirmOff => 'Waits for you to confirm';

  @override
  String get recurringNoteLabel => 'Note';

  @override
  String get recurringAboutSection => 'Details';

  @override
  String get recurringWrittenLabel => 'Recorded so far';

  @override
  String get recurringSaveFailed => 'Could not save that. Nothing was changed.';

  @override
  String get recurringPause => 'Pause it';

  @override
  String get recurringResume => 'Start it again';

  @override
  String get recurringPaused =>
      'Paused. Nothing more will be recorded until you start it again.';

  @override
  String get recurringResumed =>
      'Started again. The time it was paused for will not be recorded.';

  @override
  String get recurringCancel => 'Cancel it';

  @override
  String get recurringCancelTitle => 'Cancel this repeating entry?';

  @override
  String get recurringCancelWhy =>
      'It will stop recording anything new. Everything it has already recorded stays in your activity.';

  @override
  String get recurringCancelled => 'Cancelled';

  @override
  String get recurringCancelledWhy =>
      'This entry was cancelled. Set up a new one to start again.';

  @override
  String recurringNextOn(String date) {
    return 'Next on $date';
  }

  @override
  String recurringGeneratedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count entries recorded',
      one: '1 entry recorded',
    );
    return '$_temp0';
  }

  @override
  String recurringWrittenCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count transactions',
      one: '1 transaction',
      zero: 'None yet',
    );
    return '$_temp0';
  }

  @override
  String get eventRecurringCreated => 'You set up a repeating entry';

  @override
  String get eventPositionAccountCreated => 'You opened an account';

  @override
  String get eventPositionAccountUpdated => 'You changed an account';

  @override
  String get eventPositionAssetCreated => 'You recorded an asset';

  @override
  String get eventPositionAssetUpdated => 'You changed an asset';

  @override
  String get eventPositionAssetRevalued => 'You revalued an asset';

  @override
  String get eventPositionLiabilityCreated => 'You recorded a debt';

  @override
  String get eventPositionLiabilityUpdated => 'You changed a debt';

  @override
  String get eventPositionLiabilityAdjusted =>
      'You adjusted what is left to pay';

  @override
  String get eventPositionOpeningRecorded => 'You recorded an opening balance';

  @override
  String get eventPositionEntryReversed => 'You reversed an entry';

  @override
  String get eventPositionRateRecorded => 'You recorded an exchange rate';

  @override
  String get eventPositionRateRemoved => 'You removed an exchange rate';

  @override
  String get eventStatementExported => 'You exported a statement';

  @override
  String get eventStatementSaved => 'You saved a statement';

  @override
  String get eventStatementRemoved => 'You removed a saved statement';

  @override
  String get positionTitle => 'My position';

  @override
  String get positionSubtitle =>
      'What you own, what you owe, and what that leaves.';

  @override
  String get positionHubWhy => 'Accounts, assets, debts and your net worth';

  @override
  String get positionNetWorth => 'Net worth';

  @override
  String get positionAssets => 'What you own';

  @override
  String get positionLiabilities => 'What you owe';

  @override
  String get positionEmptyTitle => 'Nothing recorded yet';

  @override
  String get positionEmptyBody =>
      'Set up your accounts, what you own and what you owe, and LifePilot works out where you stand.';

  @override
  String get positionStartSetup => 'Set up my position';

  @override
  String get positionFinishSetup => 'Finish setting up';

  @override
  String positionUnopened(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count records have no balance yet',
      one: '1 record has no balance yet',
    );
    return '$_temp0';
  }

  @override
  String get positionOutOfBalance =>
      'These books do not balance. Nothing has been lost — tell support what you were doing.';

  @override
  String get positionDuplicateWarning =>
      'You have recorded cash or savings as an asset as well as an account. If it is the same money, it is being counted twice.';

  @override
  String get positionLoadFailed => 'Could not load your position';

  @override
  String get positionAccountsTitle => 'My accounts';

  @override
  String get positionAccountsWhy =>
      'Cash, bank, mobile money, savings and investments';

  @override
  String get positionAccountsEmptyTitle => 'No accounts yet';

  @override
  String get positionAccountsEmptyBody =>
      'Add where your money actually sits, and its balance on the day you start.';

  @override
  String get positionAddAccount => 'Add an account';

  @override
  String get positionEditAccount => 'Edit account';

  @override
  String get positionAssetsTitle => 'My assets';

  @override
  String get positionAssetsWhy =>
      'Land, property, vehicles and anything else of value';

  @override
  String get positionAssetsEmptyTitle => 'No assets yet';

  @override
  String get positionAssetsEmptyBody =>
      'Record land, a vehicle or anything else worth keeping track of.';

  @override
  String get positionAddAsset => 'Add an asset';

  @override
  String get positionEditAsset => 'Edit asset';

  @override
  String get positionLiabilitiesTitle => 'My liabilities';

  @override
  String get positionLiabilitiesWhy =>
      'Loans, mortgages and anything still to pay';

  @override
  String get positionLiabilitiesEmptyTitle => 'Nothing owed';

  @override
  String get positionLiabilitiesEmptyBody =>
      'Record a loan, a mortgage or a card balance so your net worth is the real one.';

  @override
  String get positionAddLiability => 'Add a debt';

  @override
  String get positionEditLiability => 'Edit debt';

  @override
  String get positionNameLabel => 'Name it';

  @override
  String get positionNameHint => 'CRDB current account';

  @override
  String get positionNameRequired => 'Give this a name you will recognise';

  @override
  String get positionTypeLabel => 'What kind?';

  @override
  String get positionInstitutionLabel => 'Bank or provider';

  @override
  String get positionLenderLabel => 'Lender';

  @override
  String get positionDescriptionLabel => 'Notes';

  @override
  String get positionCurrencyLabel => 'Currency';

  @override
  String get positionOpeningBalanceLabel => 'Balance today';

  @override
  String get positionOpeningBalanceHelp =>
      'What is in it right now. This is not income — it is where you are starting from.';

  @override
  String get positionValueLabel => 'What is it worth?';

  @override
  String get positionValueHelp =>
      'Your own estimate is fine. You can update it later and LifePilot keeps both figures.';

  @override
  String get positionOriginalLabel => 'Amount borrowed';

  @override
  String get positionOutstandingLabel => 'Still to pay';

  @override
  String get positionRateLabel => 'Interest rate';

  @override
  String get positionRateHelp =>
      'Yearly, as a percentage. Leave it blank if there is none.';

  @override
  String get positionRepaymentLabel => 'Repayment';

  @override
  String get positionRepaymentHint => '240,000 on the 5th of each month';

  @override
  String get positionOpenedOnLabel => 'In this position since';

  @override
  String get positionValuedOnLabel => 'Valued on';

  @override
  String get positionAcquiredOnLabel => 'Acquired on';

  @override
  String get positionSave => 'Save';

  @override
  String get positionSaved => 'Saved';

  @override
  String get positionNoBalanceYet => 'No balance recorded yet';

  @override
  String get positionAddBalance => 'Add a balance';

  @override
  String get positionRevalue => 'Update the value';

  @override
  String get positionRevalueTitle => 'What is it worth now?';

  @override
  String get positionAdjust => 'Update what is left';

  @override
  String get positionAdjustTitle => 'How much is still to pay?';

  @override
  String get positionRestateNote =>
      'The figure before this one is kept, so you can always see what changed.';

  @override
  String get positionMemoLabel => 'Why? (optional)';

  @override
  String get positionMemoHint => 'Agent\'s estimate';

  @override
  String get positionAcquiredAfterValued =>
      'This was valued before the date it was acquired';

  @override
  String get positionHistoryTitle => 'What has been recorded';

  @override
  String get positionHistoryWhy =>
      'Every change to your position, and when it took effect';

  @override
  String get positionHistoryEmpty => 'Nothing has been recorded yet.';

  @override
  String get positionReverse => 'Reverse this';

  @override
  String get positionReverseConfirm =>
      'Reverse this entry? The original stays, and the reversal is recorded beside it.';

  @override
  String get positionReversed => 'Entry reversed';

  @override
  String get positionReversesEntry => 'Reverses an earlier entry';

  @override
  String get positionSourceOpening => 'Opening balance';

  @override
  String get positionSourceValuation => 'Valuation';

  @override
  String get positionSourceAdjustment => 'Adjustment';

  @override
  String get positionSourceReversal => 'Reversal';

  @override
  String get positionAccountCash => 'Cash';

  @override
  String get positionAccountBank => 'Bank account';

  @override
  String get positionAccountMobileMoney => 'Mobile money';

  @override
  String get positionAccountSavings => 'Savings account';

  @override
  String get positionAccountInvestment => 'Investment account';

  @override
  String get positionAssetCash => 'Cash and equivalents';

  @override
  String get positionAssetSavings => 'Savings and investments';

  @override
  String get positionAssetLand => 'Land';

  @override
  String get positionAssetBuilding => 'Building or property';

  @override
  String get positionAssetVehicle => 'Vehicle';

  @override
  String get positionAssetEquipment => 'Equipment or valuables';

  @override
  String get positionDebtBankLoan => 'Bank loan';

  @override
  String get positionDebtPersonalLoan => 'Personal loan';

  @override
  String get positionDebtMortgage => 'Mortgage';

  @override
  String get positionDebtVehicle => 'Vehicle financing';

  @override
  String get positionDebtCreditCard => 'Credit card';

  @override
  String get positionKindOther => 'Other';

  @override
  String get positionSetupTitle => 'Where you stand today';

  @override
  String positionSetupStep(int number, int total) {
    return 'Step $number of $total';
  }

  @override
  String get positionSetupIntro =>
      'Record what you have, what you own and what you owe. Nothing here counts as income or spending — it is simply your starting point.';

  @override
  String get positionSetupStepAccounts => 'Your accounts';

  @override
  String get positionSetupStepAssets => 'What you own';

  @override
  String get positionSetupStepLiabilities => 'What you owe';

  @override
  String get positionSetupStepReview => 'Where that leaves you';

  @override
  String get positionSetupSkip => 'Skip for now';

  @override
  String get positionSetupSkipNote =>
      'You can come back and add this at any time.';

  @override
  String get positionSetupNext => 'Next';

  @override
  String get positionSetupFinish => 'Looks right';

  @override
  String get positionSetupDone => 'Your position is set up';

  @override
  String get positionSetupDoneBody =>
      'LifePilot will keep this up to date as you record money coming in and going out.';

  @override
  String get positionNotIncome =>
      'An opening balance is not income. It will not appear in your reports or budgets.';

  @override
  String get positionBalanceDebit => 'In';

  @override
  String get positionBalanceCredit => 'Out';

  @override
  String get eventRecurringUpdated => 'You changed a repeating entry';

  @override
  String get eventRecurringCancelled => 'You cancelled a repeating entry';

  @override
  String get eventRecurringGenerated => 'Scheduled entries were recorded';

  @override
  String get eventTransactionConfirmed => 'You confirmed a transaction';

  @override
  String get eventTransactionUnconfirmed =>
      'You marked a transaction unconfirmed';

  @override
  String get eventCategoryRefiled => 'You moved records to another category';

  @override
  String get activityTitle => 'Recent activity';

  @override
  String get activityWhy => 'What has happened to your account, newest first.';

  @override
  String get activityEmptyTitle => 'Nothing recorded yet';

  @override
  String get activityEmptyBody =>
      'Signing in, opening a scan and sharing a document are all recorded here.';

  @override
  String get activityFailed => 'We could not load your activity';

  @override
  String get activityRefusedWhy =>
      'Somebody signed in to a Google account that is not yours and was turned away. If that was not you, the address is beside it.';

  @override
  String activityFrom(String address) {
    return 'from $address';
  }

  @override
  String get navFinance => 'Finance';

  @override
  String get financeSubtitle => 'Everything about money, in one place.';

  @override
  String get financeActivityWhy => 'Every transaction, searchable';

  @override
  String get financeBudgetsWhy => 'What you planned, and what is left';

  @override
  String get financeGoalsWhy => 'What you are saving toward';

  @override
  String get financeReportsWhy => 'Where the money went, month by month';

  @override
  String financeBudgetCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count budgets this month',
      one: '1 budget this month',
      zero: 'No budgets this month',
    );
    return '$_temp0';
  }

  @override
  String financeGoalCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count goals',
      one: '1 goal',
      zero: 'No goals yet',
    );
    return '$_temp0';
  }

  @override
  String get accountCopyTitle => 'A copy of your data';

  @override
  String get accountCopyNone =>
      'Everything in your account, as one file you can keep.';

  @override
  String get accountCopyAsk => 'Prepare a copy';

  @override
  String get accountCopyWorking => 'Preparing your copy';

  @override
  String get accountCopyWorkingBody =>
      'This can take a minute. You can leave this screen.';

  @override
  String get accountCopyReady => 'Your copy is ready';

  @override
  String get accountCopyLink => 'The link below works for a few minutes.';

  @override
  String get accountCopyAgain => 'Prepare a new copy';

  @override
  String get accountCopyWarning =>
      'This file holds your document numbers and the full text of your meetings, in plain text. Keep it somewhere safe.';

  @override
  String get accountCopyFailedAction => 'Try again';

  @override
  String get accountExportPending => 'Your copy is still being prepared.';

  @override
  String get accountExportNone => 'You have not asked for a copy yet.';

  @override
  String get accountExportFailed => 'We could not prepare your copy.';

  @override
  String get accountDeletionStarted => 'Your account is already being deleted.';

  @override
  String get accountLeaveTitle => 'Delete my account';

  @override
  String get accountLeaveBody =>
      'Everything goes: your transactions, budgets, goals, documents, notes and recordings.';

  @override
  String get accountLeaveQuestion => 'Delete your account?';

  @override
  String get accountLeaveExplain =>
      'Nothing is deleted today. Your account keeps working, and you can cancel any time before the date we give you.';

  @override
  String get accountLeaveConfirm => 'Yes, delete it';

  @override
  String get accountLeavingTitle => 'Your account is scheduled for deletion';

  @override
  String accountLeavingOn(String date) {
    return 'Everything will be deleted on $date.';
  }

  @override
  String get accountLeavingNoDate => 'A date has not been set yet.';

  @override
  String get accountLeavingKeep => 'Keep my account';

  @override
  String get accountLeavingKept =>
      'Your account is no longer scheduled for deletion.';

  @override
  String get accountLeavingNote =>
      'Until then nothing changes: your account works as it always has, and cancelling costs nothing.';

  @override
  String get accountRightsFailed => 'We could not reach your account just now.';

  @override
  String get settingsNoticesScenario => 'Notice inbox';

  @override
  String get settingsNoticesScenarioNormal => 'Everything works';

  @override
  String get settingsNoticesScenarioEmpty =>
      'A quiet account, with nothing to show';

  @override
  String get settingsNoticesScenarioSaving => 'Saving a setting fails';

  @override
  String get settingsAccountScenario => 'Data rights';

  @override
  String get settingsAccountScenarioNormal => 'Everything works';

  @override
  String get settingsAccountScenarioSlow => 'The copy is never ready';

  @override
  String get settingsAccountScenarioFails => 'Preparing the copy fails';

  @override
  String get settingsAccountScenarioPurging => 'The deletion has already begun';

  @override
  String get walletStorageWhat => 'Documents and recordings';

  @override
  String get meetNoSpace =>
      'There is not enough space left for this recording.';

  @override
  String get settingsMeetingsScenario => 'Smart Meeting Recorder';

  @override
  String get settingsMeetingsScenarioNormal => 'Everything works';

  @override
  String get settingsMeetingsScenarioLoading => 'The list will not load';

  @override
  String get settingsMeetingsScenarioNoTranscriber =>
      'This server cannot transcribe';

  @override
  String get settingsMeetingsScenarioSilent => 'The recording holds no speech';

  @override
  String get settingsMeetingsScenarioAllowance =>
      'The day\'s allowance is spent';

  @override
  String get settingsMeetingsScenarioNothing => 'Nothing reads as a decision';

  @override
  String get settingsMeetingsScenarioUpload => 'The upload fails';

  @override
  String get settingsMeetingsScenarioNoSpace => 'The account is out of space';

  @override
  String get organizeTitle => 'Organize';

  @override
  String get organizeSubtitle =>
      'Your documents, your notes and your meetings.';

  @override
  String get organizeWallet => 'My Wallet';

  @override
  String get organizeWalletWhy => 'IDs, licences and certificates';

  @override
  String get organizeNotes => 'Notepad';

  @override
  String get organizeNotesWhy => 'Notes, folders and reminders';

  @override
  String get noteUntitled => 'Untitled';

  @override
  String get noteSourceWritten => 'Written';

  @override
  String get noteSourceMinutes => 'From a meeting';

  @override
  String get noteReminderNone => 'No reminder';

  @override
  String get noteReminderScheduled => 'Reminder set';

  @override
  String get noteReminderDue => 'Due now';

  @override
  String get noteReminderSent => 'Reminded';

  @override
  String get noteReminderToday => 'Today';

  @override
  String get noteReminderLabel => 'Remind me';

  @override
  String get noteReminderChoose => 'When?';

  @override
  String get noteReminderClear => 'No reminder';

  @override
  String get noteReminderThisEvening => 'This evening';

  @override
  String get noteReminderTomorrow => 'Tomorrow morning';

  @override
  String get noteReminderNextWeek => 'In a week';

  @override
  String get noteReminderPick => 'Choose a day and time';

  @override
  String get noteReminderNotAllowed =>
      'LifePilot needs permission to remind you. You can allow it in settings.';

  @override
  String get notesTitle => 'Notepad';

  @override
  String get notesSearchHint => 'Search notes';

  @override
  String get notesEmptyTitle => 'Nothing written yet';

  @override
  String get notesEmptyBody =>
      'Keep a thought, a phone number, or what a meeting decided.';

  @override
  String get notesNoMatchesTitle => 'Nothing matches';

  @override
  String get notesNoMatchesBody => 'Try a different word, or show everything.';

  @override
  String get notesShowAll => 'Show all';

  @override
  String get notesLoadFailedTitle => 'Could not load your notes';

  @override
  String get notesFilterAll => 'All';

  @override
  String get notesFilterUnfiled => 'Unfiled';

  @override
  String get notesFilterReminders => 'With a reminder';

  @override
  String get notesFilterBin => 'Bin';

  @override
  String get noteNew => 'New note';

  @override
  String get notesFolders => 'Folders';

  @override
  String get noteTitleHint => 'Title';

  @override
  String get noteBodyHint => 'Write something';

  @override
  String get noteSave => 'Save';

  @override
  String get noteSaved => 'Saved';

  @override
  String get noteSaveFailed => 'Could not save. What you wrote is still here.';

  @override
  String get noteSaving => 'Saving…';

  @override
  String get noteUnsaved => 'Not saved yet';

  @override
  String get noteEmpty => 'A note needs a title or something written in it.';

  @override
  String get noteDelete => 'Delete note';

  @override
  String get noteDeleteConfirm =>
      'Delete this note? You can get it back from the bin.';

  @override
  String get noteDeleted => 'Note deleted';

  @override
  String get noteRestore => 'Restore';

  @override
  String get noteRestored => 'Note restored';

  @override
  String get noteInBin => 'This note is in the bin.';

  @override
  String get noteGoneTitle => 'This note is no longer here';

  @override
  String get noteGoneBody => 'It may have been deleted on another device.';

  @override
  String get noteDraftFoundTitle => 'Unsaved changes';

  @override
  String get noteDraftFoundBody =>
      'LifePilot kept what you were typing. Keep it, or go back to the saved note?';

  @override
  String get noteDraftKeep => 'Keep typing';

  @override
  String get noteDraftDiscard => 'Use the saved note';

  @override
  String get noteDraftKeptNote =>
      'What you type is kept on this phone until it is saved.';

  @override
  String get noteFolderLabel => 'Folder';

  @override
  String get noteFolderNone => 'No folder';

  @override
  String get noteFolderChoose => 'Choose a folder';

  @override
  String get noteTagsLabel => 'Tags';

  @override
  String get noteTagsHint => 'Add a tag';

  @override
  String get noteHistoryLabel => 'History';

  @override
  String get noteHistoryNone => 'Nothing recorded yet';

  @override
  String get noteAttachmentsLabel => 'Documents';

  @override
  String get noteAttach => 'Attach a document';

  @override
  String get noteAttachNone => 'Nothing attached';

  @override
  String get noteAttachEmptyWallet =>
      'Your wallet is empty. Add a document first.';

  @override
  String get noteDetach => 'Remove';

  @override
  String get foldersTitle => 'Folders';

  @override
  String get folderEmpty => 'Empty';

  @override
  String get folderNew => 'New folder';

  @override
  String get folderRename => 'Rename';

  @override
  String get folderMove => 'Move';

  @override
  String get folderMoveToTop => 'Top level';

  @override
  String get folderDelete => 'Delete folder';

  @override
  String get folderDeleteConfirm =>
      'Delete this folder? What is inside moves up one level — nothing is lost.';

  @override
  String get folderDeleted => 'Folder deleted';

  @override
  String get folderNameLabel => 'Name';

  @override
  String get folderNameHint => 'Work';

  @override
  String get foldersEmptyTitle => 'No folders yet';

  @override
  String get foldersEmptyBody =>
      'Folders are optional. A note with none is still a note.';

  @override
  String noteReminderInDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'In $count days',
      one: 'In one day',
    );
    return '$_temp0';
  }

  @override
  String noteReminderWasDue(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Was due $count days ago',
      one: 'Was due yesterday',
    );
    return '$_temp0';
  }

  @override
  String folderNoteCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count notes',
      one: '1 note',
      zero: 'No notes',
    );
    return '$_temp0';
  }

  @override
  String folderChildCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count folders',
      one: '1 folder',
    );
    return '$_temp0';
  }

  @override
  String noteAttachmentCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count documents',
      one: '1 document',
    );
    return '$_temp0';
  }

  @override
  String notesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count notes',
      one: '1 note',
      zero: 'No notes',
    );
    return '$_temp0';
  }

  @override
  String folderDepthReached(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Folders can be $count levels deep.',
    );
    return '$_temp0';
  }

  @override
  String noteDraftSavedAt(String when) {
    return 'Kept at $when';
  }

  @override
  String noteSavedAt(String when) {
    return 'Saved $when';
  }

  @override
  String noteReminderAt(String when) {
    return 'Remind me $when';
  }

  @override
  String get actionMore => 'More';

  @override
  String get settingsNotesScenario => 'Notepad behaviour';

  @override
  String get settingsNotesScenarioNormal => 'Everything works';

  @override
  String get settingsNotesScenarioDraft => 'Unsaved changes waiting';

  @override
  String get settingsNotesScenarioSaving => 'Saving fails';

  @override
  String get payMethodCash => 'Cash';

  @override
  String get payMethodMobile => 'Mobile money';

  @override
  String get payMethodBank => 'Bank';

  @override
  String get payMethodCard => 'Card';

  @override
  String get txnPaidTo => 'Paid to';

  @override
  String get txnReceivedFrom => 'Received from';

  @override
  String get txnMerchantHint => 'Shop, person or company';

  @override
  String get txnPaymentMethod => 'How it was paid';

  @override
  String get txnPaymentMethodNone => 'Not stated';

  @override
  String get txnNotes => 'Notes';

  @override
  String get txnNotesHint => 'Anything else worth keeping';

  @override
  String get txnAccount => 'Which account?';

  @override
  String get txnAccountNone => 'Not tracked';

  @override
  String get txnMovedAgainst => 'What was on the other side?';

  @override
  String get txnCounterpartNothing => 'Nothing else';

  @override
  String get txnCounterpartAccount => 'Another of my accounts';

  @override
  String get txnCounterpartLiability => 'A loan or debt';

  @override
  String get txnCounterpartAsset => 'Something I own';

  @override
  String get txnCounterpartPick => 'Which one?';

  @override
  String get txnInterest => 'Interest part';

  @override
  String get txnInterestHelper =>
      'The part of this payment that is interest. The rest reduces what you owe.';

  @override
  String get txnMovementTransfer =>
      'Recorded as a transfer between your accounts — not as income or spending.';

  @override
  String get txnMovementLoanReceived =>
      'Recorded as money borrowed. It is not income: what you hold and what you owe both go up.';

  @override
  String get txnMovementLoanRepaid =>
      'The principal reduces what you owe. Only the interest is spending.';

  @override
  String get txnMovementAssetBought =>
      'Recorded as buying something, not as spending — one thing you own becomes another.';

  @override
  String get txnMovementAssetSold =>
      'Recorded as a sale. Any gain or loss against its recorded value is kept separately.';

  @override
  String get txnNotPosted =>
      'No account named, so this will not move any balance.';

  @override
  String get positionAsOfTitle => 'As it was';

  @override
  String get positionAsOfToday => 'Today';

  @override
  String get positionAsOfPick => 'Pick a date';

  @override
  String get positionAsOfNote =>
      'Showing the position as it stood on this date. Anything recorded for a later day is not in it.';

  @override
  String positionOpenedAfter(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count records did not exist yet on this date.',
      one: 'One record did not exist yet on this date.',
    );
    return '$_temp0';
  }

  @override
  String get positionReconcile => 'Check the books';

  @override
  String get positionReconcileTitle => 'Checking the books';

  @override
  String get positionReconcileIntro =>
      'Everything recorded is checked against everything posted. Nothing is changed.';

  @override
  String get positionReconciled => 'Everything agrees';

  @override
  String get positionReconciledBody =>
      'Every entry balances and the accounting equation holds for each currency.';

  @override
  String positionReconcileProblems(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count things need looking at',
      one: 'One thing needs looking at',
    );
    return '$_temp0';
  }

  @override
  String positionReconcileChecked(int entries, int accounts) {
    return '$entries entries, $accounts accounts';
  }

  @override
  String get positionUnbalanced => 'Entries that do not balance';

  @override
  String get positionOrphaned => 'Lines with no account';

  @override
  String get positionUnposted => 'Recorded but not in the books';

  @override
  String get positionDoubled => 'In the books twice';

  @override
  String get positionReconcileCurrencies => 'Currencies that do not balance';

  @override
  String get positionReconcileNoFix =>
      'Nothing here is corrected automatically. A figure that disagrees is worth understanding before it is changed.';

  @override
  String get positionRates => 'Exchange rates';

  @override
  String get positionRatesTitle => 'Exchange rates';

  @override
  String get positionRatesIntro =>
      'What a currency was worth on a day. Used only when you ask to see everything in one currency.';

  @override
  String get positionRatesEmptyTitle => 'No rates recorded';

  @override
  String get positionRatesEmptyBody =>
      'Record one and your position can be shown in a single currency.';

  @override
  String get positionRateAdd => 'Record a rate';

  @override
  String get positionRateFrom => 'From';

  @override
  String get positionRateTo => 'To';

  @override
  String get positionRateOn => 'In force from';

  @override
  String get positionRateNote => 'Note';

  @override
  String get positionRateNoteHint => 'Where it came from';

  @override
  String get positionRateRemove => 'Remove';

  @override
  String get positionRateRemoved => 'Rate removed';

  @override
  String get positionRateSaved => 'Rate recorded';

  @override
  String get positionRatesHistory =>
      'A rate is never changed — record the right one for its date and both are kept.';

  @override
  String get positionReportIn => 'Show everything in';

  @override
  String get positionReportEach => 'Each currency on its own';

  @override
  String get positionConvertedNote =>
      'Converted at the rate recorded for this date. The original figures are shown above.';

  @override
  String positionUnconvertible(String code) {
    return '$code has no rate on record, so there is no combined total.';
  }

  @override
  String get positionCombined => 'Everything together';

  @override
  String get dashTypeIt => 'Type it';

  @override
  String get settingsTrustedSave => 'Save clear recordings straight away';

  @override
  String get settingsTrustedSaveHelp =>
      'When everything we heard is clear, the record is saved as soon as you finish speaking. You get a few seconds to undo it.';

  @override
  String get voiceSavedAutomatically => 'Saved automatically';

  @override
  String get actionUndo => 'Undo';

  @override
  String get voiceUndone => 'Removed';

  @override
  String get voiceUndoFailed =>
      'That could not be undone. Open the record to remove it.';

  @override
  String get voiceEnterBudgetManually => 'Enter budget manually';

  @override
  String get voiceEnterGoalManually => 'Enter goal manually';

  @override
  String get statementsTitle => 'Financial statements';

  @override
  String get statementsIntro =>
      'What you earned and spent, what you hold and owe, and how the two are changing.';

  @override
  String get statementsIncomeTile => 'Income statement';

  @override
  String get statementsIncomeTileBody =>
      'Income and expenses by category, for any period';

  @override
  String get statementsPositionTile => 'Statement of financial position';

  @override
  String get statementsPositionTileBody => 'What you hold and owe on one date';

  @override
  String get statementsComparativeTile => 'Comparative';

  @override
  String get statementsComparativeTileBody => 'One period against another';

  @override
  String get statementsSavedTile => 'Saved statements';

  @override
  String get statementsSavedTileBody =>
      'Copies you issued, with the figures they said';

  @override
  String get stmtPeriodMonth => 'Month';

  @override
  String get stmtPeriodQuarter => 'Quarter';

  @override
  String get stmtPeriodHalf => 'Half year';

  @override
  String get stmtPeriodYear => 'Year';

  @override
  String get stmtPeriodMonths => 'Months';

  @override
  String get stmtPeriodCustom => 'Exact dates';

  @override
  String get stmtPeriodFrom => 'From';

  @override
  String get stmtPeriodTo => 'To';

  @override
  String get stmtPeriodIncomplete => 'Choose both dates to see this statement.';

  @override
  String get stmtPeriodPrevious => 'Earlier period';

  @override
  String get stmtPeriodNext => 'Later period';

  @override
  String get stmtWholeMonths =>
      'Whole months only — the first of one to the last of the other.';

  @override
  String stmtAsAt(String date) {
    return 'As at $date';
  }

  @override
  String get stmtPickDate => 'Choose a date';

  @override
  String get stmtToday => 'Today';

  @override
  String get stmtIncomeHeading => 'Income';

  @override
  String get stmtExpensesHeading => 'Expenses';

  @override
  String get stmtAssetsHeading => 'Assets';

  @override
  String get stmtLiabilitiesHeading => 'Liabilities';

  @override
  String get stmtTotalIncome => 'Total income';

  @override
  String get stmtTotalExpenses => 'Total expenses';

  @override
  String get stmtTotalAssets => 'Total assets';

  @override
  String get stmtTotalLiabilities => 'Total liabilities';

  @override
  String get stmtNet => 'Net';

  @override
  String get stmtNetSurplus => 'Net surplus';

  @override
  String get stmtNetDeficit => 'Net deficit';

  @override
  String get stmtNetWorth => 'Net worth';

  @override
  String get stmtSectionEarned => 'Earned income';

  @override
  String get stmtSectionAssetIncome => 'Income from what you own';

  @override
  String get stmtSectionSupport => 'Support and other receipts';

  @override
  String get stmtSectionEveryday => 'Everyday spending';

  @override
  String get stmtSectionHome => 'Home';

  @override
  String get stmtSectionPeople => 'Family and health';

  @override
  String get stmtSectionObligations => 'Obligations';

  @override
  String get stmtSectionOther => 'Other';

  @override
  String get stmtSectionCash => 'Cash';

  @override
  String get stmtSectionBank => 'Bank and mobile money';

  @override
  String get stmtSectionSavings => 'Savings and investments';

  @override
  String get stmtSectionProperty => 'Land and property';

  @override
  String get stmtSectionVehicles => 'Vehicles and equipment';

  @override
  String get stmtSectionOtherAssets => 'Other assets';

  @override
  String get stmtSectionLoans => 'Loans';

  @override
  String get stmtSectionMortgages => 'Mortgages and vehicle finance';

  @override
  String get stmtSectionCards => 'Credit cards';

  @override
  String get stmtSectionOtherDebts => 'Other debts';

  @override
  String get stmtNotesTitle => 'What to know about these figures';

  @override
  String stmtNoteUnposted(int count) {
    return '$count recorded transactions name no account, so they are not in these figures.';
  }

  @override
  String stmtNoteStaleValuation(int count) {
    return '$count assets were last valued more than eighteen months ago. Their worth today may differ.';
  }

  @override
  String stmtNoteUnconverted(String code) {
    return '$code has no exchange rate on record, so it is shown on its own and is not in any combined total.';
  }

  @override
  String get stmtNoteOutOfBalance =>
      'These books do not balance. The figures are shown as recorded and should be investigated rather than relied on.';

  @override
  String get stmtUnreliable => 'Treat this statement as provisional';

  @override
  String get stmtNothingRecorded => 'Nothing was recorded for this period.';

  @override
  String get stmtNothingHeld =>
      'Nothing was recorded as held or owed on this date.';

  @override
  String stmtEntries(int count) {
    return '$count entries';
  }

  @override
  String get stmtEntriesTitle => 'Entries behind this line';

  @override
  String get stmtEntriesNone => 'No entries behind this line in this period.';

  @override
  String get stmtOpenTransaction => 'Open the transaction';

  @override
  String stmtAgainst(String period) {
    return 'against $period';
  }

  @override
  String get stmtWas => 'Was';

  @override
  String get stmtNow => 'Now';

  @override
  String get stmtNoBaseline => 'no comparison';

  @override
  String get stmtNoBaselineWhy =>
      'There was nothing in the earlier period to compare against, so no percentage is shown. The amount is still exact.';

  @override
  String get stmtUnchanged => 'unchanged';

  @override
  String get stmtBySection => 'By section';

  @override
  String get stmtSaveCopy => 'Save a copy';

  @override
  String get stmtKept => 'Copy saved';

  @override
  String get stmtSavedNoneTitle => 'No copies saved yet';

  @override
  String get stmtSavedNoneBody =>
      'Save a copy of a statement and it is kept with the figures it said at the time, so a later correction cannot change it behind your back.';

  @override
  String stmtIssuedOn(String date) {
    return 'Issued $date';
  }

  @override
  String get stmtAsIssued => 'As issued';

  @override
  String get stmtReadsNow => 'Reads now';

  @override
  String get stmtOvertaken =>
      'This copy was issued earlier. Later corrections mean the same period now reads differently.';

  @override
  String get stmtStillTrue => 'Nothing has changed since this copy was issued.';

  @override
  String get stmtForget => 'Remove this copy';

  @override
  String get stmtForgotten => 'Copy removed';

  @override
  String get stmtTrendIntro => 'Tap to open the income statement.';

  @override
  String get stmtWhereItWent => 'Where it went';

  @override
  String get stmtWhereItCame => 'Where it came from';

  @override
  String get stmtExportElsewhere =>
      'PDF and spreadsheet copies are produced by the server. They are not yet available from the phone.';

  @override
  String get currencySearchHint => 'Search by name, code or symbol';

  @override
  String get currencySearchNone => 'No currency matches that.';

  @override
  String get txnCurrency => 'Currency';

  @override
  String get countrySearchHint => 'Search by name, code or dialling code';

  @override
  String get countrySearchNone => 'No country matches that.';

  @override
  String get eventPositionExchanged => 'Currency exchanged';

  @override
  String get exchangeTitle => 'Exchange currency';

  @override
  String get exchangeIntro =>
      'Move money between two of your own accounts in different currencies. Enter what left and what arrived — the rate follows from the two.';

  @override
  String get exchangeFrom => 'From';

  @override
  String get exchangeTo => 'To';

  @override
  String get exchangeLeaving => 'Amount leaving';

  @override
  String get exchangeArriving => 'Amount arriving';

  @override
  String get exchangeFee => 'Fee';

  @override
  String get exchangeFeeHelper =>
      'Charged on the account the money left, and recorded as an expense.';

  @override
  String get exchangeOn => 'Date';

  @override
  String get exchangeSave => 'Record the exchange';

  @override
  String get exchangeSaved => 'Exchange recorded';

  @override
  String get exchangeSameCurrency =>
      'Both accounts are in the same currency. Record a transfer instead.';

  @override
  String get exchangeWillRecord =>
      'Two balanced entries will be recorded, one in each currency. Neither counts as income or spending.';

  @override
  String get exchangeWillRecordWithFee =>
      'Two balanced entries will be recorded, one in each currency, and the fee separately as an expense. The exchange itself counts as neither income nor spending.';

  @override
  String get exchangeNeedsTwoTitle => 'Two accounts are needed';

  @override
  String get exchangeNeedsTwoBody =>
      'An exchange moves money between two accounts in different currencies. Add a second account first.';

  @override
  String get exchangeWhy => 'Change one of your currencies for another';

  @override
  String get eventLiveTranscriptionStarted => 'Live transcription started';

  @override
  String get eventSpeakerNamed => 'Speaker named';

  @override
  String get meetStatusDraft => 'Draft';

  @override
  String get meetStatusRecording => 'Recording';

  @override
  String get meetStatusUploading => 'Uploading';

  @override
  String get meetStatusProcessing => 'Transcribing';

  @override
  String get meetStatusCompleted => 'Done';

  @override
  String get meetStatusFailed => 'Did not finish';

  @override
  String get meetStatusArchived => 'Filed away';

  @override
  String get meetStatusDeleted => 'In the bin';

  @override
  String get liveStateRequested => 'Ready to start';

  @override
  String get liveStateStreaming => 'Listening';

  @override
  String get liveStateFinished => 'Finished';

  @override
  String get liveStateFailed => 'Did not work';

  @override
  String get liveStateExpired => 'Abandoned';

  @override
  String get liveTitle => 'Live transcription';

  @override
  String get liveIntro =>
      'The words appear as people speak. The audio goes straight to the transcription service and is also saved to this meeting.';

  @override
  String get liveOffsiteWarning =>
      'This sends what is said in the room to a transcription service outside this app. Everyone should be told that before you start.';

  @override
  String get liveStart => 'Start listening';

  @override
  String get liveStop => 'Stop';

  @override
  String get liveSaving => 'Saving the transcript';

  @override
  String get liveSaved => 'Transcript saved';

  @override
  String get liveWaitingForWords => 'Listening. Nothing has been said yet.';

  @override
  String get liveProvisionalNote =>
      'Faint words are still settling and may change.';

  @override
  String get liveNothingHeard =>
      'Nothing was said while this was listening, so there is no transcript to save.';

  @override
  String get liveUnavailable =>
      'Live transcription is not set up on this server. You can still record the meeting and transcribe it afterwards.';

  @override
  String get liveKeyRefused =>
      'The transcription service would not accept this session. Try starting it again.';

  @override
  String get liveDropped =>
      'The connection stopped part way. What was heard up to then has been kept.';

  @override
  String get liveTryAgain => 'Start again';

  @override
  String get liveAudioFailed =>
      'The transcript was saved. The audio could not be uploaded, so there is nothing to play back.';

  @override
  String get speakersTitle => 'Who was speaking';

  @override
  String get speakersIntro =>
      'The service tells the voices apart and numbers them. Put a name to a voice if you like — it stays on this meeting only.';

  @override
  String speakerUnnamed(String label) {
    return 'Speaker $label';
  }

  @override
  String get speakerName => 'Name';

  @override
  String get speakerSave => 'Save the name';

  @override
  String get speakerClear => 'Remove the name';

  @override
  String get speakerSaved => 'Name saved';

  @override
  String get speakersNone => 'This transcript does not tell the voices apart.';

  @override
  String get speakersNotIdentification =>
      'This is you writing down who you know was speaking. Nothing here works out whose voice it is.';

  @override
  String get historyTitle => 'What this line has said';

  @override
  String get revisionByMachine => 'As transcribed';

  @override
  String get revisionByPerson => 'Your correction';

  @override
  String get historyNone =>
      'Nobody has corrected this line, so it still reads as it was transcribed.';

  @override
  String get historyFull =>
      'This line has been corrected as many times as it can be. The earlier versions are kept.';

  @override
  String get meetDescription => 'What it was about';

  @override
  String get meetDescriptionHint => 'Who called it, and what for';

  @override
  String get meetEnded => 'Ended';

  @override
  String get meetArchive => 'File this away';

  @override
  String get meetUnarchive => 'Take out of the file';

  @override
  String get meetArchived => 'Filed away';

  @override
  String get meetArchivedNote =>
      'Filed meetings stay in your account and out of the main list.';

  @override
  String get meetSentOffsite => 'Transcribed by a service outside this app';

  @override
  String get settingsMeetingsScenarioLiveOff => 'Live transcription not set up';

  @override
  String get settingsMeetingsScenarioLiveLimit => 'Live allowance spent';

  @override
  String get meetTranscribeLive => 'Transcribe as it happens';

  @override
  String dictateFieldHint(String field) {
    return 'Dictate into $field';
  }

  @override
  String get dictateTitle => 'Speak';

  @override
  String get dictatePrompt =>
      'Tap the microphone and say it in your own words. Nothing is saved until you add it.';

  @override
  String get dictateStart => 'Start';

  @override
  String get dictateStop => 'Stop';

  @override
  String get dictatePause => 'Pause';

  @override
  String get dictateResume => 'Resume';

  @override
  String get dictateCancel => 'Cancel';

  @override
  String get dictateClear => 'Clear';

  @override
  String get dictateAdd => 'Add to field';

  @override
  String get dictateReplace => 'Replace';

  @override
  String get dictateReplaceNote => 'Replaces what is in the field';

  @override
  String get dictatePreparing => 'Getting ready…';

  @override
  String get dictateConnecting => 'Connecting…';

  @override
  String get dictateListening => 'Listening';

  @override
  String get dictatePaused => 'Paused';

  @override
  String get dictateSettling => 'Finishing…';

  @override
  String get dictateLinkOpening => 'Waiting for words';

  @override
  String get dictateLinkOpen => 'Words are coming through';

  @override
  String get speechTitle => 'Speech recognition';

  @override
  String get speechSubtitle => 'How LifePilot turns what you say into text';

  @override
  String get speechOnDeviceHeading => 'On this phone, and nowhere else';

  @override
  String get speechOnDeviceBody =>
      'LifePilot recognises speech on your phone. Your voice is never sent to a speech service, and recognition keeps working with no connection.';

  @override
  String speechMegabytes(int count) {
    return '$count MB';
  }

  @override
  String get speechModelHeading => 'Meeting transcription';

  @override
  String get speechModelOffered =>
      'Live meeting transcription needs a language model on this phone. English only for now.';

  @override
  String speechModelSize(String size) {
    return '$size to download, once';
  }

  @override
  String get speechModelDownload => 'Download English model';

  @override
  String get speechModelReady => 'The English model is installed.';

  @override
  String get speechModelRemove => 'Remove the model';

  @override
  String speechModelDownloading(String done, String total) {
    return 'Downloading $done of $total';
  }

  @override
  String get speechModelInstalling => 'Installing…';

  @override
  String get speechModelCancel => 'Stop the download';

  @override
  String get speechModelCancelled => 'Stopped. Nothing was kept.';

  @override
  String get speechModelFailedRoom =>
      'There is not enough room on this phone for the model.';

  @override
  String get speechModelFailedNetwork =>
      'The download could not finish. Check the connection and try again.';

  @override
  String get speechModelFailedRefused =>
      'The model could not be fetched just now. Try again later.';

  @override
  String get speechModelFailedTruncated =>
      'The download arrived incomplete and was discarded. Try again.';

  @override
  String get speechModelFailedWrite =>
      'The model could not be saved to this phone.';

  @override
  String get speechModelRetry => 'Try again';

  @override
  String get speechSwahiliHeading => 'Kiswahili';

  @override
  String get speechSwahiliBody =>
      'Dictation works in Kiswahili using your phone\'s own recogniser. Live meeting transcription does not yet — a Kiswahili meeting is recorded and transcribed after it is saved.';

  @override
  String get dictateNoLocalRecogniser =>
      'This phone cannot recognise speech on the device. LifePilot will not listen rather than send your voice to a server.';

  @override
  String get dictateTooOldForLocal =>
      'Speech recognition on the device needs Android 12 or later. LifePilot will not listen rather than send your voice to a server.';

  @override
  String get dictateLanguageNotInstalled =>
      'This phone has no offline language pack for the language you chose. Install one in the system settings, or pick another language.';

  @override
  String get dictateLinkLost => 'The connection dropped';

  @override
  String get dictateProvisionalNote => 'Faint words are still being checked';

  @override
  String get dictateLanguage => 'Language';

  @override
  String dictateHeardAs(String language) {
    return 'Heard as $language';
  }

  @override
  String get dictateHeardAsWrong =>
      'Not right? Choose the language and say it again.';

  @override
  String get dictateNothingHeard =>
      'No words came through. Try again, closer to the microphone.';

  @override
  String get dictateUnavailable =>
      'Speaking is not set up on this server. You can still type it.';

  @override
  String get dictateOffline =>
      'We could not reach LifePilot to listen. Speaking needs a connection — you can type it instead.';

  @override
  String get dictateFailed =>
      'Something went wrong while listening. What was heard is still here.';

  @override
  String get dictateMicBlocked =>
      'LifePilot needs the microphone to hear you. Turn it on in Settings.';

  @override
  String get dictateOffsiteNote =>
      'Your voice is sent to the speech service to be turned into words.';

  @override
  String get dictatePreferredLanguage => 'Voice language';

  @override
  String get dictatePreferredLanguageNote =>
      'Which language dictation listens for. You can change it for one recording at a time.';

  @override
  String get noteSpeakTooltip => 'Speak a note';

  @override
  String get noteSpeakTitle => 'Say it';

  @override
  String get noteSpeakHeardMoney =>
      'That sounded like money you spent or received.';

  @override
  String get noteSpeakHeardBudget => 'That sounded like a spending limit.';

  @override
  String get noteSpeakHeardGoal =>
      'That sounded like something you are saving for.';

  @override
  String get noteSpeakHeardQuestion =>
      'That sounded like a question about your records.';

  @override
  String get noteSpeakOpen => 'Open';
}
