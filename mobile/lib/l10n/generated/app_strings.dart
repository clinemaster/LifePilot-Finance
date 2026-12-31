import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_strings_en.dart';
import 'app_strings_sw.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppStrings
/// returned by `AppStrings.of(context)`.
///
/// Applications need to include `AppStrings.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/app_strings.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppStrings.localizationsDelegates,
///   supportedLocales: AppStrings.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppStrings.supportedLocales
/// property.
abstract class AppStrings {
  AppStrings(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppStrings? of(BuildContext context) {
    return Localizations.of<AppStrings>(context, AppStrings);
  }

  static const LocalizationsDelegate<AppStrings> delegate =
      _AppStringsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('sw'),
  ];

  /// No description provided for @organizeMeetings.
  ///
  /// In en, this message translates to:
  /// **'Meetings'**
  String get organizeMeetings;

  /// No description provided for @organizeMeetingsWhy.
  ///
  /// In en, this message translates to:
  /// **'Record a meeting, read what was said, keep what was decided.'**
  String get organizeMeetingsWhy;

  /// No description provided for @meetCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No meetings yet} =1{1 meeting} other{{count} meetings}}'**
  String meetCount(int count);

  /// No description provided for @meetTitle.
  ///
  /// In en, this message translates to:
  /// **'Meetings'**
  String get meetTitle;

  /// No description provided for @meetOneTitle.
  ///
  /// In en, this message translates to:
  /// **'Meeting'**
  String get meetOneTitle;

  /// No description provided for @meetSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search meetings'**
  String get meetSearchHint;

  /// No description provided for @meetStatsTotal.
  ///
  /// In en, this message translates to:
  /// **'Meetings'**
  String get meetStatsTotal;

  /// No description provided for @meetStatsRecorded.
  ///
  /// In en, this message translates to:
  /// **'Recorded'**
  String get meetStatsRecorded;

  /// No description provided for @meetStatsAwaiting.
  ///
  /// In en, this message translates to:
  /// **'To transcribe'**
  String get meetStatsAwaiting;

  /// No description provided for @meetStatsTranscribed.
  ///
  /// In en, this message translates to:
  /// **'Transcribed'**
  String get meetStatsTranscribed;

  /// No description provided for @meetFilterButton.
  ///
  /// In en, this message translates to:
  /// **'Filter'**
  String get meetFilterButton;

  /// No description provided for @meetFilterTitle.
  ///
  /// In en, this message translates to:
  /// **'Narrow the list'**
  String get meetFilterTitle;

  /// No description provided for @meetFilterStatus.
  ///
  /// In en, this message translates to:
  /// **'What state it is in'**
  String get meetFilterStatus;

  /// No description provided for @meetFilterWhen.
  ///
  /// In en, this message translates to:
  /// **'When it happened'**
  String get meetFilterWhen;

  /// No description provided for @meetFilterAnyStatus.
  ///
  /// In en, this message translates to:
  /// **'Any state'**
  String get meetFilterAnyStatus;

  /// No description provided for @meetFilterAnyDate.
  ///
  /// In en, this message translates to:
  /// **'Any date'**
  String get meetFilterAnyDate;

  /// No description provided for @meetFilterClear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get meetFilterClear;

  /// No description provided for @meetFilterWhenNote.
  ///
  /// In en, this message translates to:
  /// **'Dates are when the meeting happened.'**
  String get meetFilterWhenNote;

  /// No description provided for @meetWaitingTitle.
  ///
  /// In en, this message translates to:
  /// **'Waiting to be sent'**
  String get meetWaitingTitle;

  /// No description provided for @meetWaitingCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 meeting waiting to be sent} other{{count} meetings waiting to be sent}}'**
  String meetWaitingCount(int count);

  /// No description provided for @meetWaitingWhy.
  ///
  /// In en, this message translates to:
  /// **'These are kept on this phone, encrypted, until the server has them.'**
  String get meetWaitingWhy;

  /// No description provided for @meetWaitingSending.
  ///
  /// In en, this message translates to:
  /// **'Sending now'**
  String get meetWaitingSending;

  /// No description provided for @meetWaitingQueued.
  ///
  /// In en, this message translates to:
  /// **'Waiting for a connection'**
  String get meetWaitingQueued;

  /// No description provided for @meetWaitingFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not be sent'**
  String get meetWaitingFailed;

  /// No description provided for @meetWaitingAttempts.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Tried once} other{Tried {count} times}}'**
  String meetWaitingAttempts(int count);

  /// No description provided for @meetWaitingRetry.
  ///
  /// In en, this message translates to:
  /// **'Try now'**
  String get meetWaitingRetry;

  /// No description provided for @meetWaitingDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete the recording'**
  String get meetWaitingDelete;

  /// No description provided for @meetWaitingDeleteSure.
  ///
  /// In en, this message translates to:
  /// **'Delete this recording? It is on this phone only, so it cannot be recovered.'**
  String get meetWaitingDeleteSure;

  /// No description provided for @meetWaitingUntitled.
  ///
  /// In en, this message translates to:
  /// **'Untitled meeting'**
  String get meetWaitingUntitled;

  /// No description provided for @meetKeptNotSent.
  ///
  /// In en, this message translates to:
  /// **'Kept on this phone. It will be sent when there is a connection.'**
  String get meetKeptNotSent;

  /// No description provided for @liveLinkOpening.
  ///
  /// In en, this message translates to:
  /// **'Connecting…'**
  String get liveLinkOpening;

  /// No description provided for @liveLinkOpen.
  ///
  /// In en, this message translates to:
  /// **'Connected'**
  String get liveLinkOpen;

  /// No description provided for @liveLinkLost.
  ///
  /// In en, this message translates to:
  /// **'Connection lost'**
  String get liveLinkLost;

  /// No description provided for @livePause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get livePause;

  /// No description provided for @liveResume.
  ///
  /// In en, this message translates to:
  /// **'Resume'**
  String get liveResume;

  /// No description provided for @livePausedNote.
  ///
  /// In en, this message translates to:
  /// **'Paused. Nothing is being sent while this says so.'**
  String get livePausedNote;

  /// No description provided for @transcriptSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search this transcript'**
  String get transcriptSearchHint;

  /// No description provided for @transcriptSearchCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 line matches} other{{count} lines match}}'**
  String transcriptSearchCount(int count);

  /// No description provided for @meetRecordMeeting.
  ///
  /// In en, this message translates to:
  /// **'Record a meeting'**
  String get meetRecordMeeting;

  /// No description provided for @meetBackToRecording.
  ///
  /// In en, this message translates to:
  /// **'Back to the recording'**
  String get meetBackToRecording;

  /// No description provided for @meetNoneYet.
  ///
  /// In en, this message translates to:
  /// **'No meetings yet'**
  String get meetNoneYet;

  /// No description provided for @meetNoneYetWhy.
  ///
  /// In en, this message translates to:
  /// **'Record one and LifePilot can transcribe it and draft the minutes.'**
  String get meetNoneYetWhy;

  /// No description provided for @meetNoneFound.
  ///
  /// In en, this message translates to:
  /// **'No meetings match'**
  String get meetNoneFound;

  /// No description provided for @meetNoneFoundWhy.
  ///
  /// In en, this message translates to:
  /// **'Only the names are searched, not what was said.'**
  String get meetNoneFoundWhy;

  /// No description provided for @meetLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'We could not load your meetings just now.'**
  String get meetLoadFailed;

  /// No description provided for @meetLoadOneFailed.
  ///
  /// In en, this message translates to:
  /// **'We could not load this meeting.'**
  String get meetLoadOneFailed;

  /// No description provided for @meetRecorderTitle.
  ///
  /// In en, this message translates to:
  /// **'Record a meeting'**
  String get meetRecorderTitle;

  /// No description provided for @meetStorageTight.
  ///
  /// In en, this message translates to:
  /// **'Storage is nearly full, so a long meeting may not fit.'**
  String get meetStorageTight;

  /// No description provided for @meetStorageFull.
  ///
  /// In en, this message translates to:
  /// **'There is no space left, so a recording cannot be saved. Remove a recording or a scan first.'**
  String get meetStorageFull;

  /// No description provided for @meetBeforeYouStart.
  ///
  /// In en, this message translates to:
  /// **'Before you start'**
  String get meetBeforeYouStart;

  /// No description provided for @meetBeforeYouStartWhy.
  ///
  /// In en, this message translates to:
  /// **'Recording a meeting means recording the people in it. LifePilot will ask you to confirm that everyone has been told.'**
  String get meetBeforeYouStartWhy;

  /// No description provided for @meetWhatIsItAbout.
  ///
  /// In en, this message translates to:
  /// **'What is it about?'**
  String get meetWhatIsItAbout;

  /// No description provided for @meetTitleHint.
  ///
  /// In en, this message translates to:
  /// **'Board meeting, site visit, NSSF call'**
  String get meetTitleHint;

  /// No description provided for @meetWhichLanguage.
  ///
  /// In en, this message translates to:
  /// **'Which language?'**
  String get meetWhichLanguage;

  /// No description provided for @meetWhichLanguageWhy.
  ///
  /// In en, this message translates to:
  /// **'This is what the transcriber is told. Pick both if the meeting switches.'**
  String get meetWhichLanguageWhy;

  /// No description provided for @meetStartRecording.
  ///
  /// In en, this message translates to:
  /// **'Start recording'**
  String get meetStartRecording;

  /// No description provided for @meetRecordingNow.
  ///
  /// In en, this message translates to:
  /// **'Recording'**
  String get meetRecordingNow;

  /// No description provided for @meetPaused.
  ///
  /// In en, this message translates to:
  /// **'Paused'**
  String get meetPaused;

  /// No description provided for @meetPause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get meetPause;

  /// No description provided for @meetResume.
  ///
  /// In en, this message translates to:
  /// **'Resume'**
  String get meetResume;

  /// No description provided for @meetStopAndSave.
  ///
  /// In en, this message translates to:
  /// **'Stop and save'**
  String get meetStopAndSave;

  /// No description provided for @meetDiscard.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get meetDiscard;

  /// No description provided for @meetDiscardTitle.
  ///
  /// In en, this message translates to:
  /// **'Discard this recording?'**
  String get meetDiscardTitle;

  /// No description provided for @meetDiscardWhy.
  ///
  /// In en, this message translates to:
  /// **'The audio will not be kept and nothing will be saved.'**
  String get meetDiscardWhy;

  /// No description provided for @meetOfNinetyMinutes.
  ///
  /// In en, this message translates to:
  /// **'Up to {count} minutes'**
  String meetOfNinetyMinutes(int count);

  /// No description provided for @meetEveryoneCanSee.
  ///
  /// In en, this message translates to:
  /// **'Keep the phone where everyone can see it is recording.'**
  String get meetEveryoneCanSee;

  /// No description provided for @meetSaving.
  ///
  /// In en, this message translates to:
  /// **'Saving the recording'**
  String get meetSaving;

  /// No description provided for @meetSavingWhy.
  ///
  /// In en, this message translates to:
  /// **'{length} of audio is on its way to LifePilot. Keep the app open.'**
  String meetSavingWhy(String length);

  /// No description provided for @meetSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'The recording did not save'**
  String get meetSaveFailed;

  /// No description provided for @meetSaveFailedWhy.
  ///
  /// In en, this message translates to:
  /// **'We could not reach LifePilot.'**
  String get meetSaveFailedWhy;

  /// No description provided for @meetStillHeld.
  ///
  /// In en, this message translates to:
  /// **'The recording is still here. Closing the app will lose it.'**
  String get meetStillHeld;

  /// No description provided for @meetConsentTitle.
  ///
  /// In en, this message translates to:
  /// **'Has everyone been told?'**
  String get meetConsentTitle;

  /// No description provided for @meetConsentLead.
  ///
  /// In en, this message translates to:
  /// **'Before recording starts, tell the people in the meeting. Here is what happens to it:'**
  String get meetConsentLead;

  /// No description provided for @meetConsentWhat.
  ///
  /// In en, this message translates to:
  /// **'The whole meeting is recorded as audio, from now until you stop.'**
  String get meetConsentWhat;

  /// No description provided for @meetConsentWhere.
  ///
  /// In en, this message translates to:
  /// **'It is uploaded to your LifePilot account and kept there.'**
  String get meetConsentWhere;

  /// No description provided for @meetConsentWho.
  ///
  /// In en, this message translates to:
  /// **'Only you can hear it. Nobody else can open it unless you send it to them.'**
  String get meetConsentWho;

  /// No description provided for @meetConsentDelete.
  ///
  /// In en, this message translates to:
  /// **'You can delete it at any time, and the audio goes with it.'**
  String get meetConsentDelete;

  /// No description provided for @meetConsentAsk.
  ///
  /// In en, this message translates to:
  /// **'Confirm that everyone in the meeting has been told it is being recorded.'**
  String get meetConsentAsk;

  /// No description provided for @meetConsentConfirm.
  ///
  /// In en, this message translates to:
  /// **'Everyone has been told — start recording'**
  String get meetConsentConfirm;

  /// No description provided for @meetConsentRequired.
  ///
  /// In en, this message translates to:
  /// **'Everyone in the meeting has to be told it is being recorded. Confirm you have done that before recording starts.'**
  String get meetConsentRequired;

  /// No description provided for @meetConsentRecordedAt.
  ///
  /// In en, this message translates to:
  /// **'You confirmed everyone was told on {date} at {time}.'**
  String meetConsentRecordedAt(String date, String time);

  /// No description provided for @meetMicDenied.
  ///
  /// In en, this message translates to:
  /// **'LifePilot cannot use the microphone, so it cannot record.'**
  String get meetMicDenied;

  /// No description provided for @meetMicAllow.
  ///
  /// In en, this message translates to:
  /// **'Allow the microphone'**
  String get meetMicAllow;

  /// No description provided for @meetMicBlocked.
  ///
  /// In en, this message translates to:
  /// **'The microphone is blocked for LifePilot. You can allow it in Settings.'**
  String get meetMicBlocked;

  /// No description provided for @meetOpenSettings.
  ///
  /// In en, this message translates to:
  /// **'Open Settings'**
  String get meetOpenSettings;

  /// No description provided for @meetNoMicrophone.
  ///
  /// In en, this message translates to:
  /// **'This phone has no microphone LifePilot can use.'**
  String get meetNoMicrophone;

  /// No description provided for @meetMicUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The microphone could not be started.'**
  String get meetMicUnavailable;

  /// No description provided for @meetNothingRecorded.
  ///
  /// In en, this message translates to:
  /// **'Nothing was recorded.'**
  String get meetNothingRecorded;

  /// No description provided for @meetLanguageEnglish.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get meetLanguageEnglish;

  /// No description provided for @meetLanguageEnglishWhy.
  ///
  /// In en, this message translates to:
  /// **'The whole meeting is in English.'**
  String get meetLanguageEnglishWhy;

  /// No description provided for @meetLanguageSwahili.
  ///
  /// In en, this message translates to:
  /// **'Kiswahili'**
  String get meetLanguageSwahili;

  /// No description provided for @meetLanguageSwahiliWhy.
  ///
  /// In en, this message translates to:
  /// **'The whole meeting is in Kiswahili.'**
  String get meetLanguageSwahiliWhy;

  /// No description provided for @meetLanguageMixed.
  ///
  /// In en, this message translates to:
  /// **'Both'**
  String get meetLanguageMixed;

  /// No description provided for @meetLanguageMixedWhy.
  ///
  /// In en, this message translates to:
  /// **'The meeting moves between Kiswahili and English.'**
  String get meetLanguageMixedWhy;

  /// No description provided for @meetLanguageUnknown.
  ///
  /// In en, this message translates to:
  /// **'Not sure'**
  String get meetLanguageUnknown;

  /// No description provided for @meetLanguageUnknownWhy.
  ///
  /// In en, this message translates to:
  /// **'Let the transcriber work it out.'**
  String get meetLanguageUnknownWhy;

  /// No description provided for @meetLanguageNotRecorded.
  ///
  /// In en, this message translates to:
  /// **'not recorded'**
  String get meetLanguageNotRecorded;

  /// No description provided for @meetRecordedHere.
  ///
  /// In en, this message translates to:
  /// **'Recorded here'**
  String get meetRecordedHere;

  /// No description provided for @meetUploaded.
  ///
  /// In en, this message translates to:
  /// **'Uploaded'**
  String get meetUploaded;

  /// No description provided for @meetNotTranscribed.
  ///
  /// In en, this message translates to:
  /// **'Not transcribed'**
  String get meetNotTranscribed;

  /// No description provided for @meetNotTranscribedYet.
  ///
  /// In en, this message translates to:
  /// **'This meeting has not been transcribed yet.'**
  String get meetNotTranscribedYet;

  /// No description provided for @meetTranscribeWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting to transcribe'**
  String get meetTranscribeWaiting;

  /// No description provided for @meetTranscribeRunning.
  ///
  /// In en, this message translates to:
  /// **'Transcribing'**
  String get meetTranscribeRunning;

  /// No description provided for @meetTranscribed.
  ///
  /// In en, this message translates to:
  /// **'Transcribed'**
  String get meetTranscribed;

  /// No description provided for @meetTranscribeFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not transcribe'**
  String get meetTranscribeFailed;

  /// No description provided for @meetNothingSpoken.
  ///
  /// In en, this message translates to:
  /// **'No speech found'**
  String get meetNothingSpoken;

  /// No description provided for @meetTranscribeWhy.
  ///
  /// In en, this message translates to:
  /// **'LifePilot can write down what was said. It takes a few minutes.'**
  String get meetTranscribeWhy;

  /// No description provided for @meetTranscribeWaitingWhy.
  ///
  /// In en, this message translates to:
  /// **'This takes a few minutes for a long meeting.'**
  String get meetTranscribeWaitingWhy;

  /// No description provided for @meetTranscribeFailedWhy.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Trying again may work.'**
  String get meetTranscribeFailedWhy;

  /// No description provided for @meetNothingSpokenWhy.
  ///
  /// In en, this message translates to:
  /// **'There is no speech in this recording, so there is nothing to write down.'**
  String get meetNothingSpokenWhy;

  /// No description provided for @meetTranscribe.
  ///
  /// In en, this message translates to:
  /// **'Transcribe'**
  String get meetTranscribe;

  /// No description provided for @meetTranscribePending.
  ///
  /// In en, this message translates to:
  /// **'This recording is still being transcribed.'**
  String get meetTranscribePending;

  /// No description provided for @meetTranscribeUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This server cannot transcribe recordings yet.'**
  String get meetTranscribeUnavailable;

  /// No description provided for @meetTranscribeLimit.
  ///
  /// In en, this message translates to:
  /// **'You have transcribed {count} recordings today, which is today\'s limit.'**
  String meetTranscribeLimit(int count);

  /// No description provided for @meetWhatWasSaid.
  ///
  /// In en, this message translates to:
  /// **'What was said'**
  String get meetWhatWasSaid;

  /// No description provided for @meetWhatWasDecided.
  ///
  /// In en, this message translates to:
  /// **'What was decided'**
  String get meetWhatWasDecided;

  /// No description provided for @meetTheAudio.
  ///
  /// In en, this message translates to:
  /// **'The audio'**
  String get meetTheAudio;

  /// No description provided for @meetReadTranscript.
  ///
  /// In en, this message translates to:
  /// **'Read the transcript'**
  String get meetReadTranscript;

  /// No description provided for @meetTranscriptSummary.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 part, in {language}} other{{count} parts, in {language}}}'**
  String meetTranscriptSummary(int count, String language);

  /// No description provided for @meetTranscriptTruncated.
  ///
  /// In en, this message translates to:
  /// **'This transcript was cut short, so the end is missing.'**
  String get meetTranscriptTruncated;

  /// No description provided for @meetAudioStored.
  ///
  /// In en, this message translates to:
  /// **'Audio saved'**
  String get meetAudioStored;

  /// No description provided for @meetAudioSize.
  ///
  /// In en, this message translates to:
  /// **'About {megabytes} MB'**
  String meetAudioSize(int megabytes);

  /// No description provided for @meetGetAudio.
  ///
  /// In en, this message translates to:
  /// **'Get a link'**
  String get meetGetAudio;

  /// No description provided for @meetPlay.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get meetPlay;

  /// No description provided for @meetPlayAgain.
  ///
  /// In en, this message translates to:
  /// **'Play again'**
  String get meetPlayAgain;

  /// No description provided for @meetListen.
  ///
  /// In en, this message translates to:
  /// **'Listen to the recording'**
  String get meetListen;

  /// No description provided for @meetPlayExpired.
  ///
  /// In en, this message translates to:
  /// **'The link to the audio ran out. Please try again.'**
  String get meetPlayExpired;

  /// No description provided for @meetPlayNotStored.
  ///
  /// In en, this message translates to:
  /// **'There is no audio on the server for this meeting.'**
  String get meetPlayNotStored;

  /// No description provided for @meetPlayUnsupported.
  ///
  /// In en, this message translates to:
  /// **'This phone cannot play that recording.'**
  String get meetPlayUnsupported;

  /// No description provided for @meetPlayUnreachable.
  ///
  /// In en, this message translates to:
  /// **'The audio could not be reached. Check your connection.'**
  String get meetPlayUnreachable;

  /// No description provided for @meetPlayFailed.
  ///
  /// In en, this message translates to:
  /// **'The recording could not be played.'**
  String get meetPlayFailed;

  /// No description provided for @meetPlayTapSegment.
  ///
  /// In en, this message translates to:
  /// **'Tap a line to hear it.'**
  String get meetPlayTapSegment;

  /// No description provided for @meetAudioLink.
  ///
  /// In en, this message translates to:
  /// **'A link to the audio'**
  String get meetAudioLink;

  /// No description provided for @meetAudioLinkWhy.
  ///
  /// In en, this message translates to:
  /// **'This link works for a few minutes and only for you.'**
  String get meetAudioLinkWhy;

  /// No description provided for @meetAudioMissing.
  ///
  /// In en, this message translates to:
  /// **'The audio has not arrived'**
  String get meetAudioMissing;

  /// No description provided for @meetAudioMissingWhy.
  ///
  /// In en, this message translates to:
  /// **'Nothing was uploaded for this meeting, so there is nothing to transcribe.'**
  String get meetAudioMissingWhy;

  /// No description provided for @meetAudioAlreadyStored.
  ///
  /// In en, this message translates to:
  /// **'This recording already has audio.'**
  String get meetAudioAlreadyStored;

  /// No description provided for @meetNothingCaptured.
  ///
  /// In en, this message translates to:
  /// **'That was too short to keep — nothing was saved.'**
  String get meetNothingCaptured;

  /// No description provided for @meetUploadFailed.
  ///
  /// In en, this message translates to:
  /// **'The audio could not be uploaded.'**
  String get meetUploadFailed;

  /// No description provided for @meetTooLong.
  ///
  /// In en, this message translates to:
  /// **'A recording can be {count} minutes at most.'**
  String meetTooLong(int count);

  /// No description provided for @meetAudioTooBig.
  ///
  /// In en, this message translates to:
  /// **'A recording can be {megabytes} MB at most.'**
  String meetAudioTooBig(int megabytes);

  /// No description provided for @meetNotAudio.
  ///
  /// In en, this message translates to:
  /// **'A recording has to be audio. {kind} is not.'**
  String meetNotAudio(String kind);

  /// No description provided for @meetTooManyRecordings.
  ///
  /// In en, this message translates to:
  /// **'You already have {count} recordings, which is the limit.'**
  String meetTooManyRecordings(int count);

  /// No description provided for @meetRecordingMissing.
  ///
  /// In en, this message translates to:
  /// **'That recording is not in your account.'**
  String get meetRecordingMissing;

  /// No description provided for @meetLengthHours.
  ///
  /// In en, this message translates to:
  /// **'{hours} h {minutes}'**
  String meetLengthHours(int hours, int minutes);

  /// No description provided for @meetLengthMinutes.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 min} other{{count} min}}'**
  String meetLengthMinutes(int count);

  /// No description provided for @meetLengthSeconds.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 sec} other{{count} sec}}'**
  String meetLengthSeconds(int count);

  /// No description provided for @meetTranscript.
  ///
  /// In en, this message translates to:
  /// **'Transcript'**
  String get meetTranscript;

  /// No description provided for @meetNoTranscript.
  ///
  /// In en, this message translates to:
  /// **'No transcript'**
  String get meetNoTranscript;

  /// No description provided for @meetTranscriptLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'We could not load the transcript.'**
  String get meetTranscriptLoadFailed;

  /// No description provided for @meetTapToCorrect.
  ///
  /// In en, this message translates to:
  /// **'Tap any part to correct what it says.'**
  String get meetTapToCorrect;

  /// No description provided for @meetCorrectThis.
  ///
  /// In en, this message translates to:
  /// **'What was said'**
  String get meetCorrectThis;

  /// No description provided for @meetEdited.
  ///
  /// In en, this message translates to:
  /// **'edited'**
  String get meetEdited;

  /// No description provided for @meetMoreOfTranscript.
  ///
  /// In en, this message translates to:
  /// **'Show more'**
  String get meetMoreOfTranscript;

  /// No description provided for @meetSegmentEmpty.
  ///
  /// In en, this message translates to:
  /// **'A part of a transcript cannot be left empty.'**
  String get meetSegmentEmpty;

  /// No description provided for @meetSegmentTooLong.
  ///
  /// In en, this message translates to:
  /// **'One part can be {count} characters at most.'**
  String meetSegmentTooLong(int count);

  /// No description provided for @meetTranscriptMissing.
  ///
  /// In en, this message translates to:
  /// **'That transcript is not in your account.'**
  String get meetTranscriptMissing;

  /// No description provided for @meetSegmentMissing.
  ///
  /// In en, this message translates to:
  /// **'That part of the transcript does not exist.'**
  String get meetSegmentMissing;

  /// No description provided for @meetMinutes.
  ///
  /// In en, this message translates to:
  /// **'Minutes'**
  String get meetMinutes;

  /// No description provided for @meetMinutesLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'We could not load the minutes.'**
  String get meetMinutesLoadFailed;

  /// No description provided for @meetNoMinutesYet.
  ///
  /// In en, this message translates to:
  /// **'No minutes yet'**
  String get meetNoMinutesYet;

  /// No description provided for @meetNoMinutesDrafted.
  ///
  /// In en, this message translates to:
  /// **'No minutes have been drafted for this recording yet.'**
  String get meetNoMinutesDrafted;

  /// No description provided for @meetDraftWhy.
  ///
  /// In en, this message translates to:
  /// **'LifePilot can pick out the decisions, the actions and the open questions, and show you where each one was said.'**
  String get meetDraftWhy;

  /// No description provided for @meetDraftMinutes.
  ///
  /// In en, this message translates to:
  /// **'Draft the minutes'**
  String get meetDraftMinutes;

  /// No description provided for @meetOpenMinutes.
  ///
  /// In en, this message translates to:
  /// **'Open the minutes'**
  String get meetOpenMinutes;

  /// No description provided for @meetDrafting.
  ///
  /// In en, this message translates to:
  /// **'Drafting the minutes'**
  String get meetDrafting;

  /// No description provided for @meetDraftingWhy.
  ///
  /// In en, this message translates to:
  /// **'This takes a moment.'**
  String get meetDraftingWhy;

  /// No description provided for @meetNeedsTranscriptFirst.
  ///
  /// In en, this message translates to:
  /// **'Transcribe the recording first — the minutes come from the transcript.'**
  String get meetNeedsTranscriptFirst;

  /// No description provided for @meetNeedsTranscriptTitle.
  ///
  /// In en, this message translates to:
  /// **'Transcribe it first'**
  String get meetNeedsTranscriptTitle;

  /// No description provided for @meetOpenRecording.
  ///
  /// In en, this message translates to:
  /// **'Back to the meeting'**
  String get meetOpenRecording;

  /// No description provided for @meetNothingToDraft.
  ///
  /// In en, this message translates to:
  /// **'Nothing in this recording reads as a decision or an action.'**
  String get meetNothingToDraft;

  /// No description provided for @meetMinutesLimit.
  ///
  /// In en, this message translates to:
  /// **'You have drafted minutes for {count} recordings today, which is today\'s limit.'**
  String meetMinutesLimit(int count);

  /// No description provided for @meetMinutesMissing.
  ///
  /// In en, this message translates to:
  /// **'Those minutes are not in your account.'**
  String get meetMinutesMissing;

  /// No description provided for @meetDraftTitle.
  ///
  /// In en, this message translates to:
  /// **'A draft'**
  String get meetDraftTitle;

  /// No description provided for @meetDraftNote.
  ///
  /// In en, this message translates to:
  /// **'LifePilot picked these out of the transcript. Read them, fix what is wrong, and add anything it missed to the summary.'**
  String get meetDraftNote;

  /// No description provided for @meetSummary.
  ///
  /// In en, this message translates to:
  /// **'Summary'**
  String get meetSummary;

  /// No description provided for @meetSummaryLabel.
  ///
  /// In en, this message translates to:
  /// **'What was this meeting about?'**
  String get meetSummaryLabel;

  /// No description provided for @meetSummaryHint.
  ///
  /// In en, this message translates to:
  /// **'In your own words'**
  String get meetSummaryHint;

  /// No description provided for @meetSummarySaved.
  ///
  /// In en, this message translates to:
  /// **'Summary saved'**
  String get meetSummarySaved;

  /// No description provided for @meetNoSummary.
  ///
  /// In en, this message translates to:
  /// **'No summary was written.'**
  String get meetNoSummary;

  /// No description provided for @meetKindDecision.
  ///
  /// In en, this message translates to:
  /// **'Decision'**
  String get meetKindDecision;

  /// No description provided for @meetKindTopic.
  ///
  /// In en, this message translates to:
  /// **'Topic'**
  String get meetKindTopic;

  /// No description provided for @meetKindPoint.
  ///
  /// In en, this message translates to:
  /// **'Point'**
  String get meetKindPoint;

  /// No description provided for @meetReviewPending.
  ///
  /// In en, this message translates to:
  /// **'Not checked'**
  String get meetReviewPending;

  /// No description provided for @meetReviewConfirmed.
  ///
  /// In en, this message translates to:
  /// **'Confirmed'**
  String get meetReviewConfirmed;

  /// No description provided for @meetReviewRejected.
  ///
  /// In en, this message translates to:
  /// **'Rejected'**
  String get meetReviewRejected;

  /// No description provided for @meetPriorityLow.
  ///
  /// In en, this message translates to:
  /// **'Low'**
  String get meetPriorityLow;

  /// No description provided for @meetPriorityNormal.
  ///
  /// In en, this message translates to:
  /// **'Normal'**
  String get meetPriorityNormal;

  /// No description provided for @meetPriorityHigh.
  ///
  /// In en, this message translates to:
  /// **'High'**
  String get meetPriorityHigh;

  /// No description provided for @meetPriority.
  ///
  /// In en, this message translates to:
  /// **'Priority'**
  String get meetPriority;

  /// No description provided for @meetTopics.
  ///
  /// In en, this message translates to:
  /// **'Topics discussed'**
  String get meetTopics;

  /// No description provided for @meetPoints.
  ///
  /// In en, this message translates to:
  /// **'Important points'**
  String get meetPoints;

  /// No description provided for @meetKindAction.
  ///
  /// In en, this message translates to:
  /// **'Action'**
  String get meetKindAction;

  /// No description provided for @meetKindRisk.
  ///
  /// In en, this message translates to:
  /// **'Open question'**
  String get meetKindRisk;

  /// No description provided for @meetDecisions.
  ///
  /// In en, this message translates to:
  /// **'Decisions'**
  String get meetDecisions;

  /// No description provided for @meetActions.
  ///
  /// In en, this message translates to:
  /// **'Action items'**
  String get meetActions;

  /// No description provided for @meetRisks.
  ///
  /// In en, this message translates to:
  /// **'Open questions'**
  String get meetRisks;

  /// No description provided for @meetStateOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get meetStateOpen;

  /// No description provided for @meetStateDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get meetStateDone;

  /// No description provided for @meetStateDropped.
  ///
  /// In en, this message translates to:
  /// **'Dropped'**
  String get meetStateDropped;

  /// No description provided for @meetItemText.
  ///
  /// In en, this message translates to:
  /// **'What it says'**
  String get meetItemText;

  /// No description provided for @meetWho.
  ///
  /// In en, this message translates to:
  /// **'Who'**
  String get meetWho;

  /// No description provided for @meetWhoWhy.
  ///
  /// In en, this message translates to:
  /// **'A name as it was said in the meeting. LifePilot does not look it up.'**
  String get meetWhoWhy;

  /// No description provided for @meetWhoIs.
  ///
  /// In en, this message translates to:
  /// **'Who: {name}'**
  String meetWhoIs(String name);

  /// No description provided for @meetDueBy.
  ///
  /// In en, this message translates to:
  /// **'By {date}'**
  String meetDueBy(String date);

  /// No description provided for @meetItemEmpty.
  ///
  /// In en, this message translates to:
  /// **'An item cannot be left empty.'**
  String get meetItemEmpty;

  /// No description provided for @meetItemTooLong.
  ///
  /// In en, this message translates to:
  /// **'One item can be {count} characters at most.'**
  String meetItemTooLong(int count);

  /// No description provided for @meetItemMissing.
  ///
  /// In en, this message translates to:
  /// **'That item is not in these minutes.'**
  String get meetItemMissing;

  /// No description provided for @meetNoItems.
  ///
  /// In en, this message translates to:
  /// **'Nothing was picked out of this transcript.'**
  String get meetNoItems;

  /// No description provided for @meetMinutesSummary.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No items} =1{1 item} other{{count} items}}'**
  String meetMinutesSummary(int count);

  /// No description provided for @meetMinutesApproved.
  ///
  /// In en, this message translates to:
  /// **'Approved'**
  String get meetMinutesApproved;

  /// No description provided for @meetMinutesDraftWithOpen.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Draft} =1{Draft · 1 open} other{Draft · {count} open}}'**
  String meetMinutesDraftWithOpen(int count);

  /// No description provided for @meetReviewDraft.
  ///
  /// In en, this message translates to:
  /// **'Review the draft'**
  String get meetReviewDraft;

  /// No description provided for @meetReadApproved.
  ///
  /// In en, this message translates to:
  /// **'Read the minutes'**
  String get meetReadApproved;

  /// No description provided for @meetApprove.
  ///
  /// In en, this message translates to:
  /// **'Approve'**
  String get meetApprove;

  /// No description provided for @meetApproveTitle.
  ///
  /// In en, this message translates to:
  /// **'Approve these minutes?'**
  String get meetApproveTitle;

  /// No description provided for @meetApproveWhy.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{The 1 item and your summary will be saved to your notes, and these minutes can no longer be changed.} other{The {count} items and your summary will be saved to your notes, and these minutes can no longer be changed.}}'**
  String meetApproveWhy(int count);

  /// No description provided for @meetApproved.
  ///
  /// In en, this message translates to:
  /// **'Approved'**
  String get meetApproved;

  /// No description provided for @meetApprovedOn.
  ///
  /// In en, this message translates to:
  /// **'Approved on {date}'**
  String meetApprovedOn(String date);

  /// No description provided for @meetApproveFailed.
  ///
  /// In en, this message translates to:
  /// **'We could not approve these minutes.'**
  String get meetApproveFailed;

  /// No description provided for @meetAlreadyApproved.
  ///
  /// In en, this message translates to:
  /// **'These minutes have already been approved and cannot be changed.'**
  String get meetAlreadyApproved;

  /// No description provided for @meetOpenNote.
  ///
  /// In en, this message translates to:
  /// **'Open in Notes'**
  String get meetOpenNote;

  /// No description provided for @meetExport.
  ///
  /// In en, this message translates to:
  /// **'Export'**
  String get meetExport;

  /// No description provided for @meetExportFormat.
  ///
  /// In en, this message translates to:
  /// **'As'**
  String get meetExportFormat;

  /// No description provided for @meetExportMarkdown.
  ///
  /// In en, this message translates to:
  /// **'Markdown'**
  String get meetExportMarkdown;

  /// No description provided for @meetExportText.
  ///
  /// In en, this message translates to:
  /// **'Plain text'**
  String get meetExportText;

  /// No description provided for @meetIncludeTranscript.
  ///
  /// In en, this message translates to:
  /// **'Include the whole transcript'**
  String get meetIncludeTranscript;

  /// No description provided for @meetIncludeTranscriptWhy.
  ///
  /// In en, this message translates to:
  /// **'Off by default: an export is easy to forward, and a transcript holds everything everyone said.'**
  String get meetIncludeTranscriptWhy;

  /// No description provided for @meetExportReady.
  ///
  /// In en, this message translates to:
  /// **'Here is the record of the meeting.'**
  String get meetExportReady;

  /// No description provided for @meetExportCopyWhy.
  ///
  /// In en, this message translates to:
  /// **'Press and hold to select and copy.'**
  String get meetExportCopyWhy;

  /// No description provided for @meetExportFailed.
  ///
  /// In en, this message translates to:
  /// **'We could not build the export.'**
  String get meetExportFailed;

  /// No description provided for @meetHeld.
  ///
  /// In en, this message translates to:
  /// **'Held'**
  String get meetHeld;

  /// No description provided for @meetNothingDrafted.
  ///
  /// In en, this message translates to:
  /// **'Nothing was drafted from this recording yet.'**
  String get meetNothingDrafted;

  /// No description provided for @meetRename.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get meetRename;

  /// No description provided for @meetChangeLanguage.
  ///
  /// In en, this message translates to:
  /// **'Change the language'**
  String get meetChangeLanguage;

  /// No description provided for @meetChangeLanguageWhy.
  ///
  /// In en, this message translates to:
  /// **'This is what the next transcription is told. Change it and transcribe again if the words came back wrong.'**
  String get meetChangeLanguageWhy;

  /// No description provided for @meetDeleteRecording.
  ///
  /// In en, this message translates to:
  /// **'Delete the recording'**
  String get meetDeleteRecording;

  /// No description provided for @meetDeleteWhy.
  ///
  /// In en, this message translates to:
  /// **'The meeting, its transcript and its minutes go to the bin. The audio is deleted with them.'**
  String get meetDeleteWhy;

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'LifePilot Finance'**
  String get appTitle;

  /// The product tagline, shown on the welcome screen.
  ///
  /// In en, this message translates to:
  /// **'Your money, made simple'**
  String get appTagline;

  /// No description provided for @actionSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get actionSave;

  /// No description provided for @actionCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get actionCancel;

  /// No description provided for @actionDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get actionDone;

  /// No description provided for @actionRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get actionRetry;

  /// No description provided for @actionClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get actionClose;

  /// No description provided for @actionSaveChanges.
  ///
  /// In en, this message translates to:
  /// **'Save changes'**
  String get actionSaveChanges;

  /// No description provided for @actionConfirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get actionConfirm;

  /// No description provided for @actionGotIt.
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get actionGotIt;

  /// No description provided for @actionDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get actionDelete;

  /// No description provided for @actionEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get actionEdit;

  /// No description provided for @actionBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get actionBack;

  /// No description provided for @actionContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get actionContinue;

  /// No description provided for @actionClear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get actionClear;

  /// Announced to a screen reader while something is loading.
  ///
  /// In en, this message translates to:
  /// **'Loading'**
  String get stateLoading;

  /// Heading above a failure the user can retry.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong'**
  String get stateErrorTitle;

  /// Screen-reader hint on a button that is mid-action.
  ///
  /// In en, this message translates to:
  /// **'Working'**
  String get stateWorking;

  /// Button that swaps a chart for the numbers behind it.
  ///
  /// In en, this message translates to:
  /// **'Table'**
  String get chartShowTable;

  /// Button that swaps the table back for the chart.
  ///
  /// In en, this message translates to:
  /// **'Chart'**
  String get chartShowChart;

  /// No description provided for @chartShowTableHint.
  ///
  /// In en, this message translates to:
  /// **'Show values as a table'**
  String get chartShowTableHint;

  /// No description provided for @chartShowChartHint.
  ///
  /// In en, this message translates to:
  /// **'Show chart instead of table'**
  String get chartShowChartHint;

  /// No description provided for @searchHint.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get searchHint;

  /// No description provided for @searchClear.
  ///
  /// In en, this message translates to:
  /// **'Clear search'**
  String get searchClear;

  /// No description provided for @datePickHint.
  ///
  /// In en, this message translates to:
  /// **'Select a date'**
  String get datePickHint;

  /// No description provided for @currencyLabel.
  ///
  /// In en, this message translates to:
  /// **'Currency'**
  String get currencyLabel;

  /// No description provided for @currencyNameTZS.
  ///
  /// In en, this message translates to:
  /// **'Tanzanian Shilling'**
  String get currencyNameTZS;

  /// No description provided for @currencyNameKES.
  ///
  /// In en, this message translates to:
  /// **'Kenyan Shilling'**
  String get currencyNameKES;

  /// No description provided for @currencyNameUSD.
  ///
  /// In en, this message translates to:
  /// **'US Dollar'**
  String get currencyNameUSD;

  /// No description provided for @currencyNameEUR.
  ///
  /// In en, this message translates to:
  /// **'Euro'**
  String get currencyNameEUR;

  /// No description provided for @currencyNameGBP.
  ///
  /// In en, this message translates to:
  /// **'British Pound'**
  String get currencyNameGBP;

  /// A budget with room left in it.
  ///
  /// In en, this message translates to:
  /// **'On track'**
  String get budgetStatusOnTrack;

  /// A budget most of the way used.
  ///
  /// In en, this message translates to:
  /// **'Close to limit'**
  String get budgetStatusCloseToLimit;

  /// A budget that has been exceeded.
  ///
  /// In en, this message translates to:
  /// **'Over budget'**
  String get budgetStatusOverBudget;

  /// No description provided for @navHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get navHome;

  /// No description provided for @navActivity.
  ///
  /// In en, this message translates to:
  /// **'Activity'**
  String get navActivity;

  /// No description provided for @navBudgets.
  ///
  /// In en, this message translates to:
  /// **'Budgets'**
  String get navBudgets;

  /// No description provided for @navGoals.
  ///
  /// In en, this message translates to:
  /// **'Goals'**
  String get navGoals;

  /// No description provided for @navAssistant.
  ///
  /// In en, this message translates to:
  /// **'Assistant'**
  String get navAssistant;

  /// Screen-reader description of a budget card. The figures are already formatted by the money layer.
  ///
  /// In en, this message translates to:
  /// **'{category} budget. {spent} spent of {limit}. {percent} percent used. {status}.'**
  String a11yBudgetCard(
    String category,
    String spent,
    String limit,
    int percent,
    String status,
  );

  /// No description provided for @a11yBudgetUsed.
  ///
  /// In en, this message translates to:
  /// **'{category} budget used'**
  String a11yBudgetUsed(String category);

  /// Tail of a screen-reader description when a budget still has room.
  ///
  /// In en, this message translates to:
  /// **'{amount} remaining.'**
  String a11yAmountRemaining(String amount);

  /// Tail of a screen-reader description when a budget has been exceeded.
  ///
  /// In en, this message translates to:
  /// **'{amount} over.'**
  String a11yAmountOver(String amount);

  /// Group heading or row label for a date that is today.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get dateToday;

  /// No description provided for @dateYesterday.
  ///
  /// In en, this message translates to:
  /// **'Yesterday'**
  String get dateYesterday;

  /// Filter chip when no date range has been chosen.
  ///
  /// In en, this message translates to:
  /// **'Any date'**
  String get dateAny;

  /// Filter chip with an open end.
  ///
  /// In en, this message translates to:
  /// **'From {date}'**
  String dateFrom(String date);

  /// Filter chip with an open start.
  ///
  /// In en, this message translates to:
  /// **'Until {date}'**
  String dateUntil(String date);

  /// No description provided for @greetingMorning.
  ///
  /// In en, this message translates to:
  /// **'Good morning'**
  String get greetingMorning;

  /// No description provided for @greetingAfternoon.
  ///
  /// In en, this message translates to:
  /// **'Good afternoon'**
  String get greetingAfternoon;

  /// No description provided for @greetingEvening.
  ///
  /// In en, this message translates to:
  /// **'Good evening'**
  String get greetingEvening;

  /// Stands in for a first name when the profile has none. English 'Good morning, there'; Kiswahili uses 'rafiki' (friend), which reads naturally where a bare pronoun would not.
  ///
  /// In en, this message translates to:
  /// **'there'**
  String get greetingNameFallback;

  /// The dashboard greeting. A wave emoji is appended by the widget.
  ///
  /// In en, this message translates to:
  /// **'{greeting}, {name}'**
  String greetingLine(String greeting, String name);

  /// No description provided for @dashboardSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Here\'s your financial overview.'**
  String get dashboardSubtitle;

  /// No description provided for @periodThisMonth.
  ///
  /// In en, this message translates to:
  /// **'This month'**
  String get periodThisMonth;

  /// No description provided for @periodThisYear.
  ///
  /// In en, this message translates to:
  /// **'This year'**
  String get periodThisYear;

  /// No description provided for @periodCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom'**
  String get periodCustom;

  /// No description provided for @periodCustomRange.
  ///
  /// In en, this message translates to:
  /// **'Custom range'**
  String get periodCustomRange;

  /// No description provided for @navReports.
  ///
  /// In en, this message translates to:
  /// **'Reports'**
  String get navReports;

  /// No description provided for @navNotifications.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get navNotifications;

  /// Tooltip on the bell when something is waiting.
  ///
  /// In en, this message translates to:
  /// **'Notifications, {count} unread'**
  String navNotificationsUnread(int count);

  /// No description provided for @navProfileAndSettings.
  ///
  /// In en, this message translates to:
  /// **'Profile and settings'**
  String get navProfileAndSettings;

  /// No description provided for @dashNetThisMonth.
  ///
  /// In en, this message translates to:
  /// **'Net this month'**
  String get dashNetThisMonth;

  /// No description provided for @dashNetThisYear.
  ///
  /// In en, this message translates to:
  /// **'Net this year'**
  String get dashNetThisYear;

  /// No description provided for @dashNetThisPeriod.
  ///
  /// In en, this message translates to:
  /// **'Net this period'**
  String get dashNetThisPeriod;

  /// No description provided for @dashHideAmounts.
  ///
  /// In en, this message translates to:
  /// **'Hide amounts'**
  String get dashHideAmounts;

  /// No description provided for @dashRevealAmounts.
  ///
  /// In en, this message translates to:
  /// **'Show amounts'**
  String get dashRevealAmounts;

  /// No description provided for @dashAmountsHidden.
  ///
  /// In en, this message translates to:
  /// **'••••••'**
  String get dashAmountsHidden;

  /// Keeps the headline honest: the app knows what was recorded, not what is in a bank account.
  ///
  /// In en, this message translates to:
  /// **'Income minus expenses · not an account balance'**
  String get dashNetCaption;

  /// No description provided for @dashMoneyIn.
  ///
  /// In en, this message translates to:
  /// **'Money in'**
  String get dashMoneyIn;

  /// No description provided for @dashMoneyOut.
  ///
  /// In en, this message translates to:
  /// **'Money out'**
  String get dashMoneyOut;

  /// Screen-reader label for the period chips.
  ///
  /// In en, this message translates to:
  /// **'Summary period'**
  String get dashSummaryPeriod;

  /// Title of the date-range picker.
  ///
  /// In en, this message translates to:
  /// **'Select a period'**
  String get dashPickPeriod;

  /// No description provided for @dashAddExpense.
  ///
  /// In en, this message translates to:
  /// **'Add expense'**
  String get dashAddExpense;

  /// No description provided for @dashAddIncome.
  ///
  /// In en, this message translates to:
  /// **'Add income'**
  String get dashAddIncome;

  /// No description provided for @dashEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Your money journey starts here.'**
  String get dashEmptyTitle;

  /// No description provided for @dashEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Record your first income or expense to see your financial overview.'**
  String get dashEmptyBody;

  /// No description provided for @dashEmptyPrimary.
  ///
  /// In en, this message translates to:
  /// **'Add your first expense'**
  String get dashEmptyPrimary;

  /// No description provided for @dashEmptySecondary.
  ///
  /// In en, this message translates to:
  /// **'Add income instead'**
  String get dashEmptySecondary;

  /// No description provided for @dashRecentTitle.
  ///
  /// In en, this message translates to:
  /// **'Recent activity'**
  String get dashRecentTitle;

  /// No description provided for @dashViewAll.
  ///
  /// In en, this message translates to:
  /// **'View all'**
  String get dashViewAll;

  /// No description provided for @dashNothingRecorded.
  ///
  /// In en, this message translates to:
  /// **'Nothing recorded yet.'**
  String get dashNothingRecorded;

  /// No description provided for @dashTrendTitle.
  ///
  /// In en, this message translates to:
  /// **'Income and spending'**
  String get dashTrendTitle;

  /// No description provided for @dashSeriesIncome.
  ///
  /// In en, this message translates to:
  /// **'Income'**
  String get dashSeriesIncome;

  /// No description provided for @dashSeriesSpending.
  ///
  /// In en, this message translates to:
  /// **'Spending'**
  String get dashSeriesSpending;

  /// Screen-reader description of the trend chart. The amounts arrive already formatted.
  ///
  /// In en, this message translates to:
  /// **'Income and spending for {period}. Income {income}, spending {spending}.'**
  String dashTrendSemantics(String period, String income, String spending);

  /// Column heading in the table behind the trend chart.
  ///
  /// In en, this message translates to:
  /// **'Period'**
  String get dashTablePeriod;

  /// Column heading for income in the table behind a chart. The Kiswahili is the full word: 'Ndani' means inside, which is not what a money column says.
  ///
  /// In en, this message translates to:
  /// **'In'**
  String get dashTableIn;

  /// Column heading for spending in the table behind a chart.
  ///
  /// In en, this message translates to:
  /// **'Out'**
  String get dashTableOut;

  /// No description provided for @dashBudgetTitle.
  ///
  /// In en, this message translates to:
  /// **'Budget'**
  String get dashBudgetTitle;

  /// No description provided for @dashNoBudgetTitle.
  ///
  /// In en, this message translates to:
  /// **'No budget set'**
  String get dashNoBudgetTitle;

  /// No description provided for @dashNoBudgetBody.
  ///
  /// In en, this message translates to:
  /// **'Set a monthly limit and this card will show how much of it is left.'**
  String get dashNoBudgetBody;

  /// No description provided for @dashMonthlyBudget.
  ///
  /// In en, this message translates to:
  /// **'Monthly budget'**
  String get dashMonthlyBudget;

  /// Caption under a spent figure, naming the limit it counts against.
  ///
  /// In en, this message translates to:
  /// **'of {amount}'**
  String dashOfAmount(String amount);

  /// No description provided for @dashAmountOver.
  ///
  /// In en, this message translates to:
  /// **'{amount} over'**
  String dashAmountOver(String amount);

  /// No description provided for @dashAmountLeft.
  ///
  /// In en, this message translates to:
  /// **'{amount} left'**
  String dashAmountLeft(String amount);

  /// No description provided for @budgetPercentUsed.
  ///
  /// In en, this message translates to:
  /// **'{percent}% used'**
  String budgetPercentUsed(String percent);

  /// How many category budgets roll into the dashboard figure.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Across 1 category} other{Across {count} categories}}'**
  String dashAcrossCategories(int count);

  /// No description provided for @a11ySpentOf.
  ///
  /// In en, this message translates to:
  /// **'{spent} spent of {limit}'**
  String a11ySpentOf(String spent, String limit);

  /// No description provided for @a11yAmountIn.
  ///
  /// In en, this message translates to:
  /// **'{label} in {currency}'**
  String a11yAmountIn(String label, String currency);

  /// No description provided for @dashSavingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Savings goals'**
  String get dashSavingsTitle;

  /// No description provided for @dashNoGoalsTitle.
  ///
  /// In en, this message translates to:
  /// **'No goals yet'**
  String get dashNoGoalsTitle;

  /// No description provided for @dashNoGoalsBody.
  ///
  /// In en, this message translates to:
  /// **'Name something you are saving for and track it here.'**
  String get dashNoGoalsBody;

  /// No description provided for @dashSetAside.
  ///
  /// In en, this message translates to:
  /// **'Set aside'**
  String get dashSetAside;

  /// No description provided for @dashGoalCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 goal} other{{count} goals}}'**
  String dashGoalCount(int count);

  /// No description provided for @dashOfTarget.
  ///
  /// In en, this message translates to:
  /// **'of {amount} target'**
  String dashOfTarget(String amount);

  /// No description provided for @a11yGoalProgress.
  ///
  /// In en, this message translates to:
  /// **'{name}: {saved} saved of {target}'**
  String a11yGoalProgress(String name, String saved, String target);

  /// No description provided for @a11yPercent.
  ///
  /// In en, this message translates to:
  /// **'{percent} percent'**
  String a11yPercent(String percent);

  /// No description provided for @a11yGoalRow.
  ///
  /// In en, this message translates to:
  /// **'{name}, {saved} of {target}, {status}'**
  String a11yGoalRow(String name, String saved, String target, String status);

  /// No description provided for @a11ySavedOf.
  ///
  /// In en, this message translates to:
  /// **'{saved} saved of {target}'**
  String a11ySavedOf(String saved, String target);

  /// No description provided for @dashSavedOf.
  ///
  /// In en, this message translates to:
  /// **'{saved} of {target}'**
  String dashSavedOf(String saved, String target);

  /// No description provided for @goalTimingDatePassed.
  ///
  /// In en, this message translates to:
  /// **'Date passed'**
  String get goalTimingDatePassed;

  /// No description provided for @goalTimingTomorrow.
  ///
  /// In en, this message translates to:
  /// **'Tomorrow'**
  String get goalTimingTomorrow;

  /// No description provided for @goalTimingDays.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 day to go} other{{count} days to go}}'**
  String goalTimingDays(int count);

  /// No description provided for @reportsDayCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 day} other{{count} days}}'**
  String reportsDayCount(int count);

  /// No description provided for @goalTimingAboutAMonth.
  ///
  /// In en, this message translates to:
  /// **'About a month to go'**
  String get goalTimingAboutAMonth;

  /// No description provided for @goalTimingMonths.
  ///
  /// In en, this message translates to:
  /// **'{count} months to go'**
  String goalTimingMonths(int count);

  /// No description provided for @goalTimingAboutAYear.
  ///
  /// In en, this message translates to:
  /// **'About a year to go'**
  String get goalTimingAboutAYear;

  /// No description provided for @goalTimingYears.
  ///
  /// In en, this message translates to:
  /// **'{count} years to go'**
  String goalTimingYears(int count);

  /// Month and year of a goal's target date, already formatted.
  ///
  /// In en, this message translates to:
  /// **'Target: {month}'**
  String goalTimingTarget(String month);

  /// The month a goal was created, already formatted.
  ///
  /// In en, this message translates to:
  /// **'Started in {month}'**
  String goalTimingStarted(String month);

  /// Spending category. Everyday words, not accounting ones.
  ///
  /// In en, this message translates to:
  /// **'Food'**
  String get categoryFood;

  /// No description provided for @categoryMore.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get categoryMore;

  /// No description provided for @categoryAllTitle.
  ///
  /// In en, this message translates to:
  /// **'All categories'**
  String get categoryAllTitle;

  /// No description provided for @categoriesTitle.
  ///
  /// In en, this message translates to:
  /// **'My categories'**
  String get categoriesTitle;

  /// No description provided for @categoriesAdd.
  ///
  /// In en, this message translates to:
  /// **'Add a category'**
  String get categoriesAdd;

  /// No description provided for @categoriesRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get categoriesRemove;

  /// No description provided for @categoriesName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get categoriesName;

  /// No description provided for @categoriesNameHint.
  ///
  /// In en, this message translates to:
  /// **'Shule, Mradi, Kilimo'**
  String get categoriesNameHint;

  /// No description provided for @categoriesWhy.
  ///
  /// In en, this message translates to:
  /// **'Your own categories appear in every picker, beside the ones LifePilot ships.'**
  String get categoriesWhy;

  /// No description provided for @categoriesEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No categories of your own'**
  String get categoriesEmptyTitle;

  /// No description provided for @categoriesEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'LifePilot ships thirty-five. Add your own for anything they do not cover.'**
  String get categoriesEmptyBody;

  /// No description provided for @categoriesMoveTitle.
  ///
  /// In en, this message translates to:
  /// **'Move these records'**
  String get categoriesMoveTitle;

  /// No description provided for @categoriesRemoved.
  ///
  /// In en, this message translates to:
  /// **'{label} removed'**
  String categoriesRemoved(String label);

  /// No description provided for @categoriesRefiled.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 record moved, and {label} removed} other{{count} records moved, and {label} removed}}'**
  String categoriesRefiled(int count, String label);

  /// No description provided for @categoryClothing.
  ///
  /// In en, this message translates to:
  /// **'Clothing'**
  String get categoryClothing;

  /// No description provided for @categorySubscriptions.
  ///
  /// In en, this message translates to:
  /// **'Subscriptions'**
  String get categorySubscriptions;

  /// No description provided for @categoryTravel.
  ///
  /// In en, this message translates to:
  /// **'Travel'**
  String get categoryTravel;

  /// No description provided for @categoryUtilities.
  ///
  /// In en, this message translates to:
  /// **'Power and water'**
  String get categoryUtilities;

  /// No description provided for @categoryInternet.
  ///
  /// In en, this message translates to:
  /// **'Internet'**
  String get categoryInternet;

  /// No description provided for @categoryHousehold.
  ///
  /// In en, this message translates to:
  /// **'Repairs'**
  String get categoryHousehold;

  /// No description provided for @categoryFamily.
  ///
  /// In en, this message translates to:
  /// **'Family'**
  String get categoryFamily;

  /// No description provided for @categoryReligious.
  ///
  /// In en, this message translates to:
  /// **'Giving'**
  String get categoryReligious;

  /// No description provided for @categoryLoans.
  ///
  /// In en, this message translates to:
  /// **'Loans'**
  String get categoryLoans;

  /// No description provided for @categoryInsurance.
  ///
  /// In en, this message translates to:
  /// **'Insurance'**
  String get categoryInsurance;

  /// No description provided for @categoryTaxes.
  ///
  /// In en, this message translates to:
  /// **'Taxes'**
  String get categoryTaxes;

  /// No description provided for @categoryTrade.
  ///
  /// In en, this message translates to:
  /// **'Business costs'**
  String get categoryTrade;

  /// No description provided for @categoryCommission.
  ///
  /// In en, this message translates to:
  /// **'Commission'**
  String get categoryCommission;

  /// No description provided for @categoryRental.
  ///
  /// In en, this message translates to:
  /// **'Rent received'**
  String get categoryRental;

  /// No description provided for @categoryAgriculture.
  ///
  /// In en, this message translates to:
  /// **'Farming'**
  String get categoryAgriculture;

  /// No description provided for @categoryDividends.
  ///
  /// In en, this message translates to:
  /// **'Dividends'**
  String get categoryDividends;

  /// No description provided for @categoryPension.
  ///
  /// In en, this message translates to:
  /// **'Pension'**
  String get categoryPension;

  /// No description provided for @categoryAllowance.
  ///
  /// In en, this message translates to:
  /// **'Allowance'**
  String get categoryAllowance;

  /// No description provided for @categoryRefund.
  ///
  /// In en, this message translates to:
  /// **'Refund'**
  String get categoryRefund;

  /// No description provided for @categoryTransport.
  ///
  /// In en, this message translates to:
  /// **'Transport'**
  String get categoryTransport;

  /// No description provided for @categoryShopping.
  ///
  /// In en, this message translates to:
  /// **'Shopping'**
  String get categoryShopping;

  /// No description provided for @categoryHousing.
  ///
  /// In en, this message translates to:
  /// **'Housing'**
  String get categoryHousing;

  /// No description provided for @categoryBills.
  ///
  /// In en, this message translates to:
  /// **'Bills'**
  String get categoryBills;

  /// No description provided for @categoryHealth.
  ///
  /// In en, this message translates to:
  /// **'Health'**
  String get categoryHealth;

  /// No description provided for @categoryEducation.
  ///
  /// In en, this message translates to:
  /// **'Education'**
  String get categoryEducation;

  /// No description provided for @categoryEntertainment.
  ///
  /// In en, this message translates to:
  /// **'Entertainment'**
  String get categoryEntertainment;

  /// No description provided for @categorySalary.
  ///
  /// In en, this message translates to:
  /// **'Salary'**
  String get categorySalary;

  /// No description provided for @categoryBusiness.
  ///
  /// In en, this message translates to:
  /// **'Business'**
  String get categoryBusiness;

  /// No description provided for @categoryFreelance.
  ///
  /// In en, this message translates to:
  /// **'Freelance'**
  String get categoryFreelance;

  /// No description provided for @categoryInvestment.
  ///
  /// In en, this message translates to:
  /// **'Investment'**
  String get categoryInvestment;

  /// No description provided for @categoryGift.
  ///
  /// In en, this message translates to:
  /// **'Gift'**
  String get categoryGift;

  /// No description provided for @categorySavings.
  ///
  /// In en, this message translates to:
  /// **'Savings'**
  String get categorySavings;

  /// Catches what the short category list does not cover.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get categoryOther;

  /// No description provided for @typeIncome.
  ///
  /// In en, this message translates to:
  /// **'Income'**
  String get typeIncome;

  /// No description provided for @typeExpense.
  ///
  /// In en, this message translates to:
  /// **'Expense'**
  String get typeExpense;

  /// No description provided for @txnTitle.
  ///
  /// In en, this message translates to:
  /// **'Transactions'**
  String get txnTitle;

  /// No description provided for @txnOne.
  ///
  /// In en, this message translates to:
  /// **'Transaction'**
  String get txnOne;

  /// No description provided for @txnFilter.
  ///
  /// In en, this message translates to:
  /// **'Filter'**
  String get txnFilter;

  /// No description provided for @txnFilterActive.
  ///
  /// In en, this message translates to:
  /// **'Filter ({count} active)'**
  String txnFilterActive(int count);

  /// No description provided for @txnAdd.
  ///
  /// In en, this message translates to:
  /// **'Add transaction'**
  String get txnAdd;

  /// No description provided for @txnSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search description or category'**
  String get txnSearchHint;

  /// No description provided for @txnIncomes.
  ///
  /// In en, this message translates to:
  /// **'Income'**
  String get txnIncomes;

  /// No description provided for @txnExpenses.
  ///
  /// In en, this message translates to:
  /// **'Expenses'**
  String get txnExpenses;

  /// No description provided for @txnEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No transactions yet'**
  String get txnEmptyTitle;

  /// No description provided for @txnEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Record what you spend and earn, and your history builds from here.'**
  String get txnEmptyBody;

  /// No description provided for @txnEmptyAction.
  ///
  /// In en, this message translates to:
  /// **'Add your first one'**
  String get txnEmptyAction;

  /// No description provided for @txnNoMatchTitle.
  ///
  /// In en, this message translates to:
  /// **'Nothing matches'**
  String get txnNoMatchTitle;

  /// No description provided for @txnNoMatchBody.
  ///
  /// In en, this message translates to:
  /// **'No transactions match what you are looking for. Try different words, or widen the filters.'**
  String get txnNoMatchBody;

  /// No description provided for @txnClearSearch.
  ///
  /// In en, this message translates to:
  /// **'Clear search'**
  String get txnClearSearch;

  /// No description provided for @txnClearFilters.
  ///
  /// In en, this message translates to:
  /// **'Clear filters'**
  String get txnClearFilters;

  /// Shown when the list holds more than one currency. Rule: never convert silently.
  ///
  /// In en, this message translates to:
  /// **'Totals cover {currency}. Also here: {others} — currencies are never added together.'**
  String txnMixedCurrencies(String currency, String others);

  /// No description provided for @txnDemoNotice.
  ///
  /// In en, this message translates to:
  /// **'Demo data: these records are invented and are kept on this phone. Nothing here is your money.'**
  String get txnDemoNotice;

  /// No description provided for @txnCategory.
  ///
  /// In en, this message translates to:
  /// **'Category'**
  String get txnCategory;

  /// No description provided for @txnDescription.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get txnDescription;

  /// No description provided for @txnDate.
  ///
  /// In en, this message translates to:
  /// **'Date'**
  String get txnDate;

  /// No description provided for @txnReference.
  ///
  /// In en, this message translates to:
  /// **'Reference'**
  String get txnReference;

  /// No description provided for @txnNone.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get txnNone;

  /// No description provided for @txnDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete this transaction?'**
  String get txnDeleteTitle;

  /// No description provided for @txnDeleted.
  ///
  /// In en, this message translates to:
  /// **'Transaction deleted'**
  String get txnDeleted;

  /// No description provided for @txnSaved.
  ///
  /// In en, this message translates to:
  /// **'Transaction saved'**
  String get txnSaved;

  /// No description provided for @txnUpdated.
  ///
  /// In en, this message translates to:
  /// **'Transaction updated'**
  String get txnUpdated;

  /// No description provided for @txnFilterSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'Filter transactions'**
  String get txnFilterSheetTitle;

  /// No description provided for @txnFilterType.
  ///
  /// In en, this message translates to:
  /// **'Type'**
  String get txnFilterType;

  /// No description provided for @txnFilterAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get txnFilterAll;

  /// No description provided for @txnFilterCategories.
  ///
  /// In en, this message translates to:
  /// **'Categories'**
  String get txnFilterCategories;

  /// No description provided for @txnFilterDateRange.
  ///
  /// In en, this message translates to:
  /// **'Date range'**
  String get txnFilterDateRange;

  /// No description provided for @txnFilterClearAll.
  ///
  /// In en, this message translates to:
  /// **'Clear all filters'**
  String get txnFilterClearAll;

  /// No description provided for @txnFilterNote.
  ///
  /// In en, this message translates to:
  /// **'Filters change the list and the totals above it.'**
  String get txnFilterNote;

  /// No description provided for @txnFilterByDate.
  ///
  /// In en, this message translates to:
  /// **'Filter by date'**
  String get txnFilterByDate;

  /// No description provided for @txnStripOut.
  ///
  /// In en, this message translates to:
  /// **'Out'**
  String get txnStripOut;

  /// No description provided for @txnStripNet.
  ///
  /// In en, this message translates to:
  /// **'Net'**
  String get txnStripNet;

  /// No description provided for @txnStripCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 transaction} other{{count} transactions}}'**
  String txnStripCount(int count);

  /// No description provided for @txnEditTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit transaction'**
  String get txnEditTitle;

  /// No description provided for @txnNewTitle.
  ///
  /// In en, this message translates to:
  /// **'New transaction'**
  String get txnNewTitle;

  /// No description provided for @txnOpening.
  ///
  /// In en, this message translates to:
  /// **'Opening transaction'**
  String get txnOpening;

  /// No description provided for @txnGoneTitle.
  ///
  /// In en, this message translates to:
  /// **'That transaction is gone'**
  String get txnGoneTitle;

  /// No description provided for @txnGoneBody.
  ///
  /// In en, this message translates to:
  /// **'It may have been deleted. Go back to see your current list.'**
  String get txnGoneBody;

  /// No description provided for @txnGoneAction.
  ///
  /// In en, this message translates to:
  /// **'Back to transactions'**
  String get txnGoneAction;

  /// No description provided for @txnAmount.
  ///
  /// In en, this message translates to:
  /// **'Amount'**
  String get txnAmount;

  /// No description provided for @txnAmountHelperIn.
  ///
  /// In en, this message translates to:
  /// **'How much came in'**
  String get txnAmountHelperIn;

  /// No description provided for @txnAmountHelperOut.
  ///
  /// In en, this message translates to:
  /// **'How much went out'**
  String get txnAmountHelperOut;

  /// No description provided for @txnDescriptionHintIn.
  ///
  /// In en, this message translates to:
  /// **'Salary, sale, gift'**
  String get txnDescriptionHintIn;

  /// No description provided for @txnDescriptionHintOut.
  ///
  /// In en, this message translates to:
  /// **'Lunch, bus fare, airtime'**
  String get txnDescriptionHintOut;

  /// No description provided for @txnDescriptionHelper.
  ///
  /// In en, this message translates to:
  /// **'Optional. Helps you find it later.'**
  String get txnDescriptionHelper;

  /// No description provided for @txnSayItInstead.
  ///
  /// In en, this message translates to:
  /// **'Say it instead'**
  String get txnSayItInstead;

  /// No description provided for @txnDeviceOnlyNotice.
  ///
  /// In en, this message translates to:
  /// **'Saved on this device only. Nothing is sent anywhere in this phase.'**
  String get txnDeviceOnlyNotice;

  /// No description provided for @txnSaveNew.
  ///
  /// In en, this message translates to:
  /// **'Save transaction'**
  String get txnSaveNew;

  /// No description provided for @validateAmountRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter an amount'**
  String get validateAmountRequired;

  /// No description provided for @validateAmountPositive.
  ///
  /// In en, this message translates to:
  /// **'Enter an amount greater than zero'**
  String get validateAmountPositive;

  /// No description provided for @validateAmountTooLarge.
  ///
  /// In en, this message translates to:
  /// **'That amount looks too large — check the figure'**
  String get validateAmountTooLarge;

  /// No description provided for @validateCategoryRequired.
  ///
  /// In en, this message translates to:
  /// **'Choose a category'**
  String get validateCategoryRequired;

  /// No description provided for @validateDateRequired.
  ///
  /// In en, this message translates to:
  /// **'Choose a date'**
  String get validateDateRequired;

  /// No description provided for @validateDateNotFuture.
  ///
  /// In en, this message translates to:
  /// **'Pick today or a day in the past'**
  String get validateDateNotFuture;

  /// No description provided for @validateTooLong.
  ///
  /// In en, this message translates to:
  /// **'Keep it under {max} characters'**
  String validateTooLong(int max);

  /// No description provided for @txnFiltersApplied.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 filter applied} other{{count} filters applied}}'**
  String txnFiltersApplied(int count);

  /// Names the transaction being deleted, so the buttons are not the only thing the user can read.
  ///
  /// In en, this message translates to:
  /// **'This transaction will be removed from your transaction history. {summary}'**
  String txnDeleteBodyNamed(String summary);

  /// No description provided for @budgetsTitle.
  ///
  /// In en, this message translates to:
  /// **'Budgets'**
  String get budgetsTitle;

  /// No description provided for @budgetCreate.
  ///
  /// In en, this message translates to:
  /// **'Create budget'**
  String get budgetCreate;

  /// No description provided for @budgetNewTitle.
  ///
  /// In en, this message translates to:
  /// **'New budget'**
  String get budgetNewTitle;

  /// No description provided for @budgetEditTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit budget'**
  String get budgetEditTitle;

  /// No description provided for @budgetOpening.
  ///
  /// In en, this message translates to:
  /// **'Opening budget'**
  String get budgetOpening;

  /// No description provided for @budgetGoneTitle.
  ///
  /// In en, this message translates to:
  /// **'That budget is gone'**
  String get budgetGoneTitle;

  /// No description provided for @budgetGoneBody.
  ///
  /// In en, this message translates to:
  /// **'It may have been deleted. Go back to see your current list.'**
  String get budgetGoneBody;

  /// No description provided for @budgetGoneAction.
  ///
  /// In en, this message translates to:
  /// **'Back to budgets'**
  String get budgetGoneAction;

  /// No description provided for @budgetByCategory.
  ///
  /// In en, this message translates to:
  /// **'By category'**
  String get budgetByCategory;

  /// No description provided for @budgetAttentionFirst.
  ///
  /// In en, this message translates to:
  /// **'The ones needing attention first'**
  String get budgetAttentionFirst;

  /// No description provided for @budgetNoCategoryTitle.
  ///
  /// In en, this message translates to:
  /// **'No category budgets yet'**
  String get budgetNoCategoryTitle;

  /// No description provided for @budgetNoCategoryBody.
  ///
  /// In en, this message translates to:
  /// **'Set a limit for the things you spend most on, and this list will show how each is going.'**
  String get budgetNoCategoryBody;

  /// No description provided for @budgetAddCategory.
  ///
  /// In en, this message translates to:
  /// **'Add a category budget'**
  String get budgetAddCategory;

  /// No description provided for @budgetNoOverallTitle.
  ///
  /// In en, this message translates to:
  /// **'No overall budget'**
  String get budgetNoOverallTitle;

  /// No description provided for @budgetNoOverallBody.
  ///
  /// In en, this message translates to:
  /// **'Set one limit for the whole month to see at a glance how much is left.'**
  String get budgetNoOverallBody;

  /// No description provided for @budgetSetMonthly.
  ///
  /// In en, this message translates to:
  /// **'Set a monthly budget'**
  String get budgetSetMonthly;

  /// No description provided for @budgetEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Start planning your spending.'**
  String get budgetEmptyTitle;

  /// No description provided for @budgetEmptyCurrent.
  ///
  /// In en, this message translates to:
  /// **'Create a budget to see how your money is being used.'**
  String get budgetEmptyCurrent;

  /// No description provided for @budgetEmptyPast.
  ///
  /// In en, this message translates to:
  /// **'No budgets were set for this month. Step forward to this month to plan ahead.'**
  String get budgetEmptyPast;

  /// No description provided for @budgetAmount.
  ///
  /// In en, this message translates to:
  /// **'Budget amount'**
  String get budgetAmount;

  /// No description provided for @budgetAmountHelperOverall.
  ///
  /// In en, this message translates to:
  /// **'The most you plan to spend all month'**
  String get budgetAmountHelperOverall;

  /// No description provided for @budgetAmountHelperCategory.
  ///
  /// In en, this message translates to:
  /// **'The most you plan to spend in this category'**
  String get budgetAmountHelperCategory;

  /// No description provided for @budgetNote.
  ///
  /// In en, this message translates to:
  /// **'Note'**
  String get budgetNote;

  /// No description provided for @budgetNoteHint.
  ///
  /// In en, this message translates to:
  /// **'Rent and service charge'**
  String get budgetNoteHint;

  /// No description provided for @budgetNoteHelper.
  ///
  /// In en, this message translates to:
  /// **'Optional.'**
  String get budgetNoteHelper;

  /// No description provided for @budgetCreated.
  ///
  /// In en, this message translates to:
  /// **'Budget created'**
  String get budgetCreated;

  /// No description provided for @budgetUpdated.
  ///
  /// In en, this message translates to:
  /// **'Budget updated'**
  String get budgetUpdated;

  /// No description provided for @budgetCoversQuestion.
  ///
  /// In en, this message translates to:
  /// **'What does this cover?'**
  String get budgetCoversQuestion;

  /// No description provided for @budgetWholeMonth.
  ///
  /// In en, this message translates to:
  /// **'Whole month'**
  String get budgetWholeMonth;

  /// No description provided for @budgetOneCategory.
  ///
  /// In en, this message translates to:
  /// **'One category'**
  String get budgetOneCategory;

  /// No description provided for @budgetPeriod.
  ///
  /// In en, this message translates to:
  /// **'Period'**
  String get budgetPeriod;

  /// No description provided for @budgetMonthly.
  ///
  /// In en, this message translates to:
  /// **'Monthly'**
  String get budgetMonthly;

  /// No description provided for @budgetOverBy.
  ///
  /// In en, this message translates to:
  /// **'Over by'**
  String get budgetOverBy;

  /// No description provided for @budgetLeftToSpend.
  ///
  /// In en, this message translates to:
  /// **'Left to spend'**
  String get budgetLeftToSpend;

  /// No description provided for @budgetRemaining.
  ///
  /// In en, this message translates to:
  /// **'Remaining'**
  String get budgetRemaining;

  /// No description provided for @budgetBudgeted.
  ///
  /// In en, this message translates to:
  /// **'Budgeted'**
  String get budgetBudgeted;

  /// No description provided for @budgetSpent.
  ///
  /// In en, this message translates to:
  /// **'Spent'**
  String get budgetSpent;

  /// No description provided for @budgetUsed.
  ///
  /// In en, this message translates to:
  /// **'Used'**
  String get budgetUsed;

  /// No description provided for @budgetType.
  ///
  /// In en, this message translates to:
  /// **'Type'**
  String get budgetType;

  /// No description provided for @budgetOverall.
  ///
  /// In en, this message translates to:
  /// **'Overall'**
  String get budgetOverall;

  /// No description provided for @budgetNoSpendingYet.
  ///
  /// In en, this message translates to:
  /// **'No spending yet'**
  String get budgetNoSpendingYet;

  /// No description provided for @budgetSeeTransactions.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{See the 1 transaction} other{See the {count} transactions}}'**
  String budgetSeeTransactions(int count);

  /// No description provided for @budgetDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete this budget?'**
  String get budgetDeleteTitle;

  /// No description provided for @budgetDeleteBody.
  ///
  /// In en, this message translates to:
  /// **'The {amount} budget for {name} in {month} will be removed. Your transactions are not affected.'**
  String budgetDeleteBody(String amount, String name, String month);

  /// No description provided for @budgetDeleted.
  ///
  /// In en, this message translates to:
  /// **'Budget deleted'**
  String get budgetDeleted;

  /// No description provided for @budgetPreviousMonth.
  ///
  /// In en, this message translates to:
  /// **'Previous month'**
  String get budgetPreviousMonth;

  /// No description provided for @budgetNextMonth.
  ///
  /// In en, this message translates to:
  /// **'Next month'**
  String get budgetNextMonth;

  /// No description provided for @budgetKindOverallLabel.
  ///
  /// In en, this message translates to:
  /// **'Overall monthly budget'**
  String get budgetKindOverallLabel;

  /// No description provided for @budgetKindCategoryLabel.
  ///
  /// In en, this message translates to:
  /// **'Category budget'**
  String get budgetKindCategoryLabel;

  /// No description provided for @budgetNameOverall.
  ///
  /// In en, this message translates to:
  /// **'Overall budget'**
  String get budgetNameOverall;

  /// No description provided for @budgetNameFallback.
  ///
  /// In en, this message translates to:
  /// **'Budget'**
  String get budgetNameFallback;

  /// No description provided for @budgetStatusApproaching.
  ///
  /// In en, this message translates to:
  /// **'Approaching limit'**
  String get budgetStatusApproaching;

  /// No description provided for @budgetStatusNearLimit.
  ///
  /// In en, this message translates to:
  /// **'Near limit'**
  String get budgetStatusNearLimit;

  /// No description provided for @budgetStatusOnTrackWhy.
  ///
  /// In en, this message translates to:
  /// **'Spending is within the plan for this month.'**
  String get budgetStatusOnTrackWhy;

  /// No description provided for @budgetStatusApproachingWhy.
  ///
  /// In en, this message translates to:
  /// **'Most of this budget is still available, but it is going quickly.'**
  String get budgetStatusApproachingWhy;

  /// No description provided for @budgetStatusNearLimitWhy.
  ///
  /// In en, this message translates to:
  /// **'Almost all of this budget is used. What is left will not go far.'**
  String get budgetStatusNearLimitWhy;

  /// No description provided for @budgetStatusOverWhy.
  ///
  /// In en, this message translates to:
  /// **'Spending has passed the limit set for this month.'**
  String get budgetStatusOverWhy;

  /// No description provided for @budgetDuplicateOverall.
  ///
  /// In en, this message translates to:
  /// **'This month already has an overall budget. Edit that one instead.'**
  String get budgetDuplicateOverall;

  /// No description provided for @budgetDuplicateCategory.
  ///
  /// In en, this message translates to:
  /// **'{category} already has a budget this month. Edit that one instead.'**
  String budgetDuplicateCategory(String category);

  /// Screen-reader label for one category budget row.
  ///
  /// In en, this message translates to:
  /// **'{name}, {spent} of {limit}, {status}'**
  String a11yBudgetRow(String name, String spent, String limit, String status);

  /// Lowercase subtitle under the month stepper when it is the current month.
  ///
  /// In en, this message translates to:
  /// **'this month'**
  String get budgetThisMonth;

  /// No description provided for @budgetUnbudgeted.
  ///
  /// In en, this message translates to:
  /// **'{amount} went on things with no budget set.'**
  String budgetUnbudgeted(String amount);

  /// No description provided for @voiceTitle.
  ///
  /// In en, this message translates to:
  /// **'Say it'**
  String get voiceTitle;

  /// No description provided for @voicePrompt.
  ///
  /// In en, this message translates to:
  /// **'What did you spend or earn?'**
  String get voicePrompt;

  /// No description provided for @voiceTapToStart.
  ///
  /// In en, this message translates to:
  /// **'Tap to start'**
  String get voiceTapToStart;

  /// No description provided for @voiceTapToStop.
  ///
  /// In en, this message translates to:
  /// **'Tap to stop when you are done'**
  String get voiceTapToStop;

  /// No description provided for @voiceEnterManually.
  ///
  /// In en, this message translates to:
  /// **'Enter transaction manually'**
  String get voiceEnterManually;

  /// Screen-reader label while the microphone is open. The elapsed time is already formatted.
  ///
  /// In en, this message translates to:
  /// **'Recording, {elapsed}'**
  String voiceRecordingLabel(String elapsed);

  /// No description provided for @voiceStopAndContinue.
  ///
  /// In en, this message translates to:
  /// **'Stop and continue'**
  String get voiceStopAndContinue;

  /// No description provided for @voicePreparingMic.
  ///
  /// In en, this message translates to:
  /// **'Getting the microphone ready…'**
  String get voicePreparingMic;

  /// No description provided for @voiceStartRecording.
  ///
  /// In en, this message translates to:
  /// **'Start recording'**
  String get voiceStartRecording;

  /// No description provided for @voiceStopRecording.
  ///
  /// In en, this message translates to:
  /// **'Stop recording'**
  String get voiceStopRecording;

  /// No description provided for @voiceNeedsMicTitle.
  ///
  /// In en, this message translates to:
  /// **'LifePilot needs the microphone'**
  String get voiceNeedsMicTitle;

  /// No description provided for @voiceNeedsMicBody.
  ///
  /// In en, this message translates to:
  /// **'To record a transaction by speaking, the app needs permission to use the microphone. Nothing is recorded until you tap the button, and the audio is not kept.'**
  String get voiceNeedsMicBody;

  /// No description provided for @voiceMicBlockedTitle.
  ///
  /// In en, this message translates to:
  /// **'Microphone access is turned off'**
  String get voiceMicBlockedTitle;

  /// No description provided for @voiceMicBlockedBody.
  ///
  /// In en, this message translates to:
  /// **'Android is set to refuse this app the microphone. You can turn it back on in Settings — or just type the transaction instead.'**
  String get voiceMicBlockedBody;

  /// No description provided for @voiceNoRecogniserTitle.
  ///
  /// In en, this message translates to:
  /// **'This phone cannot do speech'**
  String get voiceNoRecogniserTitle;

  /// No description provided for @voiceNoRecogniserBody.
  ///
  /// In en, this message translates to:
  /// **'There is no speech recogniser installed, so LifePilot cannot listen on this device. Typing a transaction works exactly the same way.'**
  String get voiceNoRecogniserBody;

  /// No description provided for @voiceLanguageMissingTitle.
  ///
  /// In en, this message translates to:
  /// **'That language is not installed'**
  String get voiceLanguageMissingTitle;

  /// No description provided for @voiceLanguageMissingNone.
  ///
  /// In en, this message translates to:
  /// **'This phone has no speech language LifePilot can use. You can type the transaction instead.'**
  String get voiceLanguageMissingNone;

  /// No description provided for @voiceLanguageMissingSome.
  ///
  /// In en, this message translates to:
  /// **'This phone cannot hear {wanted}. It can hear {available} — or you can type the transaction instead.'**
  String voiceLanguageMissingSome(String wanted, String available);

  /// No description provided for @voiceUnavailableTitle.
  ///
  /// In en, this message translates to:
  /// **'Speech is not available'**
  String get voiceUnavailableTitle;

  /// No description provided for @voiceUnavailableBody.
  ///
  /// In en, this message translates to:
  /// **'You can type the transaction instead.'**
  String get voiceUnavailableBody;

  /// No description provided for @voiceAllowMic.
  ///
  /// In en, this message translates to:
  /// **'Allow microphone'**
  String get voiceAllowMic;

  /// No description provided for @voiceOpenSettings.
  ///
  /// In en, this message translates to:
  /// **'Open Settings'**
  String get voiceOpenSettings;

  /// No description provided for @voiceSpeakInstead.
  ///
  /// In en, this message translates to:
  /// **'Speak {language} instead'**
  String voiceSpeakInstead(String language);

  /// No description provided for @voiceUnderstanding.
  ///
  /// In en, this message translates to:
  /// **'Understanding your transaction…'**
  String get voiceUnderstanding;

  /// No description provided for @voiceWhatYouSaid.
  ///
  /// In en, this message translates to:
  /// **'What you said'**
  String get voiceWhatYouSaid;

  /// No description provided for @voiceEditHelper.
  ///
  /// In en, this message translates to:
  /// **'Fix a word we got wrong and we will read it again.'**
  String get voiceEditHelper;

  /// No description provided for @voiceDiscard.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get voiceDiscard;

  /// No description provided for @voiceUseThis.
  ///
  /// In en, this message translates to:
  /// **'Use this'**
  String get voiceUseThis;

  /// No description provided for @voiceEditText.
  ///
  /// In en, this message translates to:
  /// **'Edit text'**
  String get voiceEditText;

  /// No description provided for @voiceNothingSavedYet.
  ///
  /// In en, this message translates to:
  /// **'Nothing is saved yet. The next screen shows what we understood, for you to check.'**
  String get voiceNothingSavedYet;

  /// No description provided for @voiceWhatWeHeard.
  ///
  /// In en, this message translates to:
  /// **'What we heard'**
  String get voiceWhatWeHeard;

  /// No description provided for @voiceYourCorrection.
  ///
  /// In en, this message translates to:
  /// **'Your correction'**
  String get voiceYourCorrection;

  /// No description provided for @voiceTrySaying.
  ///
  /// In en, this message translates to:
  /// **'Try saying'**
  String get voiceTrySaying;

  /// No description provided for @voiceNotHeard.
  ///
  /// In en, this message translates to:
  /// **'Not heard'**
  String get voiceNotHeard;

  /// No description provided for @a11yVoiceNeedsReview.
  ///
  /// In en, this message translates to:
  /// **'{label}, needs review. {question}'**
  String a11yVoiceNeedsReview(String label, String question);

  /// No description provided for @a11yVoiceField.
  ///
  /// In en, this message translates to:
  /// **'{label}, {value}'**
  String a11yVoiceField(String label, String value);

  /// No description provided for @voiceReviewNote.
  ///
  /// In en, this message translates to:
  /// **'Please review your transaction before saving. These are suggestions from what you said.'**
  String get voiceReviewNote;

  /// No description provided for @voiceMoney.
  ///
  /// In en, this message translates to:
  /// **'Money'**
  String get voiceMoney;

  /// No description provided for @voiceMoneyIn.
  ///
  /// In en, this message translates to:
  /// **'In'**
  String get voiceMoneyIn;

  /// No description provided for @voiceMoneyOut.
  ///
  /// In en, this message translates to:
  /// **'Out'**
  String get voiceMoneyOut;

  /// No description provided for @voiceBackToTranscript.
  ///
  /// In en, this message translates to:
  /// **'Back to what you said'**
  String get voiceBackToTranscript;

  /// No description provided for @voiceConfirmAndSave.
  ///
  /// In en, this message translates to:
  /// **'Confirm & save'**
  String get voiceConfirmAndSave;

  /// No description provided for @voiceAddMissing.
  ///
  /// In en, this message translates to:
  /// **'Add the missing details'**
  String get voiceAddMissing;

  /// No description provided for @voiceEditDetails.
  ///
  /// In en, this message translates to:
  /// **'Edit details'**
  String get voiceEditDetails;

  /// No description provided for @voiceNotCaughtTitle.
  ///
  /// In en, this message translates to:
  /// **'We did not catch that'**
  String get voiceNotCaughtTitle;

  /// No description provided for @voiceNotCaughtBody.
  ///
  /// In en, this message translates to:
  /// **'Please try again, or enter the transaction yourself.'**
  String get voiceNotCaughtBody;

  /// No description provided for @voiceFieldType.
  ///
  /// In en, this message translates to:
  /// **'Money in or out'**
  String get voiceFieldType;

  /// No description provided for @voiceQuestionType.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t tell whether that was money in or money out. Please choose.'**
  String get voiceQuestionType;

  /// No description provided for @voiceQuestionAmount.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t confidently identify the amount. Please enter it.'**
  String get voiceQuestionAmount;

  /// No description provided for @voiceQuestionCategory.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t work out a category for this. Please choose one.'**
  String get voiceQuestionCategory;

  /// No description provided for @voiceQuestionDate.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t tell which day you meant. Please check the date.'**
  String get voiceQuestionDate;

  /// No description provided for @voiceQuestionCurrency.
  ///
  /// In en, this message translates to:
  /// **'Please check which currency you meant.'**
  String get voiceQuestionCurrency;

  /// No description provided for @voiceQuestionDescription.
  ///
  /// In en, this message translates to:
  /// **'Add a note if this needs one.'**
  String get voiceQuestionDescription;

  /// No description provided for @voiceQuestionName.
  ///
  /// In en, this message translates to:
  /// **'Please check what this goal is called.'**
  String get voiceQuestionName;

  /// No description provided for @voiceQuestionTarget.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t confidently identify how much you are saving towards. Please enter it.'**
  String get voiceQuestionTarget;

  /// No description provided for @voiceQuestionDeadline.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t tell when you want this by. Please check the date.'**
  String get voiceQuestionDeadline;

  /// No description provided for @voiceQuestionMonth.
  ///
  /// In en, this message translates to:
  /// **'Please check which month this budget is for.'**
  String get voiceQuestionMonth;

  /// No description provided for @voiceBudgetTitle.
  ///
  /// In en, this message translates to:
  /// **'Say a budget'**
  String get voiceBudgetTitle;

  /// No description provided for @voiceBudgetPrompt.
  ///
  /// In en, this message translates to:
  /// **'What do you want to set a limit on?'**
  String get voiceBudgetPrompt;

  /// No description provided for @voiceBudgetPromptHint.
  ///
  /// In en, this message translates to:
  /// **'Say the category and the amount. We\'ll help organise it.'**
  String get voiceBudgetPromptHint;

  /// No description provided for @voiceBudgetReviewNote.
  ///
  /// In en, this message translates to:
  /// **'Please review this budget before saving. These are suggestions from what you said.'**
  String get voiceBudgetReviewNote;

  /// No description provided for @voiceGoalTitle.
  ///
  /// In en, this message translates to:
  /// **'Say a goal'**
  String get voiceGoalTitle;

  /// No description provided for @voiceGoalPrompt.
  ///
  /// In en, this message translates to:
  /// **'What are you saving for?'**
  String get voiceGoalPrompt;

  /// No description provided for @voiceGoalPromptHint.
  ///
  /// In en, this message translates to:
  /// **'Say what it is for and how much. A deadline is optional.'**
  String get voiceGoalPromptHint;

  /// No description provided for @voiceGoalReviewNote.
  ///
  /// In en, this message translates to:
  /// **'Please review this goal before saving. These are suggestions from what you said.'**
  String get voiceGoalReviewNote;

  /// No description provided for @voiceBudgetKindLabel.
  ///
  /// In en, this message translates to:
  /// **'Covers'**
  String get voiceBudgetKindLabel;

  /// No description provided for @voiceBudgetStandingNote.
  ///
  /// In en, this message translates to:
  /// **'You said every month. This app keeps one budget per month, so we will set it for the month shown.'**
  String get voiceBudgetStandingNote;

  /// No description provided for @voiceNoDeadline.
  ///
  /// In en, this message translates to:
  /// **'No date — when you can'**
  String get voiceNoDeadline;

  /// No description provided for @voiceSayItInstead.
  ///
  /// In en, this message translates to:
  /// **'Say it instead'**
  String get voiceSayItInstead;

  /// No description provided for @voiceNamePlacedHint.
  ///
  /// In en, this message translates to:
  /// **'We took this name from what you said. Check it reads the way you want.'**
  String get voiceNamePlacedHint;

  /// No description provided for @voiceLangAutomatic.
  ///
  /// In en, this message translates to:
  /// **'Automatic'**
  String get voiceLangAutomatic;

  /// No description provided for @voiceLangHintAutomatic.
  ///
  /// In en, this message translates to:
  /// **'We will work out which language you used. Mixing the two is fine.'**
  String get voiceLangHintAutomatic;

  /// No description provided for @voiceLangHintEnglish.
  ///
  /// In en, this message translates to:
  /// **'Say it in English, the way you would to a friend.'**
  String get voiceLangHintEnglish;

  /// No description provided for @voiceListening.
  ///
  /// In en, this message translates to:
  /// **'Listening…'**
  String get voiceListening;

  /// No description provided for @reportsTitle.
  ///
  /// In en, this message translates to:
  /// **'Reports'**
  String get reportsTitle;

  /// No description provided for @reportAnnualTitle.
  ///
  /// In en, this message translates to:
  /// **'Annual report'**
  String get reportAnnualTitle;

  /// No description provided for @reportCompareYears.
  ///
  /// In en, this message translates to:
  /// **'Compare years'**
  String get reportCompareYears;

  /// No description provided for @reportStillRunning.
  ///
  /// In en, this message translates to:
  /// **'still running'**
  String get reportStillRunning;

  /// No description provided for @reportNothingInYear.
  ///
  /// In en, this message translates to:
  /// **'Nothing recorded in {year}'**
  String reportNothingInYear(int year);

  /// No description provided for @reportNothingInYearBody.
  ///
  /// In en, this message translates to:
  /// **'Step back to a year with records, or add transactions for this one.'**
  String get reportNothingInYearBody;

  /// No description provided for @reportYearInProgress.
  ///
  /// In en, this message translates to:
  /// **'{year} is still running. Averages here are over the months so far, not twelve.'**
  String reportYearInProgress(int year);

  /// No description provided for @reportPeriodInProgress.
  ///
  /// In en, this message translates to:
  /// **'{period} is still running, so these figures cover it only up to today.'**
  String reportPeriodInProgress(String period);

  /// No description provided for @reportMonthByMonth.
  ///
  /// In en, this message translates to:
  /// **'Month by month'**
  String get reportMonthByMonth;

  /// No description provided for @reportYearByMonth.
  ///
  /// In en, this message translates to:
  /// **'{year}, by month'**
  String reportYearByMonth(int year);

  /// No description provided for @reportTableHint.
  ///
  /// In en, this message translates to:
  /// **'Open the table to see each month, and tap one for its own report.'**
  String get reportTableHint;

  /// No description provided for @reportWhereItWentInYear.
  ///
  /// In en, this message translates to:
  /// **'Where it went in {year}'**
  String reportWhereItWentInYear(int year);

  /// No description provided for @reportCompareWithYear.
  ///
  /// In en, this message translates to:
  /// **'Compare with another year'**
  String get reportCompareWithYear;

  /// No description provided for @reportPeriodPicker.
  ///
  /// In en, this message translates to:
  /// **'Report period'**
  String get reportPeriodPicker;

  /// No description provided for @reportWhereItWent.
  ///
  /// In en, this message translates to:
  /// **'Where it went'**
  String get reportWhereItWent;

  /// No description provided for @reportWhereItWentHint.
  ///
  /// In en, this message translates to:
  /// **'Tap a category to see the transactions behind it'**
  String get reportWhereItWentHint;

  /// No description provided for @reportNothingInPeriod.
  ///
  /// In en, this message translates to:
  /// **'Nothing in {period}'**
  String reportNothingInPeriod(String period);

  /// No description provided for @reportNothingInPeriodBody.
  ///
  /// In en, this message translates to:
  /// **'No transactions were recorded in this period. Step back to an earlier one, or pick a wider window.'**
  String get reportNothingInPeriodBody;

  /// No description provided for @reportBucketDay.
  ///
  /// In en, this message translates to:
  /// **'the day'**
  String get reportBucketDay;

  /// No description provided for @reportBucketDayByDay.
  ///
  /// In en, this message translates to:
  /// **'day by day'**
  String get reportBucketDayByDay;

  /// No description provided for @reportBucketWeekByWeek.
  ///
  /// In en, this message translates to:
  /// **'week by week'**
  String get reportBucketWeekByWeek;

  /// No description provided for @reportBucketMonthByMonth.
  ///
  /// In en, this message translates to:
  /// **'month by month'**
  String get reportBucketMonthByMonth;

  /// No description provided for @reportBucketRange.
  ///
  /// In en, this message translates to:
  /// **'across the range'**
  String get reportBucketRange;

  /// No description provided for @reportKindDay.
  ///
  /// In en, this message translates to:
  /// **'Day'**
  String get reportKindDay;

  /// No description provided for @reportKindWeek.
  ///
  /// In en, this message translates to:
  /// **'Week'**
  String get reportKindWeek;

  /// No description provided for @reportKindMonth.
  ///
  /// In en, this message translates to:
  /// **'Month'**
  String get reportKindMonth;

  /// No description provided for @reportKindYear.
  ///
  /// In en, this message translates to:
  /// **'Year'**
  String get reportKindYear;

  /// No description provided for @reportNetMovement.
  ///
  /// In en, this message translates to:
  /// **'Net movement'**
  String get reportNetMovement;

  /// No description provided for @reportPreviousPeriod.
  ///
  /// In en, this message translates to:
  /// **'Previous period'**
  String get reportPreviousPeriod;

  /// No description provided for @reportNextPeriod.
  ///
  /// In en, this message translates to:
  /// **'Next period'**
  String get reportNextPeriod;

  /// No description provided for @reportNoSpending.
  ///
  /// In en, this message translates to:
  /// **'No spending in this period.'**
  String get reportNoSpending;

  /// No description provided for @reportNoTrendForOneDay.
  ///
  /// In en, this message translates to:
  /// **'A single day has no trend to show. Pick a week or longer.'**
  String get reportNoTrendForOneDay;

  /// No description provided for @reportNothingRecordedHere.
  ///
  /// In en, this message translates to:
  /// **'Nothing recorded in this period.'**
  String get reportNothingRecordedHere;

  /// No description provided for @reportTrendSemantics.
  ///
  /// In en, this message translates to:
  /// **'Income and spending across {buckets}.'**
  String reportTrendSemantics(String buckets);

  /// No description provided for @a11yCategorySlice.
  ///
  /// In en, this message translates to:
  /// **'{name}, {amount}, {percent} percent of spending, rank {rank}'**
  String a11yCategorySlice(String name, String amount, int percent, int rank);

  /// No description provided for @reportSliceMeta.
  ///
  /// In en, this message translates to:
  /// **'{percent}% · {count, plural, =1{1 entry} other{{count} entries}}'**
  String reportSliceMeta(int percent, int count);

  /// No description provided for @metricTransactions.
  ///
  /// In en, this message translates to:
  /// **'Transactions'**
  String get metricTransactions;

  /// No description provided for @metricInThisPeriod.
  ///
  /// In en, this message translates to:
  /// **'in this period'**
  String get metricInThisPeriod;

  /// No description provided for @metricAverageMonth.
  ///
  /// In en, this message translates to:
  /// **'Average month'**
  String get metricAverageMonth;

  /// No description provided for @metricAverageDay.
  ///
  /// In en, this message translates to:
  /// **'Average day'**
  String get metricAverageDay;

  /// No description provided for @metricSpending.
  ///
  /// In en, this message translates to:
  /// **'spending'**
  String get metricSpending;

  /// No description provided for @metricIncome.
  ///
  /// In en, this message translates to:
  /// **'income'**
  String get metricIncome;

  /// No description provided for @metricBiggestCategory.
  ///
  /// In en, this message translates to:
  /// **'Biggest category'**
  String get metricBiggestCategory;

  /// No description provided for @metricBiggestMonth.
  ///
  /// In en, this message translates to:
  /// **'Biggest month'**
  String get metricBiggestMonth;

  /// No description provided for @metricShareOfSpending.
  ///
  /// In en, this message translates to:
  /// **'{percent}% of spending'**
  String metricShareOfSpending(int percent);

  /// No description provided for @compareNotEnoughTitle.
  ///
  /// In en, this message translates to:
  /// **'Not enough history yet'**
  String get compareNotEnoughTitle;

  /// No description provided for @compareNotEnoughBody.
  ///
  /// In en, this message translates to:
  /// **'A comparison needs records in two different years. Come back once you have them.'**
  String get compareNotEnoughBody;

  /// No description provided for @compareLookingAtHistory.
  ///
  /// In en, this message translates to:
  /// **'Looking at your history'**
  String get compareLookingAtHistory;

  /// No description provided for @compareEarlier.
  ///
  /// In en, this message translates to:
  /// **'Earlier'**
  String get compareEarlier;

  /// No description provided for @compareLater.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get compareLater;

  /// No description provided for @compareComparing.
  ///
  /// In en, this message translates to:
  /// **'Comparing'**
  String get compareComparing;

  /// No description provided for @comparePickTwo.
  ///
  /// In en, this message translates to:
  /// **'Pick two different years to see a comparison.'**
  String get comparePickTwo;

  /// No description provided for @compareUnequalNote.
  ///
  /// In en, this message translates to:
  /// **'One of these years is incomplete, so the percentages below compare unequal stretches of time. Read them as a direction, not a measurement.'**
  String get compareUnequalNote;

  /// No description provided for @compareByCategory.
  ///
  /// In en, this message translates to:
  /// **'By category'**
  String get compareByCategory;

  /// No description provided for @compareNoChange.
  ///
  /// In en, this message translates to:
  /// **'No change'**
  String get compareNoChange;

  /// No description provided for @compareNew.
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get compareNew;

  /// No description provided for @compareSame.
  ///
  /// In en, this message translates to:
  /// **'Same'**
  String get compareSame;

  /// No description provided for @goalsTitle.
  ///
  /// In en, this message translates to:
  /// **'Goals'**
  String get goalsTitle;

  /// No description provided for @goalOne.
  ///
  /// In en, this message translates to:
  /// **'Goal'**
  String get goalOne;

  /// No description provided for @goalCreate.
  ///
  /// In en, this message translates to:
  /// **'Create goal'**
  String get goalCreate;

  /// No description provided for @goalNewTitle.
  ///
  /// In en, this message translates to:
  /// **'New goal'**
  String get goalNewTitle;

  /// No description provided for @goalEditTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit goal'**
  String get goalEditTitle;

  /// No description provided for @goalGoneTitle.
  ///
  /// In en, this message translates to:
  /// **'That goal is gone'**
  String get goalGoneTitle;

  /// No description provided for @goalGoneBody.
  ///
  /// In en, this message translates to:
  /// **'It may have been deleted. Go back to see your current list.'**
  String get goalGoneBody;

  /// No description provided for @goalGoneAction.
  ///
  /// In en, this message translates to:
  /// **'Back to goals'**
  String get goalGoneAction;

  /// No description provided for @goalOpening.
  ///
  /// In en, this message translates to:
  /// **'Opening goal'**
  String get goalOpening;

  /// No description provided for @goalSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get goalSaved;

  /// No description provided for @goalSavedSoFar.
  ///
  /// In en, this message translates to:
  /// **'Saved so far'**
  String get goalSavedSoFar;

  /// No description provided for @goalTarget.
  ///
  /// In en, this message translates to:
  /// **'Target'**
  String get goalTarget;

  /// No description provided for @goalRemaining.
  ///
  /// In en, this message translates to:
  /// **'Remaining'**
  String get goalRemaining;

  /// No description provided for @goalPutIn.
  ///
  /// In en, this message translates to:
  /// **'Put in'**
  String get goalPutIn;

  /// No description provided for @goalTakenOut.
  ///
  /// In en, this message translates to:
  /// **'Taken out'**
  String get goalTakenOut;

  /// No description provided for @goalTargetDate.
  ///
  /// In en, this message translates to:
  /// **'Target date'**
  String get goalTargetDate;

  /// No description provided for @goalNoDateSet.
  ///
  /// In en, this message translates to:
  /// **'No date set'**
  String get goalNoDateSet;

  /// No description provided for @goalTimeLeft.
  ///
  /// In en, this message translates to:
  /// **'Time left'**
  String get goalTimeLeft;

  /// No description provided for @goalStarted.
  ///
  /// In en, this message translates to:
  /// **'Started'**
  String get goalStarted;

  /// No description provided for @goalNote.
  ///
  /// In en, this message translates to:
  /// **'Note'**
  String get goalNote;

  /// No description provided for @goalHistory.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get goalHistory;

  /// No description provided for @assistantQuestionCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 question} other{{count} questions}}'**
  String assistantQuestionCount(int count);

  /// No description provided for @goalMovementCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 movement} other{{count} movements}}'**
  String goalMovementCount(int count);

  /// No description provided for @goalNoHistoryTitle.
  ///
  /// In en, this message translates to:
  /// **'Nothing recorded yet'**
  String get goalNoHistoryTitle;

  /// No description provided for @goalNoHistoryBody.
  ///
  /// In en, this message translates to:
  /// **'Add what you put aside and it will appear here, newest first.'**
  String get goalNoHistoryBody;

  /// No description provided for @goalAddMoney.
  ///
  /// In en, this message translates to:
  /// **'Add money'**
  String get goalAddMoney;

  /// No description provided for @goalTakeOut.
  ///
  /// In en, this message translates to:
  /// **'Take out'**
  String get goalTakeOut;

  /// No description provided for @goalTakeMoneyOut.
  ///
  /// In en, this message translates to:
  /// **'Take money out'**
  String get goalTakeMoneyOut;

  /// No description provided for @goalDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete this goal?'**
  String get goalDeleteTitle;

  /// No description provided for @goalDeleteBodyWithHistory.
  ///
  /// In en, this message translates to:
  /// **'{name} and its {count} recorded movements will be removed. The {amount} set aside is not a real account, so no money moves.'**
  String goalDeleteBodyWithHistory(String name, int count, String amount);

  /// No description provided for @goalDeleteBody.
  ///
  /// In en, this message translates to:
  /// **'{name} will be removed from your goals.'**
  String goalDeleteBody(String name);

  /// No description provided for @goalDeleted.
  ///
  /// In en, this message translates to:
  /// **'Goal deleted'**
  String get goalDeleted;

  /// No description provided for @goalTargetReachedNote.
  ///
  /// In en, this message translates to:
  /// **'Target reached. You saved {amount} for this.'**
  String goalTargetReachedNote(String amount);

  /// No description provided for @goalTargetReached.
  ///
  /// In en, this message translates to:
  /// **'Target reached'**
  String get goalTargetReached;

  /// No description provided for @goalAmountToGo.
  ///
  /// In en, this message translates to:
  /// **'{amount} to go'**
  String goalAmountToGo(String amount);

  /// No description provided for @goalAmountAvailable.
  ///
  /// In en, this message translates to:
  /// **'{amount} available'**
  String goalAmountAvailable(String amount);

  /// No description provided for @goalSavedOfTarget.
  ///
  /// In en, this message translates to:
  /// **'{saved} of {target} saved'**
  String goalSavedOfTarget(String saved, String target);

  /// No description provided for @goalComplete.
  ///
  /// In en, this message translates to:
  /// **'Complete'**
  String get goalComplete;

  /// No description provided for @goalCreated.
  ///
  /// In en, this message translates to:
  /// **'Goal created'**
  String get goalCreated;

  /// No description provided for @goalUpdated.
  ///
  /// In en, this message translates to:
  /// **'Goal updated'**
  String get goalUpdated;

  /// No description provided for @goalName.
  ///
  /// In en, this message translates to:
  /// **'Goal name'**
  String get goalName;

  /// No description provided for @goalNameHint.
  ///
  /// In en, this message translates to:
  /// **'Emergency fund'**
  String get goalNameHint;

  /// No description provided for @goalTargetAmount.
  ///
  /// In en, this message translates to:
  /// **'Target amount'**
  String get goalTargetAmount;

  /// No description provided for @goalTargetHelper.
  ///
  /// In en, this message translates to:
  /// **'How much you want to have put aside'**
  String get goalTargetHelper;

  /// No description provided for @goalAlreadySaved.
  ///
  /// In en, this message translates to:
  /// **'Already saved'**
  String get goalAlreadySaved;

  /// No description provided for @goalAlreadySavedHelper.
  ///
  /// In en, this message translates to:
  /// **'Optional. What you have put aside for this already.'**
  String get goalAlreadySavedHelper;

  /// No description provided for @goalOptional.
  ///
  /// In en, this message translates to:
  /// **'Optional'**
  String get goalOptional;

  /// No description provided for @goalClearDate.
  ///
  /// In en, this message translates to:
  /// **'Clear date'**
  String get goalClearDate;

  /// No description provided for @goalNoteHint.
  ///
  /// In en, this message translates to:
  /// **'Three months of essentials'**
  String get goalNoteHint;

  /// No description provided for @goalCompletionWarning.
  ///
  /// In en, this message translates to:
  /// **'You have already saved this much. Saving this target will mark the goal complete. Your history is kept.'**
  String get goalCompletionWarning;

  /// No description provided for @goalAddedTo.
  ///
  /// In en, this message translates to:
  /// **'Added to {name}'**
  String goalAddedTo(String name);

  /// No description provided for @goalTakenOutOf.
  ///
  /// In en, this message translates to:
  /// **'Taken out of {name}'**
  String goalTakenOutOf(String name);

  /// No description provided for @goalAmountToAdd.
  ///
  /// In en, this message translates to:
  /// **'Amount to add'**
  String get goalAmountToAdd;

  /// No description provided for @goalAmountToTakeOut.
  ///
  /// In en, this message translates to:
  /// **'Amount to take out'**
  String get goalAmountToTakeOut;

  /// No description provided for @goalAddHelper.
  ///
  /// In en, this message translates to:
  /// **'Money you have set aside for this goal'**
  String get goalAddHelper;

  /// No description provided for @goalTakeOutHelper.
  ///
  /// In en, this message translates to:
  /// **'Cannot be more than this goal holds'**
  String get goalTakeOutHelper;

  /// No description provided for @goalAddNoteHint.
  ///
  /// In en, this message translates to:
  /// **'Payday'**
  String get goalAddNoteHint;

  /// No description provided for @goalTakeOutNoteHint.
  ///
  /// In en, this message translates to:
  /// **'Emergency repair'**
  String get goalTakeOutNoteHint;

  /// No description provided for @goalWithdrawalNote.
  ///
  /// In en, this message translates to:
  /// **'Taking money out lowers what this goal holds. The movement stays in the history, so the goal still shows what happened.'**
  String get goalWithdrawalNote;

  /// No description provided for @goalAddToGoal.
  ///
  /// In en, this message translates to:
  /// **'Add to goal'**
  String get goalAddToGoal;

  /// No description provided for @goalsSavingToward.
  ///
  /// In en, this message translates to:
  /// **'Saving toward'**
  String get goalsSavingToward;

  /// No description provided for @goalsClosestFirst.
  ///
  /// In en, this message translates to:
  /// **'The closest to done first'**
  String get goalsClosestFirst;

  /// No description provided for @goalsNoneInProgressTitle.
  ///
  /// In en, this message translates to:
  /// **'Nothing in progress'**
  String get goalsNoneInProgressTitle;

  /// No description provided for @goalsAllDoneBody.
  ///
  /// In en, this message translates to:
  /// **'Every goal you set has been reached. Start another when you are ready.'**
  String get goalsAllDoneBody;

  /// No description provided for @goalsNoneBody.
  ///
  /// In en, this message translates to:
  /// **'Create a goal to start putting money aside.'**
  String get goalsNoneBody;

  /// No description provided for @goalsReached.
  ///
  /// In en, this message translates to:
  /// **'Reached'**
  String get goalsReached;

  /// No description provided for @goalsFinishedCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{One goal you finished} other{{count} goals you finished}}'**
  String goalsFinishedCount(int count);

  /// No description provided for @goalsEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No savings goals yet.'**
  String get goalsEmptyTitle;

  /// No description provided for @goalsEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Start saving toward something that matters to you. Set a target, put money aside when you can, and watch it add up.'**
  String get goalsEmptyBody;

  /// No description provided for @goalsOfTargetAcross.
  ///
  /// In en, this message translates to:
  /// **'of {amount} across active goals'**
  String goalsOfTargetAcross(String amount);

  /// No description provided for @goalsPercentToward.
  ///
  /// In en, this message translates to:
  /// **'{percent}% of what you are saving toward'**
  String goalsPercentToward(String percent);

  /// No description provided for @goalPicture.
  ///
  /// In en, this message translates to:
  /// **'Picture'**
  String get goalPicture;

  /// No description provided for @movementContribution.
  ///
  /// In en, this message translates to:
  /// **'Contribution'**
  String get movementContribution;

  /// No description provided for @movementWithdrawal.
  ///
  /// In en, this message translates to:
  /// **'Withdrawal'**
  String get movementWithdrawal;

  /// No description provided for @goalIconSavings.
  ///
  /// In en, this message translates to:
  /// **'Savings'**
  String get goalIconSavings;

  /// No description provided for @goalIconEducation.
  ///
  /// In en, this message translates to:
  /// **'Education'**
  String get goalIconEducation;

  /// No description provided for @goalIconTravel.
  ///
  /// In en, this message translates to:
  /// **'Travel'**
  String get goalIconTravel;

  /// No description provided for @goalIconHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get goalIconHome;

  /// No description provided for @goalIconVehicle.
  ///
  /// In en, this message translates to:
  /// **'Vehicle'**
  String get goalIconVehicle;

  /// No description provided for @goalIconBusiness.
  ///
  /// In en, this message translates to:
  /// **'Business'**
  String get goalIconBusiness;

  /// No description provided for @goalIconDevice.
  ///
  /// In en, this message translates to:
  /// **'Device'**
  String get goalIconDevice;

  /// No description provided for @validateGoalName.
  ///
  /// In en, this message translates to:
  /// **'Give this goal a name'**
  String get validateGoalName;

  /// No description provided for @validateGoalNameLong.
  ///
  /// In en, this message translates to:
  /// **'Keep the name under {max} characters'**
  String validateGoalNameLong(int max);

  /// No description provided for @validateTargetRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter a target amount'**
  String get validateTargetRequired;

  /// No description provided for @validateMoreThanTarget.
  ///
  /// In en, this message translates to:
  /// **'That is more than the target'**
  String get validateMoreThanTarget;

  /// No description provided for @validateDateFuture.
  ///
  /// In en, this message translates to:
  /// **'Choose a date in the future'**
  String get validateDateFuture;

  /// No description provided for @validateDateTooFar.
  ///
  /// In en, this message translates to:
  /// **'That is further ahead than this app plans for'**
  String get validateDateTooFar;

  /// No description provided for @validateGoalEmpty.
  ///
  /// In en, this message translates to:
  /// **'There is nothing in this goal to take out'**
  String get validateGoalEmpty;

  /// No description provided for @validateMoreThanGoalHolds.
  ///
  /// In en, this message translates to:
  /// **'That is more than this goal holds'**
  String get validateMoreThanGoalHolds;

  /// No description provided for @validateDateTodayOrPast.
  ///
  /// In en, this message translates to:
  /// **'Choose today or a past date'**
  String get validateDateTodayOrPast;

  /// No description provided for @noticeInboxEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Nothing to read'**
  String get noticeInboxEmptyTitle;

  /// No description provided for @noticeInboxEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'When a budget gets close to its limit, a savings goal reaches a milestone or a document is about to expire, it will appear here.'**
  String get noticeInboxEmptyBody;

  /// Top-bar action on the notification inbox. Kept short in both languages: it shares the bar with the title and a settings icon, and a long label overflows it on a narrow phone.
  ///
  /// In en, this message translates to:
  /// **'Mark all read'**
  String get noticeMarkAllRead;

  /// No description provided for @noticeSettingsTooltip.
  ///
  /// In en, this message translates to:
  /// **'Notification settings'**
  String get noticeSettingsTooltip;

  /// No description provided for @noticeDismiss.
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get noticeDismiss;

  /// No description provided for @noticeAllTitle.
  ///
  /// In en, this message translates to:
  /// **'All notifications'**
  String get noticeAllTitle;

  /// No description provided for @noticeAllSubtitle.
  ///
  /// In en, this message translates to:
  /// **'One switch for everything below.'**
  String get noticeAllSubtitle;

  /// No description provided for @noticeOnCount.
  ///
  /// In en, this message translates to:
  /// **'{on} of {total} on'**
  String noticeOnCount(int on, int total);

  /// No description provided for @noticeAllOff.
  ///
  /// In en, this message translates to:
  /// **'Off — nothing will be sent'**
  String get noticeAllOff;

  /// No description provided for @noticeGroupMoney.
  ///
  /// In en, this message translates to:
  /// **'Your money'**
  String get noticeGroupMoney;

  /// No description provided for @noticeGroupMoneySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Things that need you to do something about them.'**
  String get noticeGroupMoneySubtitle;

  /// No description provided for @noticeGroupReminders.
  ///
  /// In en, this message translates to:
  /// **'Reminders'**
  String get noticeGroupReminders;

  /// No description provided for @noticeGroupRemindersSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Nudges you asked for, at a time you choose.'**
  String get noticeGroupRemindersSubtitle;

  /// No description provided for @noticeGroupSummaries.
  ///
  /// In en, this message translates to:
  /// **'Summaries'**
  String get noticeGroupSummaries;

  /// No description provided for @noticeGroupSummariesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'A look back, once the month is done.'**
  String get noticeGroupSummariesSubtitle;

  /// No description provided for @noticeWhen.
  ///
  /// In en, this message translates to:
  /// **'When'**
  String get noticeWhen;

  /// No description provided for @noticeTime.
  ///
  /// In en, this message translates to:
  /// **'Time'**
  String get noticeTime;

  /// No description provided for @noticeDays.
  ///
  /// In en, this message translates to:
  /// **'Days'**
  String get noticeDays;

  /// No description provided for @noticeEveryDay.
  ///
  /// In en, this message translates to:
  /// **'Every day'**
  String get noticeEveryDay;

  /// No description provided for @noticeWhichDays.
  ///
  /// In en, this message translates to:
  /// **'Which days'**
  String get noticeWhichDays;

  /// No description provided for @noticeWhichDaysHint.
  ///
  /// In en, this message translates to:
  /// **'Choose none for every day.'**
  String get noticeWhichDaysHint;

  /// No description provided for @noticePrivacy.
  ///
  /// In en, this message translates to:
  /// **'Privacy'**
  String get noticePrivacy;

  /// No description provided for @noticePrivacySubtitle.
  ///
  /// In en, this message translates to:
  /// **'What a notification shows before you unlock.'**
  String get noticePrivacySubtitle;

  /// No description provided for @noticeHideAmounts.
  ///
  /// In en, this message translates to:
  /// **'Hide amounts'**
  String get noticeHideAmounts;

  /// No description provided for @noticeHideAmountsOn.
  ///
  /// In en, this message translates to:
  /// **'“Your budget update is ready.”'**
  String get noticeHideAmountsOn;

  /// No description provided for @noticeHideAmountsOff.
  ///
  /// In en, this message translates to:
  /// **'“You have used 90% of your Food budget.”'**
  String get noticeHideAmountsOff;

  /// No description provided for @noticeChannelBudgetAlerts.
  ///
  /// In en, this message translates to:
  /// **'Budget alerts'**
  String get noticeChannelBudgetAlerts;

  /// No description provided for @noticeChannelBudgetAlertsWhy.
  ///
  /// In en, this message translates to:
  /// **'When a budget is close to its limit, or past it.'**
  String get noticeChannelBudgetAlertsWhy;

  /// No description provided for @noticeChannelSavingsMilestones.
  ///
  /// In en, this message translates to:
  /// **'Savings milestones'**
  String get noticeChannelSavingsMilestones;

  /// No description provided for @noticeChannelSavingsMilestonesWhy.
  ///
  /// In en, this message translates to:
  /// **'When a goal reaches a quarter, half, three quarters or the whole thing.'**
  String get noticeChannelSavingsMilestonesWhy;

  /// No description provided for @noticeChannelSavingsReminders.
  ///
  /// In en, this message translates to:
  /// **'Savings reminders'**
  String get noticeChannelSavingsReminders;

  /// No description provided for @noticeChannelSavingsRemindersWhy.
  ///
  /// In en, this message translates to:
  /// **'A nudge to put something aside. Never a demand.'**
  String get noticeChannelSavingsRemindersWhy;

  /// No description provided for @noticeChannelTransactionReminders.
  ///
  /// In en, this message translates to:
  /// **'Record your spending'**
  String get noticeChannelTransactionReminders;

  /// No description provided for @noticeChannelTransactionRemindersWhy.
  ///
  /// In en, this message translates to:
  /// **'A daily prompt to record what you spent.'**
  String get noticeChannelTransactionRemindersWhy;

  /// No description provided for @noticeChannelMonthlySummary.
  ///
  /// In en, this message translates to:
  /// **'Monthly summary'**
  String get noticeChannelMonthlySummary;

  /// No description provided for @noticeChannelMonthlySummaryWhy.
  ///
  /// In en, this message translates to:
  /// **'What came in and what went out, once the month is over.'**
  String get noticeChannelMonthlySummaryWhy;

  /// No description provided for @noticeBlockedDenied.
  ///
  /// In en, this message translates to:
  /// **'Your phone is not showing LifePilot notifications. Your choices here are saved either way.'**
  String get noticeBlockedDenied;

  /// No description provided for @noticeAllowAction.
  ///
  /// In en, this message translates to:
  /// **'Allow notifications'**
  String get noticeAllowAction;

  /// No description provided for @noticeBlockedPermanently.
  ///
  /// In en, this message translates to:
  /// **'Android is set to block LifePilot notifications. You can turn them back on in Settings.'**
  String get noticeBlockedPermanently;

  /// No description provided for @noticeUnsupported.
  ///
  /// In en, this message translates to:
  /// **'This phone cannot show notifications. Everything else works as usual.'**
  String get noticeUnsupported;

  /// No description provided for @noticeBlockedUnknown.
  ///
  /// In en, this message translates to:
  /// **'We could not check whether this phone will show notifications. Try allowing them, or open your phone\'s settings.'**
  String get noticeBlockedUnknown;

  /// No description provided for @noticeLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'We could not load your notifications just now.'**
  String get noticeLoadFailed;

  /// No description provided for @noticeOfflineCatchUp.
  ///
  /// In en, this message translates to:
  /// **'We could not reach LifePilot. Your notifications will catch up when you are back online.'**
  String get noticeOfflineCatchUp;

  /// No description provided for @noticeSyncFailed.
  ///
  /// In en, this message translates to:
  /// **'We could not check for new notifications.'**
  String get noticeSyncFailed;

  /// No description provided for @noticeSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'We could not save that. Please try again.'**
  String get noticeSaveFailed;

  /// No description provided for @sessionExpired.
  ///
  /// In en, this message translates to:
  /// **'Your session has expired. Sign in again.'**
  String get sessionExpired;

  /// Name of the Android notification channel, shown in system settings.
  ///
  /// In en, this message translates to:
  /// **'Budgets and goals'**
  String get noticeAndroidChannelAlerts;

  /// No description provided for @noticeAndroidChannelAlertsWhy.
  ///
  /// In en, this message translates to:
  /// **'When a budget is close to its limit, or a savings goal reaches a milestone.'**
  String get noticeAndroidChannelAlertsWhy;

  /// No description provided for @noticeAndroidChannelReminders.
  ///
  /// In en, this message translates to:
  /// **'Reminders'**
  String get noticeAndroidChannelReminders;

  /// No description provided for @noticeAndroidChannelRemindersWhy.
  ///
  /// In en, this message translates to:
  /// **'Reminders you asked for, at the time you chose.'**
  String get noticeAndroidChannelRemindersWhy;

  /// No description provided for @reminderTransactionTitle.
  ///
  /// In en, this message translates to:
  /// **'Today in a minute'**
  String get reminderTransactionTitle;

  /// No description provided for @reminderTransactionBody.
  ///
  /// In en, this message translates to:
  /// **'Have you recorded today\'s spending?'**
  String get reminderTransactionBody;

  /// No description provided for @reminderSavingsTitle.
  ///
  /// In en, this message translates to:
  /// **'A little aside'**
  String get reminderSavingsTitle;

  /// No description provided for @reminderSavingsBody.
  ///
  /// In en, this message translates to:
  /// **'Anything you put toward a goal today counts.'**
  String get reminderSavingsBody;

  /// No description provided for @settingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Profile & settings'**
  String get settingsTitle;

  /// No description provided for @settingsPreferences.
  ///
  /// In en, this message translates to:
  /// **'Preferences'**
  String get settingsPreferences;

  /// No description provided for @settingsRegionRow.
  ///
  /// In en, this message translates to:
  /// **'Language, currency and region'**
  String get settingsRegionRow;

  /// No description provided for @settingsAppearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get settingsAppearance;

  /// No description provided for @themeSystem.
  ///
  /// In en, this message translates to:
  /// **'Match system'**
  String get themeSystem;

  /// No description provided for @themeLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get themeLight;

  /// No description provided for @themeDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get themeDark;

  /// No description provided for @themeSwitchToDark.
  ///
  /// In en, this message translates to:
  /// **'Switch to the dark theme'**
  String get themeSwitchToDark;

  /// No description provided for @themeSwitchToLight.
  ///
  /// In en, this message translates to:
  /// **'Switch to the light theme'**
  String get themeSwitchToLight;

  /// No description provided for @settingsAlertsRow.
  ///
  /// In en, this message translates to:
  /// **'Alerts and reminders'**
  String get settingsAlertsRow;

  /// No description provided for @settingsSecurityPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Security & privacy'**
  String get settingsSecurityPrivacy;

  /// No description provided for @settingsSecurity.
  ///
  /// In en, this message translates to:
  /// **'Security'**
  String get settingsSecurity;

  /// No description provided for @settingsSecuritySubtitle.
  ///
  /// In en, this message translates to:
  /// **'How you sign in, and what protects this app.'**
  String get settingsSecuritySubtitle;

  /// No description provided for @settingsYourData.
  ///
  /// In en, this message translates to:
  /// **'Your data'**
  String get settingsYourData;

  /// No description provided for @settingsYourDataSubtitle.
  ///
  /// In en, this message translates to:
  /// **'What is kept, where it goes, and how to leave.'**
  String get settingsYourDataSubtitle;

  /// No description provided for @settingsSubscription.
  ///
  /// In en, this message translates to:
  /// **'Subscription'**
  String get settingsSubscription;

  /// No description provided for @settingsYourPlan.
  ///
  /// In en, this message translates to:
  /// **'Your plan'**
  String get settingsYourPlan;

  /// No description provided for @settingsPlanPremium.
  ///
  /// In en, this message translates to:
  /// **'Premium, switched on for review'**
  String get settingsPlanPremium;

  /// No description provided for @settingsPlanFree.
  ///
  /// In en, this message translates to:
  /// **'Free — see what Premium adds'**
  String get settingsPlanFree;

  /// No description provided for @settingsHelpSupport.
  ///
  /// In en, this message translates to:
  /// **'Help & support'**
  String get settingsHelpSupport;

  /// No description provided for @settingsHelpRow.
  ///
  /// In en, this message translates to:
  /// **'Help, contact and legal'**
  String get settingsHelpRow;

  /// No description provided for @settingsReviewControls.
  ///
  /// In en, this message translates to:
  /// **'Review controls'**
  String get settingsReviewControls;

  /// No description provided for @settingsReviewControlsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Development aids. These go away with the mock data.'**
  String get settingsReviewControlsSubtitle;

  /// No description provided for @settingsEmptyDashboard.
  ///
  /// In en, this message translates to:
  /// **'Show the empty dashboard'**
  String get settingsEmptyDashboard;

  /// No description provided for @settingsEmptyDashboardSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Reports an account with nothing recorded yet.'**
  String get settingsEmptyDashboardSubtitle;

  /// No description provided for @settingsBreakReads.
  ///
  /// In en, this message translates to:
  /// **'Break every read'**
  String get settingsBreakReads;

  /// No description provided for @settingsBreakReadsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Every list fails to load, so its error state can be looked at. Takes effect the next time a screen loads.'**
  String get settingsBreakReadsSubtitle;

  /// No description provided for @settingsFailAssistant.
  ///
  /// In en, this message translates to:
  /// **'Make the assistant fail'**
  String get settingsFailAssistant;

  /// No description provided for @settingsFailAssistantSubtitle.
  ///
  /// In en, this message translates to:
  /// **'The next question comes back as an error, so the retry path can be seen.'**
  String get settingsFailAssistantSubtitle;

  /// No description provided for @settingsRecentFailures.
  ///
  /// In en, this message translates to:
  /// **'Recent failures'**
  String get settingsRecentFailures;

  /// No description provided for @settingsRecentFailuresCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Nothing has gone wrong} =1{1 noticed this session} other{{count} noticed this session}}'**
  String settingsRecentFailuresCount(int count);

  /// No description provided for @settingsRecentFailuresNone.
  ///
  /// In en, this message translates to:
  /// **'Nothing has gone wrong since the app started.'**
  String get settingsRecentFailuresNone;

  /// No description provided for @settingsShowcase.
  ///
  /// In en, this message translates to:
  /// **'Design system showcase'**
  String get settingsShowcase;

  /// No description provided for @settingsAccount.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get settingsAccount;

  /// No description provided for @settingsSignOut.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get settingsSignOut;

  /// No description provided for @settingsSignOutQuestion.
  ///
  /// In en, this message translates to:
  /// **'Sign out?'**
  String get settingsSignOutQuestion;

  /// No description provided for @settingsSignOutBody.
  ///
  /// In en, this message translates to:
  /// **'Your transactions, budgets and goals stay on this device. You will set up again the next time you sign in.'**
  String get settingsSignOutBody;

  /// No description provided for @settingsDeleteAccount.
  ///
  /// In en, this message translates to:
  /// **'Delete account'**
  String get settingsDeleteAccount;

  /// No description provided for @settingsDeleteAccountSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Removes your account and everything in it.'**
  String get settingsDeleteAccountSubtitle;

  /// No description provided for @prefLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get prefLanguage;

  /// No description provided for @prefLanguageNote.
  ///
  /// In en, this message translates to:
  /// **'Every screen is written in both English and Kiswahili. Changing this changes the app straight away.'**
  String get prefLanguageNote;

  /// No description provided for @prefCountry.
  ///
  /// In en, this message translates to:
  /// **'Country'**
  String get prefCountry;

  /// No description provided for @prefCountryNote.
  ///
  /// In en, this message translates to:
  /// **'Changing country suggests its currency. You can set the currency to anything you like below.'**
  String get prefCountryNote;

  /// No description provided for @prefCurrencyNote.
  ///
  /// In en, this message translates to:
  /// **'Amounts already recorded keep the currency they were recorded in. Nothing is converted.'**
  String get prefCurrencyNote;

  /// No description provided for @prefTimezone.
  ///
  /// In en, this message translates to:
  /// **'Timezone'**
  String get prefTimezone;

  /// No description provided for @prefTimezoneNote.
  ///
  /// In en, this message translates to:
  /// **'Decides when your day ends, which is what \"today\" and \"this month\" are measured against.'**
  String get prefTimezoneNote;

  /// No description provided for @planFree.
  ///
  /// In en, this message translates to:
  /// **'Free'**
  String get planFree;

  /// No description provided for @planPremium.
  ///
  /// In en, this message translates to:
  /// **'Premium'**
  String get planPremium;

  /// No description provided for @planFreeBody.
  ///
  /// In en, this message translates to:
  /// **'Everything you need to run your money. Premium adds higher limits and deeper reports.'**
  String get planFreeBody;

  /// No description provided for @planPremiumBody.
  ///
  /// In en, this message translates to:
  /// **'Every limit lifted, and the deeper reports unlocked.'**
  String get planPremiumBody;

  /// No description provided for @secSigningIn.
  ///
  /// In en, this message translates to:
  /// **'Signing in'**
  String get secSigningIn;

  /// No description provided for @secSigningInMock.
  ///
  /// In en, this message translates to:
  /// **'LifePilot will use your Google account.'**
  String get secSigningInMock;

  /// No description provided for @secSigningInReal.
  ///
  /// In en, this message translates to:
  /// **'LifePilot uses your Google account.'**
  String get secSigningInReal;

  /// No description provided for @secSignedInAs.
  ///
  /// In en, this message translates to:
  /// **'Signed in as'**
  String get secSignedInAs;

  /// No description provided for @secNotSignedIn.
  ///
  /// In en, this message translates to:
  /// **'Not signed in'**
  String get secNotSignedIn;

  /// No description provided for @secDemo.
  ///
  /// In en, this message translates to:
  /// **'Demo'**
  String get secDemo;

  /// No description provided for @secNoPasswordTitle.
  ///
  /// In en, this message translates to:
  /// **'No password to remember'**
  String get secNoPasswordTitle;

  /// No description provided for @secNoPasswordBody.
  ///
  /// In en, this message translates to:
  /// **'There is no LifePilot password — Google handles who you are, so there is nothing here to lose or reuse.'**
  String get secNoPasswordBody;

  /// No description provided for @secKeystoreTitle.
  ///
  /// In en, this message translates to:
  /// **'Your sign-in is kept in the phone keystore'**
  String get secKeystoreTitle;

  /// No description provided for @secKeystoreBody.
  ///
  /// In en, this message translates to:
  /// **'The proof that you signed in is encrypted by Android itself, not stored with your settings. It is deleted the moment you sign out.'**
  String get secKeystoreBody;

  /// No description provided for @secMockBuildNote.
  ///
  /// In en, this message translates to:
  /// **'This build signs in with a stand-in rather than Google: the name and email are invented and no account is contacted. A build with Google credentials compiled into it uses the real thing.'**
  String get secMockBuildNote;

  /// No description provided for @secLockingTitle.
  ///
  /// In en, this message translates to:
  /// **'Locking the app'**
  String get secLockingTitle;

  /// No description provided for @secRequireUnlock.
  ///
  /// In en, this message translates to:
  /// **'Require unlock to open'**
  String get secRequireUnlock;

  /// No description provided for @secRequireUnlockBody.
  ///
  /// In en, this message translates to:
  /// **'A screen lock in front of your figures, for a shared phone.'**
  String get secRequireUnlockBody;

  /// No description provided for @secBiometrics.
  ///
  /// In en, this message translates to:
  /// **'Use fingerprint or face'**
  String get secBiometrics;

  /// No description provided for @secBiometricsBody.
  ///
  /// In en, this message translates to:
  /// **'Unlock with whatever this phone already uses.'**
  String get secBiometricsBody;

  /// No description provided for @secLockNote.
  ///
  /// In en, this message translates to:
  /// **'Both of these are switched off and cannot be turned on yet — the lock itself arrives with the account service. They are here so the setting is where it will be.'**
  String get secLockNote;

  /// No description provided for @secDataSubtitle.
  ///
  /// In en, this message translates to:
  /// **'What LifePilot holds, and where it is.'**
  String get secDataSubtitle;

  /// No description provided for @secOnThisPhoneTitle.
  ///
  /// In en, this message translates to:
  /// **'Everything stays on this phone'**
  String get secOnThisPhoneTitle;

  /// No description provided for @secOnThisPhoneBody.
  ///
  /// In en, this message translates to:
  /// **'Transactions, budgets, goals and conversations are stored on this device. No server has them, because there is no server yet.'**
  String get secOnThisPhoneBody;

  /// No description provided for @secPrivacyPolicy.
  ///
  /// In en, this message translates to:
  /// **'Privacy policy'**
  String get secPrivacyPolicy;

  /// No description provided for @secPrivacyPolicyBody.
  ///
  /// In en, this message translates to:
  /// **'The policy is written alongside the account service, and will open here when it exists.'**
  String get secPrivacyPolicyBody;

  /// No description provided for @secPrivacyTodayNote.
  ///
  /// In en, this message translates to:
  /// **'What is true today: everything you record stays on this phone, nothing is uploaded, and no third party receives any of it.'**
  String get secPrivacyTodayNote;

  /// No description provided for @secLeaving.
  ///
  /// In en, this message translates to:
  /// **'Leaving'**
  String get secLeaving;

  /// No description provided for @secDeleteNote.
  ///
  /// In en, this message translates to:
  /// **'Deleting is permanent once the account service is live. In this build nothing is removed — the screen is here so the wording and the confirmation can be reviewed first.'**
  String get secDeleteNote;

  /// No description provided for @helpGettingHelp.
  ///
  /// In en, this message translates to:
  /// **'Getting help'**
  String get helpGettingHelp;

  /// No description provided for @helpCentre.
  ///
  /// In en, this message translates to:
  /// **'Help centre'**
  String get helpCentre;

  /// No description provided for @helpCentreSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Guides for everything in the app.'**
  String get helpCentreSubtitle;

  /// No description provided for @helpCentreBody.
  ///
  /// In en, this message translates to:
  /// **'Written guides live on the web, and this opens them. They are written alongside the public release.'**
  String get helpCentreBody;

  /// No description provided for @helpFaq.
  ///
  /// In en, this message translates to:
  /// **'Common questions'**
  String get helpFaq;

  /// No description provided for @helpFaqSubtitle.
  ///
  /// In en, this message translates to:
  /// **'The things people ask first.'**
  String get helpFaqSubtitle;

  /// No description provided for @helpFaqBody.
  ///
  /// In en, this message translates to:
  /// **'A short list of answers — how budgets are measured, why the net is not a balance, what the assistant can see. It arrives with the help centre.'**
  String get helpFaqBody;

  /// No description provided for @helpGettingInTouch.
  ///
  /// In en, this message translates to:
  /// **'Getting in touch'**
  String get helpGettingInTouch;

  /// No description provided for @helpContact.
  ///
  /// In en, this message translates to:
  /// **'Contact support'**
  String get helpContact;

  /// No description provided for @helpContactSubtitle.
  ///
  /// In en, this message translates to:
  /// **'A person, for anything the guides do not cover.'**
  String get helpContactSubtitle;

  /// No description provided for @helpContactBody.
  ///
  /// In en, this message translates to:
  /// **'This opens a message to the support team with your app version attached — and nothing else, unless you add it. There is no inbox behind it yet.'**
  String get helpContactBody;

  /// No description provided for @helpFeedback.
  ///
  /// In en, this message translates to:
  /// **'Send feedback'**
  String get helpFeedback;

  /// No description provided for @helpFeedbackSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Tell us what is wrong, or what is missing.'**
  String get helpFeedbackSubtitle;

  /// No description provided for @helpFeedbackBody.
  ///
  /// In en, this message translates to:
  /// **'Somewhere to say what is not working without filing it as a support request. The route to the team is built with the backend.'**
  String get helpFeedbackBody;

  /// No description provided for @helpLegal.
  ///
  /// In en, this message translates to:
  /// **'Legal'**
  String get helpLegal;

  /// No description provided for @helpTerms.
  ///
  /// In en, this message translates to:
  /// **'Terms of service'**
  String get helpTerms;

  /// No description provided for @helpTermsBody.
  ///
  /// In en, this message translates to:
  /// **'The terms are written before the public release, and will open here.'**
  String get helpTermsBody;

  /// No description provided for @helpVersion.
  ///
  /// In en, this message translates to:
  /// **'Version {version}'**
  String helpVersion(String version);

  /// No description provided for @helpNotWiredUp.
  ///
  /// In en, this message translates to:
  /// **'Not wired up in this build.'**
  String get helpNotWiredUp;

  /// No description provided for @subPlanTitle.
  ///
  /// In en, this message translates to:
  /// **'Your plan'**
  String get subPlanTitle;

  /// No description provided for @subNoBillingNote.
  ///
  /// In en, this message translates to:
  /// **'Prices are not set and no payment can be taken: there is no billing in this build. Switching plans here only changes what this app shows you.'**
  String get subNoBillingNote;

  /// No description provided for @subYourSubscription.
  ///
  /// In en, this message translates to:
  /// **'Your subscription'**
  String get subYourSubscription;

  /// No description provided for @subWouldRenew.
  ///
  /// In en, this message translates to:
  /// **'Would renew'**
  String get subWouldRenew;

  /// No description provided for @subManage.
  ///
  /// In en, this message translates to:
  /// **'Manage subscription'**
  String get subManage;

  /// No description provided for @subManageSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Opens the store account that owns the purchase, once there is one.'**
  String get subManageSubtitle;

  /// No description provided for @subManageTitle.
  ///
  /// In en, this message translates to:
  /// **'Managing a subscription'**
  String get subManageTitle;

  /// No description provided for @subManageBody.
  ///
  /// In en, this message translates to:
  /// **'Changing or cancelling a plan happens in the app store that took the payment. There is no purchase to manage yet.'**
  String get subManageBody;

  /// No description provided for @subWhatPremiumAdds.
  ///
  /// In en, this message translates to:
  /// **'What Premium adds'**
  String get subWhatPremiumAdds;

  /// No description provided for @subOnEveryPlan.
  ///
  /// In en, this message translates to:
  /// **'On every plan'**
  String get subOnEveryPlan;

  /// No description provided for @subSwitchBackToFree.
  ///
  /// In en, this message translates to:
  /// **'Switch back to Free'**
  String get subSwitchBackToFree;

  /// No description provided for @subTryPremium.
  ///
  /// In en, this message translates to:
  /// **'Try Premium (review only)'**
  String get subTryPremium;

  /// No description provided for @subRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore purchases'**
  String get subRestore;

  /// No description provided for @subRestoreTitle.
  ///
  /// In en, this message translates to:
  /// **'Restoring purchases'**
  String get subRestoreTitle;

  /// No description provided for @subRestoreBody.
  ///
  /// In en, this message translates to:
  /// **'This asks the app store what you have already bought and puts it back. With no store and no purchases, there is nothing to restore.'**
  String get subRestoreBody;

  /// No description provided for @subProposalNote.
  ///
  /// In en, this message translates to:
  /// **'The features listed are a proposal, not a commitment. Nothing in the app currently checks which plan you are on.'**
  String get subProposalNote;

  /// No description provided for @subSwitchQuestion.
  ///
  /// In en, this message translates to:
  /// **'Switch to Premium?'**
  String get subSwitchQuestion;

  /// No description provided for @subSwitchBody.
  ///
  /// In en, this message translates to:
  /// **'No payment is taken and no account is charged. This changes a setting on this phone so the Premium screens can be reviewed.'**
  String get subSwitchBody;

  /// No description provided for @subSwitch.
  ///
  /// In en, this message translates to:
  /// **'Switch'**
  String get subSwitch;

  /// No description provided for @subSwitchedOn.
  ///
  /// In en, this message translates to:
  /// **'Premium switched on for review'**
  String get subSwitchedOn;

  /// No description provided for @subSwitchBackQuestion.
  ///
  /// In en, this message translates to:
  /// **'Switch back to Free?'**
  String get subSwitchBackQuestion;

  /// No description provided for @subSwitchBackBody.
  ///
  /// In en, this message translates to:
  /// **'Nothing is refunded, because nothing was charged.'**
  String get subSwitchBackBody;

  /// No description provided for @subSwitchBack.
  ///
  /// In en, this message translates to:
  /// **'Switch back'**
  String get subSwitchBack;

  /// No description provided for @subBackOnFree.
  ///
  /// In en, this message translates to:
  /// **'Back on the free plan'**
  String get subBackOnFree;

  /// No description provided for @subOnFree.
  ///
  /// In en, this message translates to:
  /// **'You are on the free plan.'**
  String get subOnFree;

  /// No description provided for @subOnPremium.
  ///
  /// In en, this message translates to:
  /// **'You are on Premium.'**
  String get subOnPremium;

  /// No description provided for @subFeatureTransactions.
  ///
  /// In en, this message translates to:
  /// **'Recording transactions'**
  String get subFeatureTransactions;

  /// No description provided for @subFeatureBudgetsGoals.
  ///
  /// In en, this message translates to:
  /// **'Budgets and savings goals'**
  String get subFeatureBudgetsGoals;

  /// No description provided for @subFeatureReports.
  ///
  /// In en, this message translates to:
  /// **'Monthly and yearly reports'**
  String get subFeatureReports;

  /// No description provided for @subFeatureVoice.
  ///
  /// In en, this message translates to:
  /// **'Speaking a transaction'**
  String get subFeatureVoice;

  /// No description provided for @subFeatureAssistant.
  ///
  /// In en, this message translates to:
  /// **'Assistant questions'**
  String get subFeatureAssistant;

  /// No description provided for @subFeatureComparisons.
  ///
  /// In en, this message translates to:
  /// **'Year-on-year comparisons'**
  String get subFeatureComparisons;

  /// No description provided for @subFeatureInsights.
  ///
  /// In en, this message translates to:
  /// **'Spending insights'**
  String get subFeatureInsights;

  /// No description provided for @subFeatureExport.
  ///
  /// In en, this message translates to:
  /// **'Exporting your data'**
  String get subFeatureExport;

  /// No description provided for @subUnlimited.
  ///
  /// In en, this message translates to:
  /// **'Unlimited'**
  String get subUnlimited;

  /// No description provided for @subIncluded.
  ///
  /// In en, this message translates to:
  /// **'Included'**
  String get subIncluded;

  /// No description provided for @subTenADay.
  ///
  /// In en, this message translates to:
  /// **'10 a day'**
  String get subTenADay;

  /// No description provided for @subTwentyADay.
  ///
  /// In en, this message translates to:
  /// **'20 a day'**
  String get subTwentyADay;

  /// No description provided for @subTwoHundredADay.
  ///
  /// In en, this message translates to:
  /// **'200 a day'**
  String get subTwoHundredADay;

  /// No description provided for @subThisYearAndLast.
  ///
  /// In en, this message translates to:
  /// **'This year and last'**
  String get subThisYearAndLast;

  /// No description provided for @subEveryYear.
  ///
  /// In en, this message translates to:
  /// **'Every year you have recorded'**
  String get subEveryYear;

  /// No description provided for @subCategoryBreakdown.
  ///
  /// In en, this message translates to:
  /// **'Category breakdown'**
  String get subCategoryBreakdown;

  /// No description provided for @subTrendsAndOutliers.
  ///
  /// In en, this message translates to:
  /// **'Trends, outliers and what changed'**
  String get subTrendsAndOutliers;

  /// No description provided for @subCsv.
  ///
  /// In en, this message translates to:
  /// **'CSV'**
  String get subCsv;

  /// No description provided for @subCsvAndPdf.
  ///
  /// In en, this message translates to:
  /// **'CSV and PDF reports'**
  String get subCsvAndPdf;

  /// No description provided for @profileTitle.
  ///
  /// In en, this message translates to:
  /// **'Your profile'**
  String get profileTitle;

  /// No description provided for @profileUpdated.
  ///
  /// In en, this message translates to:
  /// **'Profile updated'**
  String get profileUpdated;

  /// No description provided for @profileInitialsNote.
  ///
  /// In en, this message translates to:
  /// **'Your initials, for now'**
  String get profileInitialsNote;

  /// No description provided for @profilePhotoNote.
  ///
  /// In en, this message translates to:
  /// **'Uploading a photo arrives with the account service. Until then everyone gets their initials, which need no upload, no storage and no moderation.'**
  String get profilePhotoNote;

  /// No description provided for @profileName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get profileName;

  /// No description provided for @profileNameHint.
  ///
  /// In en, this message translates to:
  /// **'Amina Hassan'**
  String get profileNameHint;

  /// No description provided for @profileNameHelper.
  ///
  /// In en, this message translates to:
  /// **'How the app greets you.'**
  String get profileNameHelper;

  /// No description provided for @profilePhone.
  ///
  /// In en, this message translates to:
  /// **'Phone'**
  String get profilePhone;

  /// No description provided for @profilePhoneHelper.
  ///
  /// In en, this message translates to:
  /// **'Optional. Nothing is sent to it in this phase.'**
  String get profilePhoneHelper;

  /// No description provided for @profileCountryNote.
  ///
  /// In en, this message translates to:
  /// **'Sets the dialling code and suggests a currency. Change the currency itself under Preferences.'**
  String get profileCountryNote;

  /// No description provided for @onbTagline.
  ///
  /// In en, this message translates to:
  /// **'Your money, made simple.'**
  String get onbTagline;

  /// No description provided for @onbWelcomeBody.
  ///
  /// In en, this message translates to:
  /// **'Take control of your money with a simple way to track spending, manage budgets and reach your savings goals.'**
  String get onbWelcomeBody;

  /// No description provided for @onbContinueWithGoogle.
  ///
  /// In en, this message translates to:
  /// **'Continue with Google'**
  String get onbContinueWithGoogle;

  /// No description provided for @onbSigningInWithGoogle.
  ///
  /// In en, this message translates to:
  /// **'Signing in with Google'**
  String get onbSigningInWithGoogle;

  /// No description provided for @onbSignInCancelled.
  ///
  /// In en, this message translates to:
  /// **'Sign-in cancelled. Tap below whenever you are ready.'**
  String get onbSignInCancelled;

  /// No description provided for @onbDemoSignInNote.
  ///
  /// In en, this message translates to:
  /// **'Demo sign-in: no Google account is contacted and the details are invented.'**
  String get onbDemoSignInNote;

  /// No description provided for @onbMockOutcomeTitle.
  ///
  /// In en, this message translates to:
  /// **'Mock sign-in outcome'**
  String get onbMockOutcomeTitle;

  /// No description provided for @onbMockOutcomeBody.
  ///
  /// In en, this message translates to:
  /// **'Review only. Chooses what the mock provider returns next. No Google service is contacted in this phase.'**
  String get onbMockOutcomeBody;

  /// No description provided for @onbMockSucceed.
  ///
  /// In en, this message translates to:
  /// **'Succeed'**
  String get onbMockSucceed;

  /// No description provided for @onbMockFail.
  ///
  /// In en, this message translates to:
  /// **'Fail'**
  String get onbMockFail;

  /// No description provided for @onbAgreePrefix.
  ///
  /// In en, this message translates to:
  /// **'By continuing you agree to our'**
  String get onbAgreePrefix;

  /// No description provided for @onbTerms.
  ///
  /// In en, this message translates to:
  /// **'Terms of Service'**
  String get onbTerms;

  /// No description provided for @onbTermsBody.
  ///
  /// In en, this message translates to:
  /// **'The full terms will be published before launch. LifePilot Finance is in development and this build stores nothing on a server.'**
  String get onbTermsBody;

  /// No description provided for @onbPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Privacy Policy'**
  String get onbPrivacy;

  /// No description provided for @onbPrivacyMockBody.
  ///
  /// In en, this message translates to:
  /// **'The full policy will be published before launch. This build signs in with a mock provider and contacts no Google service.'**
  String get onbPrivacyMockBody;

  /// No description provided for @onbPrivacyRealBody.
  ///
  /// In en, this message translates to:
  /// **'The full policy will be published before launch. Signing in asks Google who you are; your name and email come back to this phone and stay here.'**
  String get onbPrivacyRealBody;

  /// No description provided for @onbStepOf.
  ///
  /// In en, this message translates to:
  /// **'Step {step} of {total}'**
  String onbStepOf(int step, int total);

  /// No description provided for @onbAboutYou.
  ///
  /// In en, this message translates to:
  /// **'About you'**
  String get onbAboutYou;

  /// No description provided for @onbAboutYouSubtitle.
  ///
  /// In en, this message translates to:
  /// **'We have filled in what Google told us. Change anything that is not right.'**
  String get onbAboutYouSubtitle;

  /// No description provided for @onbLeaveSetupTooltip.
  ///
  /// In en, this message translates to:
  /// **'Leave setup'**
  String get onbLeaveSetupTooltip;

  /// No description provided for @onbLeaveSetupTitle.
  ///
  /// In en, this message translates to:
  /// **'Leave setup?'**
  String get onbLeaveSetupTitle;

  /// No description provided for @onbLeaveSetupBody.
  ///
  /// In en, this message translates to:
  /// **'You will be signed out and returned to the welcome screen. Nothing you have entered is saved yet.'**
  String get onbLeaveSetupBody;

  /// No description provided for @onbLeave.
  ///
  /// In en, this message translates to:
  /// **'Leave'**
  String get onbLeave;

  /// No description provided for @onbKeepSettingUp.
  ///
  /// In en, this message translates to:
  /// **'Keep setting up'**
  String get onbKeepSettingUp;

  /// No description provided for @onbYourName.
  ///
  /// In en, this message translates to:
  /// **'Your name'**
  String get onbYourName;

  /// No description provided for @onbYourNameHint.
  ///
  /// In en, this message translates to:
  /// **'How should we greet you?'**
  String get onbYourNameHint;

  /// No description provided for @onbPhoneNumber.
  ///
  /// In en, this message translates to:
  /// **'Phone number'**
  String get onbPhoneNumber;

  /// No description provided for @onbPhoneHelper.
  ///
  /// In en, this message translates to:
  /// **'Optional. For mobile money later.'**
  String get onbPhoneHelper;

  /// No description provided for @onbEmail.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get onbEmail;

  /// No description provided for @onbEmailSemantics.
  ///
  /// In en, this message translates to:
  /// **'Email, {email}, from your Google account and not editable'**
  String onbEmailSemantics(String email);

  /// No description provided for @onbFromGoogle.
  ///
  /// In en, this message translates to:
  /// **'From your Google account'**
  String get onbFromGoogle;

  /// No description provided for @onbPreferencesTitle.
  ///
  /// In en, this message translates to:
  /// **'Your preferences'**
  String get onbPreferencesTitle;

  /// No description provided for @onbPreferencesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'These shape how amounts and dates appear. You can change them later in Settings.'**
  String get onbPreferencesSubtitle;

  /// No description provided for @onbCountryNote.
  ///
  /// In en, this message translates to:
  /// **'Sets your currency to match. Change it below if you budget in something else.'**
  String get onbCountryNote;

  /// No description provided for @onbLanguageNote.
  ///
  /// In en, this message translates to:
  /// **'Every screen is written in both languages. Choose one now and the app follows it straight away.'**
  String get onbLanguageNote;

  /// No description provided for @onbAllSet.
  ///
  /// In en, this message translates to:
  /// **'You are all set, {name}'**
  String onbAllSet(String name);

  /// No description provided for @onbAllSetSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Here is what we have. Change anything that is not right.'**
  String get onbAllSetSubtitle;

  /// No description provided for @onbStartUsing.
  ///
  /// In en, this message translates to:
  /// **'Start using LifePilot'**
  String get onbStartUsing;

  /// No description provided for @onbNotAdded.
  ///
  /// In en, this message translates to:
  /// **'Not added'**
  String get onbNotAdded;

  /// No description provided for @onbEditField.
  ///
  /// In en, this message translates to:
  /// **'Edit {field}'**
  String onbEditField(String field);

  /// No description provided for @validateNameRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter your name so we know what to call you'**
  String get validateNameRequired;

  /// No description provided for @validateNameShort.
  ///
  /// In en, this message translates to:
  /// **'That looks too short — use at least {min} characters'**
  String validateNameShort(int min);

  /// No description provided for @validateNameLong.
  ///
  /// In en, this message translates to:
  /// **'Keep your name under {max} characters'**
  String validateNameLong(int max);

  /// No description provided for @validateNameLetters.
  ///
  /// In en, this message translates to:
  /// **'A name needs at least one letter'**
  String get validateNameLetters;

  /// No description provided for @validatePhoneDigits.
  ///
  /// In en, this message translates to:
  /// **'Use digits only, optionally starting with +'**
  String get validatePhoneDigits;

  /// No description provided for @validatePhoneShort.
  ///
  /// In en, this message translates to:
  /// **'That number looks too short'**
  String get validatePhoneShort;

  /// No description provided for @validatePhoneLong.
  ///
  /// In en, this message translates to:
  /// **'That number looks too long'**
  String get validatePhoneLong;

  /// No description provided for @authGenericFailure.
  ///
  /// In en, this message translates to:
  /// **'Could not sign in with Google. Check your connection and try again.'**
  String get authGenericFailure;

  /// No description provided for @authUnsupportedPlatform.
  ///
  /// In en, this message translates to:
  /// **'Google sign-in cannot open on this device. Please try the Android app on a phone with Google Play services.'**
  String get authUnsupportedPlatform;

  /// No description provided for @authKeystoreFailure.
  ///
  /// In en, this message translates to:
  /// **'Signed in with Google, but this phone could not store the sign-in securely. Please try again.'**
  String get authKeystoreFailure;

  /// No description provided for @authNoGoogleAccount.
  ///
  /// In en, this message translates to:
  /// **'There is no Google account on this phone yet. Add one in the phone settings, then try again.'**
  String get authNoGoogleAccount;

  /// No description provided for @authInterrupted.
  ///
  /// In en, this message translates to:
  /// **'Sign-in stopped before it finished. Please try again.'**
  String get authInterrupted;

  /// No description provided for @authUiUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Google could not open its sign-in screen. Please try again.'**
  String get authUiUnavailable;

  /// No description provided for @authMisconfigured.
  ///
  /// In en, this message translates to:
  /// **'This build of LifePilot is missing its Google sign-in setup, so signing in cannot work yet. Nothing on this screen will fix it.'**
  String get authMisconfigured;

  /// No description provided for @authPlayServices.
  ///
  /// In en, this message translates to:
  /// **'Google sign-in is unavailable on this device. It needs an up to date Google Play services.'**
  String get authPlayServices;

  /// No description provided for @authUserMismatch.
  ///
  /// In en, this message translates to:
  /// **'That is a different Google account from the one in use. Sign out first, then sign in with the account you want.'**
  String get authUserMismatch;

  /// No description provided for @asstTitle.
  ///
  /// In en, this message translates to:
  /// **'Assistant'**
  String get asstTitle;

  /// No description provided for @asstNewConversation.
  ///
  /// In en, this message translates to:
  /// **'New conversation'**
  String get asstNewConversation;

  /// No description provided for @asstHistoryTooltip.
  ///
  /// In en, this message translates to:
  /// **'Conversation history'**
  String get asstHistoryTooltip;

  /// No description provided for @asstGreeting.
  ///
  /// In en, this message translates to:
  /// **'Hi! I\'m your LifePilot assistant.'**
  String get asstGreeting;

  /// No description provided for @asstIntro.
  ///
  /// In en, this message translates to:
  /// **'I can help you understand your spending, follow your budgets and see how your savings are going — all from what you record here.'**
  String get asstIntro;

  /// No description provided for @asstTryAsking.
  ///
  /// In en, this message translates to:
  /// **'Try asking'**
  String get asstTryAsking;

  /// No description provided for @asstComposerHint.
  ///
  /// In en, this message translates to:
  /// **'Ask about your money'**
  String get asstComposerHint;

  /// No description provided for @asstSend.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get asstSend;

  /// No description provided for @asstPrivacyNote.
  ///
  /// In en, this message translates to:
  /// **'Answers come from what you record in LifePilot — nothing else. This is general guidance, not financial advice.'**
  String get asstPrivacyNote;

  /// No description provided for @asstThinking.
  ///
  /// In en, this message translates to:
  /// **'Thinking'**
  String get asstThinking;

  /// No description provided for @asstThinkingEllipsis.
  ///
  /// In en, this message translates to:
  /// **'Thinking…'**
  String get asstThinkingEllipsis;

  /// No description provided for @asstNotSent.
  ///
  /// In en, this message translates to:
  /// **'Not sent'**
  String get asstNotSent;

  /// No description provided for @asstYouAsked.
  ///
  /// In en, this message translates to:
  /// **'You asked'**
  String get asstYouAsked;

  /// No description provided for @asstAnswered.
  ///
  /// In en, this message translates to:
  /// **'Assistant answered'**
  String get asstAnswered;

  /// Screen-reader label for one chat bubble.
  ///
  /// In en, this message translates to:
  /// **'{who}: {text}'**
  String a11yChatTurn(String who, String text);

  /// No description provided for @asstConversations.
  ///
  /// In en, this message translates to:
  /// **'Conversations'**
  String get asstConversations;

  /// No description provided for @asstConversation.
  ///
  /// In en, this message translates to:
  /// **'Conversation'**
  String get asstConversation;

  /// No description provided for @asstOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get asstOpen;

  /// No description provided for @asstDeleteConversation.
  ///
  /// In en, this message translates to:
  /// **'Delete conversation'**
  String get asstDeleteConversation;

  /// No description provided for @asstDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete this conversation?'**
  String get asstDeleteTitle;

  /// No description provided for @asstDeleteBody.
  ///
  /// In en, this message translates to:
  /// **'\"{title}\" and its {count} messages will be removed. Your transactions, budgets and goals are not affected.'**
  String asstDeleteBody(String title, int count);

  /// No description provided for @asstDeleted.
  ///
  /// In en, this message translates to:
  /// **'Conversation deleted'**
  String get asstDeleted;

  /// No description provided for @asstNoHistoryTitle.
  ///
  /// In en, this message translates to:
  /// **'No conversations yet'**
  String get asstNoHistoryTitle;

  /// No description provided for @asstNoHistoryBody.
  ///
  /// In en, this message translates to:
  /// **'Ask the assistant something and it will be kept here, so you can pick the thread back up later.'**
  String get asstNoHistoryBody;

  /// No description provided for @asstNothingAsked.
  ///
  /// In en, this message translates to:
  /// **'Nothing asked yet'**
  String get asstNothingAsked;

  /// No description provided for @asstUnreachable.
  ///
  /// In en, this message translates to:
  /// **'I could not reach LifePilot to look at your finances. Check your connection and try again.'**
  String get asstUnreachable;

  /// No description provided for @asstSessionExpired.
  ///
  /// In en, this message translates to:
  /// **'Your session has expired. Sign in again and ask me once more.'**
  String get asstSessionExpired;

  /// No description provided for @asstGroupSpending.
  ///
  /// In en, this message translates to:
  /// **'Spending'**
  String get asstGroupSpending;

  /// No description provided for @asstGroupIncome.
  ///
  /// In en, this message translates to:
  /// **'Income'**
  String get asstGroupIncome;

  /// No description provided for @asstGroupBudgets.
  ///
  /// In en, this message translates to:
  /// **'Budgets'**
  String get asstGroupBudgets;

  /// No description provided for @asstGroupSavings.
  ///
  /// In en, this message translates to:
  /// **'Savings'**
  String get asstGroupSavings;

  /// No description provided for @asstGroupOverview.
  ///
  /// In en, this message translates to:
  /// **'Overview'**
  String get asstGroupOverview;

  /// No description provided for @askSpendThisMonth.
  ///
  /// In en, this message translates to:
  /// **'How much did I spend this month?'**
  String get askSpendThisMonth;

  /// No description provided for @askBiggestCategory.
  ///
  /// In en, this message translates to:
  /// **'What is my biggest spending category?'**
  String get askBiggestCategory;

  /// No description provided for @askReduceExpenses.
  ///
  /// In en, this message translates to:
  /// **'Where can I reduce my expenses?'**
  String get askReduceExpenses;

  /// No description provided for @askEarnThisMonth.
  ///
  /// In en, this message translates to:
  /// **'How much did I earn this month?'**
  String get askEarnThisMonth;

  /// No description provided for @askCompareIncome.
  ///
  /// In en, this message translates to:
  /// **'Compare my income this year with last year.'**
  String get askCompareIncome;

  /// No description provided for @askWithinBudget.
  ///
  /// In en, this message translates to:
  /// **'Am I within my budget?'**
  String get askWithinBudget;

  /// No description provided for @askBudgetNearLimit.
  ///
  /// In en, this message translates to:
  /// **'Which budget is close to its limit?'**
  String get askBudgetNearLimit;

  /// No description provided for @askSavedThisYear.
  ///
  /// In en, this message translates to:
  /// **'How much have I saved this year?'**
  String get askSavedThisYear;

  /// No description provided for @askReachGoalFaster.
  ///
  /// In en, this message translates to:
  /// **'How can I reach my savings goal faster?'**
  String get askReachGoalFaster;

  /// No description provided for @askSummary.
  ///
  /// In en, this message translates to:
  /// **'Give me a summary of my finances this month.'**
  String get askSummary;

  /// No description provided for @askWhatChanged.
  ///
  /// In en, this message translates to:
  /// **'What changed compared with last month?'**
  String get askWhatChanged;

  /// Caption under the totals when a filter is narrowing the list.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 matching · not your whole history} other{{count} matching · not your whole history}}'**
  String txnStripFiltered(int count);

  /// Stands in for the category name on a notice about the whole month's budget.
  ///
  /// In en, this message translates to:
  /// **'Overall'**
  String get noticeBudgetOverallName;

  /// No description provided for @noticeBudgetOverTitle.
  ///
  /// In en, this message translates to:
  /// **'{name} budget reached'**
  String noticeBudgetOverTitle(String name);

  /// No description provided for @noticeBudgetOverBody.
  ///
  /// In en, this message translates to:
  /// **'You have used all of your {name} budget for this month.'**
  String noticeBudgetOverBody(String name);

  /// No description provided for @noticeBudgetPastBody.
  ///
  /// In en, this message translates to:
  /// **'You have gone past your {name} budget for this month.'**
  String noticeBudgetPastBody(String name);

  /// No description provided for @noticeBudgetNearTitle.
  ///
  /// In en, this message translates to:
  /// **'{name} budget nearly used'**
  String noticeBudgetNearTitle(String name);

  /// No description provided for @noticeBudgetApproachingTitle.
  ///
  /// In en, this message translates to:
  /// **'{name} budget at {percent}%'**
  String noticeBudgetApproachingTitle(String name, int percent);

  /// No description provided for @noticeBudgetUsedBody.
  ///
  /// In en, this message translates to:
  /// **'You have used {percent}% of your {name} budget.'**
  String noticeBudgetUsedBody(int percent, String name);

  /// No description provided for @noticeSavingsCompleteTitle.
  ///
  /// In en, this message translates to:
  /// **'{goal} complete'**
  String noticeSavingsCompleteTitle(String goal);

  /// No description provided for @noticeSavingsCompleteBody.
  ///
  /// In en, this message translates to:
  /// **'You have reached your {goal} goal. That is the whole thing saved.'**
  String noticeSavingsCompleteBody(String goal);

  /// No description provided for @noticeSavingsProgressTitle.
  ///
  /// In en, this message translates to:
  /// **'{goal} is {percent}% there'**
  String noticeSavingsProgressTitle(String goal, int percent);

  /// No description provided for @noticeSavingsProgressBody.
  ///
  /// In en, this message translates to:
  /// **'Good progress — you have reached {percent}% of your {goal} goal.'**
  String noticeSavingsProgressBody(int percent, String goal);

  /// The month arrives already formatted in the reader's language.
  ///
  /// In en, this message translates to:
  /// **'Your {month} summary is ready'**
  String noticeSummaryTitle(String month);

  /// No description provided for @noticeSummaryBody.
  ///
  /// In en, this message translates to:
  /// **'You received {income} and spent {expense}.'**
  String noticeSummaryBody(String income, String expense);

  /// Appended to the summary body. Keeps the leading space.
  ///
  /// In en, this message translates to:
  /// **' Most of it went on {category}.'**
  String noticeSummaryTopSuffix(String category);

  /// No description provided for @noticePeriodBudgetsTitle.
  ///
  /// In en, this message translates to:
  /// **'Your {month} budgets are ready'**
  String noticePeriodBudgetsTitle(String month);

  /// No description provided for @noticePeriodBudgetsBody.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 budget is set for this month. Spending counts from today.} other{{count} budgets are set for this month. Spending counts from today.}}'**
  String noticePeriodBudgetsBody(int count);

  /// No description provided for @noticeQuietBudgetTitle.
  ///
  /// In en, this message translates to:
  /// **'Budget update'**
  String get noticeQuietBudgetTitle;

  /// No description provided for @noticeQuietBudgetBody.
  ///
  /// In en, this message translates to:
  /// **'Open LifePilot to see how your budgets are going.'**
  String get noticeQuietBudgetBody;

  /// No description provided for @noticeQuietSavingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Savings update'**
  String get noticeQuietSavingsTitle;

  /// No description provided for @noticeQuietSavingsBody.
  ///
  /// In en, this message translates to:
  /// **'Open LifePilot to see how your goals are going.'**
  String get noticeQuietSavingsBody;

  /// No description provided for @noticeQuietSummaryBody.
  ///
  /// In en, this message translates to:
  /// **'Open LifePilot to see how the month went.'**
  String get noticeQuietSummaryBody;

  /// No description provided for @noticeQuietPeriodBody.
  ///
  /// In en, this message translates to:
  /// **'Open LifePilot to start the month.'**
  String get noticeQuietPeriodBody;

  /// No description provided for @noticeQuietGenericTitle.
  ///
  /// In en, this message translates to:
  /// **'LifePilot update'**
  String get noticeQuietGenericTitle;

  /// No description provided for @noticeQuietGenericBody.
  ///
  /// In en, this message translates to:
  /// **'Open LifePilot to see what is new.'**
  String get noticeQuietGenericBody;

  /// Headline of the notice for a document inside its own reminder window. The document's title is the user's own words and is never translated; what is translated is the sentence around it.
  ///
  /// In en, this message translates to:
  /// **'{title} expires soon'**
  String noticeDocumentExpiringTitle(String title);

  /// Headline on the last day. Separate from the one above because 'expires soon' on the day it expires reads as if there were still time.
  ///
  /// In en, this message translates to:
  /// **'{title} expires today'**
  String noticeDocumentExpiringTodayTitle(String title);

  /// The sentence under it. The figure is the server's own (wallet.expiry.days_until); nothing in the app subtracts dates.
  ///
  /// In en, this message translates to:
  /// **'{days, plural, =0{Your {title} expires today.} =1{Your {title} expires tomorrow.} other{Your {title} expires in {days} days.}}'**
  String noticeDocumentExpiringBody(int days, String title);

  /// No description provided for @noticeDocumentExpiredTitle.
  ///
  /// In en, this message translates to:
  /// **'{title} has expired'**
  String noticeDocumentExpiredTitle(String title);

  /// The days are counted as a magnitude: the server sends how long ago, not a negative number.
  ///
  /// In en, this message translates to:
  /// **'{days, plural, =1{Your {title} expired yesterday.} other{Your {title} expired {days} days ago.}}'**
  String noticeDocumentExpiredBody(int days, String title);

  /// The sentence under a note reminder in the inbox. The headline is the note's own title, which is the user's writing and is not translated.
  ///
  /// In en, this message translates to:
  /// **'You asked to be reminded about this note.'**
  String get noticeNoteReminderBody;

  /// The lock-screen wording for an expiring document. It deliberately does not name the document: 'Amina's passport expires tomorrow' on a lock screen is nobody else's business.
  ///
  /// In en, this message translates to:
  /// **'A document needs renewing'**
  String get noticeQuietDocumentTitle;

  /// No description provided for @noticeQuietDocumentBody.
  ///
  /// In en, this message translates to:
  /// **'Open LifePilot to see which one.'**
  String get noticeQuietDocumentBody;

  /// The lock-screen wording for a note reminder. A note's title is whatever somebody wrote at the top of their own writing, so it stays inside the app.
  ///
  /// In en, this message translates to:
  /// **'A note is waiting'**
  String get noticeQuietNoteTitle;

  /// No description provided for @noticeQuietNoteBody.
  ///
  /// In en, this message translates to:
  /// **'Open LifePilot to read it.'**
  String get noticeQuietNoteBody;

  /// No description provided for @noticeGroupThings.
  ///
  /// In en, this message translates to:
  /// **'Documents and notes'**
  String get noticeGroupThings;

  /// No description provided for @noticeGroupThingsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Dates you asked LifePilot to keep an eye on.'**
  String get noticeGroupThingsSubtitle;

  /// No description provided for @noticeChannelDocumentExpiry.
  ///
  /// In en, this message translates to:
  /// **'Document expiry'**
  String get noticeChannelDocumentExpiry;

  /// No description provided for @noticeChannelDocumentExpiryWhy.
  ///
  /// In en, this message translates to:
  /// **'Before a document runs out, and once it has.'**
  String get noticeChannelDocumentExpiryWhy;

  /// No description provided for @noticeChannelNoteReminders.
  ///
  /// In en, this message translates to:
  /// **'Note reminders'**
  String get noticeChannelNoteReminders;

  /// No description provided for @noticeChannelNoteRemindersWhy.
  ///
  /// In en, this message translates to:
  /// **'When a note you set a reminder on comes due.'**
  String get noticeChannelNoteRemindersWhy;

  /// Label over the income total on the transactions summary strip. Parallel with txnStripOut.
  ///
  /// In en, this message translates to:
  /// **'In'**
  String get txnStripIn;

  /// No description provided for @mockNothingRecorded.
  ///
  /// In en, this message translates to:
  /// **'You haven\'t recorded anything yet, so there is nothing for me to look at. Add a transaction — by typing or by voice — and ask me again.'**
  String get mockNothingRecorded;

  /// No description provided for @mockNothingThisMonth.
  ///
  /// In en, this message translates to:
  /// **'Nothing has been recorded this month yet, so your spending is still at zero.'**
  String get mockNothingThisMonth;

  /// No description provided for @mockSpentThisMonth.
  ///
  /// In en, this message translates to:
  /// **'You have spent {amount} this month.'**
  String mockSpentThisMonth(String amount);

  /// No description provided for @mockSpentThisMonthWithTop.
  ///
  /// In en, this message translates to:
  /// **'You have spent {amount} this month. {category} was your biggest category, about {percent}% of it.'**
  String mockSpentThisMonthWithTop(String amount, String category, int percent);

  /// No description provided for @mockSpendingThisMonth.
  ///
  /// In en, this message translates to:
  /// **'Spending this month'**
  String get mockSpendingThisMonth;

  /// No description provided for @mockTransactionsRecorded.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 transaction recorded} other{{count} transactions recorded}}'**
  String mockTransactionsRecorded(int count);

  /// No description provided for @mockNoBiggestCategory.
  ///
  /// In en, this message translates to:
  /// **'Nothing has been recorded this month, so there is no biggest category yet.'**
  String get mockNoBiggestCategory;

  /// No description provided for @mockBiggestCategory.
  ///
  /// In en, this message translates to:
  /// **'{category} is your biggest spending category this month at {amount} — about {percent}% of everything you spent, across {count, plural, =1{1 transaction} other{{count} transactions}}.'**
  String mockBiggestCategory(
    String category,
    String amount,
    int percent,
    int count,
  );

  /// No description provided for @mockWhereItWentThisMonth.
  ///
  /// In en, this message translates to:
  /// **'Where it went this month'**
  String get mockWhereItWentThisMonth;

  /// No description provided for @mockNothingToLookThrough.
  ///
  /// In en, this message translates to:
  /// **'There is nothing recorded this month for me to look through yet.'**
  String get mockNothingToLookThrough;

  /// No description provided for @mockThreeLargest.
  ///
  /// In en, this message translates to:
  /// **'Your three largest categories this month are {list}.'**
  String mockThreeLargest(String list);

  /// No description provided for @mockEasiestChange.
  ///
  /// In en, this message translates to:
  /// **'The easiest change is usually the biggest one: {category} is {percent}% of your spending.'**
  String mockEasiestChange(String category, int percent);

  /// No description provided for @mockUnbudgetedAdvice.
  ///
  /// In en, this message translates to:
  /// **'{amount} went on categories with no budget set. Setting a limit for those makes overspending visible before it happens.'**
  String mockUnbudgetedAdvice(String amount);

  /// No description provided for @mockLargestCategories.
  ///
  /// In en, this message translates to:
  /// **'Largest categories'**
  String get mockLargestCategories;

  /// No description provided for @mockIncomeThisMonth.
  ///
  /// In en, this message translates to:
  /// **'You have recorded {income} of income this month, against {expenses} of spending. That leaves {net} — income less spending, not a bank balance.'**
  String mockIncomeThisMonth(String income, String expenses, String net);

  /// No description provided for @mockThisMonth.
  ///
  /// In en, this message translates to:
  /// **'This month'**
  String get mockThisMonth;

  /// No description provided for @mockIncomeLessSpending.
  ///
  /// In en, this message translates to:
  /// **'Income less spending'**
  String get mockIncomeLessSpending;

  /// No description provided for @mockIncomeNoLastYear.
  ///
  /// In en, this message translates to:
  /// **'You have recorded {amount} of income so far this year. There is nothing recorded for last year to compare it with.'**
  String mockIncomeNoLastYear(String amount);

  /// No description provided for @mockIncomeThisYear.
  ///
  /// In en, this message translates to:
  /// **'Income this year'**
  String get mockIncomeThisYear;

  /// No description provided for @mockYearSoFar.
  ///
  /// In en, this message translates to:
  /// **'{year}, so far'**
  String mockYearSoFar(int year);

  /// No description provided for @mockIncomeComparison.
  ///
  /// In en, this message translates to:
  /// **'So far in {year} you have recorded {amount} of income. In {previousYear} it was {previousAmount} — about {percent}% {direction}. The year is not over, so this is a part-year comparison.'**
  String mockIncomeComparison(
    int year,
    String amount,
    int previousYear,
    String previousAmount,
    int percent,
    String direction,
  );

  /// Direction word inside a comparison sentence. Lowercase: it appears mid-sentence.
  ///
  /// In en, this message translates to:
  /// **'more'**
  String get mockMore;

  /// No description provided for @mockLess.
  ///
  /// In en, this message translates to:
  /// **'less'**
  String get mockLess;

  /// No description provided for @mockIncomeByYear.
  ///
  /// In en, this message translates to:
  /// **'Income by year'**
  String get mockIncomeByYear;

  /// No description provided for @mockNoOverallBudget.
  ///
  /// In en, this message translates to:
  /// **'You have not set an overall budget for this month, so there is no limit for me to measure against. You can set one on the Budgets screen.'**
  String get mockNoOverallBudget;

  /// No description provided for @mockOverBudgetVerdict.
  ///
  /// In en, this message translates to:
  /// **'You are over your budget for this month.'**
  String get mockOverBudgetVerdict;

  /// No description provided for @mockWithinBudgetVerdict.
  ///
  /// In en, this message translates to:
  /// **'Yes — you are within your budget.'**
  String get mockWithinBudgetVerdict;

  /// No description provided for @mockBudgetUsedOver.
  ///
  /// In en, this message translates to:
  /// **'{verdict} You have used {percent}% of it: {spent} of {limit}, with {amount} over.'**
  String mockBudgetUsedOver(
    String verdict,
    int percent,
    String spent,
    String limit,
    String amount,
  );

  /// No description provided for @mockBudgetUsedLeft.
  ///
  /// In en, this message translates to:
  /// **'{verdict} You have used {percent}% of it: {spent} of {limit}, with {amount} remaining.'**
  String mockBudgetUsedLeft(
    String verdict,
    int percent,
    String spent,
    String limit,
    String amount,
  );

  /// No description provided for @mockOverTheLimit.
  ///
  /// In en, this message translates to:
  /// **'Over the limit'**
  String get mockOverTheLimit;

  /// No description provided for @mockBudgetRow.
  ///
  /// In en, this message translates to:
  /// **'Budget'**
  String get mockBudgetRow;

  /// No description provided for @mockNoCategoryBudgets.
  ///
  /// In en, this message translates to:
  /// **'You have no category budgets set for this month, so there is nothing close to a limit. Setting one for your biggest category is usually the place to start.'**
  String get mockNoCategoryBudgets;

  /// No description provided for @mockNoBudgetNeedsAttention.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Your one category budget does not need attention right now — it is comfortably within its limit.} other{None of your {count} category budgets need attention right now — they are all comfortably within their limits.}}'**
  String mockNoBudgetNeedsAttention(int count);

  /// No description provided for @mockCategoryBudgets.
  ///
  /// In en, this message translates to:
  /// **'Category budgets'**
  String get mockCategoryBudgets;

  /// No description provided for @mockPercentUsed.
  ///
  /// In en, this message translates to:
  /// **'{percent}% used'**
  String mockPercentUsed(int percent);

  /// No description provided for @mockBudgetsNeedAttentionOver.
  ///
  /// In en, this message translates to:
  /// **'{count} of your budgets need attention. {name} is the most pressing at {percent}% — {amount} over its limit.'**
  String mockBudgetsNeedAttentionOver(
    int count,
    String name,
    int percent,
    String amount,
  );

  /// No description provided for @mockBudgetsNeedAttentionLeft.
  ///
  /// In en, this message translates to:
  /// **'{count} of your budgets need attention. {name} is the most pressing at {percent}% — only {amount} left.'**
  String mockBudgetsNeedAttentionLeft(
    int count,
    String name,
    int percent,
    String amount,
  );

  /// No description provided for @mockNeedsAttention.
  ///
  /// In en, this message translates to:
  /// **'Needs attention'**
  String get mockNeedsAttention;

  /// No description provided for @mockNoGoals.
  ///
  /// In en, this message translates to:
  /// **'You have not set any savings goals yet. Creating one — even a small one — is what turns money left over into money set aside.'**
  String get mockNoGoals;

  /// No description provided for @mockAllGoalsComplete.
  ///
  /// In en, this message translates to:
  /// **'All of your goals are complete. Nothing is in progress right now.'**
  String get mockAllGoalsComplete;

  /// No description provided for @mockSavingsTotal.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{You have {saved} set aside across 1 active goal, out of {target}. {name} is furthest along at {percent}%, with {remaining} to go.} other{You have {saved} set aside across {count} active goals, out of {target}. {name} is furthest along at {percent}%, with {remaining} to go.}}'**
  String mockSavingsTotal(
    int count,
    String saved,
    String target,
    String name,
    int percent,
    String remaining,
  );

  /// No description provided for @mockAcrossActiveGoals.
  ///
  /// In en, this message translates to:
  /// **'Across active goals'**
  String get mockAcrossActiveGoals;

  /// No description provided for @mockNoGoalInProgress.
  ///
  /// In en, this message translates to:
  /// **'There is no goal in progress at the moment. Setting one gives the money somewhere to go.'**
  String get mockNoGoalInProgress;

  /// No description provided for @mockGoalNeedsMore.
  ///
  /// In en, this message translates to:
  /// **'{name} needs {amount} more to reach {target}.'**
  String mockGoalNeedsMore(String name, String amount, String target);

  /// No description provided for @mockNoDateGuess.
  ///
  /// In en, this message translates to:
  /// **'I will not guess a date for you — that depends on what you put in. What I can see is where the money is going now:'**
  String get mockNoDateGuess;

  /// No description provided for @mockUnbudgetedBullet.
  ///
  /// In en, this message translates to:
  /// **'• {amount} went on categories with no budget this month. A limit there is the most direct way to free something up.'**
  String mockUnbudgetedBullet(String amount);

  /// No description provided for @mockTopCategoryBullet.
  ///
  /// In en, this message translates to:
  /// **'• {category} is your largest category at {amount}. Even a tenth of that each month adds up against this goal.'**
  String mockTopCategoryBullet(String category, String amount);

  /// No description provided for @mockStillToGo.
  ///
  /// In en, this message translates to:
  /// **'Still to go'**
  String get mockStillToGo;

  /// No description provided for @mockSummaryOpening.
  ///
  /// In en, this message translates to:
  /// **'Here is this month so far.'**
  String get mockSummaryOpening;

  /// No description provided for @mockSummaryFlow.
  ///
  /// In en, this message translates to:
  /// **'• In: {income}, out: {expenses}, leaving {net}.'**
  String mockSummaryFlow(String income, String expenses, String net);

  /// No description provided for @mockSummaryTop.
  ///
  /// In en, this message translates to:
  /// **'• Biggest category: {category} at {amount} ({percent}%).'**
  String mockSummaryTop(String category, String amount, int percent);

  /// No description provided for @mockSummaryBudgetOver.
  ///
  /// In en, this message translates to:
  /// **'• Budget: {percent}% used, {amount} over.'**
  String mockSummaryBudgetOver(int percent, String amount);

  /// No description provided for @mockSummaryBudgetLeft.
  ///
  /// In en, this message translates to:
  /// **'• Budget: {percent}% used, {amount} left.'**
  String mockSummaryBudgetLeft(int percent, String amount);

  /// No description provided for @mockSummarySavings.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{• Savings: {amount} set aside across 1 goal.} other{• Savings: {amount} set aside across {count} goals.}}'**
  String mockSummarySavings(int count, String amount);

  /// No description provided for @mockBudgetUsedRow.
  ///
  /// In en, this message translates to:
  /// **'Budget used'**
  String get mockBudgetUsedRow;

  /// No description provided for @mockNoLastMonth.
  ///
  /// In en, this message translates to:
  /// **'There is nothing recorded for last month, so I have nothing to compare this month with. So far this month you have spent {amount}.'**
  String mockNoLastMonth(String amount);

  /// No description provided for @mockMonthComparison.
  ///
  /// In en, this message translates to:
  /// **'You have spent {amount} this month against {previous} last month — {difference} {direction}, about {percent}%. Bear in mind this month is not finished yet.'**
  String mockMonthComparison(
    String amount,
    String previous,
    String difference,
    String direction,
    int percent,
  );

  /// No description provided for @mockSpendingMonthOnMonth.
  ///
  /// In en, this message translates to:
  /// **'Spending, month on month'**
  String get mockSpendingMonthOnMonth;

  /// No description provided for @mockLastMonth.
  ///
  /// In en, this message translates to:
  /// **'Last month'**
  String get mockLastMonth;

  /// No description provided for @mockHelp.
  ///
  /// In en, this message translates to:
  /// **'I can answer questions about the money you have recorded in LifePilot — what you spent, what came in, how your budgets are doing and how your savings goals are coming along.\n\nI do not give investment or tax advice, and I only see what is in this app.'**
  String get mockHelp;

  /// No description provided for @mockWhatCanYouHelpWith.
  ///
  /// In en, this message translates to:
  /// **'What can you help me with?'**
  String get mockWhatCanYouHelpWith;

  /// No description provided for @mockSpentLastMonth.
  ///
  /// In en, this message translates to:
  /// **'How much did I spend last month?'**
  String get mockSpentLastMonth;

  /// No description provided for @apiUnreachable.
  ///
  /// In en, this message translates to:
  /// **'We could not reach LifePilot. Check your connection and try again.'**
  String get apiUnreachable;

  /// No description provided for @apiNotFound.
  ///
  /// In en, this message translates to:
  /// **'That record no longer exists.'**
  String get apiNotFound;

  /// No description provided for @apiBroken.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong on the server. Please try again.'**
  String get apiBroken;

  /// No description provided for @apiUnknown.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Please try again.'**
  String get apiUnknown;

  /// No description provided for @budgetLoadFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'We could not load your budgets'**
  String get budgetLoadFailedTitle;

  /// No description provided for @budgetOpenFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'We could not open that budget'**
  String get budgetOpenFailedTitle;

  /// No description provided for @dashLoadFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'We could not load your overview'**
  String get dashLoadFailedTitle;

  /// No description provided for @reportBuildFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'We could not build that report'**
  String get reportBuildFailedTitle;

  /// No description provided for @compareYearsFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'We could not load your years'**
  String get compareYearsFailedTitle;

  /// No description provided for @compareFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'We could not compare those years'**
  String get compareFailedTitle;

  /// No description provided for @goalsLoadFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'We could not load your goals'**
  String get goalsLoadFailedTitle;

  /// No description provided for @goalOpenFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'We could not open that goal'**
  String get goalOpenFailedTitle;

  /// No description provided for @goalHistoryFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'We could not load this history'**
  String get goalHistoryFailedTitle;

  /// No description provided for @txnOpenFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'We could not open that transaction'**
  String get txnOpenFailedTitle;

  /// No description provided for @txnLoadFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'We could not load your transactions'**
  String get txnLoadFailedTitle;

  /// Shown when speech recognition heard nothing usable.
  ///
  /// In en, this message translates to:
  /// **'We didn\'t catch that. Try again, a little closer to the microphone.'**
  String get voiceErrorNotCaught;

  /// Shown when on-device speech needs a network and has none.
  ///
  /// In en, this message translates to:
  /// **'Speech needs a connection on this phone, and it could not reach one. You can type the transaction instead.'**
  String get voiceErrorNetwork;

  /// Shown when the microphone itself failed.
  ///
  /// In en, this message translates to:
  /// **'The microphone had trouble. Try again, or type it instead.'**
  String get voiceErrorAudio;

  /// Shown when another app holds the microphone.
  ///
  /// In en, this message translates to:
  /// **'Something else is using the microphone. Close it and try again.'**
  String get voiceErrorBusy;

  /// Shown when the microphone permission is missing.
  ///
  /// In en, this message translates to:
  /// **'LifePilot needs permission to use the microphone.'**
  String get voiceErrorPermission;

  /// Shown for a speech error with no specific wording.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t hear that. Try again, or type it instead.'**
  String get voiceErrorUnknown;

  /// Shown when the microphone would not open at all.
  ///
  /// In en, this message translates to:
  /// **'The microphone would not start. Try again, or type it instead.'**
  String get voiceErrorMicStart;

  /// Shown when the recording was too brief to read.
  ///
  /// In en, this message translates to:
  /// **'That was too short for us to hear anything. Hold on a moment while you speak — or type it instead.'**
  String get voiceErrorTooShort;

  /// Shown when reading a transcript failed unexpectedly.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Please try again, or type it instead.'**
  String get voiceErrorGeneric;

  /// Shown when the server cannot be reached to read a transcript.
  ///
  /// In en, this message translates to:
  /// **'We could not reach LifePilot to read that. Check your connection, or type the transaction instead.'**
  String get voiceErrorUnreachable;

  /// Shown when a question fails for no reason worth naming.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Please try again.'**
  String get assistantFailedGeneric;

  /// Shown when a custom report range runs backwards.
  ///
  /// In en, this message translates to:
  /// **'The start date must come before the end date'**
  String get reportsRangeStartAfterEnd;

  /// Shown when a custom report range ends after today.
  ///
  /// In en, this message translates to:
  /// **'Pick an end date of today or earlier'**
  String get reportsRangeEndInFuture;

  /// Shown when a custom report range is longer than five years.
  ///
  /// In en, this message translates to:
  /// **'Ranges are limited to five years'**
  String get reportsRangeTooLong;

  /// Title of the notification inbox's error state.
  ///
  /// In en, this message translates to:
  /// **'We could not load your notifications'**
  String get noticeLoadFailedTitle;

  /// Shown when the microphone picked nothing up at all.
  ///
  /// In en, this message translates to:
  /// **'We didn\'t catch anything. Try again, a little closer to the microphone — or type it instead.'**
  String get voiceErrorNothingHeard;

  /// Sits under the voice screen's prompt, before recording.
  ///
  /// In en, this message translates to:
  /// **'Just say it naturally. We\'ll help organise it.'**
  String get voicePromptHint;

  /// Badge beside the email on a build with no Google account.
  ///
  /// In en, this message translates to:
  /// **'Demo account'**
  String get profileBadgeDemo;

  /// Badge beside the email when Google supplied it.
  ///
  /// In en, this message translates to:
  /// **'From Google'**
  String get profileBadgeGoogle;

  /// The category the importer assigns to a row no rule matched.
  ///
  /// In en, this message translates to:
  /// **'Uncategorized'**
  String get categoryUncategorized;

  /// No description provided for @periodLastMonth.
  ///
  /// In en, this message translates to:
  /// **'Last month'**
  String get periodLastMonth;

  /// No description provided for @periodLastYear.
  ///
  /// In en, this message translates to:
  /// **'Last year'**
  String get periodLastYear;

  /// No description provided for @periodThisWeek.
  ///
  /// In en, this message translates to:
  /// **'This week'**
  String get periodThisWeek;

  /// No description provided for @periodLastWeek.
  ///
  /// In en, this message translates to:
  /// **'Last week'**
  String get periodLastWeek;

  /// No description provided for @periodDayBefore.
  ///
  /// In en, this message translates to:
  /// **'The day before yesterday'**
  String get periodDayBefore;

  /// No description provided for @mockSpentInPeriod.
  ///
  /// In en, this message translates to:
  /// **'Spending for {period}: {amount}.'**
  String mockSpentInPeriod(String period, String amount);

  /// No description provided for @mockSpentInPeriodWithTop.
  ///
  /// In en, this message translates to:
  /// **'Spending for {period}: {amount}. {category} was the biggest category, about {percent}% of it.'**
  String mockSpentInPeriodWithTop(
    String period,
    String amount,
    String category,
    int percent,
  );

  /// No description provided for @mockNothingInPeriod.
  ///
  /// In en, this message translates to:
  /// **'Nothing is recorded for {period}.'**
  String mockNothingInPeriod(String period);

  /// No description provided for @mockSpendingInPeriod.
  ///
  /// In en, this message translates to:
  /// **'Spending, {period}'**
  String mockSpendingInPeriod(String period);

  /// No description provided for @mockWhereItWentInPeriod.
  ///
  /// In en, this message translates to:
  /// **'Where it went, {period}'**
  String mockWhereItWentInPeriod(String period);

  /// No description provided for @mockIncomeInPeriod.
  ///
  /// In en, this message translates to:
  /// **'Income for {period}: {income}, against {expenses} of spending. That leaves {net} — income less spending, not a bank balance.'**
  String mockIncomeInPeriod(
    String period,
    String income,
    String expenses,
    String net,
  );

  /// No description provided for @mockNoIncomeInPeriod.
  ///
  /// In en, this message translates to:
  /// **'No income is recorded for {period}.'**
  String mockNoIncomeInPeriod(String period);

  /// No description provided for @mockBiggestCategoryInPeriod.
  ///
  /// In en, this message translates to:
  /// **'{category} was the biggest spending category for {period} at {amount} — about {percent}% of everything you spent, across {count, plural, =1{1 transaction} other{{count} transactions}}.'**
  String mockBiggestCategoryInPeriod(
    String category,
    String period,
    String amount,
    int percent,
    int count,
  );

  /// No description provided for @settingsAbout.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get settingsAbout;

  /// No description provided for @settingsVersionRow.
  ///
  /// In en, this message translates to:
  /// **'Version'**
  String get settingsVersionRow;

  /// No description provided for @settingsVersionSubtitle.
  ///
  /// In en, this message translates to:
  /// **'The build running on this phone'**
  String get settingsVersionSubtitle;

  /// No description provided for @settingsAccent.
  ///
  /// In en, this message translates to:
  /// **'Accent colour'**
  String get settingsAccent;

  /// No description provided for @settingsAccentSubtitle.
  ///
  /// In en, this message translates to:
  /// **'The colour of buttons, links and anything selected'**
  String get settingsAccentSubtitle;

  /// No description provided for @accentBlue.
  ///
  /// In en, this message translates to:
  /// **'Ocean Blue'**
  String get accentBlue;

  /// No description provided for @accentGreen.
  ///
  /// In en, this message translates to:
  /// **'Emerald Green'**
  String get accentGreen;

  /// No description provided for @accentOrange.
  ///
  /// In en, this message translates to:
  /// **'Sunset Orange'**
  String get accentOrange;

  /// No description provided for @accentTeal.
  ///
  /// In en, this message translates to:
  /// **'Teal'**
  String get accentTeal;

  /// No description provided for @accentPink.
  ///
  /// In en, this message translates to:
  /// **'Rose Pink'**
  String get accentPink;

  /// No description provided for @accentPurple.
  ///
  /// In en, this message translates to:
  /// **'Royal Purple'**
  String get accentPurple;

  /// No description provided for @accentSelected.
  ///
  /// In en, this message translates to:
  /// **'{colour}, selected'**
  String accentSelected(String colour);

  /// No description provided for @appVersionDisplay.
  ///
  /// In en, this message translates to:
  /// **'{version} (build {build})'**
  String appVersionDisplay(String version, String build);

  /// No description provided for @txnServerNotice.
  ///
  /// In en, this message translates to:
  /// **'Saved to your LifePilot server at {host}.'**
  String txnServerNotice(String host);

  /// No description provided for @secOnServerBody.
  ///
  /// In en, this message translates to:
  /// **'Transactions, budgets, goals and conversations are sent to your LifePilot server at {host} and kept there. This phone does not hold a second copy.'**
  String secOnServerBody(String host);

  /// No description provided for @settingsSignOutServerBody.
  ///
  /// In en, this message translates to:
  /// **'Your transactions, budgets and goals stay on your LifePilot server. You will set up again the next time you sign in.'**
  String get settingsSignOutServerBody;

  /// No description provided for @onbPrivacyStorageDevice.
  ///
  /// In en, this message translates to:
  /// **'Everything you record — transactions, budgets, goals — is stored on this device only.'**
  String get onbPrivacyStorageDevice;

  /// No description provided for @onbPrivacyStorageServer.
  ///
  /// In en, this message translates to:
  /// **'Everything you record — transactions, budgets, goals — is sent to your own LifePilot server and kept there.'**
  String get onbPrivacyStorageServer;

  /// The documents feature.
  ///
  /// In en, this message translates to:
  /// **'My Wallet'**
  String get walletTitle;

  /// A document that never expires.
  ///
  /// In en, this message translates to:
  /// **'No expiry'**
  String get walletExpiryNone;

  /// A document in date.
  ///
  /// In en, this message translates to:
  /// **'Valid'**
  String get walletExpiryValid;

  /// A document inside its reminder window.
  ///
  /// In en, this message translates to:
  /// **'Renew soon'**
  String get walletExpirySoon;

  /// A document past its date.
  ///
  /// In en, this message translates to:
  /// **'Expired'**
  String get walletExpiryExpired;

  /// Under a document with no expiry date.
  ///
  /// In en, this message translates to:
  /// **'No expiry date recorded'**
  String get walletExpiryNoDate;

  /// No description provided for @walletExpiresIn.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Expires in 1 day} other{Expires in {count} days}}'**
  String walletExpiresIn(int count);

  /// No description provided for @walletExpiredAgo.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Expired 1 day ago} other{Expired {count} days ago}}'**
  String walletExpiredAgo(int count);

  /// No text has been extracted.
  ///
  /// In en, this message translates to:
  /// **'Not read'**
  String get walletOcrNotRead;

  /// No description provided for @walletOcrQueued.
  ///
  /// In en, this message translates to:
  /// **'Waiting to read'**
  String get walletOcrQueued;

  /// No description provided for @walletOcrRunning.
  ///
  /// In en, this message translates to:
  /// **'Reading'**
  String get walletOcrRunning;

  /// No description provided for @walletOcrDone.
  ///
  /// In en, this message translates to:
  /// **'Text read'**
  String get walletOcrDone;

  /// Reading failed and can be tried again.
  ///
  /// In en, this message translates to:
  /// **'Could not read'**
  String get walletOcrFailed;

  /// The file holds no text, and asking again will not change that.
  ///
  /// In en, this message translates to:
  /// **'Nothing to read'**
  String get walletOcrUnsupported;

  /// No description provided for @walletOcrTitle.
  ///
  /// In en, this message translates to:
  /// **'Text in this document'**
  String get walletOcrTitle;

  /// Asks the server to extract text.
  ///
  /// In en, this message translates to:
  /// **'Read the text'**
  String get walletOcrRead;

  /// No description provided for @walletOcrReadAgain.
  ///
  /// In en, this message translates to:
  /// **'Try reading again'**
  String get walletOcrReadAgain;

  /// No description provided for @walletOcrExplain.
  ///
  /// In en, this message translates to:
  /// **'LifePilot can pull the words out of a scan so you can search and copy them.'**
  String get walletOcrExplain;

  /// No description provided for @walletOcrPending.
  ///
  /// In en, this message translates to:
  /// **'This is being read. Come back in a moment.'**
  String get walletOcrPending;

  /// The language the text was recognised as, which may differ from the app's.
  ///
  /// In en, this message translates to:
  /// **'Read as {language}'**
  String walletOcrLanguageNote(String language);

  /// No description provided for @walletEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No documents yet'**
  String get walletEmptyTitle;

  /// No description provided for @walletEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Add your ID, licence or certificates and they are with you wherever you go.'**
  String get walletEmptyBody;

  /// No description provided for @walletNoMatchesTitle.
  ///
  /// In en, this message translates to:
  /// **'Nothing matches'**
  String get walletNoMatchesTitle;

  /// No description provided for @walletNoMatchesBody.
  ///
  /// In en, this message translates to:
  /// **'Try a different word, or show all documents.'**
  String get walletNoMatchesBody;

  /// No description provided for @walletSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search documents'**
  String get walletSearchHint;

  /// No description provided for @walletShowAll.
  ///
  /// In en, this message translates to:
  /// **'Show all'**
  String get walletShowAll;

  /// Shows documents of every kind.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get walletFilterAll;

  /// No description provided for @walletFilterExpiring.
  ///
  /// In en, this message translates to:
  /// **'Needs renewing'**
  String get walletFilterExpiring;

  /// No description provided for @walletLoadFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'Could not load your documents'**
  String get walletLoadFailedTitle;

  /// No description provided for @walletFileCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No files} =1{1 file} other{{count} files}}'**
  String walletFileCount(int count);

  /// No description provided for @walletAdd.
  ///
  /// In en, this message translates to:
  /// **'Add a document'**
  String get walletAdd;

  /// No description provided for @walletEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit document'**
  String get walletEdit;

  /// No description provided for @walletDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete document'**
  String get walletDelete;

  /// No description provided for @walletDeleteConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete this document? You can get it back from the bin.'**
  String get walletDeleteConfirm;

  /// No description provided for @walletDeleted.
  ///
  /// In en, this message translates to:
  /// **'Document deleted'**
  String get walletDeleted;

  /// No description provided for @walletNumberLabel.
  ///
  /// In en, this message translates to:
  /// **'Document number'**
  String get walletNumberLabel;

  /// Reveals the full document number.
  ///
  /// In en, this message translates to:
  /// **'Show'**
  String get walletNumberReveal;

  /// No description provided for @walletNumberHide.
  ///
  /// In en, this message translates to:
  /// **'Hide'**
  String get walletNumberHide;

  /// Told before a reveal, because the server audits it.
  ///
  /// In en, this message translates to:
  /// **'Showing this is recorded in your activity.'**
  String get walletNumberRecorded;

  /// No description provided for @walletNumberNone.
  ///
  /// In en, this message translates to:
  /// **'None recorded'**
  String get walletNumberNone;

  /// No description provided for @walletAuthorityLabel.
  ///
  /// In en, this message translates to:
  /// **'Issued by'**
  String get walletAuthorityLabel;

  /// No description provided for @walletIssuedLabel.
  ///
  /// In en, this message translates to:
  /// **'Issued on'**
  String get walletIssuedLabel;

  /// No description provided for @walletExpiresLabel.
  ///
  /// In en, this message translates to:
  /// **'Expires on'**
  String get walletExpiresLabel;

  /// No description provided for @walletNotesLabel.
  ///
  /// In en, this message translates to:
  /// **'Your notes'**
  String get walletNotesLabel;

  /// No description provided for @walletFilesTitle.
  ///
  /// In en, this message translates to:
  /// **'Scans'**
  String get walletFilesTitle;

  /// No description provided for @walletOpenFile.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get walletOpenFile;

  /// No description provided for @walletRemoveFile.
  ///
  /// In en, this message translates to:
  /// **'Remove scan'**
  String get walletRemoveFile;

  /// No description provided for @walletRemoveFileConfirm.
  ///
  /// In en, this message translates to:
  /// **'Remove this scan? This cannot be undone.'**
  String get walletRemoveFileConfirm;

  /// No description provided for @walletKindLabel.
  ///
  /// In en, this message translates to:
  /// **'What is it?'**
  String get walletKindLabel;

  /// No description provided for @walletTitleLabel.
  ///
  /// In en, this message translates to:
  /// **'Name it'**
  String get walletTitleLabel;

  /// No description provided for @walletTitleHint.
  ///
  /// In en, this message translates to:
  /// **'Driving licence'**
  String get walletTitleHint;

  /// No description provided for @walletTitleRequired.
  ///
  /// In en, this message translates to:
  /// **'Give it a name you will recognise'**
  String get walletTitleRequired;

  /// No description provided for @walletRemindLabel.
  ///
  /// In en, this message translates to:
  /// **'Remind me before it expires'**
  String get walletRemindLabel;

  /// No description provided for @walletRemindDays.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 day before} other{{count} days before}}'**
  String walletRemindDays(int count);

  /// No description provided for @walletSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get walletSave;

  /// No description provided for @walletSaved.
  ///
  /// In en, this message translates to:
  /// **'Document saved'**
  String get walletSaved;

  /// No description provided for @walletAddScan.
  ///
  /// In en, this message translates to:
  /// **'Add a scan'**
  String get walletAddScan;

  /// No description provided for @walletFromCamera.
  ///
  /// In en, this message translates to:
  /// **'Take a photo'**
  String get walletFromCamera;

  /// No description provided for @walletFromGallery.
  ///
  /// In en, this message translates to:
  /// **'Choose a photo'**
  String get walletFromGallery;

  /// No description provided for @walletFromFiles.
  ///
  /// In en, this message translates to:
  /// **'Choose a file'**
  String get walletFromFiles;

  /// No description provided for @walletCaptureCancelled.
  ///
  /// In en, this message translates to:
  /// **'Nothing was chosen'**
  String get walletCaptureCancelled;

  /// No description provided for @walletCaptureBlocked.
  ///
  /// In en, this message translates to:
  /// **'LifePilot needs permission to use the camera. You can allow it in settings.'**
  String get walletCaptureBlocked;

  /// No description provided for @walletUploading.
  ///
  /// In en, this message translates to:
  /// **'Sending'**
  String get walletUploading;

  /// No description provided for @walletUploadQueued.
  ///
  /// In en, this message translates to:
  /// **'Waiting to send'**
  String get walletUploadQueued;

  /// No description provided for @walletUploadFailed.
  ///
  /// In en, this message translates to:
  /// **'Did not send'**
  String get walletUploadFailed;

  /// No description provided for @walletUploadRetry.
  ///
  /// In en, this message translates to:
  /// **'Send again'**
  String get walletUploadRetry;

  /// No description provided for @walletUploadDiscard.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get walletUploadDiscard;

  /// No description provided for @walletUploadPending.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 scan waiting to send} other{{count} scans waiting to send}}'**
  String walletUploadPending(int count);

  /// No description provided for @walletUploadKeptNote.
  ///
  /// In en, this message translates to:
  /// **'A scan is sent from this phone. If the app closes before it goes, take it again.'**
  String get walletUploadKeptNote;

  /// No description provided for @walletStorageTitle.
  ///
  /// In en, this message translates to:
  /// **'Space used'**
  String get walletStorageTitle;

  /// Two already-formatted sizes.
  ///
  /// In en, this message translates to:
  /// **'{used} of {total}'**
  String walletStorageUsed(String used, String total);

  /// No description provided for @walletStorageNearlyFull.
  ///
  /// In en, this message translates to:
  /// **'Nearly full. Remove a scan you no longer need before adding more.'**
  String get walletStorageNearlyFull;

  /// No description provided for @walletStorageFull.
  ///
  /// In en, this message translates to:
  /// **'There is no space left. Remove a scan to add another.'**
  String get walletStorageFull;

  /// No description provided for @walletShareForAnHour.
  ///
  /// In en, this message translates to:
  /// **'An hour'**
  String get walletShareForAnHour;

  /// No description provided for @walletShareForADay.
  ///
  /// In en, this message translates to:
  /// **'A day'**
  String get walletShareForADay;

  /// No description provided for @walletShareForThreeDays.
  ///
  /// In en, this message translates to:
  /// **'Three days'**
  String get walletShareForThreeDays;

  /// No description provided for @walletShareForAWeek.
  ///
  /// In en, this message translates to:
  /// **'A week'**
  String get walletShareForAWeek;

  /// No description provided for @walletShareActive.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get walletShareActive;

  /// No description provided for @walletShareExpired.
  ///
  /// In en, this message translates to:
  /// **'Expired'**
  String get walletShareExpired;

  /// No description provided for @walletShareRevoked.
  ///
  /// In en, this message translates to:
  /// **'Stopped'**
  String get walletShareRevoked;

  /// No description provided for @walletShareExhausted.
  ///
  /// In en, this message translates to:
  /// **'Used up'**
  String get walletShareExhausted;

  /// Shown where a scan's size would go, when the bytes never arrived. The size on such a row is the one the client declared when it asked for the upload, not a measurement.
  ///
  /// In en, this message translates to:
  /// **'Not uploaded'**
  String get walletScanNotUploaded;

  /// The form field and detail row for a certificate's level.
  ///
  /// In en, this message translates to:
  /// **'Level of education'**
  String get walletEducationLevel;

  /// The picker entry that clears the level. Not a level itself.
  ///
  /// In en, this message translates to:
  /// **'Not stated'**
  String get walletEducationLevelNone;

  /// A level of education. Kept in step with wallet/levels.py by tests/test_api_documents.py.
  ///
  /// In en, this message translates to:
  /// **'Primary school (PSLE)'**
  String get walletLevelPrimary;

  /// A level of education. Kept in step with wallet/levels.py by tests/test_api_documents.py.
  ///
  /// In en, this message translates to:
  /// **'Secondary, Form IV (CSEE)'**
  String get walletLevelSecondary;

  /// A level of education. Kept in step with wallet/levels.py by tests/test_api_documents.py.
  ///
  /// In en, this message translates to:
  /// **'Advanced, Form VI (ACSEE)'**
  String get walletLevelAdvanced;

  /// A level of education. Kept in step with wallet/levels.py by tests/test_api_documents.py.
  ///
  /// In en, this message translates to:
  /// **'Diploma'**
  String get walletLevelDiploma;

  /// A level of education. Kept in step with wallet/levels.py by tests/test_api_documents.py.
  ///
  /// In en, this message translates to:
  /// **'Bachelor degree'**
  String get walletLevelBachelor;

  /// A level of education. Kept in step with wallet/levels.py by tests/test_api_documents.py.
  ///
  /// In en, this message translates to:
  /// **'Masters degree'**
  String get walletLevelMasters;

  /// A level of education. Kept in step with wallet/levels.py by tests/test_api_documents.py.
  ///
  /// In en, this message translates to:
  /// **'Doctorate (PhD)'**
  String get walletLevelDoctorate;

  /// A document kind. Kept in step with wallet/kinds.py by tests/test_api_documents.py.
  ///
  /// In en, this message translates to:
  /// **'National ID (NIDA)'**
  String get walletKindNida;

  /// A document kind. Kept in step with wallet/kinds.py by tests/test_api_documents.py.
  ///
  /// In en, this message translates to:
  /// **'NSSF card'**
  String get walletKindNssf;

  /// A document kind. Kept in step with wallet/kinds.py by tests/test_api_documents.py.
  ///
  /// In en, this message translates to:
  /// **'Passport'**
  String get walletKindPassport;

  /// A document kind. Kept in step with wallet/kinds.py by tests/test_api_documents.py.
  ///
  /// In en, this message translates to:
  /// **'Driving licence'**
  String get walletKindDrivingLicence;

  /// A document kind. Kept in step with wallet/kinds.py by tests/test_api_documents.py.
  ///
  /// In en, this message translates to:
  /// **'Staff ID'**
  String get walletKindStaffId;

  /// A document kind. Kept in step with wallet/kinds.py by tests/test_api_documents.py.
  ///
  /// In en, this message translates to:
  /// **'Academic certificate'**
  String get walletKindAcademicCertificate;

  /// A document kind. Kept in step with wallet/kinds.py by tests/test_api_documents.py.
  ///
  /// In en, this message translates to:
  /// **'Professional certificate'**
  String get walletKindProfessionalCertificate;

  /// A document kind. Kept in step with wallet/kinds.py by tests/test_api_documents.py.
  ///
  /// In en, this message translates to:
  /// **'Insurance document'**
  String get walletKindInsurance;

  /// A document kind. Kept in step with wallet/kinds.py by tests/test_api_documents.py.
  ///
  /// In en, this message translates to:
  /// **'Other document'**
  String get walletKindOther;

  /// No description provided for @walletUploadStored.
  ///
  /// In en, this message translates to:
  /// **'Sent'**
  String get walletUploadStored;

  /// No description provided for @walletUploadRefused.
  ///
  /// In en, this message translates to:
  /// **'Not accepted'**
  String get walletUploadRefused;

  /// No description provided for @walletUploadInterrupted.
  ///
  /// In en, this message translates to:
  /// **'Interrupted'**
  String get walletUploadInterrupted;

  /// A file size. The unit leads in Kiswahili, which is how sizes are said there.
  ///
  /// In en, this message translates to:
  /// **'{count} B'**
  String walletBytes(int count);

  /// A file size. The unit leads in Kiswahili, which is how sizes are said there.
  ///
  /// In en, this message translates to:
  /// **'{count} KB'**
  String walletKilobytes(int count);

  /// A file size. The unit leads in Kiswahili, which is how sizes are said there.
  ///
  /// In en, this message translates to:
  /// **'{size} MB'**
  String walletMegabytes(String size);

  /// No description provided for @walletUploadsTitle.
  ///
  /// In en, this message translates to:
  /// **'Scans being sent'**
  String get walletUploadsTitle;

  /// No description provided for @walletUploadNothingWaiting.
  ///
  /// In en, this message translates to:
  /// **'Nothing is waiting to send.'**
  String get walletUploadNothingWaiting;

  /// No description provided for @walletUploadClearFinished.
  ///
  /// In en, this message translates to:
  /// **'Clear finished'**
  String get walletUploadClearFinished;

  /// No description provided for @walletGoneTitle.
  ///
  /// In en, this message translates to:
  /// **'This document is no longer here'**
  String get walletGoneTitle;

  /// No description provided for @walletGoneBody.
  ///
  /// In en, this message translates to:
  /// **'It may have been deleted on another device.'**
  String get walletGoneBody;

  /// No description provided for @walletNoScansTitle.
  ///
  /// In en, this message translates to:
  /// **'No scans yet'**
  String get walletNoScansTitle;

  /// No description provided for @walletNoScansBody.
  ///
  /// In en, this message translates to:
  /// **'Add a photograph of this document and it will show here.'**
  String get walletNoScansBody;

  /// No description provided for @walletNumberKeep.
  ///
  /// In en, this message translates to:
  /// **'Leave blank to keep the stored number'**
  String get walletNumberKeep;

  /// No description provided for @walletNumberHelper.
  ///
  /// In en, this message translates to:
  /// **'Only the last four digits are shown after saving.'**
  String get walletNumberHelper;

  /// No description provided for @walletNumberClear.
  ///
  /// In en, this message translates to:
  /// **'Remove the stored number'**
  String get walletNumberClear;

  /// No description provided for @walletNumberWillClear.
  ///
  /// In en, this message translates to:
  /// **'The stored number will be removed when you save.'**
  String get walletNumberWillClear;

  /// No description provided for @walletCaptureNoCamera.
  ///
  /// In en, this message translates to:
  /// **'This phone has no camera. Choose a photo or a file instead.'**
  String get walletCaptureNoCamera;

  /// No description provided for @walletCaptureUnreadable.
  ///
  /// In en, this message translates to:
  /// **'That file could not be read. Try another one.'**
  String get walletCaptureUnreadable;

  /// No description provided for @walletCaptureFailed.
  ///
  /// In en, this message translates to:
  /// **'That did not work. Please try again.'**
  String get walletCaptureFailed;

  /// No description provided for @walletPreviewUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The scan opens outside LifePilot. Use Open to get a link to it.'**
  String get walletPreviewUnavailable;

  /// No description provided for @walletSideFront.
  ///
  /// In en, this message translates to:
  /// **'Front'**
  String get walletSideFront;

  /// No description provided for @walletSideBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get walletSideBack;

  /// No description provided for @walletSideUnstated.
  ///
  /// In en, this message translates to:
  /// **'Side not set'**
  String get walletSideUnstated;

  /// No description provided for @walletShowScan.
  ///
  /// In en, this message translates to:
  /// **'Show'**
  String get walletShowScan;

  /// No description provided for @walletScanCounter.
  ///
  /// In en, this message translates to:
  /// **'{at} of {count}'**
  String walletScanCounter(int at, int count);

  /// No description provided for @walletPdfPage.
  ///
  /// In en, this message translates to:
  /// **'Page {at} of {count}'**
  String walletPdfPage(int at, int count);

  /// No description provided for @walletPdfPreviousPage.
  ///
  /// In en, this message translates to:
  /// **'Previous page'**
  String get walletPdfPreviousPage;

  /// No description provided for @walletPdfNextPage.
  ///
  /// In en, this message translates to:
  /// **'Next page'**
  String get walletPdfNextPage;

  /// No description provided for @walletFrontMissing.
  ///
  /// In en, this message translates to:
  /// **'The front has not been added yet.'**
  String get walletFrontMissing;

  /// No description provided for @walletBackMissing.
  ///
  /// In en, this message translates to:
  /// **'The back has not been added yet.'**
  String get walletBackMissing;

  /// No description provided for @walletBothSidesMissing.
  ///
  /// In en, this message translates to:
  /// **'Neither side has been added yet.'**
  String get walletBothSidesMissing;

  /// No description provided for @walletScanUnreadable.
  ///
  /// In en, this message translates to:
  /// **'This scan could not be opened.'**
  String get walletScanUnreadable;

  /// No description provided for @walletWhichSide.
  ///
  /// In en, this message translates to:
  /// **'Which side is this?'**
  String get walletWhichSide;

  /// No description provided for @linkOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get linkOpen;

  /// No description provided for @linkCannotOpen.
  ///
  /// In en, this message translates to:
  /// **'Nothing on this phone could open that link.'**
  String get linkCannotOpen;

  /// No description provided for @linkCopiedInstead.
  ///
  /// In en, this message translates to:
  /// **'Nothing here could open that link, so we copied it instead.'**
  String get linkCopiedInstead;

  /// No description provided for @walletOcrCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy text'**
  String get walletOcrCopy;

  /// No description provided for @walletOcrCopied.
  ///
  /// In en, this message translates to:
  /// **'Text copied'**
  String get walletOcrCopied;

  /// No description provided for @settingsWalletScenario.
  ///
  /// In en, this message translates to:
  /// **'My Wallet behaviour'**
  String get settingsWalletScenario;

  /// No description provided for @settingsWalletScenarioNormal.
  ///
  /// In en, this message translates to:
  /// **'Everything works'**
  String get settingsWalletScenarioNormal;

  /// No description provided for @settingsWalletScenarioQuotaFull.
  ///
  /// In en, this message translates to:
  /// **'No space left'**
  String get settingsWalletScenarioQuotaFull;

  /// No description provided for @settingsWalletScenarioUploadFails.
  ///
  /// In en, this message translates to:
  /// **'Uploads fail'**
  String get settingsWalletScenarioUploadFails;

  /// No description provided for @settingsWalletScenarioOcrFails.
  ///
  /// In en, this message translates to:
  /// **'Reading fails once'**
  String get settingsWalletScenarioOcrFails;

  /// No description provided for @walletActivityTitle.
  ///
  /// In en, this message translates to:
  /// **'Activity'**
  String get walletActivityTitle;

  /// No description provided for @walletActivityEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing has happened to this document yet.'**
  String get walletActivityEmpty;

  /// No description provided for @eventSignedIn.
  ///
  /// In en, this message translates to:
  /// **'You signed in'**
  String get eventSignedIn;

  /// No description provided for @eventSignInRefused.
  ///
  /// In en, this message translates to:
  /// **'A sign-in was refused'**
  String get eventSignInRefused;

  /// No description provided for @eventAccountCreated.
  ///
  /// In en, this message translates to:
  /// **'Account created'**
  String get eventAccountCreated;

  /// No description provided for @eventDocumentCreated.
  ///
  /// In en, this message translates to:
  /// **'Document added'**
  String get eventDocumentCreated;

  /// No description provided for @eventDocumentUpdated.
  ///
  /// In en, this message translates to:
  /// **'Document changed'**
  String get eventDocumentUpdated;

  /// No description provided for @eventDocumentRevealed.
  ///
  /// In en, this message translates to:
  /// **'Number revealed'**
  String get eventDocumentRevealed;

  /// No description provided for @eventDocumentDeleted.
  ///
  /// In en, this message translates to:
  /// **'Document deleted'**
  String get eventDocumentDeleted;

  /// No description provided for @eventDocumentDownloaded.
  ///
  /// In en, this message translates to:
  /// **'Scan link issued'**
  String get eventDocumentDownloaded;

  /// No description provided for @eventShareCreated.
  ///
  /// In en, this message translates to:
  /// **'Share link created'**
  String get eventShareCreated;

  /// No description provided for @eventShareResolved.
  ///
  /// In en, this message translates to:
  /// **'Share link opened'**
  String get eventShareResolved;

  /// No description provided for @eventShareRevoked.
  ///
  /// In en, this message translates to:
  /// **'Share link revoked'**
  String get eventShareRevoked;

  /// No description provided for @eventNoteCreated.
  ///
  /// In en, this message translates to:
  /// **'Note created'**
  String get eventNoteCreated;

  /// No description provided for @eventNoteUpdated.
  ///
  /// In en, this message translates to:
  /// **'Note changed'**
  String get eventNoteUpdated;

  /// No description provided for @eventNoteDeleted.
  ///
  /// In en, this message translates to:
  /// **'Note deleted'**
  String get eventNoteDeleted;

  /// No description provided for @eventNoteRestored.
  ///
  /// In en, this message translates to:
  /// **'Note restored'**
  String get eventNoteRestored;

  /// No description provided for @eventNoteDocumentAttached.
  ///
  /// In en, this message translates to:
  /// **'Document attached to a note'**
  String get eventNoteDocumentAttached;

  /// No description provided for @eventNoteDocumentDetached.
  ///
  /// In en, this message translates to:
  /// **'Document removed from a note'**
  String get eventNoteDocumentDetached;

  /// No description provided for @eventFolderCreated.
  ///
  /// In en, this message translates to:
  /// **'Folder created'**
  String get eventFolderCreated;

  /// No description provided for @eventFolderUpdated.
  ///
  /// In en, this message translates to:
  /// **'Folder changed'**
  String get eventFolderUpdated;

  /// No description provided for @eventFolderDeleted.
  ///
  /// In en, this message translates to:
  /// **'Folder deleted'**
  String get eventFolderDeleted;

  /// No description provided for @eventRecordingCreated.
  ///
  /// In en, this message translates to:
  /// **'Recording saved'**
  String get eventRecordingCreated;

  /// No description provided for @eventRecordingUpdated.
  ///
  /// In en, this message translates to:
  /// **'Recording changed'**
  String get eventRecordingUpdated;

  /// No description provided for @eventRecordingDeleted.
  ///
  /// In en, this message translates to:
  /// **'Recording deleted'**
  String get eventRecordingDeleted;

  /// No description provided for @eventRecordingDownloaded.
  ///
  /// In en, this message translates to:
  /// **'Audio link issued'**
  String get eventRecordingDownloaded;

  /// No description provided for @eventTranscriptionRequested.
  ///
  /// In en, this message translates to:
  /// **'Transcript requested'**
  String get eventTranscriptionRequested;

  /// No description provided for @eventTranscriptEdited.
  ///
  /// In en, this message translates to:
  /// **'Transcript corrected'**
  String get eventTranscriptEdited;

  /// No description provided for @eventMinutesRequested.
  ///
  /// In en, this message translates to:
  /// **'Minutes requested'**
  String get eventMinutesRequested;

  /// No description provided for @eventMinutesEdited.
  ///
  /// In en, this message translates to:
  /// **'Minutes edited'**
  String get eventMinutesEdited;

  /// No description provided for @eventMinutesApproved.
  ///
  /// In en, this message translates to:
  /// **'Minutes approved'**
  String get eventMinutesApproved;

  /// No description provided for @eventMinutesExported.
  ///
  /// In en, this message translates to:
  /// **'Meeting record exported'**
  String get eventMinutesExported;

  /// No description provided for @eventExportRequested.
  ///
  /// In en, this message translates to:
  /// **'Copy of your data requested'**
  String get eventExportRequested;

  /// No description provided for @eventExportDownloaded.
  ///
  /// In en, this message translates to:
  /// **'Copy of your data downloaded'**
  String get eventExportDownloaded;

  /// No description provided for @eventDeletionRequested.
  ///
  /// In en, this message translates to:
  /// **'Account deletion requested'**
  String get eventDeletionRequested;

  /// No description provided for @eventDeletionCancelled.
  ///
  /// In en, this message translates to:
  /// **'Account deletion cancelled'**
  String get eventDeletionCancelled;

  /// No description provided for @recurringTitle.
  ///
  /// In en, this message translates to:
  /// **'Repeating money'**
  String get recurringTitle;

  /// No description provided for @txnUnconfirmedBadge.
  ///
  /// In en, this message translates to:
  /// **'Not confirmed'**
  String get txnUnconfirmedBadge;

  /// No description provided for @txnUnconfirmedWhy.
  ///
  /// In en, this message translates to:
  /// **'A schedule recorded this for you. It is not counted in your reports or budgets until you confirm the money actually moved.'**
  String get txnUnconfirmedWhy;

  /// No description provided for @txnConfirmAction.
  ///
  /// In en, this message translates to:
  /// **'Confirm it moved'**
  String get txnConfirmAction;

  /// No description provided for @txnUnconfirmAction.
  ///
  /// In en, this message translates to:
  /// **'Mark as not confirmed'**
  String get txnUnconfirmAction;

  /// No description provided for @txnConfirmed.
  ///
  /// In en, this message translates to:
  /// **'Confirmed. It now counts in your reports.'**
  String get txnConfirmed;

  /// No description provided for @txnUnconfirmed.
  ///
  /// In en, this message translates to:
  /// **'Marked as not confirmed. It no longer counts in your reports.'**
  String get txnUnconfirmed;

  /// No description provided for @noticeRecurringUnnamed.
  ///
  /// In en, this message translates to:
  /// **'A repeating entry'**
  String get noticeRecurringUnnamed;

  /// No description provided for @noticeQuietRecurringTitle.
  ///
  /// In en, this message translates to:
  /// **'Something was recorded for you'**
  String get noticeQuietRecurringTitle;

  /// No description provided for @noticeQuietRecurringBody.
  ///
  /// In en, this message translates to:
  /// **'Open LifePilot to see what.'**
  String get noticeQuietRecurringBody;

  /// No description provided for @noticeChannelRecurringGenerated.
  ///
  /// In en, this message translates to:
  /// **'Repeating entries recorded'**
  String get noticeChannelRecurringGenerated;

  /// No description provided for @noticeChannelRecurringGeneratedWhy.
  ///
  /// In en, this message translates to:
  /// **'When a schedule records income or a bill for you'**
  String get noticeChannelRecurringGeneratedWhy;

  /// No description provided for @noticeRecurringRecordedBody.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 entry was recorded for you} other{{count} entries were recorded for you}}'**
  String noticeRecurringRecordedBody(int count);

  /// No description provided for @noticeRecurringToConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 entry is waiting for you to confirm the money moved} other{{count} entries are waiting for you to confirm the money moved}}'**
  String noticeRecurringToConfirmBody(int count);

  /// No description provided for @recurringHubWhy.
  ///
  /// In en, this message translates to:
  /// **'Income and bills that arrive on a schedule'**
  String get recurringHubWhy;

  /// No description provided for @recurringWhy.
  ///
  /// In en, this message translates to:
  /// **'Each of these records itself on the day it falls due.'**
  String get recurringWhy;

  /// No description provided for @recurringAdd.
  ///
  /// In en, this message translates to:
  /// **'New repeating entry'**
  String get recurringAdd;

  /// No description provided for @recurringCreate.
  ///
  /// In en, this message translates to:
  /// **'Set it up'**
  String get recurringCreate;

  /// No description provided for @recurringEditTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit repeating entry'**
  String get recurringEditTitle;

  /// No description provided for @recurringDetailTitle.
  ///
  /// In en, this message translates to:
  /// **'Repeating entry'**
  String get recurringDetailTitle;

  /// No description provided for @recurringEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Nothing repeating yet'**
  String get recurringEmptyTitle;

  /// No description provided for @recurringEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Set up your salary, your rent or a subscription and it will record itself each time it is due.'**
  String get recurringEmptyBody;

  /// No description provided for @recurringErrorTitle.
  ///
  /// In en, this message translates to:
  /// **'Could not load your repeating entries'**
  String get recurringErrorTitle;

  /// No description provided for @recurringErrorBody.
  ///
  /// In en, this message translates to:
  /// **'Check your connection and try again.'**
  String get recurringErrorBody;

  /// No description provided for @recurringGoneTitle.
  ///
  /// In en, this message translates to:
  /// **'That entry is gone'**
  String get recurringGoneTitle;

  /// No description provided for @recurringGoneBody.
  ///
  /// In en, this message translates to:
  /// **'It may have been removed on another device.'**
  String get recurringGoneBody;

  /// No description provided for @recurringNoNextOccurrence.
  ///
  /// In en, this message translates to:
  /// **'No more due'**
  String get recurringNoNextOccurrence;

  /// No description provided for @recurringNextLabel.
  ///
  /// In en, this message translates to:
  /// **'Next due'**
  String get recurringNextLabel;

  /// No description provided for @recurringGenerateNow.
  ///
  /// In en, this message translates to:
  /// **'Record what is due'**
  String get recurringGenerateNow;

  /// No description provided for @recurringGenerateFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not record what is due. Nothing was added.'**
  String get recurringGenerateFailed;

  /// No description provided for @recurringNothingOwed.
  ///
  /// In en, this message translates to:
  /// **'Nothing is due yet'**
  String get recurringNothingOwed;

  /// No description provided for @recurringMoreOwed.
  ///
  /// In en, this message translates to:
  /// **'More are still due — record again to catch up.'**
  String get recurringMoreOwed;

  /// No description provided for @recurringNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get recurringNameLabel;

  /// No description provided for @recurringNameHint.
  ///
  /// In en, this message translates to:
  /// **'Salary, House rent, Internet'**
  String get recurringNameHint;

  /// No description provided for @recurringNameRequired.
  ///
  /// In en, this message translates to:
  /// **'Give this a name'**
  String get recurringNameRequired;

  /// No description provided for @recurringTypeLabel.
  ///
  /// In en, this message translates to:
  /// **'Money in or out'**
  String get recurringTypeLabel;

  /// No description provided for @recurringCategoryHint.
  ///
  /// In en, this message translates to:
  /// **'Choose a category'**
  String get recurringCategoryHint;

  /// No description provided for @recurringCategoryRequired.
  ///
  /// In en, this message translates to:
  /// **'Choose a category'**
  String get recurringCategoryRequired;

  /// No description provided for @recurringAmountLabel.
  ///
  /// In en, this message translates to:
  /// **'Expected amount'**
  String get recurringAmountLabel;

  /// No description provided for @recurringAmountRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter the amount you expect'**
  String get recurringAmountRequired;

  /// No description provided for @recurringFrequencyLabel.
  ///
  /// In en, this message translates to:
  /// **'How often'**
  String get recurringFrequencyLabel;

  /// No description provided for @recurringFrequencyDaily.
  ///
  /// In en, this message translates to:
  /// **'Every day'**
  String get recurringFrequencyDaily;

  /// No description provided for @recurringFrequencyWeekly.
  ///
  /// In en, this message translates to:
  /// **'Every week'**
  String get recurringFrequencyWeekly;

  /// No description provided for @recurringFrequencyMonthly.
  ///
  /// In en, this message translates to:
  /// **'Every month'**
  String get recurringFrequencyMonthly;

  /// No description provided for @recurringFrequencyQuarterly.
  ///
  /// In en, this message translates to:
  /// **'Every three months'**
  String get recurringFrequencyQuarterly;

  /// No description provided for @recurringFrequencyAnnually.
  ///
  /// In en, this message translates to:
  /// **'Every year'**
  String get recurringFrequencyAnnually;

  /// No description provided for @recurringFrequencyCustom.
  ///
  /// In en, this message translates to:
  /// **'Every so many days'**
  String get recurringFrequencyCustom;

  /// No description provided for @recurringStatusActive.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get recurringStatusActive;

  /// No description provided for @recurringStatusPaused.
  ///
  /// In en, this message translates to:
  /// **'Paused'**
  String get recurringStatusPaused;

  /// No description provided for @recurringStatusCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get recurringStatusCancelled;

  /// No description provided for @recurringStartLabel.
  ///
  /// In en, this message translates to:
  /// **'Starting from'**
  String get recurringStartLabel;

  /// No description provided for @recurringEndLabel.
  ///
  /// In en, this message translates to:
  /// **'Until'**
  String get recurringEndLabel;

  /// No description provided for @recurringEndHint.
  ///
  /// In en, this message translates to:
  /// **'Keep going'**
  String get recurringEndHint;

  /// No description provided for @recurringOpenEnded.
  ///
  /// In en, this message translates to:
  /// **'No end date'**
  String get recurringOpenEnded;

  /// No description provided for @recurringIntervalLabel.
  ///
  /// In en, this message translates to:
  /// **'Days between'**
  String get recurringIntervalLabel;

  /// No description provided for @recurringIntervalHelper.
  ///
  /// In en, this message translates to:
  /// **'For example 14 for every fortnight.'**
  String get recurringIntervalHelper;

  /// No description provided for @recurringIntervalRequired.
  ///
  /// In en, this message translates to:
  /// **'How many days apart?'**
  String get recurringIntervalRequired;

  /// No description provided for @recurringDayOfMonthLabel.
  ///
  /// In en, this message translates to:
  /// **'Day of the month'**
  String get recurringDayOfMonthLabel;

  /// No description provided for @recurringDayOfWeekLabel.
  ///
  /// In en, this message translates to:
  /// **'Day of the week'**
  String get recurringDayOfWeekLabel;

  /// No description provided for @recurringDayFromStart.
  ///
  /// In en, this message translates to:
  /// **'Same as the start date'**
  String get recurringDayFromStart;

  /// No description provided for @recurringLastDayOfMonth.
  ///
  /// In en, this message translates to:
  /// **'Last day'**
  String get recurringLastDayOfMonth;

  /// No description provided for @recurringAutoconfirmLabel.
  ///
  /// In en, this message translates to:
  /// **'Record it as already paid'**
  String get recurringAutoconfirmLabel;

  /// No description provided for @recurringAutoconfirmWhy.
  ///
  /// In en, this message translates to:
  /// **'Leave this off and each entry waits for you to confirm the money actually moved. Turn it on for a salary or a standing order you can rely on.'**
  String get recurringAutoconfirmWhy;

  /// No description provided for @recurringAutoconfirmOn.
  ///
  /// In en, this message translates to:
  /// **'Yes'**
  String get recurringAutoconfirmOn;

  /// No description provided for @recurringAutoconfirmOff.
  ///
  /// In en, this message translates to:
  /// **'Waits for you to confirm'**
  String get recurringAutoconfirmOff;

  /// No description provided for @recurringNoteLabel.
  ///
  /// In en, this message translates to:
  /// **'Note'**
  String get recurringNoteLabel;

  /// No description provided for @recurringAboutSection.
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get recurringAboutSection;

  /// No description provided for @recurringWrittenLabel.
  ///
  /// In en, this message translates to:
  /// **'Recorded so far'**
  String get recurringWrittenLabel;

  /// No description provided for @recurringSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save that. Nothing was changed.'**
  String get recurringSaveFailed;

  /// No description provided for @recurringPause.
  ///
  /// In en, this message translates to:
  /// **'Pause it'**
  String get recurringPause;

  /// No description provided for @recurringResume.
  ///
  /// In en, this message translates to:
  /// **'Start it again'**
  String get recurringResume;

  /// No description provided for @recurringPaused.
  ///
  /// In en, this message translates to:
  /// **'Paused. Nothing more will be recorded until you start it again.'**
  String get recurringPaused;

  /// No description provided for @recurringResumed.
  ///
  /// In en, this message translates to:
  /// **'Started again. The time it was paused for will not be recorded.'**
  String get recurringResumed;

  /// No description provided for @recurringCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel it'**
  String get recurringCancel;

  /// No description provided for @recurringCancelTitle.
  ///
  /// In en, this message translates to:
  /// **'Cancel this repeating entry?'**
  String get recurringCancelTitle;

  /// No description provided for @recurringCancelWhy.
  ///
  /// In en, this message translates to:
  /// **'It will stop recording anything new. Everything it has already recorded stays in your activity.'**
  String get recurringCancelWhy;

  /// No description provided for @recurringCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get recurringCancelled;

  /// No description provided for @recurringCancelledWhy.
  ///
  /// In en, this message translates to:
  /// **'This entry was cancelled. Set up a new one to start again.'**
  String get recurringCancelledWhy;

  /// No description provided for @recurringNextOn.
  ///
  /// In en, this message translates to:
  /// **'Next on {date}'**
  String recurringNextOn(String date);

  /// No description provided for @recurringGeneratedCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 entry recorded} other{{count} entries recorded}}'**
  String recurringGeneratedCount(int count);

  /// No description provided for @recurringWrittenCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{None yet} =1{1 transaction} other{{count} transactions}}'**
  String recurringWrittenCount(int count);

  /// No description provided for @eventRecurringCreated.
  ///
  /// In en, this message translates to:
  /// **'You set up a repeating entry'**
  String get eventRecurringCreated;

  /// No description provided for @eventPositionAccountCreated.
  ///
  /// In en, this message translates to:
  /// **'You opened an account'**
  String get eventPositionAccountCreated;

  /// No description provided for @eventPositionAccountUpdated.
  ///
  /// In en, this message translates to:
  /// **'You changed an account'**
  String get eventPositionAccountUpdated;

  /// No description provided for @eventPositionAssetCreated.
  ///
  /// In en, this message translates to:
  /// **'You recorded an asset'**
  String get eventPositionAssetCreated;

  /// No description provided for @eventPositionAssetUpdated.
  ///
  /// In en, this message translates to:
  /// **'You changed an asset'**
  String get eventPositionAssetUpdated;

  /// No description provided for @eventPositionAssetRevalued.
  ///
  /// In en, this message translates to:
  /// **'You revalued an asset'**
  String get eventPositionAssetRevalued;

  /// No description provided for @eventPositionLiabilityCreated.
  ///
  /// In en, this message translates to:
  /// **'You recorded a debt'**
  String get eventPositionLiabilityCreated;

  /// No description provided for @eventPositionLiabilityUpdated.
  ///
  /// In en, this message translates to:
  /// **'You changed a debt'**
  String get eventPositionLiabilityUpdated;

  /// No description provided for @eventPositionLiabilityAdjusted.
  ///
  /// In en, this message translates to:
  /// **'You adjusted what is left to pay'**
  String get eventPositionLiabilityAdjusted;

  /// No description provided for @eventPositionOpeningRecorded.
  ///
  /// In en, this message translates to:
  /// **'You recorded an opening balance'**
  String get eventPositionOpeningRecorded;

  /// No description provided for @eventPositionEntryReversed.
  ///
  /// In en, this message translates to:
  /// **'You reversed an entry'**
  String get eventPositionEntryReversed;

  /// No description provided for @eventPositionRateRecorded.
  ///
  /// In en, this message translates to:
  /// **'You recorded an exchange rate'**
  String get eventPositionRateRecorded;

  /// No description provided for @eventPositionRateRemoved.
  ///
  /// In en, this message translates to:
  /// **'You removed an exchange rate'**
  String get eventPositionRateRemoved;

  /// No description provided for @eventStatementExported.
  ///
  /// In en, this message translates to:
  /// **'You exported a statement'**
  String get eventStatementExported;

  /// No description provided for @eventStatementSaved.
  ///
  /// In en, this message translates to:
  /// **'You saved a statement'**
  String get eventStatementSaved;

  /// No description provided for @eventStatementRemoved.
  ///
  /// In en, this message translates to:
  /// **'You removed a saved statement'**
  String get eventStatementRemoved;

  /// No description provided for @positionTitle.
  ///
  /// In en, this message translates to:
  /// **'My position'**
  String get positionTitle;

  /// No description provided for @positionSubtitle.
  ///
  /// In en, this message translates to:
  /// **'What you own, what you owe, and what that leaves.'**
  String get positionSubtitle;

  /// No description provided for @positionHubWhy.
  ///
  /// In en, this message translates to:
  /// **'Accounts, assets, debts and your net worth'**
  String get positionHubWhy;

  /// No description provided for @positionNetWorth.
  ///
  /// In en, this message translates to:
  /// **'Net worth'**
  String get positionNetWorth;

  /// No description provided for @positionAssets.
  ///
  /// In en, this message translates to:
  /// **'What you own'**
  String get positionAssets;

  /// No description provided for @positionLiabilities.
  ///
  /// In en, this message translates to:
  /// **'What you owe'**
  String get positionLiabilities;

  /// No description provided for @positionEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Nothing recorded yet'**
  String get positionEmptyTitle;

  /// No description provided for @positionEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Set up your accounts, what you own and what you owe, and LifePilot works out where you stand.'**
  String get positionEmptyBody;

  /// No description provided for @positionStartSetup.
  ///
  /// In en, this message translates to:
  /// **'Set up my position'**
  String get positionStartSetup;

  /// No description provided for @positionFinishSetup.
  ///
  /// In en, this message translates to:
  /// **'Finish setting up'**
  String get positionFinishSetup;

  /// No description provided for @positionUnopened.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 record has no balance yet} other{{count} records have no balance yet}}'**
  String positionUnopened(int count);

  /// No description provided for @positionOutOfBalance.
  ///
  /// In en, this message translates to:
  /// **'These books do not balance. Nothing has been lost — tell support what you were doing.'**
  String get positionOutOfBalance;

  /// No description provided for @positionDuplicateWarning.
  ///
  /// In en, this message translates to:
  /// **'You have recorded cash or savings as an asset as well as an account. If it is the same money, it is being counted twice.'**
  String get positionDuplicateWarning;

  /// No description provided for @positionLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load your position'**
  String get positionLoadFailed;

  /// No description provided for @positionAccountsTitle.
  ///
  /// In en, this message translates to:
  /// **'My accounts'**
  String get positionAccountsTitle;

  /// No description provided for @positionAccountsWhy.
  ///
  /// In en, this message translates to:
  /// **'Cash, bank, mobile money, savings and investments'**
  String get positionAccountsWhy;

  /// No description provided for @positionAccountsEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No accounts yet'**
  String get positionAccountsEmptyTitle;

  /// No description provided for @positionAccountsEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Add where your money actually sits, and its balance on the day you start.'**
  String get positionAccountsEmptyBody;

  /// No description provided for @positionAddAccount.
  ///
  /// In en, this message translates to:
  /// **'Add an account'**
  String get positionAddAccount;

  /// No description provided for @positionEditAccount.
  ///
  /// In en, this message translates to:
  /// **'Edit account'**
  String get positionEditAccount;

  /// No description provided for @positionAssetsTitle.
  ///
  /// In en, this message translates to:
  /// **'My assets'**
  String get positionAssetsTitle;

  /// No description provided for @positionAssetsWhy.
  ///
  /// In en, this message translates to:
  /// **'Land, property, vehicles and anything else of value'**
  String get positionAssetsWhy;

  /// No description provided for @positionAssetsEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No assets yet'**
  String get positionAssetsEmptyTitle;

  /// No description provided for @positionAssetsEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Record land, a vehicle or anything else worth keeping track of.'**
  String get positionAssetsEmptyBody;

  /// No description provided for @positionAddAsset.
  ///
  /// In en, this message translates to:
  /// **'Add an asset'**
  String get positionAddAsset;

  /// No description provided for @positionEditAsset.
  ///
  /// In en, this message translates to:
  /// **'Edit asset'**
  String get positionEditAsset;

  /// No description provided for @positionLiabilitiesTitle.
  ///
  /// In en, this message translates to:
  /// **'My liabilities'**
  String get positionLiabilitiesTitle;

  /// No description provided for @positionLiabilitiesWhy.
  ///
  /// In en, this message translates to:
  /// **'Loans, mortgages and anything still to pay'**
  String get positionLiabilitiesWhy;

  /// No description provided for @positionLiabilitiesEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Nothing owed'**
  String get positionLiabilitiesEmptyTitle;

  /// No description provided for @positionLiabilitiesEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Record a loan, a mortgage or a card balance so your net worth is the real one.'**
  String get positionLiabilitiesEmptyBody;

  /// No description provided for @positionAddLiability.
  ///
  /// In en, this message translates to:
  /// **'Add a debt'**
  String get positionAddLiability;

  /// No description provided for @positionEditLiability.
  ///
  /// In en, this message translates to:
  /// **'Edit debt'**
  String get positionEditLiability;

  /// No description provided for @positionNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Name it'**
  String get positionNameLabel;

  /// No description provided for @positionNameHint.
  ///
  /// In en, this message translates to:
  /// **'CRDB current account'**
  String get positionNameHint;

  /// No description provided for @positionNameRequired.
  ///
  /// In en, this message translates to:
  /// **'Give this a name you will recognise'**
  String get positionNameRequired;

  /// No description provided for @positionTypeLabel.
  ///
  /// In en, this message translates to:
  /// **'What kind?'**
  String get positionTypeLabel;

  /// No description provided for @positionInstitutionLabel.
  ///
  /// In en, this message translates to:
  /// **'Bank or provider'**
  String get positionInstitutionLabel;

  /// No description provided for @positionLenderLabel.
  ///
  /// In en, this message translates to:
  /// **'Lender'**
  String get positionLenderLabel;

  /// No description provided for @positionDescriptionLabel.
  ///
  /// In en, this message translates to:
  /// **'Notes'**
  String get positionDescriptionLabel;

  /// No description provided for @positionCurrencyLabel.
  ///
  /// In en, this message translates to:
  /// **'Currency'**
  String get positionCurrencyLabel;

  /// No description provided for @positionOpeningBalanceLabel.
  ///
  /// In en, this message translates to:
  /// **'Balance today'**
  String get positionOpeningBalanceLabel;

  /// No description provided for @positionOpeningBalanceHelp.
  ///
  /// In en, this message translates to:
  /// **'What is in it right now. This is not income — it is where you are starting from.'**
  String get positionOpeningBalanceHelp;

  /// No description provided for @positionValueLabel.
  ///
  /// In en, this message translates to:
  /// **'What is it worth?'**
  String get positionValueLabel;

  /// No description provided for @positionValueHelp.
  ///
  /// In en, this message translates to:
  /// **'Your own estimate is fine. You can update it later and LifePilot keeps both figures.'**
  String get positionValueHelp;

  /// No description provided for @positionOriginalLabel.
  ///
  /// In en, this message translates to:
  /// **'Amount borrowed'**
  String get positionOriginalLabel;

  /// No description provided for @positionOutstandingLabel.
  ///
  /// In en, this message translates to:
  /// **'Still to pay'**
  String get positionOutstandingLabel;

  /// No description provided for @positionRateLabel.
  ///
  /// In en, this message translates to:
  /// **'Interest rate'**
  String get positionRateLabel;

  /// No description provided for @positionRateHelp.
  ///
  /// In en, this message translates to:
  /// **'Yearly, as a percentage. Leave it blank if there is none.'**
  String get positionRateHelp;

  /// No description provided for @positionRepaymentLabel.
  ///
  /// In en, this message translates to:
  /// **'Repayment'**
  String get positionRepaymentLabel;

  /// No description provided for @positionRepaymentHint.
  ///
  /// In en, this message translates to:
  /// **'240,000 on the 5th of each month'**
  String get positionRepaymentHint;

  /// No description provided for @positionOpenedOnLabel.
  ///
  /// In en, this message translates to:
  /// **'In this position since'**
  String get positionOpenedOnLabel;

  /// No description provided for @positionValuedOnLabel.
  ///
  /// In en, this message translates to:
  /// **'Valued on'**
  String get positionValuedOnLabel;

  /// No description provided for @positionAcquiredOnLabel.
  ///
  /// In en, this message translates to:
  /// **'Acquired on'**
  String get positionAcquiredOnLabel;

  /// No description provided for @positionSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get positionSave;

  /// No description provided for @positionSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get positionSaved;

  /// No description provided for @positionNoBalanceYet.
  ///
  /// In en, this message translates to:
  /// **'No balance recorded yet'**
  String get positionNoBalanceYet;

  /// No description provided for @positionAddBalance.
  ///
  /// In en, this message translates to:
  /// **'Add a balance'**
  String get positionAddBalance;

  /// No description provided for @positionRevalue.
  ///
  /// In en, this message translates to:
  /// **'Update the value'**
  String get positionRevalue;

  /// No description provided for @positionRevalueTitle.
  ///
  /// In en, this message translates to:
  /// **'What is it worth now?'**
  String get positionRevalueTitle;

  /// No description provided for @positionAdjust.
  ///
  /// In en, this message translates to:
  /// **'Update what is left'**
  String get positionAdjust;

  /// No description provided for @positionAdjustTitle.
  ///
  /// In en, this message translates to:
  /// **'How much is still to pay?'**
  String get positionAdjustTitle;

  /// No description provided for @positionRestateNote.
  ///
  /// In en, this message translates to:
  /// **'The figure before this one is kept, so you can always see what changed.'**
  String get positionRestateNote;

  /// No description provided for @positionMemoLabel.
  ///
  /// In en, this message translates to:
  /// **'Why? (optional)'**
  String get positionMemoLabel;

  /// No description provided for @positionMemoHint.
  ///
  /// In en, this message translates to:
  /// **'Agent\'s estimate'**
  String get positionMemoHint;

  /// No description provided for @positionAcquiredAfterValued.
  ///
  /// In en, this message translates to:
  /// **'This was valued before the date it was acquired'**
  String get positionAcquiredAfterValued;

  /// No description provided for @positionHistoryTitle.
  ///
  /// In en, this message translates to:
  /// **'What has been recorded'**
  String get positionHistoryTitle;

  /// No description provided for @positionHistoryWhy.
  ///
  /// In en, this message translates to:
  /// **'Every change to your position, and when it took effect'**
  String get positionHistoryWhy;

  /// No description provided for @positionHistoryEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing has been recorded yet.'**
  String get positionHistoryEmpty;

  /// No description provided for @positionReverse.
  ///
  /// In en, this message translates to:
  /// **'Reverse this'**
  String get positionReverse;

  /// No description provided for @positionReverseConfirm.
  ///
  /// In en, this message translates to:
  /// **'Reverse this entry? The original stays, and the reversal is recorded beside it.'**
  String get positionReverseConfirm;

  /// No description provided for @positionReversed.
  ///
  /// In en, this message translates to:
  /// **'Entry reversed'**
  String get positionReversed;

  /// No description provided for @positionReversesEntry.
  ///
  /// In en, this message translates to:
  /// **'Reverses an earlier entry'**
  String get positionReversesEntry;

  /// No description provided for @positionSourceOpening.
  ///
  /// In en, this message translates to:
  /// **'Opening balance'**
  String get positionSourceOpening;

  /// No description provided for @positionSourceValuation.
  ///
  /// In en, this message translates to:
  /// **'Valuation'**
  String get positionSourceValuation;

  /// No description provided for @positionSourceAdjustment.
  ///
  /// In en, this message translates to:
  /// **'Adjustment'**
  String get positionSourceAdjustment;

  /// No description provided for @positionSourceReversal.
  ///
  /// In en, this message translates to:
  /// **'Reversal'**
  String get positionSourceReversal;

  /// No description provided for @positionAccountCash.
  ///
  /// In en, this message translates to:
  /// **'Cash'**
  String get positionAccountCash;

  /// No description provided for @positionAccountBank.
  ///
  /// In en, this message translates to:
  /// **'Bank account'**
  String get positionAccountBank;

  /// No description provided for @positionAccountMobileMoney.
  ///
  /// In en, this message translates to:
  /// **'Mobile money'**
  String get positionAccountMobileMoney;

  /// No description provided for @positionAccountSavings.
  ///
  /// In en, this message translates to:
  /// **'Savings account'**
  String get positionAccountSavings;

  /// No description provided for @positionAccountInvestment.
  ///
  /// In en, this message translates to:
  /// **'Investment account'**
  String get positionAccountInvestment;

  /// No description provided for @positionAssetCash.
  ///
  /// In en, this message translates to:
  /// **'Cash and equivalents'**
  String get positionAssetCash;

  /// No description provided for @positionAssetSavings.
  ///
  /// In en, this message translates to:
  /// **'Savings and investments'**
  String get positionAssetSavings;

  /// No description provided for @positionAssetLand.
  ///
  /// In en, this message translates to:
  /// **'Land'**
  String get positionAssetLand;

  /// No description provided for @positionAssetBuilding.
  ///
  /// In en, this message translates to:
  /// **'Building or property'**
  String get positionAssetBuilding;

  /// No description provided for @positionAssetVehicle.
  ///
  /// In en, this message translates to:
  /// **'Vehicle'**
  String get positionAssetVehicle;

  /// No description provided for @positionAssetEquipment.
  ///
  /// In en, this message translates to:
  /// **'Equipment or valuables'**
  String get positionAssetEquipment;

  /// No description provided for @positionDebtBankLoan.
  ///
  /// In en, this message translates to:
  /// **'Bank loan'**
  String get positionDebtBankLoan;

  /// No description provided for @positionDebtPersonalLoan.
  ///
  /// In en, this message translates to:
  /// **'Personal loan'**
  String get positionDebtPersonalLoan;

  /// No description provided for @positionDebtMortgage.
  ///
  /// In en, this message translates to:
  /// **'Mortgage'**
  String get positionDebtMortgage;

  /// No description provided for @positionDebtVehicle.
  ///
  /// In en, this message translates to:
  /// **'Vehicle financing'**
  String get positionDebtVehicle;

  /// No description provided for @positionDebtCreditCard.
  ///
  /// In en, this message translates to:
  /// **'Credit card'**
  String get positionDebtCreditCard;

  /// No description provided for @positionKindOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get positionKindOther;

  /// No description provided for @positionSetupTitle.
  ///
  /// In en, this message translates to:
  /// **'Where you stand today'**
  String get positionSetupTitle;

  /// No description provided for @positionSetupStep.
  ///
  /// In en, this message translates to:
  /// **'Step {number} of {total}'**
  String positionSetupStep(int number, int total);

  /// No description provided for @positionSetupIntro.
  ///
  /// In en, this message translates to:
  /// **'Record what you have, what you own and what you owe. Nothing here counts as income or spending — it is simply your starting point.'**
  String get positionSetupIntro;

  /// No description provided for @positionSetupStepAccounts.
  ///
  /// In en, this message translates to:
  /// **'Your accounts'**
  String get positionSetupStepAccounts;

  /// No description provided for @positionSetupStepAssets.
  ///
  /// In en, this message translates to:
  /// **'What you own'**
  String get positionSetupStepAssets;

  /// No description provided for @positionSetupStepLiabilities.
  ///
  /// In en, this message translates to:
  /// **'What you owe'**
  String get positionSetupStepLiabilities;

  /// No description provided for @positionSetupStepReview.
  ///
  /// In en, this message translates to:
  /// **'Where that leaves you'**
  String get positionSetupStepReview;

  /// No description provided for @positionSetupSkip.
  ///
  /// In en, this message translates to:
  /// **'Skip for now'**
  String get positionSetupSkip;

  /// No description provided for @positionSetupSkipNote.
  ///
  /// In en, this message translates to:
  /// **'You can come back and add this at any time.'**
  String get positionSetupSkipNote;

  /// No description provided for @positionSetupNext.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get positionSetupNext;

  /// No description provided for @positionSetupFinish.
  ///
  /// In en, this message translates to:
  /// **'Looks right'**
  String get positionSetupFinish;

  /// No description provided for @positionSetupDone.
  ///
  /// In en, this message translates to:
  /// **'Your position is set up'**
  String get positionSetupDone;

  /// No description provided for @positionSetupDoneBody.
  ///
  /// In en, this message translates to:
  /// **'LifePilot will keep this up to date as you record money coming in and going out.'**
  String get positionSetupDoneBody;

  /// No description provided for @positionNotIncome.
  ///
  /// In en, this message translates to:
  /// **'An opening balance is not income. It will not appear in your reports or budgets.'**
  String get positionNotIncome;

  /// No description provided for @positionBalanceDebit.
  ///
  /// In en, this message translates to:
  /// **'In'**
  String get positionBalanceDebit;

  /// No description provided for @positionBalanceCredit.
  ///
  /// In en, this message translates to:
  /// **'Out'**
  String get positionBalanceCredit;

  /// No description provided for @eventRecurringUpdated.
  ///
  /// In en, this message translates to:
  /// **'You changed a repeating entry'**
  String get eventRecurringUpdated;

  /// No description provided for @eventRecurringCancelled.
  ///
  /// In en, this message translates to:
  /// **'You cancelled a repeating entry'**
  String get eventRecurringCancelled;

  /// No description provided for @eventRecurringGenerated.
  ///
  /// In en, this message translates to:
  /// **'Scheduled entries were recorded'**
  String get eventRecurringGenerated;

  /// No description provided for @eventTransactionConfirmed.
  ///
  /// In en, this message translates to:
  /// **'You confirmed a transaction'**
  String get eventTransactionConfirmed;

  /// No description provided for @eventTransactionUnconfirmed.
  ///
  /// In en, this message translates to:
  /// **'You marked a transaction unconfirmed'**
  String get eventTransactionUnconfirmed;

  /// No description provided for @eventCategoryRefiled.
  ///
  /// In en, this message translates to:
  /// **'You moved records to another category'**
  String get eventCategoryRefiled;

  /// No description provided for @activityTitle.
  ///
  /// In en, this message translates to:
  /// **'Recent activity'**
  String get activityTitle;

  /// No description provided for @activityWhy.
  ///
  /// In en, this message translates to:
  /// **'What has happened to your account, newest first.'**
  String get activityWhy;

  /// No description provided for @activityEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Nothing recorded yet'**
  String get activityEmptyTitle;

  /// No description provided for @activityEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Signing in, opening a scan and sharing a document are all recorded here.'**
  String get activityEmptyBody;

  /// No description provided for @activityFailed.
  ///
  /// In en, this message translates to:
  /// **'We could not load your activity'**
  String get activityFailed;

  /// No description provided for @activityRefusedWhy.
  ///
  /// In en, this message translates to:
  /// **'Somebody signed in to a Google account that is not yours and was turned away. If that was not you, the address is beside it.'**
  String get activityRefusedWhy;

  /// Where a recorded event came from.
  ///
  /// In en, this message translates to:
  /// **'from {address}'**
  String activityFrom(String address);

  /// No description provided for @navFinance.
  ///
  /// In en, this message translates to:
  /// **'Finance'**
  String get navFinance;

  /// No description provided for @financeSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Everything about money, in one place.'**
  String get financeSubtitle;

  /// No description provided for @financeActivityWhy.
  ///
  /// In en, this message translates to:
  /// **'Every transaction, searchable'**
  String get financeActivityWhy;

  /// No description provided for @financeBudgetsWhy.
  ///
  /// In en, this message translates to:
  /// **'What you planned, and what is left'**
  String get financeBudgetsWhy;

  /// No description provided for @financeGoalsWhy.
  ///
  /// In en, this message translates to:
  /// **'What you are saving toward'**
  String get financeGoalsWhy;

  /// No description provided for @financeReportsWhy.
  ///
  /// In en, this message translates to:
  /// **'Where the money went, month by month'**
  String get financeReportsWhy;

  /// No description provided for @financeBudgetCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No budgets this month} =1{1 budget this month} other{{count} budgets this month}}'**
  String financeBudgetCount(int count);

  /// No description provided for @financeGoalCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No goals yet} =1{1 goal} other{{count} goals}}'**
  String financeGoalCount(int count);

  /// No description provided for @accountCopyTitle.
  ///
  /// In en, this message translates to:
  /// **'A copy of your data'**
  String get accountCopyTitle;

  /// No description provided for @accountCopyNone.
  ///
  /// In en, this message translates to:
  /// **'Everything in your account, as one file you can keep.'**
  String get accountCopyNone;

  /// No description provided for @accountCopyAsk.
  ///
  /// In en, this message translates to:
  /// **'Prepare a copy'**
  String get accountCopyAsk;

  /// No description provided for @accountCopyWorking.
  ///
  /// In en, this message translates to:
  /// **'Preparing your copy'**
  String get accountCopyWorking;

  /// No description provided for @accountCopyWorkingBody.
  ///
  /// In en, this message translates to:
  /// **'This can take a minute. You can leave this screen.'**
  String get accountCopyWorkingBody;

  /// No description provided for @accountCopyReady.
  ///
  /// In en, this message translates to:
  /// **'Your copy is ready'**
  String get accountCopyReady;

  /// No description provided for @accountCopyLink.
  ///
  /// In en, this message translates to:
  /// **'The link below works for a few minutes.'**
  String get accountCopyLink;

  /// No description provided for @accountCopyAgain.
  ///
  /// In en, this message translates to:
  /// **'Prepare a new copy'**
  String get accountCopyAgain;

  /// No description provided for @accountCopyWarning.
  ///
  /// In en, this message translates to:
  /// **'This file holds your document numbers and the full text of your meetings, in plain text. Keep it somewhere safe.'**
  String get accountCopyWarning;

  /// No description provided for @accountCopyFailedAction.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get accountCopyFailedAction;

  /// No description provided for @accountExportPending.
  ///
  /// In en, this message translates to:
  /// **'Your copy is still being prepared.'**
  String get accountExportPending;

  /// No description provided for @accountExportNone.
  ///
  /// In en, this message translates to:
  /// **'You have not asked for a copy yet.'**
  String get accountExportNone;

  /// No description provided for @accountExportFailed.
  ///
  /// In en, this message translates to:
  /// **'We could not prepare your copy.'**
  String get accountExportFailed;

  /// No description provided for @accountDeletionStarted.
  ///
  /// In en, this message translates to:
  /// **'Your account is already being deleted.'**
  String get accountDeletionStarted;

  /// No description provided for @accountLeaveTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete my account'**
  String get accountLeaveTitle;

  /// No description provided for @accountLeaveBody.
  ///
  /// In en, this message translates to:
  /// **'Everything goes: your transactions, budgets, goals, documents, notes and recordings.'**
  String get accountLeaveBody;

  /// No description provided for @accountLeaveQuestion.
  ///
  /// In en, this message translates to:
  /// **'Delete your account?'**
  String get accountLeaveQuestion;

  /// No description provided for @accountLeaveExplain.
  ///
  /// In en, this message translates to:
  /// **'Nothing is deleted today. Your account keeps working, and you can cancel any time before the date we give you.'**
  String get accountLeaveExplain;

  /// No description provided for @accountLeaveConfirm.
  ///
  /// In en, this message translates to:
  /// **'Yes, delete it'**
  String get accountLeaveConfirm;

  /// No description provided for @accountLeavingTitle.
  ///
  /// In en, this message translates to:
  /// **'Your account is scheduled for deletion'**
  String get accountLeavingTitle;

  /// No description provided for @accountLeavingOn.
  ///
  /// In en, this message translates to:
  /// **'Everything will be deleted on {date}.'**
  String accountLeavingOn(String date);

  /// No description provided for @accountLeavingNoDate.
  ///
  /// In en, this message translates to:
  /// **'A date has not been set yet.'**
  String get accountLeavingNoDate;

  /// No description provided for @accountLeavingKeep.
  ///
  /// In en, this message translates to:
  /// **'Keep my account'**
  String get accountLeavingKeep;

  /// No description provided for @accountLeavingKept.
  ///
  /// In en, this message translates to:
  /// **'Your account is no longer scheduled for deletion.'**
  String get accountLeavingKept;

  /// No description provided for @accountLeavingNote.
  ///
  /// In en, this message translates to:
  /// **'Until then nothing changes: your account works as it always has, and cancelling costs nothing.'**
  String get accountLeavingNote;

  /// No description provided for @accountRightsFailed.
  ///
  /// In en, this message translates to:
  /// **'We could not reach your account just now.'**
  String get accountRightsFailed;

  /// No description provided for @settingsNoticesScenario.
  ///
  /// In en, this message translates to:
  /// **'Notice inbox'**
  String get settingsNoticesScenario;

  /// No description provided for @settingsNoticesScenarioNormal.
  ///
  /// In en, this message translates to:
  /// **'Everything works'**
  String get settingsNoticesScenarioNormal;

  /// No description provided for @settingsNoticesScenarioEmpty.
  ///
  /// In en, this message translates to:
  /// **'A quiet account, with nothing to show'**
  String get settingsNoticesScenarioEmpty;

  /// No description provided for @settingsNoticesScenarioSaving.
  ///
  /// In en, this message translates to:
  /// **'Saving a setting fails'**
  String get settingsNoticesScenarioSaving;

  /// No description provided for @settingsAccountScenario.
  ///
  /// In en, this message translates to:
  /// **'Data rights'**
  String get settingsAccountScenario;

  /// No description provided for @settingsAccountScenarioNormal.
  ///
  /// In en, this message translates to:
  /// **'Everything works'**
  String get settingsAccountScenarioNormal;

  /// No description provided for @settingsAccountScenarioSlow.
  ///
  /// In en, this message translates to:
  /// **'The copy is never ready'**
  String get settingsAccountScenarioSlow;

  /// No description provided for @settingsAccountScenarioFails.
  ///
  /// In en, this message translates to:
  /// **'Preparing the copy fails'**
  String get settingsAccountScenarioFails;

  /// No description provided for @settingsAccountScenarioPurging.
  ///
  /// In en, this message translates to:
  /// **'The deletion has already begun'**
  String get settingsAccountScenarioPurging;

  /// No description provided for @walletStorageWhat.
  ///
  /// In en, this message translates to:
  /// **'Documents and recordings'**
  String get walletStorageWhat;

  /// No description provided for @meetNoSpace.
  ///
  /// In en, this message translates to:
  /// **'There is not enough space left for this recording.'**
  String get meetNoSpace;

  /// No description provided for @settingsMeetingsScenario.
  ///
  /// In en, this message translates to:
  /// **'Smart Meeting Recorder'**
  String get settingsMeetingsScenario;

  /// No description provided for @settingsMeetingsScenarioNormal.
  ///
  /// In en, this message translates to:
  /// **'Everything works'**
  String get settingsMeetingsScenarioNormal;

  /// No description provided for @settingsMeetingsScenarioLoading.
  ///
  /// In en, this message translates to:
  /// **'The list will not load'**
  String get settingsMeetingsScenarioLoading;

  /// No description provided for @settingsMeetingsScenarioNoTranscriber.
  ///
  /// In en, this message translates to:
  /// **'This server cannot transcribe'**
  String get settingsMeetingsScenarioNoTranscriber;

  /// No description provided for @settingsMeetingsScenarioSilent.
  ///
  /// In en, this message translates to:
  /// **'The recording holds no speech'**
  String get settingsMeetingsScenarioSilent;

  /// No description provided for @settingsMeetingsScenarioAllowance.
  ///
  /// In en, this message translates to:
  /// **'The day\'s allowance is spent'**
  String get settingsMeetingsScenarioAllowance;

  /// No description provided for @settingsMeetingsScenarioNothing.
  ///
  /// In en, this message translates to:
  /// **'Nothing reads as a decision'**
  String get settingsMeetingsScenarioNothing;

  /// No description provided for @settingsMeetingsScenarioUpload.
  ///
  /// In en, this message translates to:
  /// **'The upload fails'**
  String get settingsMeetingsScenarioUpload;

  /// No description provided for @settingsMeetingsScenarioNoSpace.
  ///
  /// In en, this message translates to:
  /// **'The account is out of space'**
  String get settingsMeetingsScenarioNoSpace;

  /// No description provided for @organizeTitle.
  ///
  /// In en, this message translates to:
  /// **'Organize'**
  String get organizeTitle;

  /// No description provided for @organizeSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Your documents, your notes and your meetings.'**
  String get organizeSubtitle;

  /// No description provided for @organizeWallet.
  ///
  /// In en, this message translates to:
  /// **'My Wallet'**
  String get organizeWallet;

  /// No description provided for @organizeWalletWhy.
  ///
  /// In en, this message translates to:
  /// **'IDs, licences and certificates'**
  String get organizeWalletWhy;

  /// No description provided for @organizeNotes.
  ///
  /// In en, this message translates to:
  /// **'Notepad'**
  String get organizeNotes;

  /// No description provided for @organizeNotesWhy.
  ///
  /// In en, this message translates to:
  /// **'Notes, folders and reminders'**
  String get organizeNotesWhy;

  /// No description provided for @noteUntitled.
  ///
  /// In en, this message translates to:
  /// **'Untitled'**
  String get noteUntitled;

  /// No description provided for @noteSourceWritten.
  ///
  /// In en, this message translates to:
  /// **'Written'**
  String get noteSourceWritten;

  /// No description provided for @noteSourceMinutes.
  ///
  /// In en, this message translates to:
  /// **'From a meeting'**
  String get noteSourceMinutes;

  /// No description provided for @noteReminderNone.
  ///
  /// In en, this message translates to:
  /// **'No reminder'**
  String get noteReminderNone;

  /// No description provided for @noteReminderScheduled.
  ///
  /// In en, this message translates to:
  /// **'Reminder set'**
  String get noteReminderScheduled;

  /// No description provided for @noteReminderDue.
  ///
  /// In en, this message translates to:
  /// **'Due now'**
  String get noteReminderDue;

  /// No description provided for @noteReminderSent.
  ///
  /// In en, this message translates to:
  /// **'Reminded'**
  String get noteReminderSent;

  /// No description provided for @noteReminderToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get noteReminderToday;

  /// No description provided for @noteReminderLabel.
  ///
  /// In en, this message translates to:
  /// **'Remind me'**
  String get noteReminderLabel;

  /// No description provided for @noteReminderChoose.
  ///
  /// In en, this message translates to:
  /// **'When?'**
  String get noteReminderChoose;

  /// No description provided for @noteReminderClear.
  ///
  /// In en, this message translates to:
  /// **'No reminder'**
  String get noteReminderClear;

  /// No description provided for @noteReminderThisEvening.
  ///
  /// In en, this message translates to:
  /// **'This evening'**
  String get noteReminderThisEvening;

  /// No description provided for @noteReminderTomorrow.
  ///
  /// In en, this message translates to:
  /// **'Tomorrow morning'**
  String get noteReminderTomorrow;

  /// No description provided for @noteReminderNextWeek.
  ///
  /// In en, this message translates to:
  /// **'In a week'**
  String get noteReminderNextWeek;

  /// No description provided for @noteReminderPick.
  ///
  /// In en, this message translates to:
  /// **'Choose a day and time'**
  String get noteReminderPick;

  /// No description provided for @noteReminderNotAllowed.
  ///
  /// In en, this message translates to:
  /// **'LifePilot needs permission to remind you. You can allow it in settings.'**
  String get noteReminderNotAllowed;

  /// No description provided for @notesTitle.
  ///
  /// In en, this message translates to:
  /// **'Notepad'**
  String get notesTitle;

  /// No description provided for @notesSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search notes'**
  String get notesSearchHint;

  /// No description provided for @notesEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Nothing written yet'**
  String get notesEmptyTitle;

  /// No description provided for @notesEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Keep a thought, a phone number, or what a meeting decided.'**
  String get notesEmptyBody;

  /// No description provided for @notesNoMatchesTitle.
  ///
  /// In en, this message translates to:
  /// **'Nothing matches'**
  String get notesNoMatchesTitle;

  /// No description provided for @notesNoMatchesBody.
  ///
  /// In en, this message translates to:
  /// **'Try a different word, or show everything.'**
  String get notesNoMatchesBody;

  /// No description provided for @notesShowAll.
  ///
  /// In en, this message translates to:
  /// **'Show all'**
  String get notesShowAll;

  /// No description provided for @notesLoadFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'Could not load your notes'**
  String get notesLoadFailedTitle;

  /// No description provided for @notesFilterAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get notesFilterAll;

  /// No description provided for @notesFilterUnfiled.
  ///
  /// In en, this message translates to:
  /// **'Unfiled'**
  String get notesFilterUnfiled;

  /// No description provided for @notesFilterReminders.
  ///
  /// In en, this message translates to:
  /// **'With a reminder'**
  String get notesFilterReminders;

  /// No description provided for @notesFilterBin.
  ///
  /// In en, this message translates to:
  /// **'Bin'**
  String get notesFilterBin;

  /// No description provided for @noteNew.
  ///
  /// In en, this message translates to:
  /// **'New note'**
  String get noteNew;

  /// No description provided for @notesFolders.
  ///
  /// In en, this message translates to:
  /// **'Folders'**
  String get notesFolders;

  /// No description provided for @noteTitleHint.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get noteTitleHint;

  /// No description provided for @noteBodyHint.
  ///
  /// In en, this message translates to:
  /// **'Write something'**
  String get noteBodyHint;

  /// No description provided for @noteSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get noteSave;

  /// No description provided for @noteSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get noteSaved;

  /// No description provided for @noteSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save. What you wrote is still here.'**
  String get noteSaveFailed;

  /// No description provided for @noteSaving.
  ///
  /// In en, this message translates to:
  /// **'Saving…'**
  String get noteSaving;

  /// No description provided for @noteUnsaved.
  ///
  /// In en, this message translates to:
  /// **'Not saved yet'**
  String get noteUnsaved;

  /// No description provided for @noteEmpty.
  ///
  /// In en, this message translates to:
  /// **'A note needs a title or something written in it.'**
  String get noteEmpty;

  /// No description provided for @noteDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete note'**
  String get noteDelete;

  /// No description provided for @noteDeleteConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete this note? You can get it back from the bin.'**
  String get noteDeleteConfirm;

  /// No description provided for @noteDeleted.
  ///
  /// In en, this message translates to:
  /// **'Note deleted'**
  String get noteDeleted;

  /// No description provided for @noteRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get noteRestore;

  /// No description provided for @noteRestored.
  ///
  /// In en, this message translates to:
  /// **'Note restored'**
  String get noteRestored;

  /// No description provided for @noteInBin.
  ///
  /// In en, this message translates to:
  /// **'This note is in the bin.'**
  String get noteInBin;

  /// No description provided for @noteGoneTitle.
  ///
  /// In en, this message translates to:
  /// **'This note is no longer here'**
  String get noteGoneTitle;

  /// No description provided for @noteGoneBody.
  ///
  /// In en, this message translates to:
  /// **'It may have been deleted on another device.'**
  String get noteGoneBody;

  /// No description provided for @noteDraftFoundTitle.
  ///
  /// In en, this message translates to:
  /// **'Unsaved changes'**
  String get noteDraftFoundTitle;

  /// No description provided for @noteDraftFoundBody.
  ///
  /// In en, this message translates to:
  /// **'LifePilot kept what you were typing. Keep it, or go back to the saved note?'**
  String get noteDraftFoundBody;

  /// No description provided for @noteDraftKeep.
  ///
  /// In en, this message translates to:
  /// **'Keep typing'**
  String get noteDraftKeep;

  /// No description provided for @noteDraftDiscard.
  ///
  /// In en, this message translates to:
  /// **'Use the saved note'**
  String get noteDraftDiscard;

  /// No description provided for @noteDraftKeptNote.
  ///
  /// In en, this message translates to:
  /// **'What you type is kept on this phone until it is saved.'**
  String get noteDraftKeptNote;

  /// No description provided for @noteFolderLabel.
  ///
  /// In en, this message translates to:
  /// **'Folder'**
  String get noteFolderLabel;

  /// No description provided for @noteFolderNone.
  ///
  /// In en, this message translates to:
  /// **'No folder'**
  String get noteFolderNone;

  /// No description provided for @noteFolderChoose.
  ///
  /// In en, this message translates to:
  /// **'Choose a folder'**
  String get noteFolderChoose;

  /// No description provided for @noteTagsLabel.
  ///
  /// In en, this message translates to:
  /// **'Tags'**
  String get noteTagsLabel;

  /// No description provided for @noteTagsHint.
  ///
  /// In en, this message translates to:
  /// **'Add a tag'**
  String get noteTagsHint;

  /// No description provided for @noteHistoryLabel.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get noteHistoryLabel;

  /// No description provided for @noteHistoryNone.
  ///
  /// In en, this message translates to:
  /// **'Nothing recorded yet'**
  String get noteHistoryNone;

  /// No description provided for @noteAttachmentsLabel.
  ///
  /// In en, this message translates to:
  /// **'Documents'**
  String get noteAttachmentsLabel;

  /// No description provided for @noteAttach.
  ///
  /// In en, this message translates to:
  /// **'Attach a document'**
  String get noteAttach;

  /// No description provided for @noteAttachNone.
  ///
  /// In en, this message translates to:
  /// **'Nothing attached'**
  String get noteAttachNone;

  /// No description provided for @noteAttachEmptyWallet.
  ///
  /// In en, this message translates to:
  /// **'Your wallet is empty. Add a document first.'**
  String get noteAttachEmptyWallet;

  /// No description provided for @noteDetach.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get noteDetach;

  /// No description provided for @foldersTitle.
  ///
  /// In en, this message translates to:
  /// **'Folders'**
  String get foldersTitle;

  /// No description provided for @folderEmpty.
  ///
  /// In en, this message translates to:
  /// **'Empty'**
  String get folderEmpty;

  /// No description provided for @folderNew.
  ///
  /// In en, this message translates to:
  /// **'New folder'**
  String get folderNew;

  /// No description provided for @folderRename.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get folderRename;

  /// No description provided for @folderMove.
  ///
  /// In en, this message translates to:
  /// **'Move'**
  String get folderMove;

  /// No description provided for @folderMoveToTop.
  ///
  /// In en, this message translates to:
  /// **'Top level'**
  String get folderMoveToTop;

  /// No description provided for @folderDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete folder'**
  String get folderDelete;

  /// No description provided for @folderDeleteConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete this folder? What is inside moves up one level — nothing is lost.'**
  String get folderDeleteConfirm;

  /// No description provided for @folderDeleted.
  ///
  /// In en, this message translates to:
  /// **'Folder deleted'**
  String get folderDeleted;

  /// No description provided for @folderNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get folderNameLabel;

  /// No description provided for @folderNameHint.
  ///
  /// In en, this message translates to:
  /// **'Work'**
  String get folderNameHint;

  /// No description provided for @foldersEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No folders yet'**
  String get foldersEmptyTitle;

  /// No description provided for @foldersEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Folders are optional. A note with none is still a note.'**
  String get foldersEmptyBody;

  /// A count, in the notepad.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{In one day} other{In {count} days}}'**
  String noteReminderInDays(int count);

  /// A count, in the notepad.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Was due yesterday} other{Was due {count} days ago}}'**
  String noteReminderWasDue(int count);

  /// A count, in the notepad.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No notes} =1{1 note} other{{count} notes}}'**
  String folderNoteCount(int count);

  /// A count, in the notepad.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 folder} other{{count} folders}}'**
  String folderChildCount(int count);

  /// A count, in the notepad.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 document} other{{count} documents}}'**
  String noteAttachmentCount(int count);

  /// A count, in the notepad.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No notes} =1{1 note} other{{count} notes}}'**
  String notesCount(int count);

  /// A count, in the notepad.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, other{Folders can be {count} levels deep.}}'**
  String folderDepthReached(int count);

  /// A moment, already formatted by DateLabels.
  ///
  /// In en, this message translates to:
  /// **'Kept at {when}'**
  String noteDraftSavedAt(String when);

  /// A moment, already formatted by DateLabels.
  ///
  /// In en, this message translates to:
  /// **'Saved {when}'**
  String noteSavedAt(String when);

  /// A moment, already formatted by DateLabels.
  ///
  /// In en, this message translates to:
  /// **'Remind me {when}'**
  String noteReminderAt(String when);

  /// No description provided for @actionMore.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get actionMore;

  /// No description provided for @settingsNotesScenario.
  ///
  /// In en, this message translates to:
  /// **'Notepad behaviour'**
  String get settingsNotesScenario;

  /// No description provided for @settingsNotesScenarioNormal.
  ///
  /// In en, this message translates to:
  /// **'Everything works'**
  String get settingsNotesScenarioNormal;

  /// No description provided for @settingsNotesScenarioDraft.
  ///
  /// In en, this message translates to:
  /// **'Unsaved changes waiting'**
  String get settingsNotesScenarioDraft;

  /// No description provided for @settingsNotesScenarioSaving.
  ///
  /// In en, this message translates to:
  /// **'Saving fails'**
  String get settingsNotesScenarioSaving;

  /// No description provided for @payMethodCash.
  ///
  /// In en, this message translates to:
  /// **'Cash'**
  String get payMethodCash;

  /// No description provided for @payMethodMobile.
  ///
  /// In en, this message translates to:
  /// **'Mobile money'**
  String get payMethodMobile;

  /// No description provided for @payMethodBank.
  ///
  /// In en, this message translates to:
  /// **'Bank'**
  String get payMethodBank;

  /// No description provided for @payMethodCard.
  ///
  /// In en, this message translates to:
  /// **'Card'**
  String get payMethodCard;

  /// No description provided for @txnPaidTo.
  ///
  /// In en, this message translates to:
  /// **'Paid to'**
  String get txnPaidTo;

  /// No description provided for @txnReceivedFrom.
  ///
  /// In en, this message translates to:
  /// **'Received from'**
  String get txnReceivedFrom;

  /// No description provided for @txnMerchantHint.
  ///
  /// In en, this message translates to:
  /// **'Shop, person or company'**
  String get txnMerchantHint;

  /// No description provided for @txnPaymentMethod.
  ///
  /// In en, this message translates to:
  /// **'How it was paid'**
  String get txnPaymentMethod;

  /// No description provided for @txnPaymentMethodNone.
  ///
  /// In en, this message translates to:
  /// **'Not stated'**
  String get txnPaymentMethodNone;

  /// No description provided for @txnNotes.
  ///
  /// In en, this message translates to:
  /// **'Notes'**
  String get txnNotes;

  /// No description provided for @txnNotesHint.
  ///
  /// In en, this message translates to:
  /// **'Anything else worth keeping'**
  String get txnNotesHint;

  /// No description provided for @txnAccount.
  ///
  /// In en, this message translates to:
  /// **'Which account?'**
  String get txnAccount;

  /// No description provided for @txnAccountNone.
  ///
  /// In en, this message translates to:
  /// **'Not tracked'**
  String get txnAccountNone;

  /// No description provided for @txnMovedAgainst.
  ///
  /// In en, this message translates to:
  /// **'What was on the other side?'**
  String get txnMovedAgainst;

  /// No description provided for @txnCounterpartNothing.
  ///
  /// In en, this message translates to:
  /// **'Nothing else'**
  String get txnCounterpartNothing;

  /// No description provided for @txnCounterpartAccount.
  ///
  /// In en, this message translates to:
  /// **'Another of my accounts'**
  String get txnCounterpartAccount;

  /// No description provided for @txnCounterpartLiability.
  ///
  /// In en, this message translates to:
  /// **'A loan or debt'**
  String get txnCounterpartLiability;

  /// No description provided for @txnCounterpartAsset.
  ///
  /// In en, this message translates to:
  /// **'Something I own'**
  String get txnCounterpartAsset;

  /// No description provided for @txnCounterpartPick.
  ///
  /// In en, this message translates to:
  /// **'Which one?'**
  String get txnCounterpartPick;

  /// No description provided for @txnInterest.
  ///
  /// In en, this message translates to:
  /// **'Interest part'**
  String get txnInterest;

  /// No description provided for @txnInterestHelper.
  ///
  /// In en, this message translates to:
  /// **'The part of this payment that is interest. The rest reduces what you owe.'**
  String get txnInterestHelper;

  /// No description provided for @txnMovementTransfer.
  ///
  /// In en, this message translates to:
  /// **'Recorded as a transfer between your accounts — not as income or spending.'**
  String get txnMovementTransfer;

  /// No description provided for @txnMovementLoanReceived.
  ///
  /// In en, this message translates to:
  /// **'Recorded as money borrowed. It is not income: what you hold and what you owe both go up.'**
  String get txnMovementLoanReceived;

  /// No description provided for @txnMovementLoanRepaid.
  ///
  /// In en, this message translates to:
  /// **'The principal reduces what you owe. Only the interest is spending.'**
  String get txnMovementLoanRepaid;

  /// No description provided for @txnMovementAssetBought.
  ///
  /// In en, this message translates to:
  /// **'Recorded as buying something, not as spending — one thing you own becomes another.'**
  String get txnMovementAssetBought;

  /// No description provided for @txnMovementAssetSold.
  ///
  /// In en, this message translates to:
  /// **'Recorded as a sale. Any gain or loss against its recorded value is kept separately.'**
  String get txnMovementAssetSold;

  /// No description provided for @txnNotPosted.
  ///
  /// In en, this message translates to:
  /// **'No account named, so this will not move any balance.'**
  String get txnNotPosted;

  /// No description provided for @positionAsOfTitle.
  ///
  /// In en, this message translates to:
  /// **'As it was'**
  String get positionAsOfTitle;

  /// No description provided for @positionAsOfToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get positionAsOfToday;

  /// No description provided for @positionAsOfPick.
  ///
  /// In en, this message translates to:
  /// **'Pick a date'**
  String get positionAsOfPick;

  /// No description provided for @positionAsOfNote.
  ///
  /// In en, this message translates to:
  /// **'Showing the position as it stood on this date. Anything recorded for a later day is not in it.'**
  String get positionAsOfNote;

  /// No description provided for @positionOpenedAfter.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{One record did not exist yet on this date.} other{{count} records did not exist yet on this date.}}'**
  String positionOpenedAfter(int count);

  /// No description provided for @positionReconcile.
  ///
  /// In en, this message translates to:
  /// **'Check the books'**
  String get positionReconcile;

  /// No description provided for @positionReconcileTitle.
  ///
  /// In en, this message translates to:
  /// **'Checking the books'**
  String get positionReconcileTitle;

  /// No description provided for @positionReconcileIntro.
  ///
  /// In en, this message translates to:
  /// **'Everything recorded is checked against everything posted. Nothing is changed.'**
  String get positionReconcileIntro;

  /// No description provided for @positionReconciled.
  ///
  /// In en, this message translates to:
  /// **'Everything agrees'**
  String get positionReconciled;

  /// No description provided for @positionReconciledBody.
  ///
  /// In en, this message translates to:
  /// **'Every entry balances and the accounting equation holds for each currency.'**
  String get positionReconciledBody;

  /// No description provided for @positionReconcileProblems.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{One thing needs looking at} other{{count} things need looking at}}'**
  String positionReconcileProblems(int count);

  /// No description provided for @positionReconcileChecked.
  ///
  /// In en, this message translates to:
  /// **'{entries} entries, {accounts} accounts'**
  String positionReconcileChecked(int entries, int accounts);

  /// No description provided for @positionUnbalanced.
  ///
  /// In en, this message translates to:
  /// **'Entries that do not balance'**
  String get positionUnbalanced;

  /// No description provided for @positionOrphaned.
  ///
  /// In en, this message translates to:
  /// **'Lines with no account'**
  String get positionOrphaned;

  /// No description provided for @positionUnposted.
  ///
  /// In en, this message translates to:
  /// **'Recorded but not in the books'**
  String get positionUnposted;

  /// No description provided for @positionDoubled.
  ///
  /// In en, this message translates to:
  /// **'In the books twice'**
  String get positionDoubled;

  /// No description provided for @positionReconcileCurrencies.
  ///
  /// In en, this message translates to:
  /// **'Currencies that do not balance'**
  String get positionReconcileCurrencies;

  /// No description provided for @positionReconcileNoFix.
  ///
  /// In en, this message translates to:
  /// **'Nothing here is corrected automatically. A figure that disagrees is worth understanding before it is changed.'**
  String get positionReconcileNoFix;

  /// No description provided for @positionRates.
  ///
  /// In en, this message translates to:
  /// **'Exchange rates'**
  String get positionRates;

  /// No description provided for @positionRatesTitle.
  ///
  /// In en, this message translates to:
  /// **'Exchange rates'**
  String get positionRatesTitle;

  /// No description provided for @positionRatesIntro.
  ///
  /// In en, this message translates to:
  /// **'What a currency was worth on a day. Used only when you ask to see everything in one currency.'**
  String get positionRatesIntro;

  /// No description provided for @positionRatesEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No rates recorded'**
  String get positionRatesEmptyTitle;

  /// No description provided for @positionRatesEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Record one and your position can be shown in a single currency.'**
  String get positionRatesEmptyBody;

  /// No description provided for @positionRateAdd.
  ///
  /// In en, this message translates to:
  /// **'Record a rate'**
  String get positionRateAdd;

  /// No description provided for @positionRateFrom.
  ///
  /// In en, this message translates to:
  /// **'From'**
  String get positionRateFrom;

  /// No description provided for @positionRateTo.
  ///
  /// In en, this message translates to:
  /// **'To'**
  String get positionRateTo;

  /// No description provided for @positionRateOn.
  ///
  /// In en, this message translates to:
  /// **'In force from'**
  String get positionRateOn;

  /// No description provided for @positionRateNote.
  ///
  /// In en, this message translates to:
  /// **'Note'**
  String get positionRateNote;

  /// No description provided for @positionRateNoteHint.
  ///
  /// In en, this message translates to:
  /// **'Where it came from'**
  String get positionRateNoteHint;

  /// No description provided for @positionRateRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get positionRateRemove;

  /// No description provided for @positionRateRemoved.
  ///
  /// In en, this message translates to:
  /// **'Rate removed'**
  String get positionRateRemoved;

  /// No description provided for @positionRateSaved.
  ///
  /// In en, this message translates to:
  /// **'Rate recorded'**
  String get positionRateSaved;

  /// No description provided for @positionRatesHistory.
  ///
  /// In en, this message translates to:
  /// **'A rate is never changed — record the right one for its date and both are kept.'**
  String get positionRatesHistory;

  /// No description provided for @positionReportIn.
  ///
  /// In en, this message translates to:
  /// **'Show everything in'**
  String get positionReportIn;

  /// No description provided for @positionReportEach.
  ///
  /// In en, this message translates to:
  /// **'Each currency on its own'**
  String get positionReportEach;

  /// No description provided for @positionConvertedNote.
  ///
  /// In en, this message translates to:
  /// **'Converted at the rate recorded for this date. The original figures are shown above.'**
  String get positionConvertedNote;

  /// No description provided for @positionUnconvertible.
  ///
  /// In en, this message translates to:
  /// **'{code} has no rate on record, so there is no combined total.'**
  String positionUnconvertible(String code);

  /// No description provided for @positionCombined.
  ///
  /// In en, this message translates to:
  /// **'Everything together'**
  String get positionCombined;

  /// No description provided for @dashTypeIt.
  ///
  /// In en, this message translates to:
  /// **'Type it'**
  String get dashTypeIt;

  /// No description provided for @settingsTrustedSave.
  ///
  /// In en, this message translates to:
  /// **'Save clear recordings straight away'**
  String get settingsTrustedSave;

  /// No description provided for @settingsTrustedSaveHelp.
  ///
  /// In en, this message translates to:
  /// **'When everything we heard is clear, the record is saved as soon as you finish speaking. You get a few seconds to undo it.'**
  String get settingsTrustedSaveHelp;

  /// No description provided for @voiceSavedAutomatically.
  ///
  /// In en, this message translates to:
  /// **'Saved automatically'**
  String get voiceSavedAutomatically;

  /// No description provided for @actionUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get actionUndo;

  /// No description provided for @voiceUndone.
  ///
  /// In en, this message translates to:
  /// **'Removed'**
  String get voiceUndone;

  /// No description provided for @voiceUndoFailed.
  ///
  /// In en, this message translates to:
  /// **'That could not be undone. Open the record to remove it.'**
  String get voiceUndoFailed;

  /// No description provided for @voiceEnterBudgetManually.
  ///
  /// In en, this message translates to:
  /// **'Enter budget manually'**
  String get voiceEnterBudgetManually;

  /// No description provided for @voiceEnterGoalManually.
  ///
  /// In en, this message translates to:
  /// **'Enter goal manually'**
  String get voiceEnterGoalManually;

  /// No description provided for @statementsTitle.
  ///
  /// In en, this message translates to:
  /// **'Financial statements'**
  String get statementsTitle;

  /// No description provided for @statementsIntro.
  ///
  /// In en, this message translates to:
  /// **'What you earned and spent, what you hold and owe, and how the two are changing.'**
  String get statementsIntro;

  /// No description provided for @statementsIncomeTile.
  ///
  /// In en, this message translates to:
  /// **'Income statement'**
  String get statementsIncomeTile;

  /// No description provided for @statementsIncomeTileBody.
  ///
  /// In en, this message translates to:
  /// **'Income and expenses by category, for any period'**
  String get statementsIncomeTileBody;

  /// No description provided for @statementsPositionTile.
  ///
  /// In en, this message translates to:
  /// **'Statement of financial position'**
  String get statementsPositionTile;

  /// No description provided for @statementsPositionTileBody.
  ///
  /// In en, this message translates to:
  /// **'What you hold and owe on one date'**
  String get statementsPositionTileBody;

  /// No description provided for @statementsComparativeTile.
  ///
  /// In en, this message translates to:
  /// **'Comparative'**
  String get statementsComparativeTile;

  /// No description provided for @statementsComparativeTileBody.
  ///
  /// In en, this message translates to:
  /// **'One period against another'**
  String get statementsComparativeTileBody;

  /// No description provided for @statementsSavedTile.
  ///
  /// In en, this message translates to:
  /// **'Saved statements'**
  String get statementsSavedTile;

  /// No description provided for @statementsSavedTileBody.
  ///
  /// In en, this message translates to:
  /// **'Copies you issued, with the figures they said'**
  String get statementsSavedTileBody;

  /// No description provided for @stmtPeriodMonth.
  ///
  /// In en, this message translates to:
  /// **'Month'**
  String get stmtPeriodMonth;

  /// No description provided for @stmtPeriodQuarter.
  ///
  /// In en, this message translates to:
  /// **'Quarter'**
  String get stmtPeriodQuarter;

  /// No description provided for @stmtPeriodHalf.
  ///
  /// In en, this message translates to:
  /// **'Half year'**
  String get stmtPeriodHalf;

  /// No description provided for @stmtPeriodYear.
  ///
  /// In en, this message translates to:
  /// **'Year'**
  String get stmtPeriodYear;

  /// No description provided for @stmtPeriodMonths.
  ///
  /// In en, this message translates to:
  /// **'Months'**
  String get stmtPeriodMonths;

  /// No description provided for @stmtPeriodCustom.
  ///
  /// In en, this message translates to:
  /// **'Exact dates'**
  String get stmtPeriodCustom;

  /// No description provided for @stmtPeriodFrom.
  ///
  /// In en, this message translates to:
  /// **'From'**
  String get stmtPeriodFrom;

  /// No description provided for @stmtPeriodTo.
  ///
  /// In en, this message translates to:
  /// **'To'**
  String get stmtPeriodTo;

  /// No description provided for @stmtPeriodIncomplete.
  ///
  /// In en, this message translates to:
  /// **'Choose both dates to see this statement.'**
  String get stmtPeriodIncomplete;

  /// No description provided for @stmtPeriodPrevious.
  ///
  /// In en, this message translates to:
  /// **'Earlier period'**
  String get stmtPeriodPrevious;

  /// No description provided for @stmtPeriodNext.
  ///
  /// In en, this message translates to:
  /// **'Later period'**
  String get stmtPeriodNext;

  /// No description provided for @stmtWholeMonths.
  ///
  /// In en, this message translates to:
  /// **'Whole months only — the first of one to the last of the other.'**
  String get stmtWholeMonths;

  /// No description provided for @stmtAsAt.
  ///
  /// In en, this message translates to:
  /// **'As at {date}'**
  String stmtAsAt(String date);

  /// No description provided for @stmtPickDate.
  ///
  /// In en, this message translates to:
  /// **'Choose a date'**
  String get stmtPickDate;

  /// No description provided for @stmtToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get stmtToday;

  /// No description provided for @stmtIncomeHeading.
  ///
  /// In en, this message translates to:
  /// **'Income'**
  String get stmtIncomeHeading;

  /// No description provided for @stmtExpensesHeading.
  ///
  /// In en, this message translates to:
  /// **'Expenses'**
  String get stmtExpensesHeading;

  /// No description provided for @stmtAssetsHeading.
  ///
  /// In en, this message translates to:
  /// **'Assets'**
  String get stmtAssetsHeading;

  /// No description provided for @stmtLiabilitiesHeading.
  ///
  /// In en, this message translates to:
  /// **'Liabilities'**
  String get stmtLiabilitiesHeading;

  /// No description provided for @stmtTotalIncome.
  ///
  /// In en, this message translates to:
  /// **'Total income'**
  String get stmtTotalIncome;

  /// No description provided for @stmtTotalExpenses.
  ///
  /// In en, this message translates to:
  /// **'Total expenses'**
  String get stmtTotalExpenses;

  /// No description provided for @stmtTotalAssets.
  ///
  /// In en, this message translates to:
  /// **'Total assets'**
  String get stmtTotalAssets;

  /// No description provided for @stmtTotalLiabilities.
  ///
  /// In en, this message translates to:
  /// **'Total liabilities'**
  String get stmtTotalLiabilities;

  /// No description provided for @stmtNet.
  ///
  /// In en, this message translates to:
  /// **'Net'**
  String get stmtNet;

  /// No description provided for @stmtNetSurplus.
  ///
  /// In en, this message translates to:
  /// **'Net surplus'**
  String get stmtNetSurplus;

  /// No description provided for @stmtNetDeficit.
  ///
  /// In en, this message translates to:
  /// **'Net deficit'**
  String get stmtNetDeficit;

  /// No description provided for @stmtNetWorth.
  ///
  /// In en, this message translates to:
  /// **'Net worth'**
  String get stmtNetWorth;

  /// No description provided for @stmtSectionEarned.
  ///
  /// In en, this message translates to:
  /// **'Earned income'**
  String get stmtSectionEarned;

  /// No description provided for @stmtSectionAssetIncome.
  ///
  /// In en, this message translates to:
  /// **'Income from what you own'**
  String get stmtSectionAssetIncome;

  /// No description provided for @stmtSectionSupport.
  ///
  /// In en, this message translates to:
  /// **'Support and other receipts'**
  String get stmtSectionSupport;

  /// No description provided for @stmtSectionEveryday.
  ///
  /// In en, this message translates to:
  /// **'Everyday spending'**
  String get stmtSectionEveryday;

  /// No description provided for @stmtSectionHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get stmtSectionHome;

  /// No description provided for @stmtSectionPeople.
  ///
  /// In en, this message translates to:
  /// **'Family and health'**
  String get stmtSectionPeople;

  /// No description provided for @stmtSectionObligations.
  ///
  /// In en, this message translates to:
  /// **'Obligations'**
  String get stmtSectionObligations;

  /// No description provided for @stmtSectionOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get stmtSectionOther;

  /// No description provided for @stmtSectionCash.
  ///
  /// In en, this message translates to:
  /// **'Cash'**
  String get stmtSectionCash;

  /// No description provided for @stmtSectionBank.
  ///
  /// In en, this message translates to:
  /// **'Bank and mobile money'**
  String get stmtSectionBank;

  /// No description provided for @stmtSectionSavings.
  ///
  /// In en, this message translates to:
  /// **'Savings and investments'**
  String get stmtSectionSavings;

  /// No description provided for @stmtSectionProperty.
  ///
  /// In en, this message translates to:
  /// **'Land and property'**
  String get stmtSectionProperty;

  /// No description provided for @stmtSectionVehicles.
  ///
  /// In en, this message translates to:
  /// **'Vehicles and equipment'**
  String get stmtSectionVehicles;

  /// No description provided for @stmtSectionOtherAssets.
  ///
  /// In en, this message translates to:
  /// **'Other assets'**
  String get stmtSectionOtherAssets;

  /// No description provided for @stmtSectionLoans.
  ///
  /// In en, this message translates to:
  /// **'Loans'**
  String get stmtSectionLoans;

  /// No description provided for @stmtSectionMortgages.
  ///
  /// In en, this message translates to:
  /// **'Mortgages and vehicle finance'**
  String get stmtSectionMortgages;

  /// No description provided for @stmtSectionCards.
  ///
  /// In en, this message translates to:
  /// **'Credit cards'**
  String get stmtSectionCards;

  /// No description provided for @stmtSectionOtherDebts.
  ///
  /// In en, this message translates to:
  /// **'Other debts'**
  String get stmtSectionOtherDebts;

  /// No description provided for @stmtNotesTitle.
  ///
  /// In en, this message translates to:
  /// **'What to know about these figures'**
  String get stmtNotesTitle;

  /// No description provided for @stmtNoteUnposted.
  ///
  /// In en, this message translates to:
  /// **'{count} recorded transactions name no account, so they are not in these figures.'**
  String stmtNoteUnposted(int count);

  /// No description provided for @stmtNoteStaleValuation.
  ///
  /// In en, this message translates to:
  /// **'{count} assets were last valued more than eighteen months ago. Their worth today may differ.'**
  String stmtNoteStaleValuation(int count);

  /// No description provided for @stmtNoteUnconverted.
  ///
  /// In en, this message translates to:
  /// **'{code} has no exchange rate on record, so it is shown on its own and is not in any combined total.'**
  String stmtNoteUnconverted(String code);

  /// No description provided for @stmtNoteOutOfBalance.
  ///
  /// In en, this message translates to:
  /// **'These books do not balance. The figures are shown as recorded and should be investigated rather than relied on.'**
  String get stmtNoteOutOfBalance;

  /// No description provided for @stmtUnreliable.
  ///
  /// In en, this message translates to:
  /// **'Treat this statement as provisional'**
  String get stmtUnreliable;

  /// No description provided for @stmtNothingRecorded.
  ///
  /// In en, this message translates to:
  /// **'Nothing was recorded for this period.'**
  String get stmtNothingRecorded;

  /// No description provided for @stmtNothingHeld.
  ///
  /// In en, this message translates to:
  /// **'Nothing was recorded as held or owed on this date.'**
  String get stmtNothingHeld;

  /// No description provided for @stmtEntries.
  ///
  /// In en, this message translates to:
  /// **'{count} entries'**
  String stmtEntries(int count);

  /// No description provided for @stmtEntriesTitle.
  ///
  /// In en, this message translates to:
  /// **'Entries behind this line'**
  String get stmtEntriesTitle;

  /// No description provided for @stmtEntriesNone.
  ///
  /// In en, this message translates to:
  /// **'No entries behind this line in this period.'**
  String get stmtEntriesNone;

  /// No description provided for @stmtOpenTransaction.
  ///
  /// In en, this message translates to:
  /// **'Open the transaction'**
  String get stmtOpenTransaction;

  /// No description provided for @stmtAgainst.
  ///
  /// In en, this message translates to:
  /// **'against {period}'**
  String stmtAgainst(String period);

  /// No description provided for @stmtWas.
  ///
  /// In en, this message translates to:
  /// **'Was'**
  String get stmtWas;

  /// No description provided for @stmtNow.
  ///
  /// In en, this message translates to:
  /// **'Now'**
  String get stmtNow;

  /// No description provided for @stmtNoBaseline.
  ///
  /// In en, this message translates to:
  /// **'no comparison'**
  String get stmtNoBaseline;

  /// No description provided for @stmtNoBaselineWhy.
  ///
  /// In en, this message translates to:
  /// **'There was nothing in the earlier period to compare against, so no percentage is shown. The amount is still exact.'**
  String get stmtNoBaselineWhy;

  /// No description provided for @stmtUnchanged.
  ///
  /// In en, this message translates to:
  /// **'unchanged'**
  String get stmtUnchanged;

  /// No description provided for @stmtBySection.
  ///
  /// In en, this message translates to:
  /// **'By section'**
  String get stmtBySection;

  /// No description provided for @stmtSaveCopy.
  ///
  /// In en, this message translates to:
  /// **'Save a copy'**
  String get stmtSaveCopy;

  /// No description provided for @stmtKept.
  ///
  /// In en, this message translates to:
  /// **'Copy saved'**
  String get stmtKept;

  /// No description provided for @stmtSavedNoneTitle.
  ///
  /// In en, this message translates to:
  /// **'No copies saved yet'**
  String get stmtSavedNoneTitle;

  /// No description provided for @stmtSavedNoneBody.
  ///
  /// In en, this message translates to:
  /// **'Save a copy of a statement and it is kept with the figures it said at the time, so a later correction cannot change it behind your back.'**
  String get stmtSavedNoneBody;

  /// No description provided for @stmtIssuedOn.
  ///
  /// In en, this message translates to:
  /// **'Issued {date}'**
  String stmtIssuedOn(String date);

  /// No description provided for @stmtAsIssued.
  ///
  /// In en, this message translates to:
  /// **'As issued'**
  String get stmtAsIssued;

  /// No description provided for @stmtReadsNow.
  ///
  /// In en, this message translates to:
  /// **'Reads now'**
  String get stmtReadsNow;

  /// No description provided for @stmtOvertaken.
  ///
  /// In en, this message translates to:
  /// **'This copy was issued earlier. Later corrections mean the same period now reads differently.'**
  String get stmtOvertaken;

  /// No description provided for @stmtStillTrue.
  ///
  /// In en, this message translates to:
  /// **'Nothing has changed since this copy was issued.'**
  String get stmtStillTrue;

  /// No description provided for @stmtForget.
  ///
  /// In en, this message translates to:
  /// **'Remove this copy'**
  String get stmtForget;

  /// No description provided for @stmtForgotten.
  ///
  /// In en, this message translates to:
  /// **'Copy removed'**
  String get stmtForgotten;

  /// No description provided for @stmtTrendIntro.
  ///
  /// In en, this message translates to:
  /// **'Tap to open the income statement.'**
  String get stmtTrendIntro;

  /// No description provided for @stmtWhereItWent.
  ///
  /// In en, this message translates to:
  /// **'Where it went'**
  String get stmtWhereItWent;

  /// No description provided for @stmtWhereItCame.
  ///
  /// In en, this message translates to:
  /// **'Where it came from'**
  String get stmtWhereItCame;

  /// No description provided for @stmtExportElsewhere.
  ///
  /// In en, this message translates to:
  /// **'PDF and spreadsheet copies are produced by the server. They are not yet available from the phone.'**
  String get stmtExportElsewhere;

  /// No description provided for @currencySearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search by name, code or symbol'**
  String get currencySearchHint;

  /// No description provided for @currencySearchNone.
  ///
  /// In en, this message translates to:
  /// **'No currency matches that.'**
  String get currencySearchNone;

  /// No description provided for @txnCurrency.
  ///
  /// In en, this message translates to:
  /// **'Currency'**
  String get txnCurrency;

  /// No description provided for @countrySearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search by name, code or dialling code'**
  String get countrySearchHint;

  /// No description provided for @countrySearchNone.
  ///
  /// In en, this message translates to:
  /// **'No country matches that.'**
  String get countrySearchNone;

  /// No description provided for @eventPositionExchanged.
  ///
  /// In en, this message translates to:
  /// **'Currency exchanged'**
  String get eventPositionExchanged;

  /// No description provided for @exchangeTitle.
  ///
  /// In en, this message translates to:
  /// **'Exchange currency'**
  String get exchangeTitle;

  /// No description provided for @exchangeIntro.
  ///
  /// In en, this message translates to:
  /// **'Move money between two of your own accounts in different currencies. Enter what left and what arrived — the rate follows from the two.'**
  String get exchangeIntro;

  /// No description provided for @exchangeFrom.
  ///
  /// In en, this message translates to:
  /// **'From'**
  String get exchangeFrom;

  /// No description provided for @exchangeTo.
  ///
  /// In en, this message translates to:
  /// **'To'**
  String get exchangeTo;

  /// No description provided for @exchangeLeaving.
  ///
  /// In en, this message translates to:
  /// **'Amount leaving'**
  String get exchangeLeaving;

  /// No description provided for @exchangeArriving.
  ///
  /// In en, this message translates to:
  /// **'Amount arriving'**
  String get exchangeArriving;

  /// No description provided for @exchangeFee.
  ///
  /// In en, this message translates to:
  /// **'Fee'**
  String get exchangeFee;

  /// No description provided for @exchangeFeeHelper.
  ///
  /// In en, this message translates to:
  /// **'Charged on the account the money left, and recorded as an expense.'**
  String get exchangeFeeHelper;

  /// No description provided for @exchangeOn.
  ///
  /// In en, this message translates to:
  /// **'Date'**
  String get exchangeOn;

  /// No description provided for @exchangeSave.
  ///
  /// In en, this message translates to:
  /// **'Record the exchange'**
  String get exchangeSave;

  /// No description provided for @exchangeSaved.
  ///
  /// In en, this message translates to:
  /// **'Exchange recorded'**
  String get exchangeSaved;

  /// No description provided for @exchangeSameCurrency.
  ///
  /// In en, this message translates to:
  /// **'Both accounts are in the same currency. Record a transfer instead.'**
  String get exchangeSameCurrency;

  /// No description provided for @exchangeWillRecord.
  ///
  /// In en, this message translates to:
  /// **'Two balanced entries will be recorded, one in each currency. Neither counts as income or spending.'**
  String get exchangeWillRecord;

  /// No description provided for @exchangeWillRecordWithFee.
  ///
  /// In en, this message translates to:
  /// **'Two balanced entries will be recorded, one in each currency, and the fee separately as an expense. The exchange itself counts as neither income nor spending.'**
  String get exchangeWillRecordWithFee;

  /// No description provided for @exchangeNeedsTwoTitle.
  ///
  /// In en, this message translates to:
  /// **'Two accounts are needed'**
  String get exchangeNeedsTwoTitle;

  /// No description provided for @exchangeNeedsTwoBody.
  ///
  /// In en, this message translates to:
  /// **'An exchange moves money between two accounts in different currencies. Add a second account first.'**
  String get exchangeNeedsTwoBody;

  /// No description provided for @exchangeWhy.
  ///
  /// In en, this message translates to:
  /// **'Change one of your currencies for another'**
  String get exchangeWhy;

  /// No description provided for @eventLiveTranscriptionStarted.
  ///
  /// In en, this message translates to:
  /// **'Live transcription started'**
  String get eventLiveTranscriptionStarted;

  /// No description provided for @eventSpeakerNamed.
  ///
  /// In en, this message translates to:
  /// **'Speaker named'**
  String get eventSpeakerNamed;

  /// No description provided for @meetStatusDraft.
  ///
  /// In en, this message translates to:
  /// **'Draft'**
  String get meetStatusDraft;

  /// No description provided for @meetStatusRecording.
  ///
  /// In en, this message translates to:
  /// **'Recording'**
  String get meetStatusRecording;

  /// No description provided for @meetStatusUploading.
  ///
  /// In en, this message translates to:
  /// **'Uploading'**
  String get meetStatusUploading;

  /// No description provided for @meetStatusProcessing.
  ///
  /// In en, this message translates to:
  /// **'Transcribing'**
  String get meetStatusProcessing;

  /// No description provided for @meetStatusCompleted.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get meetStatusCompleted;

  /// No description provided for @meetStatusFailed.
  ///
  /// In en, this message translates to:
  /// **'Did not finish'**
  String get meetStatusFailed;

  /// No description provided for @meetStatusArchived.
  ///
  /// In en, this message translates to:
  /// **'Filed away'**
  String get meetStatusArchived;

  /// No description provided for @meetStatusDeleted.
  ///
  /// In en, this message translates to:
  /// **'In the bin'**
  String get meetStatusDeleted;

  /// No description provided for @liveStateRequested.
  ///
  /// In en, this message translates to:
  /// **'Ready to start'**
  String get liveStateRequested;

  /// No description provided for @liveStateStreaming.
  ///
  /// In en, this message translates to:
  /// **'Listening'**
  String get liveStateStreaming;

  /// No description provided for @liveStateFinished.
  ///
  /// In en, this message translates to:
  /// **'Finished'**
  String get liveStateFinished;

  /// No description provided for @liveStateFailed.
  ///
  /// In en, this message translates to:
  /// **'Did not work'**
  String get liveStateFailed;

  /// No description provided for @liveStateExpired.
  ///
  /// In en, this message translates to:
  /// **'Abandoned'**
  String get liveStateExpired;

  /// No description provided for @liveTitle.
  ///
  /// In en, this message translates to:
  /// **'Live transcription'**
  String get liveTitle;

  /// No description provided for @liveIntro.
  ///
  /// In en, this message translates to:
  /// **'The words appear as people speak. The audio goes straight to the transcription service and is also saved to this meeting.'**
  String get liveIntro;

  /// No description provided for @liveOffsiteWarning.
  ///
  /// In en, this message translates to:
  /// **'This sends what is said in the room to a transcription service outside this app. Everyone should be told that before you start.'**
  String get liveOffsiteWarning;

  /// No description provided for @liveStart.
  ///
  /// In en, this message translates to:
  /// **'Start listening'**
  String get liveStart;

  /// No description provided for @liveStop.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get liveStop;

  /// No description provided for @liveSaving.
  ///
  /// In en, this message translates to:
  /// **'Saving the transcript'**
  String get liveSaving;

  /// No description provided for @liveSaved.
  ///
  /// In en, this message translates to:
  /// **'Transcript saved'**
  String get liveSaved;

  /// No description provided for @liveWaitingForWords.
  ///
  /// In en, this message translates to:
  /// **'Listening. Nothing has been said yet.'**
  String get liveWaitingForWords;

  /// No description provided for @liveProvisionalNote.
  ///
  /// In en, this message translates to:
  /// **'Faint words are still settling and may change.'**
  String get liveProvisionalNote;

  /// No description provided for @liveNothingHeard.
  ///
  /// In en, this message translates to:
  /// **'Nothing was said while this was listening, so there is no transcript to save.'**
  String get liveNothingHeard;

  /// No description provided for @liveUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Live transcription is not set up on this server. You can still record the meeting and transcribe it afterwards.'**
  String get liveUnavailable;

  /// No description provided for @liveKeyRefused.
  ///
  /// In en, this message translates to:
  /// **'The transcription service would not accept this session. Try starting it again.'**
  String get liveKeyRefused;

  /// No description provided for @liveDropped.
  ///
  /// In en, this message translates to:
  /// **'The connection stopped part way. What was heard up to then has been kept.'**
  String get liveDropped;

  /// No description provided for @liveTryAgain.
  ///
  /// In en, this message translates to:
  /// **'Start again'**
  String get liveTryAgain;

  /// No description provided for @liveAudioFailed.
  ///
  /// In en, this message translates to:
  /// **'The transcript was saved. The audio could not be uploaded, so there is nothing to play back.'**
  String get liveAudioFailed;

  /// No description provided for @speakersTitle.
  ///
  /// In en, this message translates to:
  /// **'Who was speaking'**
  String get speakersTitle;

  /// No description provided for @speakersIntro.
  ///
  /// In en, this message translates to:
  /// **'The service tells the voices apart and numbers them. Put a name to a voice if you like — it stays on this meeting only.'**
  String get speakersIntro;

  /// No description provided for @speakerUnnamed.
  ///
  /// In en, this message translates to:
  /// **'Speaker {label}'**
  String speakerUnnamed(String label);

  /// No description provided for @speakerName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get speakerName;

  /// No description provided for @speakerSave.
  ///
  /// In en, this message translates to:
  /// **'Save the name'**
  String get speakerSave;

  /// No description provided for @speakerClear.
  ///
  /// In en, this message translates to:
  /// **'Remove the name'**
  String get speakerClear;

  /// No description provided for @speakerSaved.
  ///
  /// In en, this message translates to:
  /// **'Name saved'**
  String get speakerSaved;

  /// No description provided for @speakersNone.
  ///
  /// In en, this message translates to:
  /// **'This transcript does not tell the voices apart.'**
  String get speakersNone;

  /// No description provided for @speakersNotIdentification.
  ///
  /// In en, this message translates to:
  /// **'This is you writing down who you know was speaking. Nothing here works out whose voice it is.'**
  String get speakersNotIdentification;

  /// No description provided for @historyTitle.
  ///
  /// In en, this message translates to:
  /// **'What this line has said'**
  String get historyTitle;

  /// No description provided for @revisionByMachine.
  ///
  /// In en, this message translates to:
  /// **'As transcribed'**
  String get revisionByMachine;

  /// No description provided for @revisionByPerson.
  ///
  /// In en, this message translates to:
  /// **'Your correction'**
  String get revisionByPerson;

  /// No description provided for @historyNone.
  ///
  /// In en, this message translates to:
  /// **'Nobody has corrected this line, so it still reads as it was transcribed.'**
  String get historyNone;

  /// No description provided for @historyFull.
  ///
  /// In en, this message translates to:
  /// **'This line has been corrected as many times as it can be. The earlier versions are kept.'**
  String get historyFull;

  /// No description provided for @meetDescription.
  ///
  /// In en, this message translates to:
  /// **'What it was about'**
  String get meetDescription;

  /// No description provided for @meetDescriptionHint.
  ///
  /// In en, this message translates to:
  /// **'Who called it, and what for'**
  String get meetDescriptionHint;

  /// No description provided for @meetEnded.
  ///
  /// In en, this message translates to:
  /// **'Ended'**
  String get meetEnded;

  /// No description provided for @meetArchive.
  ///
  /// In en, this message translates to:
  /// **'File this away'**
  String get meetArchive;

  /// No description provided for @meetUnarchive.
  ///
  /// In en, this message translates to:
  /// **'Take out of the file'**
  String get meetUnarchive;

  /// No description provided for @meetArchived.
  ///
  /// In en, this message translates to:
  /// **'Filed away'**
  String get meetArchived;

  /// No description provided for @meetArchivedNote.
  ///
  /// In en, this message translates to:
  /// **'Filed meetings stay in your account and out of the main list.'**
  String get meetArchivedNote;

  /// No description provided for @meetSentOffsite.
  ///
  /// In en, this message translates to:
  /// **'Transcribed by a service outside this app'**
  String get meetSentOffsite;

  /// No description provided for @settingsMeetingsScenarioLiveOff.
  ///
  /// In en, this message translates to:
  /// **'Live transcription not set up'**
  String get settingsMeetingsScenarioLiveOff;

  /// No description provided for @settingsMeetingsScenarioLiveLimit.
  ///
  /// In en, this message translates to:
  /// **'Live allowance spent'**
  String get settingsMeetingsScenarioLiveLimit;

  /// No description provided for @meetTranscribeLive.
  ///
  /// In en, this message translates to:
  /// **'Transcribe as it happens'**
  String get meetTranscribeLive;

  /// No description provided for @dictateFieldHint.
  ///
  /// In en, this message translates to:
  /// **'Dictate into {field}'**
  String dictateFieldHint(String field);

  /// No description provided for @dictateTitle.
  ///
  /// In en, this message translates to:
  /// **'Speak'**
  String get dictateTitle;

  /// No description provided for @dictatePrompt.
  ///
  /// In en, this message translates to:
  /// **'Tap the microphone and say it in your own words. Nothing is saved until you add it.'**
  String get dictatePrompt;

  /// No description provided for @dictateStart.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get dictateStart;

  /// No description provided for @dictateStop.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get dictateStop;

  /// No description provided for @dictatePause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get dictatePause;

  /// No description provided for @dictateResume.
  ///
  /// In en, this message translates to:
  /// **'Resume'**
  String get dictateResume;

  /// No description provided for @dictateCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get dictateCancel;

  /// No description provided for @dictateClear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get dictateClear;

  /// No description provided for @dictateAdd.
  ///
  /// In en, this message translates to:
  /// **'Add to field'**
  String get dictateAdd;

  /// No description provided for @dictateReplace.
  ///
  /// In en, this message translates to:
  /// **'Replace'**
  String get dictateReplace;

  /// No description provided for @dictateReplaceNote.
  ///
  /// In en, this message translates to:
  /// **'Replaces what is in the field'**
  String get dictateReplaceNote;

  /// No description provided for @dictatePreparing.
  ///
  /// In en, this message translates to:
  /// **'Getting ready…'**
  String get dictatePreparing;

  /// No description provided for @dictateConnecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting…'**
  String get dictateConnecting;

  /// No description provided for @dictateListening.
  ///
  /// In en, this message translates to:
  /// **'Listening'**
  String get dictateListening;

  /// No description provided for @dictatePaused.
  ///
  /// In en, this message translates to:
  /// **'Paused'**
  String get dictatePaused;

  /// No description provided for @dictateSettling.
  ///
  /// In en, this message translates to:
  /// **'Finishing…'**
  String get dictateSettling;

  /// No description provided for @dictateLinkOpening.
  ///
  /// In en, this message translates to:
  /// **'Waiting for words'**
  String get dictateLinkOpening;

  /// No description provided for @dictateLinkOpen.
  ///
  /// In en, this message translates to:
  /// **'Words are coming through'**
  String get dictateLinkOpen;

  /// No description provided for @speechTitle.
  ///
  /// In en, this message translates to:
  /// **'Speech recognition'**
  String get speechTitle;

  /// No description provided for @speechSubtitle.
  ///
  /// In en, this message translates to:
  /// **'How LifePilot turns what you say into text'**
  String get speechSubtitle;

  /// No description provided for @speechOnDeviceHeading.
  ///
  /// In en, this message translates to:
  /// **'On this phone, and nowhere else'**
  String get speechOnDeviceHeading;

  /// No description provided for @speechOnDeviceBody.
  ///
  /// In en, this message translates to:
  /// **'LifePilot recognises speech on your phone. Your voice is never sent to a speech service, and recognition keeps working with no connection.'**
  String get speechOnDeviceBody;

  /// No description provided for @speechMegabytes.
  ///
  /// In en, this message translates to:
  /// **'{count} MB'**
  String speechMegabytes(int count);

  /// No description provided for @speechModelHeading.
  ///
  /// In en, this message translates to:
  /// **'Meeting transcription'**
  String get speechModelHeading;

  /// No description provided for @speechModelOffered.
  ///
  /// In en, this message translates to:
  /// **'Live meeting transcription needs a language model on this phone. English only for now.'**
  String get speechModelOffered;

  /// No description provided for @speechModelSize.
  ///
  /// In en, this message translates to:
  /// **'{size} to download, once'**
  String speechModelSize(String size);

  /// No description provided for @speechModelDownload.
  ///
  /// In en, this message translates to:
  /// **'Download English model'**
  String get speechModelDownload;

  /// No description provided for @speechModelReady.
  ///
  /// In en, this message translates to:
  /// **'The English model is installed.'**
  String get speechModelReady;

  /// No description provided for @speechModelRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove the model'**
  String get speechModelRemove;

  /// No description provided for @speechModelDownloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading {done} of {total}'**
  String speechModelDownloading(String done, String total);

  /// No description provided for @speechModelInstalling.
  ///
  /// In en, this message translates to:
  /// **'Installing…'**
  String get speechModelInstalling;

  /// No description provided for @speechModelCancel.
  ///
  /// In en, this message translates to:
  /// **'Stop the download'**
  String get speechModelCancel;

  /// No description provided for @speechModelCancelled.
  ///
  /// In en, this message translates to:
  /// **'Stopped. Nothing was kept.'**
  String get speechModelCancelled;

  /// No description provided for @speechModelFailedRoom.
  ///
  /// In en, this message translates to:
  /// **'There is not enough room on this phone for the model.'**
  String get speechModelFailedRoom;

  /// No description provided for @speechModelFailedNetwork.
  ///
  /// In en, this message translates to:
  /// **'The download could not finish. Check the connection and try again.'**
  String get speechModelFailedNetwork;

  /// No description provided for @speechModelFailedRefused.
  ///
  /// In en, this message translates to:
  /// **'The model could not be fetched just now. Try again later.'**
  String get speechModelFailedRefused;

  /// No description provided for @speechModelFailedTruncated.
  ///
  /// In en, this message translates to:
  /// **'The download arrived incomplete and was discarded. Try again.'**
  String get speechModelFailedTruncated;

  /// No description provided for @speechModelFailedWrite.
  ///
  /// In en, this message translates to:
  /// **'The model could not be saved to this phone.'**
  String get speechModelFailedWrite;

  /// No description provided for @speechModelRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get speechModelRetry;

  /// No description provided for @speechSwahiliHeading.
  ///
  /// In en, this message translates to:
  /// **'Kiswahili'**
  String get speechSwahiliHeading;

  /// No description provided for @speechSwahiliBody.
  ///
  /// In en, this message translates to:
  /// **'Dictation works in Kiswahili using your phone\'s own recogniser. Live meeting transcription does not yet — a Kiswahili meeting is recorded and transcribed after it is saved.'**
  String get speechSwahiliBody;

  /// No description provided for @dictateNoLocalRecogniser.
  ///
  /// In en, this message translates to:
  /// **'This phone cannot recognise speech on the device. LifePilot will not listen rather than send your voice to a server.'**
  String get dictateNoLocalRecogniser;

  /// No description provided for @dictateTooOldForLocal.
  ///
  /// In en, this message translates to:
  /// **'Speech recognition on the device needs Android 12 or later. LifePilot will not listen rather than send your voice to a server.'**
  String get dictateTooOldForLocal;

  /// No description provided for @dictateLanguageNotInstalled.
  ///
  /// In en, this message translates to:
  /// **'This phone has no offline language pack for the language you chose. Install one in the system settings, or pick another language.'**
  String get dictateLanguageNotInstalled;

  /// No description provided for @dictateLinkLost.
  ///
  /// In en, this message translates to:
  /// **'The connection dropped'**
  String get dictateLinkLost;

  /// No description provided for @dictateProvisionalNote.
  ///
  /// In en, this message translates to:
  /// **'Faint words are still being checked'**
  String get dictateProvisionalNote;

  /// No description provided for @dictateLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get dictateLanguage;

  /// No description provided for @dictateHeardAs.
  ///
  /// In en, this message translates to:
  /// **'Heard as {language}'**
  String dictateHeardAs(String language);

  /// No description provided for @dictateHeardAsWrong.
  ///
  /// In en, this message translates to:
  /// **'Not right? Choose the language and say it again.'**
  String get dictateHeardAsWrong;

  /// No description provided for @dictateNothingHeard.
  ///
  /// In en, this message translates to:
  /// **'No words came through. Try again, closer to the microphone.'**
  String get dictateNothingHeard;

  /// No description provided for @dictateUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Speaking is not set up on this server. You can still type it.'**
  String get dictateUnavailable;

  /// No description provided for @dictateOffline.
  ///
  /// In en, this message translates to:
  /// **'We could not reach LifePilot to listen. Speaking needs a connection — you can type it instead.'**
  String get dictateOffline;

  /// No description provided for @dictateFailed.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong while listening. What was heard is still here.'**
  String get dictateFailed;

  /// No description provided for @dictateMicBlocked.
  ///
  /// In en, this message translates to:
  /// **'LifePilot needs the microphone to hear you. Turn it on in Settings.'**
  String get dictateMicBlocked;

  /// No description provided for @dictateOffsiteNote.
  ///
  /// In en, this message translates to:
  /// **'Your voice is sent to the speech service to be turned into words.'**
  String get dictateOffsiteNote;

  /// No description provided for @dictatePreferredLanguage.
  ///
  /// In en, this message translates to:
  /// **'Voice language'**
  String get dictatePreferredLanguage;

  /// No description provided for @dictatePreferredLanguageNote.
  ///
  /// In en, this message translates to:
  /// **'Which language dictation listens for. You can change it for one recording at a time.'**
  String get dictatePreferredLanguageNote;

  /// No description provided for @noteSpeakTooltip.
  ///
  /// In en, this message translates to:
  /// **'Speak a note'**
  String get noteSpeakTooltip;

  /// No description provided for @noteSpeakTitle.
  ///
  /// In en, this message translates to:
  /// **'Say it'**
  String get noteSpeakTitle;

  /// No description provided for @noteSpeakHeardMoney.
  ///
  /// In en, this message translates to:
  /// **'That sounded like money you spent or received.'**
  String get noteSpeakHeardMoney;

  /// No description provided for @noteSpeakHeardBudget.
  ///
  /// In en, this message translates to:
  /// **'That sounded like a spending limit.'**
  String get noteSpeakHeardBudget;

  /// No description provided for @noteSpeakHeardGoal.
  ///
  /// In en, this message translates to:
  /// **'That sounded like something you are saving for.'**
  String get noteSpeakHeardGoal;

  /// No description provided for @noteSpeakHeardQuestion.
  ///
  /// In en, this message translates to:
  /// **'That sounded like a question about your records.'**
  String get noteSpeakHeardQuestion;

  /// No description provided for @noteSpeakOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get noteSpeakOpen;
}

class _AppStringsDelegate extends LocalizationsDelegate<AppStrings> {
  const _AppStringsDelegate();

  @override
  Future<AppStrings> load(Locale locale) {
    return SynchronousFuture<AppStrings>(lookupAppStrings(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'sw'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppStringsDelegate old) => false;
}

AppStrings lookupAppStrings(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppStringsEn();
    case 'sw':
      return AppStringsSw();
  }

  throw FlutterError(
    'AppStrings.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
