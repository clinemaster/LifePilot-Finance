// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_strings.dart';

// ignore_for_file: type=lint

/// The translations for Swahili (`sw`).
class AppStringsSw extends AppStrings {
  AppStringsSw([String locale = 'sw']) : super(locale);

  @override
  String get organizeMeetings => 'Mikutano';

  @override
  String get organizeMeetingsWhy =>
      'Rekodi mkutano, soma yaliyosemwa, weka yaliyoamuliwa.';

  @override
  String meetCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Mikutano $count',
      one: 'Mkutano 1',
      zero: 'Hakuna mikutano bado',
    );
    return '$_temp0';
  }

  @override
  String get meetTitle => 'Mikutano';

  @override
  String get meetOneTitle => 'Mkutano';

  @override
  String get meetSearchHint => 'Tafuta mikutano';

  @override
  String get meetStatsTotal => 'Mikutano';

  @override
  String get meetStatsRecorded => 'Imerekodiwa';

  @override
  String get meetStatsAwaiting => 'Za kunukuu';

  @override
  String get meetStatsTranscribed => 'Zimenukuliwa';

  @override
  String get meetFilterButton => 'Chuja';

  @override
  String get meetFilterTitle => 'Punguza orodha';

  @override
  String get meetFilterStatus => 'Iko katika hali gani';

  @override
  String get meetFilterWhen => 'Ulifanyika lini';

  @override
  String get meetFilterAnyStatus => 'Hali yoyote';

  @override
  String get meetFilterAnyDate => 'Tarehe yoyote';

  @override
  String get meetFilterClear => 'Futa';

  @override
  String get meetFilterWhenNote => 'Tarehe ni wakati mkutano ulipofanyika.';

  @override
  String get meetWaitingTitle => 'Zinasubiri kutumwa';

  @override
  String meetWaitingCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Mikutano $count inasubiri kutumwa',
      one: 'Mkutano 1 unasubiri kutumwa',
    );
    return '$_temp0';
  }

  @override
  String get meetWaitingWhy =>
      'Hizi zimehifadhiwa kwenye simu hii kwa usimbaji fiche, hadi seva iwe nazo.';

  @override
  String get meetWaitingSending => 'Inatumwa sasa';

  @override
  String get meetWaitingQueued => 'Inasubiri muunganisho';

  @override
  String get meetWaitingFailed => 'Haikuweza kutumwa';

  @override
  String meetWaitingAttempts(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Imejaribiwa mara $count',
      one: 'Imejaribiwa mara moja',
    );
    return '$_temp0';
  }

  @override
  String get meetWaitingRetry => 'Jaribu sasa';

  @override
  String get meetWaitingDelete => 'Futa rekodi';

  @override
  String get meetWaitingDeleteSure =>
      'Futa rekodi hii? Iko kwenye simu hii pekee, kwa hiyo haiwezi kurudishwa.';

  @override
  String get meetWaitingUntitled => 'Mkutano usio na jina';

  @override
  String get meetKeptNotSent =>
      'Imehifadhiwa kwenye simu hii. Itatumwa kutakapokuwa na muunganisho.';

  @override
  String get liveLinkOpening => 'Inaunganisha…';

  @override
  String get liveLinkOpen => 'Imeunganishwa';

  @override
  String get liveLinkLost => 'Muunganisho umekatika';

  @override
  String get livePause => 'Simamisha';

  @override
  String get liveResume => 'Endelea';

  @override
  String get livePausedNote =>
      'Imesimama. Hakuna kinachotumwa wakati hii inaonyeshwa.';

  @override
  String get transcriptSearchHint => 'Tafuta katika nukuu hii';

  @override
  String transcriptSearchCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Mistari $count inalingana',
      one: 'Mstari 1 unalingana',
    );
    return '$_temp0';
  }

  @override
  String get meetRecordMeeting => 'Rekodi mkutano';

  @override
  String get meetBackToRecording => 'Rudi kwenye kurekodi';

  @override
  String get meetNoneYet => 'Hakuna mikutano bado';

  @override
  String get meetNoneYetWhy =>
      'Rekodi mmoja na LifePilot anaweza kuinakili na kuandika muhtasari.';

  @override
  String get meetNoneFound => 'Hakuna mkutano unaolingana';

  @override
  String get meetNoneFoundWhy => 'Majina tu yanatafutwa, si yaliyosemwa.';

  @override
  String get meetLoadFailed => 'Hatukuweza kupakia mikutano yako sasa.';

  @override
  String get meetLoadOneFailed => 'Hatukuweza kupakia mkutano huu.';

  @override
  String get meetRecorderTitle => 'Rekodi mkutano';

  @override
  String get meetStorageTight =>
      'Hifadhi imekaribia kujaa, hivyo mkutano mrefu unaweza kutoshea.';

  @override
  String get meetStorageFull =>
      'Hakuna nafasi iliyobaki, hivyo rekodi haiwezi kuhifadhiwa. Ondoa rekodi au picha kwanza.';

  @override
  String get meetBeforeYouStart => 'Kabla ya kuanza';

  @override
  String get meetBeforeYouStartWhy =>
      'Kurekodi mkutano ni kurekodi watu waliomo. LifePilot atakuomba uthibitishe kuwa kila mtu ameambiwa.';

  @override
  String get meetWhatIsItAbout => 'Ni kuhusu nini?';

  @override
  String get meetTitleHint => 'Mkutano wa bodi, ziara ya eneo, simu ya NSSF';

  @override
  String get meetWhichLanguage => 'Lugha ipi?';

  @override
  String get meetWhichLanguageWhy =>
      'Hii ni anayoambiwa anayenakili. Chagua zote mbili kama mkutano unabadilisha.';

  @override
  String get meetStartRecording => 'Anza kurekodi';

  @override
  String get meetRecordingNow => 'Inarekodi';

  @override
  String get meetPaused => 'Imesitishwa';

  @override
  String get meetPause => 'Sitisha';

  @override
  String get meetResume => 'Endelea';

  @override
  String get meetStopAndSave => 'Simamisha na hifadhi';

  @override
  String get meetDiscard => 'Tupa';

  @override
  String get meetDiscardTitle => 'Utupe rekodi hii?';

  @override
  String get meetDiscardWhy =>
      'Sauti haitahifadhiwa na hakuna kitakachookolewa.';

  @override
  String meetOfNinetyMinutes(int count) {
    return 'Hadi dakika $count';
  }

  @override
  String get meetEveryoneCanSee =>
      'Weka simu mahali ambapo kila mtu anaona inarekodi.';

  @override
  String get meetSaving => 'Inahifadhi rekodi';

  @override
  String meetSavingWhy(String length) {
    return 'Sauti ya $length inakwenda LifePilot. Acha programu ikiwa wazi.';
  }

  @override
  String get meetSaveFailed => 'Rekodi haikuhifadhiwa';

  @override
  String get meetSaveFailedWhy => 'Hatukuweza kufikia LifePilot.';

  @override
  String get meetStillHeld =>
      'Rekodi bado ipo hapa. Kufunga programu kutaipoteza.';

  @override
  String get meetConsentTitle => 'Kila mtu ameambiwa?';

  @override
  String get meetConsentLead =>
      'Kabla kurekodi kuanza, waambie watu waliomo kwenye mkutano. Hivi ndivyo inavyotokea:';

  @override
  String get meetConsentWhat =>
      'Mkutano wote unarekodiwa kama sauti, kuanzia sasa hadi usimamishe.';

  @override
  String get meetConsentWhere =>
      'Inapakiwa kwenye akaunti yako ya LifePilot na kuhifadhiwa hapo.';

  @override
  String get meetConsentWho =>
      'Wewe tu unaweza kuisikiliza. Hakuna mwingine anayeweza kuifungua isipokuwa umtumie.';

  @override
  String get meetConsentDelete =>
      'Unaweza kuifuta wakati wowote, na sauti inafutwa nayo.';

  @override
  String get meetConsentAsk =>
      'Thibitisha kuwa kila mtu kwenye mkutano ameambiwa kuwa unarekodiwa.';

  @override
  String get meetConsentConfirm => 'Kila mtu ameambiwa — anza kurekodi';

  @override
  String get meetConsentRequired =>
      'Kila mtu kwenye mkutano anapaswa kuambiwa kuwa unarekodiwa. Thibitisha umefanya hivyo kabla kurekodi kuanza.';

  @override
  String meetConsentRecordedAt(String date, String time) {
    return 'Ulithibitisha kila mtu aliambiwa tarehe $date saa $time.';
  }

  @override
  String get meetMicDenied =>
      'LifePilot hawezi kutumia kipaza sauti, hivyo hawezi kurekodi.';

  @override
  String get meetMicAllow => 'Ruhusu kipaza sauti';

  @override
  String get meetMicBlocked =>
      'Kipaza sauti kimezuiwa kwa LifePilot. Unaweza kuiruhusu kwenye Mipangilio.';

  @override
  String get meetOpenSettings => 'Fungua Mipangilio';

  @override
  String get meetNoMicrophone =>
      'Simu hii haina kipaza sauti ambacho LifePilot anaweza kutumia.';

  @override
  String get meetMicUnavailable => 'Kipaza sauti hakikuweza kuanzishwa.';

  @override
  String get meetNothingRecorded => 'Hakuna kilichorekodiwa.';

  @override
  String get meetLanguageEnglish => 'Kiingereza';

  @override
  String get meetLanguageEnglishWhy => 'Mkutano wote ni kwa Kiingereza.';

  @override
  String get meetLanguageSwahili => 'Kiswahili';

  @override
  String get meetLanguageSwahiliWhy => 'Mkutano wote ni kwa Kiswahili.';

  @override
  String get meetLanguageMixed => 'Zote mbili';

  @override
  String get meetLanguageMixedWhy =>
      'Mkutano unabadilisha kati ya Kiswahili na Kiingereza.';

  @override
  String get meetLanguageUnknown => 'Sijui';

  @override
  String get meetLanguageUnknownWhy => 'Acha anayenakili aamue.';

  @override
  String get meetLanguageNotRecorded => 'haijarekodiwa';

  @override
  String get meetRecordedHere => 'Ilirekodiwa hapa';

  @override
  String get meetUploaded => 'Ilipakiwa';

  @override
  String get meetNotTranscribed => 'Haijanakiliwa';

  @override
  String get meetNotTranscribedYet => 'Mkutano huu haujanakiliwa bado.';

  @override
  String get meetTranscribeWaiting => 'Inasubiri kunakiliwa';

  @override
  String get meetTranscribeRunning => 'Inanakiliwa';

  @override
  String get meetTranscribed => 'Imenakiliwa';

  @override
  String get meetTranscribeFailed => 'Haikuweza kunakiliwa';

  @override
  String get meetNothingSpoken => 'Hakuna maneno yaliyopatikana';

  @override
  String get meetTranscribeWhy =>
      'LifePilot anaweza kuandika yaliyosemwa. Inachukua dakika kadhaa.';

  @override
  String get meetTranscribeWaitingWhy =>
      'Hii inachukua dakika kadhaa kwa mkutano mrefu.';

  @override
  String get meetTranscribeFailedWhy =>
      'Kitu kilikwama. Kujaribu tena kunaweza kufanikiwa.';

  @override
  String get meetNothingSpokenWhy =>
      'Hakuna maneno katika rekodi hii, hivyo hakuna cha kuandika.';

  @override
  String get meetTranscribe => 'Nakili';

  @override
  String get meetTranscribePending => 'Rekodi hii bado inanakiliwa.';

  @override
  String get meetTranscribeUnavailable =>
      'Seva hii haiwezi kunakili rekodi bado.';

  @override
  String meetTranscribeLimit(int count) {
    return 'Umenakili rekodi $count leo, ambayo ni kikomo cha leo.';
  }

  @override
  String get meetWhatWasSaid => 'Yaliyosemwa';

  @override
  String get meetWhatWasDecided => 'Yaliyoamuliwa';

  @override
  String get meetTheAudio => 'Sauti';

  @override
  String get meetReadTranscript => 'Soma nakala';

  @override
  String meetTranscriptSummary(int count, String language) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Sehemu $count, kwa $language',
      one: 'Sehemu 1, kwa $language',
    );
    return '$_temp0';
  }

  @override
  String get meetTranscriptTruncated =>
      'Nakala hii ilikatwa, hivyo mwisho haupo.';

  @override
  String get meetAudioStored => 'Sauti imehifadhiwa';

  @override
  String meetAudioSize(int megabytes) {
    return 'Takriban MB $megabytes';
  }

  @override
  String get meetGetAudio => 'Pata kiungo';

  @override
  String get meetPlay => 'Sikiliza';

  @override
  String get meetPlayAgain => 'Sikiliza tena';

  @override
  String get meetListen => 'Sikiliza rekodi';

  @override
  String get meetPlayExpired =>
      'Kiungo cha sauti kimeisha. Tafadhali jaribu tena.';

  @override
  String get meetPlayNotStored => 'Hakuna sauti kwenye seva kwa mkutano huu.';

  @override
  String get meetPlayUnsupported => 'Simu hii haiwezi kucheza rekodi hiyo.';

  @override
  String get meetPlayUnreachable =>
      'Sauti haikuweza kufikiwa. Angalia mtandao wako.';

  @override
  String get meetPlayFailed => 'Rekodi haikuweza kuchezwa.';

  @override
  String get meetPlayTapSegment => 'Gusa mstari ili kuusikiliza.';

  @override
  String get meetAudioLink => 'Kiungo cha sauti';

  @override
  String get meetAudioLinkWhy =>
      'Kiungo hiki hufanya kazi kwa dakika kadhaa na kwa wewe tu.';

  @override
  String get meetAudioMissing => 'Sauti haijafika';

  @override
  String get meetAudioMissingWhy =>
      'Hakuna kilichopakiwa kwa mkutano huu, hivyo hakuna cha kunakili.';

  @override
  String get meetAudioAlreadyStored => 'Rekodi hii ina sauti tayari.';

  @override
  String get meetNothingCaptured =>
      'Hiyo ilikuwa fupi mno kuhifadhiwa — hakuna kilichohifadhiwa.';

  @override
  String get meetUploadFailed => 'Sauti haikuweza kupakiwa.';

  @override
  String meetTooLong(int count) {
    return 'Rekodi inaweza kuwa dakika $count kwa upeo.';
  }

  @override
  String meetAudioTooBig(int megabytes) {
    return 'Rekodi inaweza kuwa MB $megabytes kwa upeo.';
  }

  @override
  String meetNotAudio(String kind) {
    return 'Rekodi inapaswa kuwa sauti. $kind si sauti.';
  }

  @override
  String meetTooManyRecordings(int count) {
    return 'Una rekodi $count, ambayo ni kikomo.';
  }

  @override
  String get meetRecordingMissing => 'Rekodi hiyo haipo katika akaunti yako.';

  @override
  String meetLengthHours(int hours, int minutes) {
    return 'saa $hours dk $minutes';
  }

  @override
  String meetLengthMinutes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'dk $count',
      one: 'dk 1',
    );
    return '$_temp0';
  }

  @override
  String meetLengthSeconds(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'sek $count',
      one: 'sek 1',
    );
    return '$_temp0';
  }

  @override
  String get meetTranscript => 'Nakala';

  @override
  String get meetNoTranscript => 'Hakuna nakala';

  @override
  String get meetTranscriptLoadFailed => 'Hatukuweza kupakia nakala.';

  @override
  String get meetTapToCorrect => 'Gusa sehemu yoyote kusahihisha inayosema.';

  @override
  String get meetCorrectThis => 'Yaliyosemwa';

  @override
  String get meetEdited => 'imesahihishwa';

  @override
  String get meetMoreOfTranscript => 'Onyesha zaidi';

  @override
  String get meetSegmentEmpty => 'Sehemu ya nakala haiwezi kuachwa wazi.';

  @override
  String meetSegmentTooLong(int count) {
    return 'Sehemu moja inaweza kuwa herufi $count kwa upeo.';
  }

  @override
  String get meetTranscriptMissing => 'Nakala hiyo haipo katika akaunti yako.';

  @override
  String get meetSegmentMissing => 'Sehemu hiyo ya nakala haipo.';

  @override
  String get meetMinutes => 'Muhtasari';

  @override
  String get meetMinutesLoadFailed => 'Hatukuweza kupakia muhtasari.';

  @override
  String get meetNoMinutesYet => 'Hakuna muhtasari bado';

  @override
  String get meetNoMinutesDrafted =>
      'Hakuna muhtasari ulioandikwa kwa rekodi hii bado.';

  @override
  String get meetDraftWhy =>
      'LifePilot anaweza kuchagua maamuzi, hatua na masuala yaliyosalia, na kukuonyesha wapi kila moja ilisemwa.';

  @override
  String get meetDraftMinutes => 'Andika muhtasari';

  @override
  String get meetOpenMinutes => 'Fungua muhtasari';

  @override
  String get meetDrafting => 'Inaandika muhtasari';

  @override
  String get meetDraftingWhy => 'Hii inachukua kidogo.';

  @override
  String get meetNeedsTranscriptFirst =>
      'Nakili rekodi kwanza — muhtasari unatoka kwenye nakala.';

  @override
  String get meetNeedsTranscriptTitle => 'Nakili kwanza';

  @override
  String get meetOpenRecording => 'Rudi kwenye mkutano';

  @override
  String get meetNothingToDraft =>
      'Hakuna kitu katika rekodi hii kinachoonekana kama uamuzi au hatua.';

  @override
  String meetMinutesLimit(int count) {
    return 'Umeandika muhtasari wa rekodi $count leo, ambayo ni kikomo cha leo.';
  }

  @override
  String get meetMinutesMissing => 'Muhtasari huo haupo katika akaunti yako.';

  @override
  String get meetDraftTitle => 'Rasimu';

  @override
  String get meetDraftNote =>
      'LifePilot aliyachagua haya kutoka kwenye nakala. Yasome, sahihisha yaliyokosewa, na ongeza aliyoyaacha kwenye muhtasari.';

  @override
  String get meetSummary => 'Muhtasari';

  @override
  String get meetSummaryLabel => 'Mkutano huu ulikuwa kuhusu nini?';

  @override
  String get meetSummaryHint => 'Kwa maneno yako';

  @override
  String get meetSummarySaved => 'Muhtasari umehifadhiwa';

  @override
  String get meetNoSummary => 'Hakuna muhtasari uliandikwa.';

  @override
  String get meetKindDecision => 'Uamuzi';

  @override
  String get meetKindTopic => 'Mada';

  @override
  String get meetKindPoint => 'Hoja';

  @override
  String get meetReviewPending => 'Haijakaguliwa';

  @override
  String get meetReviewConfirmed => 'Imethibitishwa';

  @override
  String get meetReviewRejected => 'Imekataliwa';

  @override
  String get meetPriorityLow => 'Chini';

  @override
  String get meetPriorityNormal => 'Kawaida';

  @override
  String get meetPriorityHigh => 'Juu';

  @override
  String get meetPriority => 'Kipaumbele';

  @override
  String get meetTopics => 'Mada zilizojadiliwa';

  @override
  String get meetPoints => 'Hoja muhimu';

  @override
  String get meetKindAction => 'Hatua';

  @override
  String get meetKindRisk => 'Suala lililosalia';

  @override
  String get meetDecisions => 'Maamuzi';

  @override
  String get meetActions => 'Hatua za kuchukua';

  @override
  String get meetRisks => 'Masuala yaliyosalia';

  @override
  String get meetStateOpen => 'Wazi';

  @override
  String get meetStateDone => 'Imefanyika';

  @override
  String get meetStateDropped => 'Imeachwa';

  @override
  String get meetItemText => 'Inayosema';

  @override
  String get meetWho => 'Nani';

  @override
  String get meetWhoWhy =>
      'Jina kama lilivyosemwa kwenye mkutano. LifePilot hatafuti ni nani.';

  @override
  String meetWhoIs(String name) {
    return 'Nani: $name';
  }

  @override
  String meetDueBy(String date) {
    return 'Ifikapo $date';
  }

  @override
  String get meetItemEmpty => 'Kipengele hakiwezi kuachwa wazi.';

  @override
  String meetItemTooLong(int count) {
    return 'Kipengele kimoja kinaweza kuwa herufi $count kwa upeo.';
  }

  @override
  String get meetItemMissing => 'Kipengele hicho hakipo katika muhtasari huu.';

  @override
  String get meetNoItems => 'Hakuna kilichochaguliwa kutoka nakala hii.';

  @override
  String meetMinutesSummary(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Vipengele $count',
      one: 'Kipengele 1',
      zero: 'Hakuna vipengele',
    );
    return '$_temp0';
  }

  @override
  String get meetMinutesApproved => 'Imeidhinishwa';

  @override
  String meetMinutesDraftWithOpen(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Rasimu · $count wazi',
      one: 'Rasimu · 1 wazi',
      zero: 'Rasimu',
    );
    return '$_temp0';
  }

  @override
  String get meetReviewDraft => 'Pitia rasimu';

  @override
  String get meetReadApproved => 'Soma muhtasari';

  @override
  String get meetApprove => 'Idhinisha';

  @override
  String get meetApproveTitle => 'Uidhinishe muhtasari huu?';

  @override
  String meetApproveWhy(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Vipengele $count na muhtasari wako vitahifadhiwa kwenye madokezo yako, na muhtasari huu hautaweza kubadilishwa.',
      one: 'Kipengele 1 na muhtasari wako vitahifadhiwa kwenye madokezo yako, na muhtasari huu hautaweza kubadilishwa.',
    );
    return '$_temp0';
  }

  @override
  String get meetApproved => 'Imeidhinishwa';

  @override
  String meetApprovedOn(String date) {
    return 'Iliidhinishwa tarehe $date';
  }

  @override
  String get meetApproveFailed => 'Hatukuweza kuidhinisha muhtasari huu.';

  @override
  String get meetAlreadyApproved =>
      'Muhtasari huu umeidhinishwa tayari na hauwezi kubadilishwa.';

  @override
  String get meetOpenNote => 'Fungua kwenye Madokezo';

  @override
  String get meetExport => 'Hamisha';

  @override
  String get meetExportFormat => 'Kama';

  @override
  String get meetExportMarkdown => 'Markdown';

  @override
  String get meetExportText => 'Maandishi tu';

  @override
  String get meetIncludeTranscript => 'Jumuisha nakala yote';

  @override
  String get meetIncludeTranscriptWhy =>
      'Imezimwa kwa chaguo-msingi: kuhamisha ni rahisi kutuma mbele, na nakala ina kila kitu kila mtu alisema.';

  @override
  String get meetExportReady => 'Hii ni kumbukumbu ya mkutano.';

  @override
  String get meetExportCopyWhy => 'Bonyeza na ushikilie kuchagua na kunakili.';

  @override
  String get meetExportFailed => 'Hatukuweza kuunda hamisho.';

  @override
  String get meetHeld => 'Ilifanyika';

  @override
  String get meetNothingDrafted =>
      'Hakuna kilichoandikwa kutoka rekodi hii bado.';

  @override
  String get meetRename => 'Badilisha jina';

  @override
  String get meetChangeLanguage => 'Badilisha lugha';

  @override
  String get meetChangeLanguageWhy =>
      'Hii ni anayoambiwa anayenakili mara ijayo. Ibadilishe na unakili tena kama maneno yalirudi vibaya.';

  @override
  String get meetDeleteRecording => 'Futa rekodi';

  @override
  String get meetDeleteWhy =>
      'Mkutano, nakala yake na muhtasari wake vinakwenda kwenye tupio. Sauti inafutwa navyo.';

  @override
  String get appTitle => 'LifePilot Finance';

  @override
  String get appTagline => 'Pesa yako, kwa urahisi';

  @override
  String get actionSave => 'Hifadhi';

  @override
  String get actionCancel => 'Ghairi';

  @override
  String get actionDone => 'Tayari';

  @override
  String get actionRetry => 'Jaribu tena';

  @override
  String get actionClose => 'Funga';

  @override
  String get actionSaveChanges => 'Hifadhi mabadiliko';

  @override
  String get actionConfirm => 'Thibitisha';

  @override
  String get actionGotIt => 'Nimeelewa';

  @override
  String get actionDelete => 'Futa';

  @override
  String get actionEdit => 'Badilisha';

  @override
  String get actionBack => 'Rudi';

  @override
  String get actionContinue => 'Endelea';

  @override
  String get actionClear => 'Ondoa';

  @override
  String get stateLoading => 'Inapakia';

  @override
  String get stateErrorTitle => 'Kitu hakikwenda sawa';

  @override
  String get stateWorking => 'Inafanya kazi';

  @override
  String get chartShowTable => 'Jedwali';

  @override
  String get chartShowChart => 'Chati';

  @override
  String get chartShowTableHint => 'Onyesha takwimu kama jedwali';

  @override
  String get chartShowChartHint => 'Onyesha chati badala ya jedwali';

  @override
  String get searchHint => 'Tafuta';

  @override
  String get searchClear => 'Ondoa utafutaji';

  @override
  String get datePickHint => 'Chagua tarehe';

  @override
  String get currencyLabel => 'Sarafu';

  @override
  String get currencyNameTZS => 'Shilingi ya Tanzania';

  @override
  String get currencyNameKES => 'Shilingi ya Kenya';

  @override
  String get currencyNameUSD => 'Dola ya Marekani';

  @override
  String get currencyNameEUR => 'Yuro';

  @override
  String get currencyNameGBP => 'Pauni ya Uingereza';

  @override
  String get budgetStatusOnTrack => 'Unaendelea vyema';

  @override
  String get budgetStatusCloseToLimit => 'Unakaribia kikomo';

  @override
  String get budgetStatusOverBudget => 'Umezidi kikomo';

  @override
  String get navHome => 'Mwanzo';

  @override
  String get navActivity => 'Miamala';

  @override
  String get navBudgets => 'Bajeti';

  @override
  String get navGoals => 'Malengo';

  @override
  String get navAssistant => 'Msaidizi';

  @override
  String a11yBudgetCard(
    String category,
    String spent,
    String limit,
    int percent,
    String status,
  ) {
    return 'Bajeti ya $category. $spent zimetumika kati ya $limit. Asilimia $percent zimetumika. $status.';
  }

  @override
  String a11yBudgetUsed(String category) {
    return 'Bajeti ya $category iliyotumika';
  }

  @override
  String a11yAmountRemaining(String amount) {
    return '$amount zimesalia.';
  }

  @override
  String a11yAmountOver(String amount) {
    return '$amount zaidi ya kikomo.';
  }

  @override
  String get dateToday => 'Leo';

  @override
  String get dateYesterday => 'Jana';

  @override
  String get dateAny => 'Tarehe yoyote';

  @override
  String dateFrom(String date) {
    return 'Kuanzia $date';
  }

  @override
  String dateUntil(String date) {
    return 'Hadi $date';
  }

  @override
  String get greetingMorning => 'Habari ya asubuhi';

  @override
  String get greetingAfternoon => 'Habari ya mchana';

  @override
  String get greetingEvening => 'Habari ya jioni';

  @override
  String get greetingNameFallback => 'rafiki';

  @override
  String greetingLine(String greeting, String name) {
    return '$greeting, $name';
  }

  @override
  String get dashboardSubtitle => 'Huu ni muhtasari wa fedha zako.';

  @override
  String get periodThisMonth => 'Mwezi huu';

  @override
  String get periodThisYear => 'Mwaka huu';

  @override
  String get periodCustom => 'Maalum';

  @override
  String get periodCustomRange => 'Kipindi maalum';

  @override
  String get navReports => 'Ripoti';

  @override
  String get navNotifications => 'Taarifa';

  @override
  String navNotificationsUnread(int count) {
    return 'Taarifa, $count hazijafunguliwa';
  }

  @override
  String get navProfileAndSettings => 'Wasifu na mipangilio';

  @override
  String get dashNetThisMonth => 'Salio la mwezi huu';

  @override
  String get dashNetThisYear => 'Salio la mwaka huu';

  @override
  String get dashNetThisPeriod => 'Salio la kipindi hiki';

  @override
  String get dashHideAmounts => 'Ficha kiasi';

  @override
  String get dashRevealAmounts => 'Onyesha kiasi';

  @override
  String get dashAmountsHidden => '••••••';

  @override
  String get dashNetCaption => 'Mapato kuondoa matumizi · si salio la akaunti';

  @override
  String get dashMoneyIn => 'Pesa iliyoingia';

  @override
  String get dashMoneyOut => 'Pesa iliyotoka';

  @override
  String get dashSummaryPeriod => 'Kipindi cha muhtasari';

  @override
  String get dashPickPeriod => 'Chagua kipindi';

  @override
  String get dashAddExpense => 'Weka matumizi';

  @override
  String get dashAddIncome => 'Weka mapato';

  @override
  String get dashEmptyTitle => 'Safari yako ya fedha inaanzia hapa.';

  @override
  String get dashEmptyBody =>
      'Weka mapato au matumizi yako ya kwanza ili uone muhtasari wa fedha zako.';

  @override
  String get dashEmptyPrimary => 'Weka matumizi yako ya kwanza';

  @override
  String get dashEmptySecondary => 'Au weka mapato';

  @override
  String get dashRecentTitle => 'Miamala ya karibuni';

  @override
  String get dashViewAll => 'Ona yote';

  @override
  String get dashNothingRecorded => 'Hakuna kilichowekwa bado.';

  @override
  String get dashTrendTitle => 'Mapato na matumizi';

  @override
  String get dashSeriesIncome => 'Mapato';

  @override
  String get dashSeriesSpending => 'Matumizi';

  @override
  String dashTrendSemantics(String period, String income, String spending) {
    return 'Mapato na matumizi kwa $period. Mapato $income, matumizi $spending.';
  }

  @override
  String get dashTablePeriod => 'Kipindi';

  @override
  String get dashTableIn => 'Mapato';

  @override
  String get dashTableOut => 'Matumizi';

  @override
  String get dashBudgetTitle => 'Bajeti';

  @override
  String get dashNoBudgetTitle => 'Hakuna bajeti';

  @override
  String get dashNoBudgetBody =>
      'Weka kikomo cha mwezi na kadi hii itaonyesha kilichosalia.';

  @override
  String get dashMonthlyBudget => 'Bajeti ya mwezi';

  @override
  String dashOfAmount(String amount) {
    return 'kati ya $amount';
  }

  @override
  String dashAmountOver(String amount) {
    return '$amount zaidi ya kikomo';
  }

  @override
  String dashAmountLeft(String amount) {
    return '$amount zimesalia';
  }

  @override
  String budgetPercentUsed(String percent) {
    return 'Asilimia $percent zimetumika';
  }

  @override
  String dashAcrossCategories(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Katika makundi $count',
      one: 'Katika kundi 1',
    );
    return '$_temp0';
  }

  @override
  String a11ySpentOf(String spent, String limit) {
    return '$spent zimetumika kati ya $limit';
  }

  @override
  String a11yAmountIn(String label, String currency) {
    return '$label kwa $currency';
  }

  @override
  String get dashSavingsTitle => 'Malengo ya akiba';

  @override
  String get dashNoGoalsTitle => 'Hakuna malengo bado';

  @override
  String get dashNoGoalsBody =>
      'Taja kitu unachoweka akiba kwa ajili yake na kifuatilie hapa.';

  @override
  String get dashSetAside => 'Zilizowekwa akiba';

  @override
  String dashGoalCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'malengo $count',
      one: 'lengo 1',
    );
    return '$_temp0';
  }

  @override
  String dashOfTarget(String amount) {
    return 'kati ya lengo la $amount';
  }

  @override
  String a11yGoalProgress(String name, String saved, String target) {
    return '$name: $saved zimewekwa kati ya $target';
  }

  @override
  String a11yPercent(String percent) {
    return 'asilimia $percent';
  }

  @override
  String a11yGoalRow(String name, String saved, String target, String status) {
    return '$name, $saved kati ya $target, $status';
  }

  @override
  String a11ySavedOf(String saved, String target) {
    return '$saved zimewekwa kati ya $target';
  }

  @override
  String dashSavedOf(String saved, String target) {
    return '$saved kati ya $target';
  }

  @override
  String get goalTimingDatePassed => 'Tarehe imepita';

  @override
  String get goalTimingTomorrow => 'Kesho';

  @override
  String goalTimingDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'siku $count zimesalia',
      one: 'siku 1 imesalia',
    );
    return '$_temp0';
  }

  @override
  String reportsDayCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'siku $count',
      one: 'siku 1',
    );
    return '$_temp0';
  }

  @override
  String get goalTimingAboutAMonth => 'Mwezi mmoja hivi umesalia';

  @override
  String goalTimingMonths(int count) {
    return 'Miezi $count imesalia';
  }

  @override
  String get goalTimingAboutAYear => 'Mwaka mmoja hivi umesalia';

  @override
  String goalTimingYears(int count) {
    return 'Miaka $count imesalia';
  }

  @override
  String goalTimingTarget(String month) {
    return 'Lengo: $month';
  }

  @override
  String goalTimingStarted(String month) {
    return 'Ilianza $month';
  }

  @override
  String get categoryFood => 'Chakula';

  @override
  String get categoryMore => 'Zaidi';

  @override
  String get categoryAllTitle => 'Makundi yote';

  @override
  String get categoriesTitle => 'Makundi yangu';

  @override
  String get categoriesAdd => 'Ongeza kundi';

  @override
  String get categoriesRemove => 'Ondoa';

  @override
  String get categoriesName => 'Jina';

  @override
  String get categoriesNameHint => 'Shule, Mradi, Kilimo';

  @override
  String get categoriesWhy =>
      'Makundi yako yanaonekana kwenye kila chaguo, pamoja na yale LifePilot inaleta.';

  @override
  String get categoriesEmptyTitle => 'Hakuna makundi yako';

  @override
  String get categoriesEmptyBody =>
      'LifePilot inaleta thelathini na tano. Ongeza yako kwa kitu ambacho hayajakihusisha.';

  @override
  String get categoriesMoveTitle => 'Hamisha kumbukumbu hizi';

  @override
  String categoriesRemoved(String label) {
    return '$label limeondolewa';
  }

  @override
  String categoriesRefiled(int count, String label) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Kumbukumbu $count zimehamishwa, na $label limeondolewa',
      one: 'Kumbukumbu 1 imehamishwa, na $label limeondolewa',
    );
    return '$_temp0';
  }

  @override
  String get categoryClothing => 'Mavazi';

  @override
  String get categorySubscriptions => 'Usajili';

  @override
  String get categoryTravel => 'Safari';

  @override
  String get categoryUtilities => 'Umeme na maji';

  @override
  String get categoryInternet => 'Intaneti';

  @override
  String get categoryHousehold => 'Matengenezo';

  @override
  String get categoryFamily => 'Familia';

  @override
  String get categoryReligious => 'Michango';

  @override
  String get categoryLoans => 'Mikopo';

  @override
  String get categoryInsurance => 'Bima';

  @override
  String get categoryTaxes => 'Kodi ya serikali';

  @override
  String get categoryTrade => 'Gharama za biashara';

  @override
  String get categoryCommission => 'Kamisheni';

  @override
  String get categoryRental => 'Kodi ya pango';

  @override
  String get categoryAgriculture => 'Kilimo';

  @override
  String get categoryDividends => 'Gawio';

  @override
  String get categoryPension => 'Pensheni';

  @override
  String get categoryAllowance => 'Posho';

  @override
  String get categoryRefund => 'Marejesho';

  @override
  String get categoryTransport => 'Usafiri';

  @override
  String get categoryShopping => 'Manunuzi';

  @override
  String get categoryHousing => 'Nyumba';

  @override
  String get categoryBills => 'Bili';

  @override
  String get categoryHealth => 'Afya';

  @override
  String get categoryEducation => 'Elimu';

  @override
  String get categoryEntertainment => 'Burudani';

  @override
  String get categorySalary => 'Mshahara';

  @override
  String get categoryBusiness => 'Biashara';

  @override
  String get categoryFreelance => 'Kazi za kujitegemea';

  @override
  String get categoryInvestment => 'Uwekezaji';

  @override
  String get categoryGift => 'Zawadi';

  @override
  String get categorySavings => 'Akiba';

  @override
  String get categoryOther => 'Nyingine';

  @override
  String get typeIncome => 'Mapato';

  @override
  String get typeExpense => 'Matumizi';

  @override
  String get txnTitle => 'Miamala';

  @override
  String get txnOne => 'Muamala';

  @override
  String get txnFilter => 'Chuja';

  @override
  String txnFilterActive(int count) {
    return 'Chuja (vichujio $count)';
  }

  @override
  String get txnAdd => 'Ongeza muamala';

  @override
  String get txnSearchHint => 'Tafuta maelezo au kundi';

  @override
  String get txnIncomes => 'Mapato';

  @override
  String get txnExpenses => 'Matumizi';

  @override
  String get txnEmptyTitle => 'Hakuna miamala bado';

  @override
  String get txnEmptyBody =>
      'Weka unachotumia na unachopata, na historia yako itaanza kujengeka hapa.';

  @override
  String get txnEmptyAction => 'Weka wa kwanza';

  @override
  String get txnNoMatchTitle => 'Hakuna kinacholingana';

  @override
  String get txnNoMatchBody =>
      'Hakuna muamala unaolingana na unachotafuta. Jaribu maneno mengine, au panua vichujio.';

  @override
  String get txnClearSearch => 'Ondoa utafutaji';

  @override
  String get txnClearFilters => 'Ondoa vichujio';

  @override
  String txnMixedCurrencies(String currency, String others) {
    return 'Jumla ni za $currency. Pia zipo: $others — sarafu hazijumlishwi pamoja.';
  }

  @override
  String get txnDemoNotice =>
      'Data ya majaribio: kumbukumbu hizi zimetungwa na zimehifadhiwa kwenye simu hii. Hakuna pesa yako hapa.';

  @override
  String get txnCategory => 'Kundi';

  @override
  String get txnDescription => 'Maelezo';

  @override
  String get txnDate => 'Tarehe';

  @override
  String get txnReference => 'Kumbukumbu';

  @override
  String get txnNone => 'Hakuna';

  @override
  String get txnDeleteTitle => 'Futa muamala huu?';

  @override
  String get txnDeleted => 'Muamala umefutwa';

  @override
  String get txnSaved => 'Muamala umehifadhiwa';

  @override
  String get txnUpdated => 'Muamala umebadilishwa';

  @override
  String get txnFilterSheetTitle => 'Chuja miamala';

  @override
  String get txnFilterType => 'Aina';

  @override
  String get txnFilterAll => 'Zote';

  @override
  String get txnFilterCategories => 'Makundi';

  @override
  String get txnFilterDateRange => 'Kipindi';

  @override
  String get txnFilterClearAll => 'Ondoa vichujio vyote';

  @override
  String get txnFilterNote =>
      'Vichujio hubadilisha orodha na jumla zilizo juu yake.';

  @override
  String get txnFilterByDate => 'Chuja kwa tarehe';

  @override
  String get txnStripOut => 'Zilizotoka';

  @override
  String get txnStripNet => 'Salio';

  @override
  String txnStripCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'miamala $count',
      one: 'muamala 1',
    );
    return '$_temp0';
  }

  @override
  String get txnEditTitle => 'Badilisha muamala';

  @override
  String get txnNewTitle => 'Muamala mpya';

  @override
  String get txnOpening => 'Inafungua muamala';

  @override
  String get txnGoneTitle => 'Muamala huo haupo';

  @override
  String get txnGoneBody =>
      'Inawezekana ulifutwa. Rudi kuona orodha yako ya sasa.';

  @override
  String get txnGoneAction => 'Rudi kwa miamala';

  @override
  String get txnAmount => 'Kiasi';

  @override
  String get txnAmountHelperIn => 'Kiasi kilichoingia';

  @override
  String get txnAmountHelperOut => 'Kiasi kilichotoka';

  @override
  String get txnDescriptionHintIn => 'Mshahara, mauzo, zawadi';

  @override
  String get txnDescriptionHintOut => 'Chakula, nauli, muda wa maongezi';

  @override
  String get txnDescriptionHelper => 'Si lazima. Hukusaidia kuupata baadaye.';

  @override
  String get txnSayItInstead => 'Sema kwa sauti';

  @override
  String get txnDeviceOnlyNotice =>
      'Imehifadhiwa kwenye simu hii tu. Hakuna kinachotumwa mahali pengine kwa sasa.';

  @override
  String get txnSaveNew => 'Hifadhi muamala';

  @override
  String get validateAmountRequired => 'Weka kiasi';

  @override
  String get validateAmountPositive => 'Weka kiasi kikubwa kuliko sifuri';

  @override
  String get validateAmountTooLarge =>
      'Kiasi hicho kinaonekana kikubwa mno — angalia tarakimu';

  @override
  String get validateCategoryRequired => 'Chagua kundi';

  @override
  String get validateDateRequired => 'Chagua tarehe';

  @override
  String get validateDateNotFuture => 'Chagua leo au siku iliyopita';

  @override
  String validateTooLong(int max) {
    return 'Tumia herufi chini ya $max';
  }

  @override
  String txnFiltersApplied(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'vichujio $count vimetumika',
      one: 'kichujio 1 kimetumika',
    );
    return '$_temp0';
  }

  @override
  String txnDeleteBodyNamed(String summary) {
    return 'Muamala huu utaondolewa katika historia yako ya miamala. $summary';
  }

  @override
  String get budgetsTitle => 'Bajeti';

  @override
  String get budgetCreate => 'Tengeneza bajeti';

  @override
  String get budgetNewTitle => 'Bajeti mpya';

  @override
  String get budgetEditTitle => 'Badilisha bajeti';

  @override
  String get budgetOpening => 'Inafungua bajeti';

  @override
  String get budgetGoneTitle => 'Bajeti hiyo haipo';

  @override
  String get budgetGoneBody =>
      'Inawezekana ilifutwa. Rudi kuona orodha yako ya sasa.';

  @override
  String get budgetGoneAction => 'Rudi kwa bajeti';

  @override
  String get budgetByCategory => 'Kwa makundi';

  @override
  String get budgetAttentionFirst => 'Zinazohitaji uangalizi kwanza';

  @override
  String get budgetNoCategoryTitle => 'Hakuna bajeti za makundi bado';

  @override
  String get budgetNoCategoryBody =>
      'Weka kikomo kwa vitu unavyotumia zaidi, na orodha hii itaonyesha hali ya kila kimoja.';

  @override
  String get budgetAddCategory => 'Ongeza bajeti ya kundi';

  @override
  String get budgetNoOverallTitle => 'Hakuna bajeti ya jumla';

  @override
  String get budgetNoOverallBody =>
      'Weka kikomo kimoja cha mwezi wote ili uone kwa haraka kilichosalia.';

  @override
  String get budgetSetMonthly => 'Weka bajeti ya mwezi';

  @override
  String get budgetEmptyTitle => 'Anza kupanga matumizi yako.';

  @override
  String get budgetEmptyCurrent =>
      'Tengeneza bajeti ili uone pesa yako inatumikaje.';

  @override
  String get budgetEmptyPast =>
      'Hakuna bajeti zilizowekwa kwa mwezi huu. Nenda mbele hadi mwezi huu ili kupanga.';

  @override
  String get budgetAmount => 'Kiasi cha bajeti';

  @override
  String get budgetAmountHelperOverall =>
      'Kiasi kikubwa unachopanga kutumia mwezi wote';

  @override
  String get budgetAmountHelperCategory =>
      'Kiasi kikubwa unachopanga kutumia katika kundi hili';

  @override
  String get budgetNote => 'Maelezo';

  @override
  String get budgetNoteHint => 'Kodi na gharama za huduma';

  @override
  String get budgetNoteHelper => 'Si lazima.';

  @override
  String get budgetCreated => 'Bajeti imetengenezwa';

  @override
  String get budgetUpdated => 'Bajeti imebadilishwa';

  @override
  String get budgetCoversQuestion => 'Hii inahusu nini?';

  @override
  String get budgetWholeMonth => 'Mwezi wote';

  @override
  String get budgetOneCategory => 'Kundi moja';

  @override
  String get budgetPeriod => 'Kipindi';

  @override
  String get budgetMonthly => 'Kila mwezi';

  @override
  String get budgetOverBy => 'Zaidi kwa';

  @override
  String get budgetLeftToSpend => 'Zilizosalia kutumia';

  @override
  String get budgetRemaining => 'Zilizosalia';

  @override
  String get budgetBudgeted => 'Zilizopangwa';

  @override
  String get budgetSpent => 'Zilizotumika';

  @override
  String get budgetUsed => 'Zimetumika';

  @override
  String get budgetType => 'Aina';

  @override
  String get budgetOverall => 'Jumla';

  @override
  String get budgetNoSpendingYet => 'Hakuna matumizi bado';

  @override
  String budgetSeeTransactions(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Ona miamala $count',
      one: 'Ona muamala 1',
    );
    return '$_temp0';
  }

  @override
  String get budgetDeleteTitle => 'Futa bajeti hii?';

  @override
  String budgetDeleteBody(String amount, String name, String month) {
    return 'Bajeti ya $amount kwa $name ya $month itaondolewa. Miamala yako haitaguswa.';
  }

  @override
  String get budgetDeleted => 'Bajeti imefutwa';

  @override
  String get budgetPreviousMonth => 'Mwezi uliopita';

  @override
  String get budgetNextMonth => 'Mwezi ujao';

  @override
  String get budgetKindOverallLabel => 'Bajeti ya jumla ya mwezi';

  @override
  String get budgetKindCategoryLabel => 'Bajeti ya kundi';

  @override
  String get budgetNameOverall => 'Bajeti ya jumla';

  @override
  String get budgetNameFallback => 'Bajeti';

  @override
  String get budgetStatusApproaching => 'Inakaribia kikomo';

  @override
  String get budgetStatusNearLimit => 'Karibu na kikomo';

  @override
  String get budgetStatusOnTrackWhy =>
      'Matumizi yako ni ndani ya mpango wa mwezi huu.';

  @override
  String get budgetStatusApproachingWhy =>
      'Bajeti hii bado ipo kwa sehemu kubwa, lakini inatumika haraka.';

  @override
  String get budgetStatusNearLimitWhy =>
      'Karibu bajeti yote imetumika. Kilichosalia hakitatosha sana.';

  @override
  String get budgetStatusOverWhy =>
      'Matumizi yamepita kikomo kilichowekwa kwa mwezi huu.';

  @override
  String get budgetDuplicateOverall =>
      'Mwezi huu una bajeti ya jumla tayari. Badilisha ile badala yake.';

  @override
  String budgetDuplicateCategory(String category) {
    return '$category ina bajeti mwezi huu tayari. Badilisha ile badala yake.';
  }

  @override
  String a11yBudgetRow(String name, String spent, String limit, String status) {
    return '$name, $spent kati ya $limit, $status';
  }

  @override
  String get budgetThisMonth => 'mwezi huu';

  @override
  String budgetUnbudgeted(String amount) {
    return '$amount zilitumika kwa vitu visivyo na bajeti.';
  }

  @override
  String get voiceTitle => 'Sema';

  @override
  String get voicePrompt => 'Ulitumia au ulipata nini?';

  @override
  String get voiceTapToStart => 'Gusa kuanza';

  @override
  String get voiceTapToStop => 'Gusa kusimamisha ukimaliza';

  @override
  String get voiceEnterManually => 'Weka muamala kwa kuandika';

  @override
  String voiceRecordingLabel(String elapsed) {
    return 'Inarekodi, $elapsed';
  }

  @override
  String get voiceStopAndContinue => 'Simamisha na endelea';

  @override
  String get voicePreparingMic => 'Inatayarisha kipaza sauti…';

  @override
  String get voiceStartRecording => 'Anza kurekodi';

  @override
  String get voiceStopRecording => 'Simamisha kurekodi';

  @override
  String get voiceNeedsMicTitle => 'LifePilot inahitaji kipaza sauti';

  @override
  String get voiceNeedsMicBody =>
      'Ili kuweka muamala kwa kusema, programu inahitaji ruhusa ya kutumia kipaza sauti. Hakuna kinachorekodiwa hadi ugonge kitufe, na sauti haihifadhiwi.';

  @override
  String get voiceMicBlockedTitle => 'Ruhusa ya kipaza sauti imezimwa';

  @override
  String get voiceMicBlockedBody =>
      'Android imewekwa kukataa programu hii kipaza sauti. Unaweza kuiwasha tena katika Mipangilio — au andika muamala badala yake.';

  @override
  String get voiceNoRecogniserTitle => 'Simu hii haiwezi kutambua sauti';

  @override
  String get voiceNoRecogniserBody =>
      'Hakuna kitambua sauti kilichowekwa, hivyo LifePilot haiwezi kusikiliza kwenye kifaa hiki. Kuandika muamala hufanya kazi vilevile.';

  @override
  String get voiceLanguageMissingTitle => 'Lugha hiyo haipo kwenye simu';

  @override
  String get voiceLanguageMissingNone =>
      'Simu hii haina lugha ya sauti ambayo LifePilot inaweza kutumia. Unaweza kuandika muamala badala yake.';

  @override
  String voiceLanguageMissingSome(String wanted, String available) {
    return 'Simu hii haiwezi kusikia $wanted. Inaweza kusikia $available — au unaweza kuandika muamala badala yake.';
  }

  @override
  String get voiceUnavailableTitle => 'Huduma ya sauti haipatikani';

  @override
  String get voiceUnavailableBody => 'Unaweza kuandika muamala badala yake.';

  @override
  String get voiceAllowMic => 'Ruhusu kipaza sauti';

  @override
  String get voiceOpenSettings => 'Fungua Mipangilio';

  @override
  String voiceSpeakInstead(String language) {
    return 'Sema $language badala yake';
  }

  @override
  String get voiceUnderstanding => 'Inaelewa muamala wako…';

  @override
  String get voiceWhatYouSaid => 'Ulichosema';

  @override
  String get voiceEditHelper =>
      'Sahihisha neno tulilokosea na tutalisoma tena.';

  @override
  String get voiceDiscard => 'Tupa';

  @override
  String get voiceUseThis => 'Tumia hii';

  @override
  String get voiceEditText => 'Badilisha maandishi';

  @override
  String get voiceNothingSavedYet =>
      'Hakuna kilichohifadhiwa bado. Skrini inayofuata itaonyesha tuliloelewa, ili uhakiki.';

  @override
  String get voiceWhatWeHeard => 'Tuliyosikia';

  @override
  String get voiceYourCorrection => 'Marekebisho yako';

  @override
  String get voiceTrySaying => 'Jaribu kusema';

  @override
  String get voiceNotHeard => 'Hatukusikia';

  @override
  String a11yVoiceNeedsReview(String label, String question) {
    return '$label, inahitaji kukaguliwa. $question';
  }

  @override
  String a11yVoiceField(String label, String value) {
    return '$label, $value';
  }

  @override
  String get voiceReviewNote =>
      'Tafadhali hakiki muamala wako kabla ya kuhifadhi. Haya ni mapendekezo kutoka uliyosema.';

  @override
  String get voiceMoney => 'Pesa';

  @override
  String get voiceMoneyIn => 'Imeingia';

  @override
  String get voiceMoneyOut => 'Imetoka';

  @override
  String get voiceBackToTranscript => 'Rudi kwa uliyosema';

  @override
  String get voiceConfirmAndSave => 'Thibitisha na hifadhi';

  @override
  String get voiceAddMissing => 'Ongeza taarifa zilizopungua';

  @override
  String get voiceEditDetails => 'Badilisha taarifa';

  @override
  String get voiceNotCaughtTitle => 'Hatukuelewa hilo';

  @override
  String get voiceNotCaughtBody =>
      'Tafadhali jaribu tena, au weka muamala mwenyewe.';

  @override
  String get voiceFieldType => 'Pesa imeingia au imetoka';

  @override
  String get voiceQuestionType =>
      'Hatukuweza kujua kama ni pesa iliyoingia au iliyotoka. Tafadhali chagua.';

  @override
  String get voiceQuestionAmount =>
      'Hatukuweza kubaini kiasi kwa uhakika. Tafadhali kiweke.';

  @override
  String get voiceQuestionCategory =>
      'Hatukuweza kubaini kundi la hii. Tafadhali chagua moja.';

  @override
  String get voiceQuestionDate =>
      'Hatukuweza kujua siku uliyomaanisha. Tafadhali angalia tarehe.';

  @override
  String get voiceQuestionCurrency => 'Tafadhali angalia sarafu uliyomaanisha.';

  @override
  String get voiceQuestionDescription => 'Ongeza maelezo kama inahitaji.';

  @override
  String get voiceQuestionName => 'Tafadhali angalia jina la lengo hili.';

  @override
  String get voiceQuestionTarget =>
      'Hatukuweza kubaini kwa uhakika kiasi unachokilenga. Tafadhali kiweke.';

  @override
  String get voiceQuestionDeadline =>
      'Hatukuweza kujua unataka hili lifikiwe lini. Tafadhali angalia tarehe.';

  @override
  String get voiceQuestionMonth =>
      'Tafadhali angalia bajeti hii ni ya mwezi upi.';

  @override
  String get voiceBudgetTitle => 'Sema bajeti';

  @override
  String get voiceBudgetPrompt => 'Unataka kuweka kikomo kwa nini?';

  @override
  String get voiceBudgetPromptHint =>
      'Sema kundi na kiasi. Tutakusaidia kupanga.';

  @override
  String get voiceBudgetReviewNote =>
      'Tafadhali kagua bajeti hii kabla ya kuhifadhi. Haya ni mapendekezo kutokana na uliyosema.';

  @override
  String get voiceGoalTitle => 'Sema lengo';

  @override
  String get voiceGoalPrompt => 'Unawekea akiba kwa ajili ya nini?';

  @override
  String get voiceGoalPromptHint =>
      'Sema ni kwa ajili ya nini na kiasi gani. Tarehe si lazima.';

  @override
  String get voiceGoalReviewNote =>
      'Tafadhali kagua lengo hili kabla ya kuhifadhi. Haya ni mapendekezo kutokana na uliyosema.';

  @override
  String get voiceBudgetKindLabel => 'Inahusu';

  @override
  String get voiceBudgetStandingNote =>
      'Ulisema kila mwezi. Programu hii huweka bajeti moja kwa mwezi, kwa hiyo tutaiweka kwa mwezi ulioonyeshwa.';

  @override
  String get voiceNoDeadline => 'Hakuna tarehe — utakapoweza';

  @override
  String get voiceSayItInstead => 'Sema badala yake';

  @override
  String get voiceNamePlacedHint =>
      'Tumechukua jina hili kutokana na uliyosema. Hakikisha linasomeka unavyotaka.';

  @override
  String get voiceLangAutomatic => 'Otomatiki';

  @override
  String get voiceLangHintAutomatic =>
      'Tutajua lugha uliyotumia. Kuchanganya lugha mbili ni sawa.';

  @override
  String get voiceLangHintEnglish =>
      'Sema kwa Kiingereza, kama unavyozungumza na rafiki.';

  @override
  String get voiceListening => 'Ninasikiliza…';

  @override
  String get reportsTitle => 'Ripoti';

  @override
  String get reportAnnualTitle => 'Ripoti ya mwaka';

  @override
  String get reportCompareYears => 'Linganisha miaka';

  @override
  String get reportStillRunning => 'bado inaendelea';

  @override
  String reportNothingInYear(int year) {
    return 'Hakuna kilichowekwa mwaka $year';
  }

  @override
  String get reportNothingInYearBody =>
      'Rudi kwa mwaka ulio na kumbukumbu, au weka miamala kwa huu.';

  @override
  String reportYearInProgress(int year) {
    return 'Mwaka $year bado unaendelea. Wastani hapa ni wa miezi iliyopita, si kumi na miwili.';
  }

  @override
  String reportPeriodInProgress(String period) {
    return '$period bado inaendelea, hivyo takwimu hizi ni hadi leo tu.';
  }

  @override
  String get reportMonthByMonth => 'Mwezi kwa mwezi';

  @override
  String reportYearByMonth(int year) {
    return '$year, kwa mwezi';
  }

  @override
  String get reportTableHint =>
      'Fungua jedwali kuona kila mwezi, na gusa mmoja kuona ripoti yake.';

  @override
  String reportWhereItWentInYear(int year) {
    return 'Zilienda wapi mwaka $year';
  }

  @override
  String get reportCompareWithYear => 'Linganisha na mwaka mwingine';

  @override
  String get reportPeriodPicker => 'Kipindi cha ripoti';

  @override
  String get reportWhereItWent => 'Zilienda wapi';

  @override
  String get reportWhereItWentHint =>
      'Gusa kundi kuona miamala iliyo nyuma yake';

  @override
  String reportNothingInPeriod(String period) {
    return 'Hakuna chochote katika $period';
  }

  @override
  String get reportNothingInPeriodBody =>
      'Hakuna miamala iliyowekwa katika kipindi hiki. Rudi kipindi kilichopita, au chagua kipindi kipana.';

  @override
  String get reportBucketDay => 'siku hiyo';

  @override
  String get reportBucketDayByDay => 'siku kwa siku';

  @override
  String get reportBucketWeekByWeek => 'wiki kwa wiki';

  @override
  String get reportBucketMonthByMonth => 'mwezi kwa mwezi';

  @override
  String get reportBucketRange => 'katika kipindi chote';

  @override
  String get reportKindDay => 'Siku';

  @override
  String get reportKindWeek => 'Wiki';

  @override
  String get reportKindMonth => 'Mwezi';

  @override
  String get reportKindYear => 'Mwaka';

  @override
  String get reportNetMovement => 'Mwenendo wa salio';

  @override
  String get reportPreviousPeriod => 'Kipindi kilichopita';

  @override
  String get reportNextPeriod => 'Kipindi kijacho';

  @override
  String get reportNoSpending => 'Hakuna matumizi katika kipindi hiki.';

  @override
  String get reportNoTrendForOneDay =>
      'Siku moja haina mwenendo wa kuonyesha. Chagua wiki au zaidi.';

  @override
  String get reportNothingRecordedHere =>
      'Hakuna kilichowekwa katika kipindi hiki.';

  @override
  String reportTrendSemantics(String buckets) {
    return 'Mapato na matumizi katika $buckets.';
  }

  @override
  String a11yCategorySlice(String name, String amount, int percent, int rank) {
    return '$name, $amount, asilimia $percent ya matumizi, nafasi ya $rank';
  }

  @override
  String reportSliceMeta(int percent, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'miamala $count',
      one: 'muamala 1',
    );
    return '$percent% · $_temp0';
  }

  @override
  String get metricTransactions => 'Miamala';

  @override
  String get metricInThisPeriod => 'katika kipindi hiki';

  @override
  String get metricAverageMonth => 'Wastani wa mwezi';

  @override
  String get metricAverageDay => 'Wastani wa siku';

  @override
  String get metricSpending => 'matumizi';

  @override
  String get metricIncome => 'mapato';

  @override
  String get metricBiggestCategory => 'Kundi kubwa zaidi';

  @override
  String get metricBiggestMonth => 'Mwezi mkubwa zaidi';

  @override
  String metricShareOfSpending(int percent) {
    return 'asilimia $percent ya matumizi';
  }

  @override
  String get compareNotEnoughTitle => 'Historia haitoshi bado';

  @override
  String get compareNotEnoughBody =>
      'Ulinganisho unahitaji kumbukumbu za miaka miwili tofauti. Rudi ukishazipata.';

  @override
  String get compareLookingAtHistory => 'Inapitia historia yako';

  @override
  String get compareEarlier => 'Mwaka wa awali';

  @override
  String get compareLater => 'Mwaka wa baadaye';

  @override
  String get compareComparing => 'Inalinganisha';

  @override
  String get comparePickTwo => 'Chagua miaka miwili tofauti kuona ulinganisho.';

  @override
  String get compareUnequalNote =>
      'Mmoja wa miaka hii haujakamilika, hivyo asilimia zilizo chini zinalinganisha vipindi visivyo sawa. Zichukulie kama mwelekeo, si kipimo.';

  @override
  String get compareByCategory => 'Kwa makundi';

  @override
  String get compareNoChange => 'Hakuna mabadiliko';

  @override
  String get compareNew => 'Mpya';

  @override
  String get compareSame => 'Sawa';

  @override
  String get goalsTitle => 'Malengo';

  @override
  String get goalOne => 'Lengo';

  @override
  String get goalCreate => 'Tengeneza lengo';

  @override
  String get goalNewTitle => 'Lengo jipya';

  @override
  String get goalEditTitle => 'Badilisha lengo';

  @override
  String get goalGoneTitle => 'Lengo hilo halipo';

  @override
  String get goalGoneBody =>
      'Inawezekana lilifutwa. Rudi kuona orodha yako ya sasa.';

  @override
  String get goalGoneAction => 'Rudi kwa malengo';

  @override
  String get goalOpening => 'Inafungua lengo';

  @override
  String get goalSaved => 'Zilizowekwa';

  @override
  String get goalSavedSoFar => 'Zilizowekwa hadi sasa';

  @override
  String get goalTarget => 'Lengo';

  @override
  String get goalRemaining => 'Zilizosalia';

  @override
  String get goalPutIn => 'Zilizoingizwa';

  @override
  String get goalTakenOut => 'Zilizotolewa';

  @override
  String get goalTargetDate => 'Tarehe ya lengo';

  @override
  String get goalNoDateSet => 'Hakuna tarehe';

  @override
  String get goalTimeLeft => 'Muda uliosalia';

  @override
  String get goalStarted => 'Lilianza';

  @override
  String get goalNote => 'Maelezo';

  @override
  String get goalHistory => 'Historia';

  @override
  String assistantQuestionCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'maswali $count',
      one: 'swali 1',
    );
    return '$_temp0';
  }

  @override
  String goalMovementCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'miamala $count',
      one: 'muamala 1',
    );
    return '$_temp0';
  }

  @override
  String get goalNoHistoryTitle => 'Hakuna kilichowekwa bado';

  @override
  String get goalNoHistoryBody =>
      'Weka unachoweka akiba na kitaonekana hapa, kipya kwanza.';

  @override
  String get goalAddMoney => 'Ongeza pesa';

  @override
  String get goalTakeOut => 'Toa';

  @override
  String get goalTakeMoneyOut => 'Toa pesa';

  @override
  String get goalDeleteTitle => 'Futa lengo hili?';

  @override
  String goalDeleteBodyWithHistory(String name, int count, String amount) {
    return '$name na miamala $count iliyorekodiwa yataondolewa. $amount zilizowekwa si akaunti halisi, hivyo hakuna pesa inayohama.';
  }

  @override
  String goalDeleteBody(String name) {
    return '$name litaondolewa kwenye malengo yako.';
  }

  @override
  String get goalDeleted => 'Lengo limefutwa';

  @override
  String goalTargetReachedNote(String amount) {
    return 'Lengo limefikiwa. Uliweka $amount kwa hili.';
  }

  @override
  String get goalTargetReached => 'Lengo limefikiwa';

  @override
  String goalAmountToGo(String amount) {
    return '$amount zimesalia';
  }

  @override
  String goalAmountAvailable(String amount) {
    return '$amount zinapatikana';
  }

  @override
  String goalSavedOfTarget(String saved, String target) {
    return '$saved kati ya $target zimewekwa';
  }

  @override
  String get goalComplete => 'Limekamilika';

  @override
  String get goalCreated => 'Lengo limetengenezwa';

  @override
  String get goalUpdated => 'Lengo limebadilishwa';

  @override
  String get goalName => 'Jina la lengo';

  @override
  String get goalNameHint => 'Akiba ya dharura';

  @override
  String get goalTargetAmount => 'Kiasi cha lengo';

  @override
  String get goalTargetHelper => 'Kiasi unachotaka kuwa umeweka akiba';

  @override
  String get goalAlreadySaved => 'Nimeshaweka';

  @override
  String get goalAlreadySavedHelper =>
      'Si lazima. Ulichokwisha kuweka akiba kwa hili.';

  @override
  String get goalOptional => 'Si lazima';

  @override
  String get goalClearDate => 'Ondoa tarehe';

  @override
  String get goalNoteHint => 'Miezi mitatu ya mahitaji muhimu';

  @override
  String get goalCompletionWarning =>
      'Umeshaweka kiasi hiki. Kuhifadhi lengo hili kutalifanya likamilike. Historia yako inabaki.';

  @override
  String goalAddedTo(String name) {
    return 'Imeongezwa kwa $name';
  }

  @override
  String goalTakenOutOf(String name) {
    return 'Imetolewa kutoka $name';
  }

  @override
  String get goalAmountToAdd => 'Kiasi cha kuongeza';

  @override
  String get goalAmountToTakeOut => 'Kiasi cha kutoa';

  @override
  String get goalAddHelper => 'Pesa uliyoweka akiba kwa lengo hili';

  @override
  String get goalTakeOutHelper => 'Haiwezi kuzidi kilichopo kwenye lengo hili';

  @override
  String get goalAddNoteHint => 'Siku ya mshahara';

  @override
  String get goalTakeOutNoteHint => 'Matengenezo ya dharura';

  @override
  String get goalWithdrawalNote =>
      'Kutoa pesa hupunguza kilichopo kwenye lengo hili. Muamala unabaki kwenye historia, hivyo lengo linaonyesha kilichotokea.';

  @override
  String get goalAddToGoal => 'Ongeza kwenye lengo';

  @override
  String get goalsSavingToward => 'Unaweka akiba kwa';

  @override
  String get goalsClosestFirst => 'Yaliyo karibu kukamilika kwanza';

  @override
  String get goalsNoneInProgressTitle => 'Hakuna linaloendelea';

  @override
  String get goalsAllDoneBody =>
      'Kila lengo ulilowekea limefikiwa. Anza lingine ukiwa tayari.';

  @override
  String get goalsNoneBody => 'Tengeneza lengo ili uanze kuweka pesa akiba.';

  @override
  String get goalsReached => 'Yaliyofikiwa';

  @override
  String goalsFinishedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Malengo $count uliyokamilisha',
      one: 'Lengo 1 ulilokamilisha',
    );
    return '$_temp0';
  }

  @override
  String get goalsEmptyTitle => 'Hakuna malengo ya akiba bado.';

  @override
  String get goalsEmptyBody =>
      'Anza kuweka akiba kwa kitu kinachokuhusu. Weka lengo, weka pesa pembeni unapoweza, na uone zinavyoongezeka.';

  @override
  String goalsOfTargetAcross(String amount) {
    return 'kati ya $amount katika malengo yanayoendelea';
  }

  @override
  String goalsPercentToward(String percent) {
    return 'Asilimia $percent ya lengo lako lote';
  }

  @override
  String get goalPicture => 'Picha';

  @override
  String get movementContribution => 'Mchango';

  @override
  String get movementWithdrawal => 'Utoaji';

  @override
  String get goalIconSavings => 'Akiba';

  @override
  String get goalIconEducation => 'Elimu';

  @override
  String get goalIconTravel => 'Safari';

  @override
  String get goalIconHome => 'Nyumba';

  @override
  String get goalIconVehicle => 'Gari';

  @override
  String get goalIconBusiness => 'Biashara';

  @override
  String get goalIconDevice => 'Kifaa';

  @override
  String get validateGoalName => 'Lipe lengo hili jina';

  @override
  String validateGoalNameLong(int max) {
    return 'Jina liwe chini ya herufi $max';
  }

  @override
  String get validateTargetRequired => 'Weka kiasi cha lengo';

  @override
  String get validateMoreThanTarget => 'Hiyo ni zaidi ya lengo';

  @override
  String get validateDateFuture => 'Chagua tarehe ijayo';

  @override
  String get validateDateTooFar =>
      'Hiyo ni mbali zaidi ya programu hii inapanga';

  @override
  String get validateGoalEmpty => 'Hakuna kitu katika lengo hili cha kutoa';

  @override
  String get validateMoreThanGoalHolds =>
      'Hiyo ni zaidi ya kilichopo kwenye lengo hili';

  @override
  String get validateDateTodayOrPast => 'Chagua leo au tarehe iliyopita';

  @override
  String get noticeInboxEmptyTitle => 'Hakuna cha kusoma';

  @override
  String get noticeInboxEmptyBody =>
      'Bajeti ikikaribia kikomo, lengo la akiba likifika hatua muhimu au muda wa hati ukikaribia kuisha, kitaonekana hapa.';

  @override
  String get noticeMarkAllRead => 'Soma zote';

  @override
  String get noticeSettingsTooltip => 'Mipangilio ya taarifa';

  @override
  String get noticeDismiss => 'Ondoa';

  @override
  String get noticeAllTitle => 'Taarifa zote';

  @override
  String get noticeAllSubtitle => 'Kitufe kimoja kwa kila kitu kilicho chini.';

  @override
  String noticeOnCount(int on, int total) {
    return '$on kati ya $total zimewashwa';
  }

  @override
  String get noticeAllOff => 'Zimezimwa — hakuna kitakachotumwa';

  @override
  String get noticeGroupMoney => 'Pesa yako';

  @override
  String get noticeGroupMoneySubtitle =>
      'Mambo yanayohitaji hatua kutoka kwako.';

  @override
  String get noticeGroupReminders => 'Vikumbusho';

  @override
  String get noticeGroupRemindersSubtitle =>
      'Vikumbusho ulivyoomba, kwa wakati unaochagua.';

  @override
  String get noticeGroupSummaries => 'Muhtasari';

  @override
  String get noticeGroupSummariesSubtitle => 'Mrejesho, mwezi ukiisha.';

  @override
  String get noticeWhen => 'Wakati';

  @override
  String get noticeTime => 'Saa';

  @override
  String get noticeDays => 'Siku';

  @override
  String get noticeEveryDay => 'Kila siku';

  @override
  String get noticeWhichDays => 'Siku zipi';

  @override
  String get noticeWhichDaysHint => 'Usichague yoyote kwa kila siku.';

  @override
  String get noticePrivacy => 'Faragha';

  @override
  String get noticePrivacySubtitle =>
      'Kinachoonekana kwenye taarifa kabla ya kufungua simu.';

  @override
  String get noticeHideAmounts => 'Ficha viwango';

  @override
  String get noticeHideAmountsOn => '“Taarifa ya bajeti yako ipo tayari.”';

  @override
  String get noticeHideAmountsOff =>
      '“Umetumia asilimia 90 ya bajeti yako ya Chakula.”';

  @override
  String get noticeChannelBudgetAlerts => 'Taarifa za bajeti';

  @override
  String get noticeChannelBudgetAlertsWhy =>
      'Bajeti ikikaribia kikomo chake, au ikipita.';

  @override
  String get noticeChannelSavingsMilestones => 'Hatua za akiba';

  @override
  String get noticeChannelSavingsMilestonesWhy =>
      'Lengo likifika robo, nusu, robo tatu au lote.';

  @override
  String get noticeChannelSavingsReminders => 'Vikumbusho vya akiba';

  @override
  String get noticeChannelSavingsRemindersWhy =>
      'Kikumbusho cha kuweka kitu akiba. Si agizo.';

  @override
  String get noticeChannelTransactionReminders => 'Weka matumizi yako';

  @override
  String get noticeChannelTransactionRemindersWhy =>
      'Kikumbusho cha kila siku kuweka ulichotumia.';

  @override
  String get noticeChannelMonthlySummary => 'Muhtasari wa mwezi';

  @override
  String get noticeChannelMonthlySummaryWhy =>
      'Kilichoingia na kilichotoka, mwezi ukiisha.';

  @override
  String get noticeBlockedDenied =>
      'Simu yako haionyeshi taarifa za LifePilot. Mapendeleo yako hapa yanahifadhiwa vyovyote.';

  @override
  String get noticeAllowAction => 'Ruhusu taarifa';

  @override
  String get noticeBlockedPermanently =>
      'Android imewekwa kuzuia taarifa za LifePilot. Unaweza kuziwasha tena katika Mipangilio.';

  @override
  String get noticeUnsupported =>
      'Simu hii haiwezi kuonyesha taarifa. Kila kitu kingine kinafanya kazi kama kawaida.';

  @override
  String get noticeBlockedUnknown =>
      'Hatukuweza kuthibitisha kama simu hii itaonyesha taarifa. Jaribu kuruhusu, au fungua mipangilio ya simu yako.';

  @override
  String get noticeLoadFailed => 'Hatukuweza kupakua taarifa zako kwa sasa.';

  @override
  String get noticeOfflineCatchUp =>
      'Hatukuweza kufikia LifePilot. Taarifa zako zitakupata utakaporejea mtandaoni.';

  @override
  String get noticeSyncFailed => 'Hatukuweza kuangalia taarifa mpya.';

  @override
  String get noticeSaveFailed => 'Hatukuweza kuhifadhi. Tafadhali jaribu tena.';

  @override
  String get sessionExpired => 'Kipindi chako kimeisha. Ingia tena.';

  @override
  String get noticeAndroidChannelAlerts => 'Bajeti na malengo';

  @override
  String get noticeAndroidChannelAlertsWhy =>
      'Bajeti ikikaribia kikomo, au lengo la akiba likifika hatua muhimu.';

  @override
  String get noticeAndroidChannelReminders => 'Vikumbusho';

  @override
  String get noticeAndroidChannelRemindersWhy =>
      'Vikumbusho ulivyoomba, kwa wakati uliochagua.';

  @override
  String get reminderTransactionTitle => 'Leo kwa dakika moja';

  @override
  String get reminderTransactionBody => 'Umeweka matumizi ya leo?';

  @override
  String get reminderSavingsTitle => 'Kidogo pembeni';

  @override
  String get reminderSavingsBody =>
      'Chochote unachoweka kwa lengo leo kinahesabika.';

  @override
  String get settingsTitle => 'Wasifu na mipangilio';

  @override
  String get settingsPreferences => 'Mapendeleo';

  @override
  String get settingsRegionRow => 'Lugha, sarafu na eneo';

  @override
  String get settingsAppearance => 'Mwonekano';

  @override
  String get themeSystem => 'Fuata mfumo';

  @override
  String get themeLight => 'Mwanga';

  @override
  String get themeDark => 'Giza';

  @override
  String get themeSwitchToDark => 'Badilisha hadi mandhari ya giza';

  @override
  String get themeSwitchToLight => 'Badilisha hadi mandhari ya mwanga';

  @override
  String get settingsAlertsRow => 'Taarifa na vikumbusho';

  @override
  String get settingsSecurityPrivacy => 'Usalama na faragha';

  @override
  String get settingsSecurity => 'Usalama';

  @override
  String get settingsSecuritySubtitle =>
      'Jinsi unavyoingia, na kinacholinda programu hii.';

  @override
  String get settingsYourData => 'Data yako';

  @override
  String get settingsYourDataSubtitle =>
      'Kinachohifadhiwa, kinakoenda, na jinsi ya kuondoka.';

  @override
  String get settingsSubscription => 'Usajili';

  @override
  String get settingsYourPlan => 'Mpango wako';

  @override
  String get settingsPlanPremium => 'Premium, imewashwa kwa ukaguzi';

  @override
  String get settingsPlanFree => 'Bure — ona Premium inaongeza nini';

  @override
  String get settingsHelpSupport => 'Msaada';

  @override
  String get settingsHelpRow => 'Msaada, mawasiliano na masharti';

  @override
  String get settingsReviewControls => 'Vidhibiti vya ukaguzi';

  @override
  String get settingsReviewControlsSubtitle =>
      'Vifaa vya maendeleo. Vitaondoka pamoja na data ya majaribio.';

  @override
  String get settingsEmptyDashboard => 'Onyesha dashibodi tupu';

  @override
  String get settingsEmptyDashboardSubtitle =>
      'Huonyesha akaunti isiyo na kumbukumbu yoyote.';

  @override
  String get settingsBreakReads => 'Vunja kila usomaji';

  @override
  String get settingsBreakReadsSubtitle =>
      'Kila orodha hushindwa kupakia, ili hali yake ya hitilafu ionekane. Huanza kufanya kazi mara tu skrini inapopakia upya.';

  @override
  String get settingsFailAssistant => 'Fanya msaidizi ashindwe';

  @override
  String get settingsFailAssistantSubtitle =>
      'Swali lijalo litarudi kama hitilafu, ili njia ya kujaribu tena ionekane.';

  @override
  String get settingsRecentFailures => 'Hitilafu za hivi karibuni';

  @override
  String settingsRecentFailuresCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count zimeonekana kipindi hiki',
      one: '1 imeonekana kipindi hiki',
      zero: 'Hakuna kilichoharibika',
    );
    return '$_temp0';
  }

  @override
  String get settingsRecentFailuresNone =>
      'Hakuna kilichoharibika tangu programu ianze.';

  @override
  String get settingsShowcase => 'Maonyesho ya mfumo wa muundo';

  @override
  String get settingsAccount => 'Akaunti';

  @override
  String get settingsSignOut => 'Toka';

  @override
  String get settingsSignOutQuestion => 'Utoke?';

  @override
  String get settingsSignOutBody =>
      'Miamala, bajeti na malengo yako yatasalia kwenye kifaa hiki. Utasanidi tena mara ijayo unapoingia.';

  @override
  String get settingsDeleteAccount => 'Futa akaunti';

  @override
  String get settingsDeleteAccountSubtitle =>
      'Huondoa akaunti yako na kila kilichomo.';

  @override
  String get prefLanguage => 'Lugha';

  @override
  String get prefLanguageNote =>
      'Kila skrini imeandikwa kwa Kiingereza na Kiswahili. Kubadilisha hii hubadilisha programu papo hapo.';

  @override
  String get prefCountry => 'Nchi';

  @override
  String get prefCountryNote =>
      'Kubadilisha nchi hupendekeza sarafu yake. Unaweza kuweka sarafu yoyote unayotaka hapa chini.';

  @override
  String get prefCurrencyNote =>
      'Viwango vilivyowekwa vinabaki na sarafu vilivyowekwa nayo. Hakuna kinachobadilishwa.';

  @override
  String get prefTimezone => 'Saa za eneo';

  @override
  String get prefTimezoneNote =>
      'Huamua siku yako inaisha lini, ambacho ni kipimo cha \"leo\" na \"mwezi huu\".';

  @override
  String get planFree => 'Bure';

  @override
  String get planPremium => 'Premium';

  @override
  String get planFreeBody =>
      'Kila unachohitaji kusimamia pesa zako. Premium huongeza vikomo vikubwa na ripoti za kina.';

  @override
  String get planPremiumBody =>
      'Vikomo vyote vimeondolewa, na ripoti za kina zimefunguliwa.';

  @override
  String get secSigningIn => 'Kuingia';

  @override
  String get secSigningInMock => 'LifePilot itatumia akaunti yako ya Google.';

  @override
  String get secSigningInReal => 'LifePilot inatumia akaunti yako ya Google.';

  @override
  String get secSignedInAs => 'Umeingia kama';

  @override
  String get secNotSignedIn => 'Hujaingia';

  @override
  String get secDemo => 'Majaribio';

  @override
  String get secNoPasswordTitle => 'Hakuna neno la siri la kukumbuka';

  @override
  String get secNoPasswordBody =>
      'Hakuna neno la siri la LifePilot — Google inashughulikia utambulisho wako, hivyo hakuna kitu cha kupoteza au kutumia tena.';

  @override
  String get secKeystoreTitle =>
      'Uthibitisho wako umehifadhiwa katika keystore ya simu';

  @override
  String get secKeystoreBody =>
      'Uthibitisho wa kuingia kwako unasimbwa na Android yenyewe, hauhifadhiwi pamoja na mipangilio yako. Unafutwa mara unapotoka.';

  @override
  String get secMockBuildNote =>
      'Toleo hili linaingia kwa kibadala badala ya Google: jina na barua pepe zimetungwa na hakuna akaunti inayowasiliwa. Toleo lenye vitambulisho vya Google hutumia Google halisi.';

  @override
  String get secLockingTitle => 'Kufunga programu';

  @override
  String get secRequireUnlock => 'Hitaji kufungua ili kuingia';

  @override
  String get secRequireUnlockBody =>
      'Kufuli mbele ya takwimu zako, kwa simu inayotumiwa na watu wengi.';

  @override
  String get secBiometrics => 'Tumia alama ya kidole au uso';

  @override
  String get secBiometricsBody => 'Fungua kwa kile simu hii inatumia tayari.';

  @override
  String get secLockNote =>
      'Vyote viwili vimezimwa na haviwezi kuwashwa bado — kufuli yenyewe inakuja na huduma ya akaunti. Vipo hapa ili mpangilio uwe pale utakapokuwa.';

  @override
  String get secDataSubtitle => 'Kinachohifadhiwa na LifePilot, na kilipo.';

  @override
  String get secOnThisPhoneTitle => 'Kila kitu kinasalia kwenye simu hii';

  @override
  String get secOnThisPhoneBody =>
      'Miamala, bajeti, malengo na mazungumzo yamehifadhiwa kwenye kifaa hiki. Hakuna seva iliyo nayo, kwa sababu hakuna seva bado.';

  @override
  String get secPrivacyPolicy => 'Sera ya faragha';

  @override
  String get secPrivacyPolicyBody =>
      'Sera inaandikwa pamoja na huduma ya akaunti, na itafunguka hapa itakapokuwepo.';

  @override
  String get secPrivacyTodayNote =>
      'Kilicho kweli leo: kila unachoweka kinasalia kwenye simu hii, hakuna kinachotumwa, na hakuna mtu wa tatu anayepata chochote.';

  @override
  String get secLeaving => 'Kuondoka';

  @override
  String get secDeleteNote =>
      'Kufuta ni kwa kudumu huduma ya akaunti ikianza. Katika toleo hili hakuna kinachoondolewa — skrini ipo hapa ili maneno na uthibitisho vikaguliwe kwanza.';

  @override
  String get helpGettingHelp => 'Kupata msaada';

  @override
  String get helpCentre => 'Kituo cha msaada';

  @override
  String get helpCentreSubtitle =>
      'Miongozo ya kila kitu kilicho katika programu.';

  @override
  String get helpCentreBody =>
      'Miongozo imeandikwa mtandaoni, na hii inaifungua. Inaandikwa pamoja na toleo la umma.';

  @override
  String get helpFaq => 'Maswali ya kawaida';

  @override
  String get helpFaqSubtitle => 'Mambo watu wanayouliza kwanza.';

  @override
  String get helpFaqBody =>
      'Orodha fupi ya majibu — bajeti hupimwaje, kwa nini salio si salio la akaunti, msaidizi anaona nini. Inakuja pamoja na kituo cha msaada.';

  @override
  String get helpGettingInTouch => 'Kuwasiliana';

  @override
  String get helpContact => 'Wasiliana na msaada';

  @override
  String get helpContactSubtitle =>
      'Mtu, kwa chochote miongozo haikizungumzii.';

  @override
  String get helpContactBody =>
      'Hii inafungua ujumbe kwa timu ya msaada na toleo la programu yako limeambatishwa — na si kingine, isipokuwa ukiongeza. Hakuna kikasha nyuma yake bado.';

  @override
  String get helpFeedback => 'Tuma maoni';

  @override
  String get helpFeedbackSubtitle =>
      'Tuambie kisichofanya kazi, au kinachokosekana.';

  @override
  String get helpFeedbackBody =>
      'Mahali pa kusema kisichofanya kazi bila kuwasilisha kama ombi la msaada. Njia ya kufikia timu inatengenezwa pamoja na seva.';

  @override
  String get helpLegal => 'Masharti';

  @override
  String get helpTerms => 'Masharti ya huduma';

  @override
  String get helpTermsBody =>
      'Masharti yanaandikwa kabla ya toleo la umma, na yatafunguka hapa.';

  @override
  String helpVersion(String version) {
    return 'Toleo $version';
  }

  @override
  String get helpNotWiredUp => 'Haijaunganishwa katika toleo hili.';

  @override
  String get subPlanTitle => 'Mpango wako';

  @override
  String get subNoBillingNote =>
      'Bei hazijawekwa na hakuna malipo yanayoweza kuchukuliwa: hakuna mfumo wa malipo katika toleo hili. Kubadilisha mpango hapa hubadilisha tu kinachoonyeshwa.';

  @override
  String get subYourSubscription => 'Usajili wako';

  @override
  String get subWouldRenew => 'Ingejirejesha';

  @override
  String get subManage => 'Simamia usajili';

  @override
  String get subManageSubtitle =>
      'Hufungua akaunti ya duka inayomiliki manunuzi, itakapokuwepo.';

  @override
  String get subManageTitle => 'Kusimamia usajili';

  @override
  String get subManageBody =>
      'Kubadilisha au kusitisha mpango hufanyika katika duka la programu lililochukua malipo. Hakuna manunuzi ya kusimamia bado.';

  @override
  String get subWhatPremiumAdds => 'Premium inaongeza nini';

  @override
  String get subOnEveryPlan => 'Katika mpango wowote';

  @override
  String get subSwitchBackToFree => 'Rudi kwa mpango wa Bure';

  @override
  String get subTryPremium => 'Jaribu Premium (kwa ukaguzi tu)';

  @override
  String get subRestore => 'Rejesha manunuzi';

  @override
  String get subRestoreTitle => 'Kurejesha manunuzi';

  @override
  String get subRestoreBody =>
      'Hii inauliza duka la programu ulichonunua na kukirejesha. Bila duka na bila manunuzi, hakuna cha kurejesha.';

  @override
  String get subProposalNote =>
      'Vipengele vilivyoorodheshwa ni pendekezo, si ahadi. Hakuna kitu katika programu kinachoangalia mpango ulipo.';

  @override
  String get subSwitchQuestion => 'Nenda kwa Premium?';

  @override
  String get subSwitchBody =>
      'Hakuna malipo yanayochukuliwa na hakuna akaunti inayotozwa. Hii inabadilisha mpangilio kwenye simu hii ili skrini za Premium zikaguliwe.';

  @override
  String get subSwitch => 'Badilisha';

  @override
  String get subSwitchedOn => 'Premium imewashwa kwa ukaguzi';

  @override
  String get subSwitchBackQuestion => 'Urudi kwa mpango wa Bure?';

  @override
  String get subSwitchBackBody =>
      'Hakuna kinachorejeshwa, kwa sababu hakuna kilichotozwa.';

  @override
  String get subSwitchBack => 'Rudi';

  @override
  String get subBackOnFree => 'Umerudi kwenye mpango wa bure';

  @override
  String get subOnFree => 'Upo kwenye mpango wa bure.';

  @override
  String get subOnPremium => 'Upo kwenye Premium.';

  @override
  String get subFeatureTransactions => 'Kuweka miamala';

  @override
  String get subFeatureBudgetsGoals => 'Bajeti na malengo ya akiba';

  @override
  String get subFeatureReports => 'Ripoti za mwezi na mwaka';

  @override
  String get subFeatureVoice => 'Kusema muamala';

  @override
  String get subFeatureAssistant => 'Maswali kwa msaidizi';

  @override
  String get subFeatureComparisons => 'Ulinganisho wa mwaka kwa mwaka';

  @override
  String get subFeatureInsights => 'Maarifa ya matumizi';

  @override
  String get subFeatureExport => 'Kuhamisha data yako';

  @override
  String get subUnlimited => 'Bila kikomo';

  @override
  String get subIncluded => 'Imejumuishwa';

  @override
  String get subTenADay => '10 kwa siku';

  @override
  String get subTwentyADay => '20 kwa siku';

  @override
  String get subTwoHundredADay => '200 kwa siku';

  @override
  String get subThisYearAndLast => 'Mwaka huu na uliopita';

  @override
  String get subEveryYear => 'Kila mwaka ulioweka kumbukumbu';

  @override
  String get subCategoryBreakdown => 'Mchanganuo wa makundi';

  @override
  String get subTrendsAndOutliers =>
      'Mwenendo, vilivyotofautiana na kilichobadilika';

  @override
  String get subCsv => 'CSV';

  @override
  String get subCsvAndPdf => 'Ripoti za CSV na PDF';

  @override
  String get profileTitle => 'Wasifu wako';

  @override
  String get profileUpdated => 'Wasifu umebadilishwa';

  @override
  String get profileInitialsNote => 'Herufi zako za kwanza, kwa sasa';

  @override
  String get profilePhotoNote =>
      'Kuweka picha kunakuja na huduma ya akaunti. Hadi wakati huo kila mtu anapata herufi zake za kwanza, ambazo hazihitaji kutumwa, kuhifadhiwa au kuhakikiwa.';

  @override
  String get profileName => 'Jina';

  @override
  String get profileNameHint => 'Amina Hassan';

  @override
  String get profileNameHelper => 'Jinsi programu inakusalimia.';

  @override
  String get profilePhone => 'Simu';

  @override
  String get profilePhoneHelper =>
      'Si lazima. Hakuna kinachotumwa kwake kwa sasa.';

  @override
  String get profileCountryNote =>
      'Huweka kodi ya simu na kupendekeza sarafu. Badilisha sarafu yenyewe katika Mapendeleo.';

  @override
  String get onbTagline => 'Pesa yako, kwa urahisi.';

  @override
  String get onbWelcomeBody =>
      'Simamia pesa zako kwa njia rahisi ya kufuatilia matumizi, kudhibiti bajeti na kufikia malengo yako ya akiba.';

  @override
  String get onbContinueWithGoogle => 'Endelea na Google';

  @override
  String get onbSigningInWithGoogle => 'Inaingia kwa Google';

  @override
  String get onbSignInCancelled =>
      'Kuingia kumeghairiwa. Gusa hapa chini ukiwa tayari.';

  @override
  String get onbDemoSignInNote =>
      'Kuingia kwa majaribio: hakuna akaunti ya Google inayowasiliwa na taarifa zimetungwa.';

  @override
  String get onbMockOutcomeTitle => 'Matokeo ya kuingia kwa majaribio';

  @override
  String get onbMockOutcomeBody =>
      'Kwa ukaguzi tu. Huchagua kitakachorejeshwa na kibadala. Hakuna huduma ya Google inayowasiliwa kwa sasa.';

  @override
  String get onbMockSucceed => 'Fanikiwa';

  @override
  String get onbMockFail => 'Shindwa';

  @override
  String get onbAgreePrefix => 'Kwa kuendelea unakubali';

  @override
  String get onbTerms => 'Masharti ya Huduma';

  @override
  String get onbTermsBody =>
      'Masharti kamili yatatolewa kabla ya kuanza. LifePilot Finance inaendelezwa na toleo hili halihifadhi kitu kwenye seva.';

  @override
  String get onbPrivacy => 'Sera ya Faragha';

  @override
  String get onbPrivacyMockBody =>
      'Sera kamili itachapishwa kabla ya uzinduzi. Toleo hili linaingia kwa kibadala na haliwasiliani na huduma yoyote ya Google.';

  @override
  String get onbPrivacyRealBody =>
      'Sera kamili itachapishwa kabla ya uzinduzi. Kuingia humuuliza Google wewe ni nani; jina na barua pepe yako hurudi kwenye simu hii na kubaki hapa.';

  @override
  String onbStepOf(int step, int total) {
    return 'Hatua $step ya $total';
  }

  @override
  String get onbAboutYou => 'Kuhusu wewe';

  @override
  String get onbAboutYouSubtitle =>
      'Tumeweka yale Google ilituambia. Badilisha chochote ambacho si sahihi.';

  @override
  String get onbLeaveSetupTooltip => 'Acha usanidi';

  @override
  String get onbLeaveSetupTitle => 'Uache usanidi?';

  @override
  String get onbLeaveSetupBody =>
      'Utatolewa na kurudishwa kwenye skrini ya kuanza. Hakuna ulichoweka kilichohifadhiwa bado.';

  @override
  String get onbLeave => 'Acha';

  @override
  String get onbKeepSettingUp => 'Endelea na usanidi';

  @override
  String get onbYourName => 'Jina lako';

  @override
  String get onbYourNameHint => 'Tukusalimie vipi?';

  @override
  String get onbPhoneNumber => 'Namba ya simu';

  @override
  String get onbPhoneHelper => 'Si lazima. Kwa pesa za simu baadaye.';

  @override
  String get onbEmail => 'Barua pepe';

  @override
  String onbEmailSemantics(String email) {
    return 'Barua pepe, $email, kutoka akaunti yako ya Google na haibadiliki';
  }

  @override
  String get onbFromGoogle => 'Kutoka akaunti yako ya Google';

  @override
  String get onbPreferencesTitle => 'Mapendeleo yako';

  @override
  String get onbPreferencesSubtitle =>
      'Haya huamua jinsi viwango na tarehe zinaonekana. Unaweza kuyabadilisha baadaye katika Mipangilio.';

  @override
  String get onbCountryNote =>
      'Huweka sarafu yako kulingana nayo. Ibadilishe hapa chini kama unapanga kwa sarafu nyingine.';

  @override
  String get onbLanguageNote =>
      'Kila skrini imeandikwa kwa lugha zote mbili. Chagua moja sasa na programu itaifuata papo hapo.';

  @override
  String onbAllSet(String name) {
    return 'Umekamilisha, $name';
  }

  @override
  String get onbAllSetSubtitle =>
      'Haya ni tuliyonayo. Badilisha chochote ambacho si sahihi.';

  @override
  String get onbStartUsing => 'Anza kutumia LifePilot';

  @override
  String get onbNotAdded => 'Haikuwekwa';

  @override
  String onbEditField(String field) {
    return 'Badilisha $field';
  }

  @override
  String get validateNameRequired => 'Weka jina lako ili tujue tukuite nani';

  @override
  String validateNameShort(int min) {
    return 'Hiyo ni fupi mno — tumia angalau herufi $min';
  }

  @override
  String validateNameLong(int max) {
    return 'Jina lako liwe chini ya herufi $max';
  }

  @override
  String get validateNameLetters => 'Jina linahitaji angalau herufi moja';

  @override
  String get validatePhoneDigits => 'Tumia tarakimu pekee, unaweza kuanza na +';

  @override
  String get validatePhoneShort => 'Namba hiyo ni fupi mno';

  @override
  String get validatePhoneLong => 'Namba hiyo ni ndefu mno';

  @override
  String get authGenericFailure =>
      'Hatukuweza kuingia kwa Google. Angalia mtandao wako na ujaribu tena.';

  @override
  String get authUnsupportedPlatform =>
      'Kuingia kwa Google hakuwezi kufunguka kwenye kifaa hiki. Tafadhali tumia programu ya Android kwenye simu yenye huduma za Google Play.';

  @override
  String get authKeystoreFailure =>
      'Umeingia kwa Google, lakini simu hii haikuweza kuhifadhi uthibitisho kwa usalama. Tafadhali jaribu tena.';

  @override
  String get authNoGoogleAccount =>
      'Hakuna akaunti ya Google kwenye simu hii bado. Ongeza moja katika mipangilio ya simu, kisha jaribu tena.';

  @override
  String get authInterrupted =>
      'Kuingia kulisimama kabla ya kukamilika. Tafadhali jaribu tena.';

  @override
  String get authUiUnavailable =>
      'Google haikuweza kufungua skrini yake ya kuingia. Tafadhali jaribu tena.';

  @override
  String get authMisconfigured =>
      'Toleo hili la LifePilot halina usanidi wa kuingia kwa Google, hivyo kuingia hakuwezi kufanya kazi bado. Hakuna kitu kwenye skrini hii kitakachorekebisha.';

  @override
  String get authPlayServices =>
      'Kuingia kwa Google hakupatikani kwenye kifaa hiki. Kunahitaji huduma za Google Play za kisasa.';

  @override
  String get authUserMismatch =>
      'Hiyo ni akaunti ya Google tofauti na inayotumika. Toka kwanza, kisha ingia na akaunti unayotaka.';

  @override
  String get asstTitle => 'Msaidizi';

  @override
  String get asstNewConversation => 'Mazungumzo mapya';

  @override
  String get asstHistoryTooltip => 'Historia ya mazungumzo';

  @override
  String get asstGreeting => 'Habari! Mimi ni msaidizi wako wa LifePilot.';

  @override
  String get asstIntro =>
      'Naweza kukusaidia kuelewa matumizi yako, kufuatilia bajeti zako na kuona akiba yako inaendeleaje — yote kutoka unachoweka hapa.';

  @override
  String get asstTryAsking => 'Jaribu kuuliza';

  @override
  String get asstComposerHint => 'Uliza kuhusu pesa zako';

  @override
  String get asstSend => 'Tuma';

  @override
  String get asstPrivacyNote =>
      'Majibu yanatoka kwa unachoweka katika LifePilot — si kingine. Huu ni mwongozo wa jumla, si ushauri wa kifedha.';

  @override
  String get asstThinking => 'Inafikiri';

  @override
  String get asstThinkingEllipsis => 'Inafikiri…';

  @override
  String get asstNotSent => 'Haikutumwa';

  @override
  String get asstYouAsked => 'Uliuliza';

  @override
  String get asstAnswered => 'Msaidizi alijibu';

  @override
  String a11yChatTurn(String who, String text) {
    return '$who: $text';
  }

  @override
  String get asstConversations => 'Mazungumzo';

  @override
  String get asstConversation => 'Mazungumzo';

  @override
  String get asstOpen => 'Yamefunguliwa';

  @override
  String get asstDeleteConversation => 'Futa mazungumzo';

  @override
  String get asstDeleteTitle => 'Futa mazungumzo haya?';

  @override
  String asstDeleteBody(String title, int count) {
    return '\"$title\" na ujumbe wake $count yataondolewa. Miamala, bajeti na malengo yako hayataguswa.';
  }

  @override
  String get asstDeleted => 'Mazungumzo yamefutwa';

  @override
  String get asstNoHistoryTitle => 'Hakuna mazungumzo bado';

  @override
  String get asstNoHistoryBody =>
      'Uliza msaidizi kitu na yatahifadhiwa hapa, ili uweze kuendelea nayo baadaye.';

  @override
  String get asstNothingAsked => 'Hakuna kilichoulizwa bado';

  @override
  String get asstUnreachable =>
      'Sikuweza kufikia LifePilot ili kuangalia fedha zako. Angalia mtandao wako na ujaribu tena.';

  @override
  String get asstSessionExpired =>
      'Kipindi chako kimeisha. Ingia tena na uniulize mara nyingine.';

  @override
  String get asstGroupSpending => 'Matumizi';

  @override
  String get asstGroupIncome => 'Mapato';

  @override
  String get asstGroupBudgets => 'Bajeti';

  @override
  String get asstGroupSavings => 'Akiba';

  @override
  String get asstGroupOverview => 'Muhtasari';

  @override
  String get askSpendThisMonth => 'Nilitumia kiasi gani mwezi huu?';

  @override
  String get askBiggestCategory => 'Kundi langu kubwa la matumizi ni lipi?';

  @override
  String get askReduceExpenses => 'Ninaweza kupunguza matumizi yangu wapi?';

  @override
  String get askEarnThisMonth => 'Nilipata kiasi gani mwezi huu?';

  @override
  String get askCompareIncome =>
      'Linganisha mapato yangu mwaka huu na mwaka uliopita.';

  @override
  String get askWithinBudget => 'Nipo ndani ya bajeti yangu?';

  @override
  String get askBudgetNearLimit => 'Bajeti ipi inakaribia kikomo chake?';

  @override
  String get askSavedThisYear => 'Nimeweka akiba kiasi gani mwaka huu?';

  @override
  String get askReachGoalFaster =>
      'Nitafikia lengo langu la akiba haraka vipi?';

  @override
  String get askSummary => 'Nipe muhtasari wa fedha zangu mwezi huu.';

  @override
  String get askWhatChanged =>
      'Nini kilibadilika kulinganisha na mwezi uliopita?';

  @override
  String txnStripFiltered(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count zinazolingana · si historia yako yote',
      one: '1 inayolingana · si historia yako yote',
    );
    return '$_temp0';
  }

  @override
  String get noticeBudgetOverallName => 'Jumla';

  @override
  String noticeBudgetOverTitle(String name) {
    return 'Bajeti ya $name imefikia kikomo';
  }

  @override
  String noticeBudgetOverBody(String name) {
    return 'Umetumia bajeti yako yote ya $name kwa mwezi huu.';
  }

  @override
  String noticeBudgetPastBody(String name) {
    return 'Umepita bajeti yako ya $name kwa mwezi huu.';
  }

  @override
  String noticeBudgetNearTitle(String name) {
    return 'Bajeti ya $name imekaribia kuisha';
  }

  @override
  String noticeBudgetApproachingTitle(String name, int percent) {
    return 'Bajeti ya $name ipo asilimia $percent';
  }

  @override
  String noticeBudgetUsedBody(int percent, String name) {
    return 'Umetumia asilimia $percent ya bajeti yako ya $name.';
  }

  @override
  String noticeSavingsCompleteTitle(String goal) {
    return '$goal limekamilika';
  }

  @override
  String noticeSavingsCompleteBody(String goal) {
    return 'Umefikia lengo lako la $goal. Hilo ni lote limewekwa akiba.';
  }

  @override
  String noticeSavingsProgressTitle(String goal, int percent) {
    return '$goal lipo asilimia $percent';
  }

  @override
  String noticeSavingsProgressBody(int percent, String goal) {
    return 'Maendeleo mazuri — umefikia asilimia $percent ya lengo lako la $goal.';
  }

  @override
  String noticeSummaryTitle(String month) {
    return 'Muhtasari wako wa $month upo tayari';
  }

  @override
  String noticeSummaryBody(String income, String expense) {
    return 'Ulipokea $income na ukatumia $expense.';
  }

  @override
  String noticeSummaryTopSuffix(String category) {
    return ' Kiasi kikubwa kilienda kwa $category.';
  }

  @override
  String noticePeriodBudgetsTitle(String month) {
    return 'Bajeti zako za $month zipo tayari';
  }

  @override
  String noticePeriodBudgetsBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Bajeti $count zimewekwa kwa mwezi huu. Matumizi yanahesabiwa kuanzia leo.',
      one:
          'Bajeti 1 imewekwa kwa mwezi huu. Matumizi yanahesabiwa kuanzia leo.',
    );
    return '$_temp0';
  }

  @override
  String get noticeQuietBudgetTitle => 'Taarifa ya bajeti';

  @override
  String get noticeQuietBudgetBody =>
      'Fungua LifePilot kuona bajeti zako zinaendeleaje.';

  @override
  String get noticeQuietSavingsTitle => 'Taarifa ya akiba';

  @override
  String get noticeQuietSavingsBody =>
      'Fungua LifePilot kuona malengo yako yanaendeleaje.';

  @override
  String get noticeQuietSummaryBody =>
      'Fungua LifePilot kuona mwezi ulikwendaje.';

  @override
  String get noticeQuietPeriodBody => 'Fungua LifePilot kuanza mwezi.';

  @override
  String get noticeQuietGenericTitle => 'Taarifa ya LifePilot';

  @override
  String get noticeQuietGenericBody => 'Fungua LifePilot kuona kipya.';

  @override
  String noticeDocumentExpiringTitle(String title) {
    return '$title inaisha karibuni';
  }

  @override
  String noticeDocumentExpiringTodayTitle(String title) {
    return '$title inaisha leo';
  }

  @override
  String noticeDocumentExpiringBody(int days, String title) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'Muda wa $title unaisha baada ya siku $days.',
      one: 'Muda wa $title unaisha kesho.',
      zero: 'Muda wa $title unaisha leo.',
    );
    return '$_temp0';
  }

  @override
  String noticeDocumentExpiredTitle(String title) {
    return 'Muda wa $title umeisha';
  }

  @override
  String noticeDocumentExpiredBody(int days, String title) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'Muda wa $title uliisha siku $days zilizopita.',
      one: 'Muda wa $title uliisha jana.',
    );
    return '$_temp0';
  }

  @override
  String get noticeNoteReminderBody =>
      'Uliomba kukumbushwa kuhusu dokezo hili.';

  @override
  String get noticeQuietDocumentTitle => 'Kuna hati inayohitaji kuhuishwa';

  @override
  String get noticeQuietDocumentBody => 'Fungua LifePilot kuona ni ipi.';

  @override
  String get noticeQuietNoteTitle => 'Kuna dokezo linalokusubiri';

  @override
  String get noticeQuietNoteBody => 'Fungua LifePilot kulisoma.';

  @override
  String get noticeGroupThings => 'Hati na madokezo';

  @override
  String get noticeGroupThingsSubtitle =>
      'Tarehe ulizoomba LifePilot azifuatilie.';

  @override
  String get noticeChannelDocumentExpiry => 'Kuisha kwa muda wa hati';

  @override
  String get noticeChannelDocumentExpiryWhy =>
      'Kabla muda wa hati kuisha, na baada ya kuisha.';

  @override
  String get noticeChannelNoteReminders => 'Vikumbusho vya madokezo';

  @override
  String get noticeChannelNoteRemindersWhy =>
      'Dokezo ulilojiwekea kikumbusho likifika wakati wake.';

  @override
  String get txnStripIn => 'Zilizoingia';

  @override
  String get mockNothingRecorded =>
      'Hujaweka kitu bado, hivyo hakuna nitakachoangalia. Weka muamala — kwa kuandika au kwa sauti — kisha uniulize tena.';

  @override
  String get mockNothingThisMonth =>
      'Hakuna kilichowekwa mwezi huu bado, hivyo matumizi yako bado ni sifuri.';

  @override
  String mockSpentThisMonth(String amount) {
    return 'Mwezi huu umetumia $amount.';
  }

  @override
  String mockSpentThisMonthWithTop(
    String amount,
    String category,
    int percent,
  ) {
    return 'Mwezi huu umetumia $amount. $category lilikuwa kundi lako kubwa, takriban asilimia $percent ya hiyo.';
  }

  @override
  String get mockSpendingThisMonth => 'Matumizi ya mwezi huu';

  @override
  String mockTransactionsRecorded(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'miamala $count imewekwa',
      one: 'muamala 1 umewekwa',
    );
    return '$_temp0';
  }

  @override
  String get mockNoBiggestCategory =>
      'Hakuna kilichowekwa mwezi huu, hivyo hakuna kundi kubwa bado.';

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
      other: 'miamala $count',
      one: 'muamala 1',
    );
    return '$category ni kundi lako kubwa la matumizi mwezi huu kwa $amount — takriban asilimia $percent ya yote uliyotumia, katika $_temp0.';
  }

  @override
  String get mockWhereItWentThisMonth => 'Zilienda wapi mwezi huu';

  @override
  String get mockNothingToLookThrough =>
      'Hakuna kilichowekwa mwezi huu nikaangalie bado.';

  @override
  String mockThreeLargest(String list) {
    return 'Makundi yako matatu makubwa mwezi huu ni $list.';
  }

  @override
  String mockEasiestChange(String category, int percent) {
    return 'Badiliko rahisi zaidi huwa lile kubwa: $category ni asilimia $percent ya matumizi yako.';
  }

  @override
  String mockUnbudgetedAdvice(String amount) {
    return '$amount zilienda kwa makundi yasiyo na bajeti. Kuweka kikomo kwa hayo hufanya matumizi ya kuzidi yaonekane kabla ya kutokea.';
  }

  @override
  String get mockLargestCategories => 'Makundi makubwa';

  @override
  String mockIncomeThisMonth(String income, String expenses, String net) {
    return 'Mwezi huu umeweka mapato ya $income, dhidi ya matumizi ya $expenses. Hiyo inaacha $net — mapato kuondoa matumizi, si salio la benki.';
  }

  @override
  String get mockThisMonth => 'Mwezi huu';

  @override
  String get mockIncomeLessSpending => 'Mapato kuondoa matumizi';

  @override
  String mockIncomeNoLastYear(String amount) {
    return 'Mwaka huu umeweka mapato ya $amount hadi sasa. Hakuna kilichowekwa mwaka uliopita cha kulinganisha nacho.';
  }

  @override
  String get mockIncomeThisYear => 'Mapato ya mwaka huu';

  @override
  String mockYearSoFar(int year) {
    return '$year, hadi sasa';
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
    return 'Hadi sasa mwaka $year umeweka mapato ya $amount. Mwaka $previousYear yalikuwa $previousAmount — takriban asilimia $percent $direction. Mwaka haujaisha, hivyo huu ni ulinganisho wa mwaka usiokamilika.';
  }

  @override
  String get mockMore => 'zaidi';

  @override
  String get mockLess => 'pungufu';

  @override
  String get mockIncomeByYear => 'Mapato kwa mwaka';

  @override
  String get mockNoOverallBudget =>
      'Hujaweka bajeti ya jumla kwa mwezi huu, hivyo hakuna kikomo cha kupima. Unaweza kuiweka kwenye skrini ya Bajeti.';

  @override
  String get mockOverBudgetVerdict => 'Umezidi bajeti yako ya mwezi huu.';

  @override
  String get mockWithinBudgetVerdict => 'Ndiyo — upo ndani ya bajeti yako.';

  @override
  String mockBudgetUsedOver(
    String verdict,
    int percent,
    String spent,
    String limit,
    String amount,
  ) {
    return '$verdict Umetumia asilimia $percent yake: $spent kati ya $limit, na $amount zaidi ya kikomo.';
  }

  @override
  String mockBudgetUsedLeft(
    String verdict,
    int percent,
    String spent,
    String limit,
    String amount,
  ) {
    return '$verdict Umetumia asilimia $percent yake: $spent kati ya $limit, na $amount zimesalia.';
  }

  @override
  String get mockOverTheLimit => 'Zaidi ya kikomo';

  @override
  String get mockBudgetRow => 'Bajeti';

  @override
  String get mockNoCategoryBudgets =>
      'Hauna bajeti za makundi kwa mwezi huu, hivyo hakuna kinachokaribia kikomo. Kuweka moja kwa kundi lako kubwa huwa mwanzo mzuri.';

  @override
  String mockNoBudgetNeedsAttention(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Hakuna kati ya bajeti $count za makundi inayohitaji uangalizi sasa — zote zipo vizuri ndani ya vikomo vyao.',
      one: 'Bajeti yako moja ya kundi haihitaji uangalizi sasa — ipo vizuri ndani ya kikomo chake.',
    );
    return '$_temp0';
  }

  @override
  String get mockCategoryBudgets => 'Bajeti za makundi';

  @override
  String mockPercentUsed(int percent) {
    return 'asilimia $percent zimetumika';
  }

  @override
  String mockBudgetsNeedAttentionOver(
    int count,
    String name,
    int percent,
    String amount,
  ) {
    return 'Bajeti $count zako zinahitaji uangalizi. $name ndiyo ya dharura zaidi kwa asilimia $percent — $amount zaidi ya kikomo chake.';
  }

  @override
  String mockBudgetsNeedAttentionLeft(
    int count,
    String name,
    int percent,
    String amount,
  ) {
    return 'Bajeti $count zako zinahitaji uangalizi. $name ndiyo ya dharura zaidi kwa asilimia $percent — $amount tu zimesalia.';
  }

  @override
  String get mockNeedsAttention => 'Inahitaji uangalizi';

  @override
  String get mockNoGoals =>
      'Hujaweka malengo ya akiba bado. Kutengeneza moja — hata dogo — ndiyo kinachobadilisha pesa iliyobaki kuwa pesa ya akiba.';

  @override
  String get mockAllGoalsComplete =>
      'Malengo yako yote yamekamilika. Hakuna linaloendelea sasa.';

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
          'Umeweka akiba ya $saved katika malengo $count yanayoendelea, kati ya $target. $name limeenda mbali zaidi kwa asilimia $percent, na $remaining zimesalia.',
      one:
          'Umeweka akiba ya $saved katika lengo 1 linaloendelea, kati ya $target. $name limeenda mbali zaidi kwa asilimia $percent, na $remaining zimesalia.',
    );
    return '$_temp0';
  }

  @override
  String get mockAcrossActiveGoals => 'Katika malengo yanayoendelea';

  @override
  String get mockNoGoalInProgress =>
      'Hakuna lengo linaloendelea kwa sasa. Kuweka moja hupa pesa mahali pa kwenda.';

  @override
  String mockGoalNeedsMore(String name, String amount, String target) {
    return '$name linahitaji $amount zaidi kufikia $target.';
  }

  @override
  String get mockNoDateGuess =>
      'Sitakisia tarehe kwako — hiyo inategemea unachoweka. Ninachoweza kuona ni pesa inakwenda wapi sasa:';

  @override
  String mockUnbudgetedBullet(String amount) {
    return '• $amount zilienda kwa makundi yasiyo na bajeti mwezi huu. Kikomo hapo ni njia ya moja kwa moja ya kupata kiasi.';
  }

  @override
  String mockTopCategoryBullet(String category, String amount) {
    return '• $category ni kundi lako kubwa kwa $amount. Hata moja ya kumi ya hiyo kila mwezi inaongezeka kwa lengo hili.';
  }

  @override
  String get mockStillToGo => 'Zilizosalia';

  @override
  String get mockSummaryOpening => 'Huu ni mwezi huu hadi sasa.';

  @override
  String mockSummaryFlow(String income, String expenses, String net) {
    return '• Ndani: $income, nje: $expenses, inaacha $net.';
  }

  @override
  String mockSummaryTop(String category, String amount, int percent) {
    return '• Kundi kubwa: $category kwa $amount (asilimia $percent).';
  }

  @override
  String mockSummaryBudgetOver(int percent, String amount) {
    return '• Bajeti: asilimia $percent zimetumika, $amount zaidi ya kikomo.';
  }

  @override
  String mockSummaryBudgetLeft(int percent, String amount) {
    return '• Bajeti: asilimia $percent zimetumika, $amount zimesalia.';
  }

  @override
  String mockSummarySavings(int count, String amount) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '• Akiba: $amount zimewekwa katika malengo $count.',
      one: '• Akiba: $amount zimewekwa katika lengo 1.',
    );
    return '$_temp0';
  }

  @override
  String get mockBudgetUsedRow => 'Bajeti iliyotumika';

  @override
  String mockNoLastMonth(String amount) {
    return 'Hakuna kilichowekwa mwezi uliopita, hivyo sina cha kulinganisha mwezi huu nacho. Hadi sasa mwezi huu umetumia $amount.';
  }

  @override
  String mockMonthComparison(
    String amount,
    String previous,
    String difference,
    String direction,
    int percent,
  ) {
    return 'Mwezi huu umetumia $amount dhidi ya $previous mwezi uliopita — $difference $direction, takriban asilimia $percent. Kumbuka mwezi huu haujaisha.';
  }

  @override
  String get mockSpendingMonthOnMonth => 'Matumizi, mwezi kwa mwezi';

  @override
  String get mockLastMonth => 'Mwezi uliopita';

  @override
  String get mockHelp =>
      'Naweza kujibu maswali kuhusu pesa uliyoweka katika LifePilot — ulichotumia, kilichoingia, bajeti zako zinaendeleaje na malengo yako ya akiba yanaendeleaje.\n\nSitoi ushauri wa uwekezaji au kodi, na naona tu kilicho katika programu hii.';

  @override
  String get mockWhatCanYouHelpWith => 'Unaweza kunisaidia na nini?';

  @override
  String get mockSpentLastMonth => 'Nilitumia kiasi gani mwezi uliopita?';

  @override
  String get apiUnreachable =>
      'Hatukuweza kufikia LifePilot. Angalia mtandao wako na ujaribu tena.';

  @override
  String get apiNotFound => 'Kumbukumbu hiyo haipo tena.';

  @override
  String get apiBroken =>
      'Kitu hakikwenda sawa kwenye seva. Tafadhali jaribu tena.';

  @override
  String get apiUnknown => 'Kitu hakikwenda sawa. Tafadhali jaribu tena.';

  @override
  String get budgetLoadFailedTitle => 'Hatukuweza kupakua bajeti zako';

  @override
  String get budgetOpenFailedTitle => 'Hatukuweza kufungua bajeti hiyo';

  @override
  String get dashLoadFailedTitle => 'Hatukuweza kupakua muhtasari wako';

  @override
  String get reportBuildFailedTitle => 'Hatukuweza kutengeneza ripoti hiyo';

  @override
  String get compareYearsFailedTitle => 'Hatukuweza kupakua miaka yako';

  @override
  String get compareFailedTitle => 'Hatukuweza kulinganisha miaka hiyo';

  @override
  String get goalsLoadFailedTitle => 'Hatukuweza kupakua malengo yako';

  @override
  String get goalOpenFailedTitle => 'Hatukuweza kufungua lengo hilo';

  @override
  String get goalHistoryFailedTitle => 'Hatukuweza kupakua historia hii';

  @override
  String get txnOpenFailedTitle => 'Hatukuweza kufungua muamala huo';

  @override
  String get txnLoadFailedTitle => 'Hatukuweza kupakua miamala yako';

  @override
  String get voiceErrorNotCaught =>
      'Hatukusikia vizuri. Jaribu tena, karibu zaidi na kipaza sauti.';

  @override
  String get voiceErrorNetwork =>
      'Usomaji wa sauti unahitaji mtandao kwenye simu hii, na haukuupata. Unaweza kuandika muamala badala yake.';

  @override
  String get voiceErrorAudio =>
      'Kipaza sauti kimepata tatizo. Jaribu tena, au andika badala yake.';

  @override
  String get voiceErrorBusy =>
      'Kitu kingine kinatumia kipaza sauti. Kifunge kisha jaribu tena.';

  @override
  String get voiceErrorPermission =>
      'LifePilot inahitaji ruhusa ya kutumia kipaza sauti.';

  @override
  String get voiceErrorUnknown =>
      'Hatukuweza kusikia hilo. Jaribu tena, au andika badala yake.';

  @override
  String get voiceErrorMicStart =>
      'Kipaza sauti hakikuanza. Jaribu tena, au andika badala yake.';

  @override
  String get voiceErrorTooShort =>
      'Hiyo ilikuwa fupi mno kusikia kitu. Shikilia kitufe unapozungumza — au andika badala yake.';

  @override
  String get voiceErrorGeneric =>
      'Kitu hakikwenda sawa. Tafadhali jaribu tena, au andika badala yake.';

  @override
  String get voiceErrorUnreachable =>
      'Hatukuweza kufikia LifePilot kusoma hilo. Angalia mtandao wako, au andika muamala badala yake.';

  @override
  String get assistantFailedGeneric =>
      'Kitu hakikwenda sawa. Tafadhali jaribu tena.';

  @override
  String get reportsRangeStartAfterEnd =>
      'Tarehe ya kuanzia ni lazima iwe kabla ya tarehe ya kumalizia';

  @override
  String get reportsRangeEndInFuture =>
      'Chagua tarehe ya kumalizia ya leo au iliyopita';

  @override
  String get reportsRangeTooLong => 'Kipindi hakiwezi kuzidi miaka mitano';

  @override
  String get noticeLoadFailedTitle => 'Hatukuweza kupakia taarifa zako';

  @override
  String get voiceErrorNothingHeard =>
      'Hatukupata kitu. Jaribu tena, karibu zaidi na kipaza sauti — au andika badala yake.';

  @override
  String get voicePromptHint => 'Sema kwa kawaida. Tutakusaidia kuiweka sawa.';

  @override
  String get profileBadgeDemo => 'Akaunti ya majaribio';

  @override
  String get profileBadgeGoogle => 'Kutoka Google';

  @override
  String get categoryUncategorized => 'Bila kundi';

  @override
  String get periodLastMonth => 'Mwezi uliopita';

  @override
  String get periodLastYear => 'Mwaka jana';

  @override
  String get periodThisWeek => 'Wiki hii';

  @override
  String get periodLastWeek => 'Wiki iliyopita';

  @override
  String get periodDayBefore => 'Juzi';

  @override
  String mockSpentInPeriod(String period, String amount) {
    return 'Matumizi ya $period: $amount.';
  }

  @override
  String mockSpentInPeriodWithTop(
    String period,
    String amount,
    String category,
    int percent,
  ) {
    return 'Matumizi ya $period: $amount. $category lilikuwa kundi kubwa, takriban asilimia $percent ya hiyo.';
  }

  @override
  String mockNothingInPeriod(String period) {
    return 'Hakuna kilichowekwa kwa $period.';
  }

  @override
  String mockSpendingInPeriod(String period) {
    return 'Matumizi, $period';
  }

  @override
  String mockWhereItWentInPeriod(String period) {
    return 'Zilienda wapi, $period';
  }

  @override
  String mockIncomeInPeriod(
    String period,
    String income,
    String expenses,
    String net,
  ) {
    return 'Mapato ya $period: $income, dhidi ya matumizi ya $expenses. Hiyo inaacha $net — mapato kuondoa matumizi, si salio la benki.';
  }

  @override
  String mockNoIncomeInPeriod(String period) {
    return 'Hakuna mapato yaliyowekwa kwa $period.';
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
      other: 'miamala $count',
      one: 'muamala 1',
    );
    return '$category lilikuwa kundi kubwa la matumizi kwa $period kwa $amount — takriban asilimia $percent ya yote uliyotumia, katika $_temp0.';
  }

  @override
  String get settingsAbout => 'Kuhusu';

  @override
  String get settingsVersionRow => 'Toleo';

  @override
  String get settingsVersionSubtitle => 'Linalotumika kwenye simu hii';

  @override
  String get settingsAccent => 'Rangi kuu';

  @override
  String get settingsAccentSubtitle =>
      'Rangi ya vitufe, viungo na chochote kilichochaguliwa';

  @override
  String get accentBlue => 'Bluu ya bahari';

  @override
  String get accentGreen => 'Kijani zumaridi';

  @override
  String get accentOrange => 'Chungwa cha machweo';

  @override
  String get accentTeal => 'Kijani-bluu';

  @override
  String get accentPink => 'Waridi';

  @override
  String get accentPurple => 'Zambarau ya kifalme';

  @override
  String accentSelected(String colour) {
    return '$colour, imechaguliwa';
  }

  @override
  String appVersionDisplay(String version, String build) {
    return '$version ($build)';
  }

  @override
  String txnServerNotice(String host) {
    return 'Imehifadhiwa kwenye seva yako ya LifePilot kwenye $host.';
  }

  @override
  String secOnServerBody(String host) {
    return 'Miamala, bajeti, malengo na mazungumzo hupelekwa kwenye seva yako ya LifePilot kwenye $host na kuhifadhiwa huko. Simu hii haina nakala ya pili.';
  }

  @override
  String get settingsSignOutServerBody =>
      'Miamala, bajeti na malengo yako yanabaki kwenye seva yako ya LifePilot. Utaweka tena mara utakapoingia tena.';

  @override
  String get onbPrivacyStorageDevice =>
      'Kila unachorekodi — miamala, bajeti, malengo — huhifadhiwa kwenye kifaa hiki pekee.';

  @override
  String get onbPrivacyStorageServer =>
      'Kila unachorekodi — miamala, bajeti, malengo — hupelekwa kwenye seva yako mwenyewe ya LifePilot na kuhifadhiwa huko.';

  @override
  String get walletTitle => 'Pochi Yangu';

  @override
  String get walletExpiryNone => 'Haina mwisho';

  @override
  String get walletExpiryValid => 'Inatumika';

  @override
  String get walletExpirySoon => 'Huisha karibuni';

  @override
  String get walletExpiryExpired => 'Imeisha';

  @override
  String get walletExpiryNoDate => 'Hakuna tarehe ya mwisho iliyoandikwa';

  @override
  String walletExpiresIn(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Inaisha baada ya siku $count',
      one: 'Inaisha baada ya siku 1',
    );
    return '$_temp0';
  }

  @override
  String walletExpiredAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Iliisha siku $count zilizopita',
      one: 'Iliisha siku 1 iliyopita',
    );
    return '$_temp0';
  }

  @override
  String get walletOcrNotRead => 'Haijasomwa';

  @override
  String get walletOcrQueued => 'Inasubiri kusomwa';

  @override
  String get walletOcrRunning => 'Inasomwa';

  @override
  String get walletOcrDone => 'Maandishi yamesomwa';

  @override
  String get walletOcrFailed => 'Haikusomeka';

  @override
  String get walletOcrUnsupported => 'Hakuna cha kusoma';

  @override
  String get walletOcrTitle => 'Maandishi katika hati hii';

  @override
  String get walletOcrRead => 'Soma maandishi';

  @override
  String get walletOcrReadAgain => 'Jaribu kusoma tena';

  @override
  String get walletOcrExplain =>
      'LifePilot inaweza kuchukua maneno kutoka kwenye picha ili uweze kutafuta na kunakili.';

  @override
  String get walletOcrPending => 'Hii inasomwa. Rudi baada ya muda mfupi.';

  @override
  String walletOcrLanguageNote(String language) {
    return 'Ilisomwa kama $language';
  }

  @override
  String get walletEmptyTitle => 'Hakuna hati bado';

  @override
  String get walletEmptyBody =>
      'Ongeza kitambulisho, leseni au vyeti vyako na utakuwa navyo uendako.';

  @override
  String get walletNoMatchesTitle => 'Hakuna kinacholingana';

  @override
  String get walletNoMatchesBody =>
      'Jaribu neno lingine, au onyesha hati zote.';

  @override
  String get walletSearchHint => 'Tafuta hati';

  @override
  String get walletShowAll => 'Onyesha zote';

  @override
  String get walletFilterAll => 'Zote';

  @override
  String get walletFilterExpiring => 'Zinahitaji kuhuishwa';

  @override
  String get walletLoadFailedTitle => 'Haikuweza kupakia hati zako';

  @override
  String walletFileCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'mafaili $count',
      one: 'faili 1',
      zero: 'Hakuna mafaili',
    );
    return '$_temp0';
  }

  @override
  String get walletAdd => 'Ongeza hati';

  @override
  String get walletEdit => 'Badilisha hati';

  @override
  String get walletDelete => 'Futa hati';

  @override
  String get walletDeleteConfirm =>
      'Futa hati hii? Unaweza kuirejesha kutoka kwenye tupio.';

  @override
  String get walletDeleted => 'Hati imefutwa';

  @override
  String get walletNumberLabel => 'Namba ya hati';

  @override
  String get walletNumberReveal => 'Onyesha';

  @override
  String get walletNumberHide => 'Ficha';

  @override
  String get walletNumberRecorded =>
      'Kuonyesha hii kunaandikwa katika shughuli zako.';

  @override
  String get walletNumberNone => 'Hakuna iliyoandikwa';

  @override
  String get walletAuthorityLabel => 'Imetolewa na';

  @override
  String get walletIssuedLabel => 'Ilitolewa';

  @override
  String get walletExpiresLabel => 'Inaisha';

  @override
  String get walletNotesLabel => 'Vidokezo vyako';

  @override
  String get walletFilesTitle => 'Picha za hati';

  @override
  String get walletOpenFile => 'Fungua';

  @override
  String get walletRemoveFile => 'Ondoa picha';

  @override
  String get walletRemoveFileConfirm =>
      'Ondoa picha hii? Hili haliwezi kurudishwa.';

  @override
  String get walletKindLabel => 'Ni nini?';

  @override
  String get walletTitleLabel => 'Ipe jina';

  @override
  String get walletTitleHint => 'Leseni ya udereva';

  @override
  String get walletTitleRequired => 'Ipe jina utakalolitambua';

  @override
  String get walletRemindLabel => 'Nikumbushe kabla ya kuisha';

  @override
  String walletRemindDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'siku $count kabla',
      one: 'siku 1 kabla',
    );
    return '$_temp0';
  }

  @override
  String get walletSave => 'Hifadhi';

  @override
  String get walletSaved => 'Hati imehifadhiwa';

  @override
  String get walletAddScan => 'Ongeza picha';

  @override
  String get walletFromCamera => 'Piga picha';

  @override
  String get walletFromGallery => 'Chagua picha';

  @override
  String get walletFromFiles => 'Chagua faili';

  @override
  String get walletCaptureCancelled => 'Hakuna kilichochaguliwa';

  @override
  String get walletCaptureBlocked =>
      'LifePilot inahitaji ruhusa kutumia kamera. Unaweza kuiruhusu katika mipangilio.';

  @override
  String get walletUploading => 'Inatuma';

  @override
  String get walletUploadQueued => 'Inasubiri kutumwa';

  @override
  String get walletUploadFailed => 'Haikutumwa';

  @override
  String get walletUploadRetry => 'Tuma tena';

  @override
  String get walletUploadDiscard => 'Tupa';

  @override
  String walletUploadPending(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'picha $count zinasubiri kutumwa',
      one: 'picha 1 inasubiri kutumwa',
    );
    return '$_temp0';
  }

  @override
  String get walletUploadKeptNote =>
      'Picha hutumwa kutoka kwenye simu hii. Programu ikifungwa kabla itumwe, ipige tena.';

  @override
  String get walletStorageTitle => 'Nafasi iliyotumika';

  @override
  String walletStorageUsed(String used, String total) {
    return '$used kati ya $total';
  }

  @override
  String get walletStorageNearlyFull =>
      'Karibu imejaa. Ondoa picha usiyoihitaji kabla ya kuongeza nyingine.';

  @override
  String get walletStorageFull =>
      'Hakuna nafasi iliyobaki. Ondoa picha ili uongeze nyingine.';

  @override
  String get walletShareForAnHour => 'Saa moja';

  @override
  String get walletShareForADay => 'Siku moja';

  @override
  String get walletShareForThreeDays => 'Siku tatu';

  @override
  String get walletShareForAWeek => 'Wiki moja';

  @override
  String get walletShareActive => 'Inatumika';

  @override
  String get walletShareExpired => 'Muda umeisha';

  @override
  String get walletShareRevoked => 'Imesitishwa';

  @override
  String get walletShareExhausted => 'Imetumika yote';

  @override
  String get walletScanNotUploaded => 'Haijapakiwa';

  @override
  String get walletEducationLevel => 'Kiwango cha elimu';

  @override
  String get walletEducationLevelNone => 'Hakijatajwa';

  @override
  String get walletLevelPrimary => 'Elimu ya msingi (PSLE)';

  @override
  String get walletLevelSecondary => 'Sekondari, Kidato cha Nne (CSEE)';

  @override
  String get walletLevelAdvanced => 'Sekondari ya juu, Kidato cha Sita (ACSEE)';

  @override
  String get walletLevelDiploma => 'Stashahada';

  @override
  String get walletLevelBachelor => 'Shahada ya kwanza';

  @override
  String get walletLevelMasters => 'Shahada ya uzamili';

  @override
  String get walletLevelDoctorate => 'Shahada ya uzamivu (PhD)';

  @override
  String get walletKindNida => 'Kitambulisho cha Taifa (NIDA)';

  @override
  String get walletKindNssf => 'Kadi ya NSSF';

  @override
  String get walletKindPassport => 'Paspoti';

  @override
  String get walletKindDrivingLicence => 'Leseni ya udereva';

  @override
  String get walletKindStaffId => 'Kitambulisho cha kazi';

  @override
  String get walletKindAcademicCertificate => 'Cheti cha masomo';

  @override
  String get walletKindProfessionalCertificate => 'Cheti cha taaluma';

  @override
  String get walletKindInsurance => 'Hati ya bima';

  @override
  String get walletKindOther => 'Hati nyingine';

  @override
  String get walletUploadStored => 'Imetumwa';

  @override
  String get walletUploadRefused => 'Haikukubaliwa';

  @override
  String get walletUploadInterrupted => 'Ilikatizwa';

  @override
  String walletBytes(int count) {
    return 'B $count';
  }

  @override
  String walletKilobytes(int count) {
    return 'KB $count';
  }

  @override
  String walletMegabytes(String size) {
    return 'MB $size';
  }

  @override
  String get walletUploadsTitle => 'Picha zinazotumwa';

  @override
  String get walletUploadNothingWaiting => 'Hakuna kinachosubiri kutumwa.';

  @override
  String get walletUploadClearFinished => 'Ondoa zilizokamilika';

  @override
  String get walletGoneTitle => 'Hati hii haipo tena';

  @override
  String get walletGoneBody => 'Inawezekana ilifutwa kwenye kifaa kingine.';

  @override
  String get walletNoScansTitle => 'Hakuna picha bado';

  @override
  String get walletNoScansBody =>
      'Ongeza picha ya hati hii nayo itaonekana hapa.';

  @override
  String get walletNumberKeep => 'Acha wazi ili kubaki na namba iliyohifadhiwa';

  @override
  String get walletNumberHelper =>
      'Baada ya kuhifadhi, tarakimu nne za mwisho tu zinaonekana.';

  @override
  String get walletNumberClear => 'Ondoa namba iliyohifadhiwa';

  @override
  String get walletNumberWillClear =>
      'Namba iliyohifadhiwa itaondolewa utakapohifadhi.';

  @override
  String get walletCaptureNoCamera =>
      'Simu hii haina kamera. Chagua picha au faili badala yake.';

  @override
  String get walletCaptureUnreadable =>
      'Faili hilo haliwezi kusomwa. Jaribu lingine.';

  @override
  String get walletCaptureFailed => 'Haikufanya kazi. Tafadhali jaribu tena.';

  @override
  String get walletPreviewUnavailable =>
      'Picha hufunguliwa nje ya LifePilot. Tumia Fungua kupata kiungo chake.';

  @override
  String get walletSideFront => 'Mbele';

  @override
  String get walletSideBack => 'Nyuma';

  @override
  String get walletSideUnstated => 'Upande haujawekwa';

  @override
  String get walletShowScan => 'Onyesha';

  @override
  String walletScanCounter(int at, int count) {
    return '$at kati ya $count';
  }

  @override
  String walletPdfPage(int at, int count) {
    return 'Ukurasa $at kati ya $count';
  }

  @override
  String get walletPdfPreviousPage => 'Ukurasa uliotangulia';

  @override
  String get walletPdfNextPage => 'Ukurasa unaofuata';

  @override
  String get walletFrontMissing => 'Upande wa mbele haujaongezwa bado.';

  @override
  String get walletBackMissing => 'Upande wa nyuma haujaongezwa bado.';

  @override
  String get walletBothSidesMissing => 'Hakuna upande ulioongezwa bado.';

  @override
  String get walletScanUnreadable => 'Picha hii haikuweza kufunguliwa.';

  @override
  String get walletWhichSide => 'Huu ni upande gani?';

  @override
  String get linkOpen => 'Fungua';

  @override
  String get linkCannotOpen =>
      'Hakuna kitu kwenye simu hii kilichoweza kufungua kiungo hicho.';

  @override
  String get linkCopiedInstead =>
      'Hakuna kilichoweza kufungua kiungo hicho, hivyo tumekinakili.';

  @override
  String get walletOcrCopy => 'Nakili maandishi';

  @override
  String get walletOcrCopied => 'Maandishi yamenakiliwa';

  @override
  String get settingsWalletScenario => 'Tabia ya Mkoba Wangu';

  @override
  String get settingsWalletScenarioNormal => 'Kila kitu kinafanya kazi';

  @override
  String get settingsWalletScenarioQuotaFull => 'Hakuna nafasi iliyobaki';

  @override
  String get settingsWalletScenarioUploadFails => 'Kutuma kunashindikana';

  @override
  String get settingsWalletScenarioOcrFails =>
      'Kusoma kunashindikana mara moja';

  @override
  String get walletActivityTitle => 'Matukio';

  @override
  String get walletActivityEmpty => 'Hakuna lililotokea kwa hati hii bado.';

  @override
  String get eventSignedIn => 'Umeingia';

  @override
  String get eventSignInRefused => 'Jaribio la kuingia limekataliwa';

  @override
  String get eventAccountCreated => 'Akaunti imeundwa';

  @override
  String get eventDocumentCreated => 'Hati imeongezwa';

  @override
  String get eventDocumentUpdated => 'Hati imebadilishwa';

  @override
  String get eventDocumentRevealed => 'Namba imeonyeshwa';

  @override
  String get eventDocumentDeleted => 'Hati imefutwa';

  @override
  String get eventDocumentDownloaded => 'Kiungo cha picha kimetolewa';

  @override
  String get eventShareCreated => 'Kiungo cha kushirikisha kimetengenezwa';

  @override
  String get eventShareResolved => 'Kiungo cha kushirikisha kimefunguliwa';

  @override
  String get eventShareRevoked => 'Kiungo cha kushirikisha kimezimwa';

  @override
  String get eventNoteCreated => 'Dokezo limeundwa';

  @override
  String get eventNoteUpdated => 'Dokezo limebadilishwa';

  @override
  String get eventNoteDeleted => 'Dokezo limefutwa';

  @override
  String get eventNoteRestored => 'Dokezo limerejeshwa';

  @override
  String get eventNoteDocumentAttached => 'Hati imeambatishwa kwenye dokezo';

  @override
  String get eventNoteDocumentDetached => 'Hati imeondolewa kwenye dokezo';

  @override
  String get eventFolderCreated => 'Folda imeundwa';

  @override
  String get eventFolderUpdated => 'Folda imebadilishwa';

  @override
  String get eventFolderDeleted => 'Folda imefutwa';

  @override
  String get eventRecordingCreated => 'Rekodi imehifadhiwa';

  @override
  String get eventRecordingUpdated => 'Rekodi imebadilishwa';

  @override
  String get eventRecordingDeleted => 'Rekodi imefutwa';

  @override
  String get eventRecordingDownloaded => 'Kiungo cha sauti kimetolewa';

  @override
  String get eventTranscriptionRequested => 'Nakala imeombwa';

  @override
  String get eventTranscriptEdited => 'Nakala imesahihishwa';

  @override
  String get eventMinutesRequested => 'Muhtasari umeombwa';

  @override
  String get eventMinutesEdited => 'Muhtasari umehaririwa';

  @override
  String get eventMinutesApproved => 'Muhtasari umethibitishwa';

  @override
  String get eventMinutesExported => 'Kumbukumbu ya mkutano imehamishwa';

  @override
  String get eventExportRequested => 'Nakala ya taarifa zako imeombwa';

  @override
  String get eventExportDownloaded => 'Nakala ya taarifa zako imepakuliwa';

  @override
  String get eventDeletionRequested => 'Ufutaji wa akaunti umeombwa';

  @override
  String get eventDeletionCancelled => 'Ufutaji wa akaunti umesitishwa';

  @override
  String get recurringTitle => 'Pesa inayojirudia';

  @override
  String get txnUnconfirmedBadge => 'Haijathibitishwa';

  @override
  String get txnUnconfirmedWhy =>
      'Ratiba ilirekodi hii kwa ajili yako. Haihesabiwi katika ripoti au bajeti zako hadi uthibitishe kuwa pesa ilihamishwa.';

  @override
  String get txnConfirmAction => 'Thibitisha ilihamishwa';

  @override
  String get txnUnconfirmAction => 'Weka kama haijathibitishwa';

  @override
  String get txnConfirmed =>
      'Imethibitishwa. Sasa inahesabiwa katika ripoti zako.';

  @override
  String get txnUnconfirmed =>
      'Imewekwa kama haijathibitishwa. Haihesabiwi tena katika ripoti zako.';

  @override
  String get noticeRecurringUnnamed => 'Kipengele kinachojirudia';

  @override
  String get noticeQuietRecurringTitle => 'Kitu kilirekodiwa kwa ajili yako';

  @override
  String get noticeQuietRecurringBody => 'Fungua LifePilot uone ni kitu gani.';

  @override
  String get noticeChannelRecurringGenerated =>
      'Vipengele vinavyojirudia vilivyorekodiwa';

  @override
  String get noticeChannelRecurringGeneratedWhy =>
      'Wakati ratiba inarekodi mapato au bili kwa ajili yako';

  @override
  String noticeRecurringRecordedBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Vipengele $count vilirekodiwa kwa ajili yako',
      one: 'Kipengele 1 kilirekodiwa kwa ajili yako',
    );
    return '$_temp0';
  }

  @override
  String noticeRecurringToConfirmBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Vipengele $count vinasubiri uthibitishe kuwa pesa ilihamishwa',
      one: 'Kipengele 1 kinasubiri uthibitishe kuwa pesa ilihamishwa',
    );
    return '$_temp0';
  }

  @override
  String get recurringHubWhy => 'Mapato na bili zinazofika kwa ratiba';

  @override
  String get recurringWhy => 'Kila kimoja hujirekodi siku kinapofika.';

  @override
  String get recurringAdd => 'Kipengele kipya kinachojirudia';

  @override
  String get recurringCreate => 'Kiweke';

  @override
  String get recurringEditTitle => 'Badilisha kipengele';

  @override
  String get recurringDetailTitle => 'Kipengele kinachojirudia';

  @override
  String get recurringEmptyTitle => 'Hakuna kinachojirudia bado';

  @override
  String get recurringEmptyBody =>
      'Weka mshahara, kodi ya nyumba au usajili na kitajirekodi kila mara kinapofika.';

  @override
  String get recurringErrorTitle =>
      'Haikuweza kupakia vipengele vyako vinavyojirudia';

  @override
  String get recurringErrorBody => 'Angalia mtandao wako na ujaribu tena.';

  @override
  String get recurringGoneTitle => 'Kipengele hicho hakipo';

  @override
  String get recurringGoneBody =>
      'Kinaweza kuwa kiliondolewa kwenye kifaa kingine.';

  @override
  String get recurringNoNextOccurrence => 'Hakuna kingine kinachofika';

  @override
  String get recurringNextLabel => 'Kinachofuata';

  @override
  String get recurringGenerateNow => 'Rekodi kinachofika';

  @override
  String get recurringGenerateFailed =>
      'Haikuweza kurekodi kinachofika. Hakuna kilichoongezwa.';

  @override
  String get recurringNothingOwed => 'Hakuna kinachofika bado';

  @override
  String get recurringMoreOwed =>
      'Vingine bado vinafika — rekodi tena ili kukamilisha.';

  @override
  String get recurringNameLabel => 'Jina';

  @override
  String get recurringNameHint => 'Mshahara, Kodi ya nyumba, Intaneti';

  @override
  String get recurringNameRequired => 'Lipe hili jina';

  @override
  String get recurringTypeLabel => 'Pesa inayoingia au kutoka';

  @override
  String get recurringCategoryHint => 'Chagua kundi';

  @override
  String get recurringCategoryRequired => 'Chagua kundi';

  @override
  String get recurringAmountLabel => 'Kiasi kinachotarajiwa';

  @override
  String get recurringAmountRequired => 'Weka kiasi unachotarajia';

  @override
  String get recurringFrequencyLabel => 'Kila baada ya muda gani';

  @override
  String get recurringFrequencyDaily => 'Kila siku';

  @override
  String get recurringFrequencyWeekly => 'Kila wiki';

  @override
  String get recurringFrequencyMonthly => 'Kila mwezi';

  @override
  String get recurringFrequencyQuarterly => 'Kila miezi mitatu';

  @override
  String get recurringFrequencyAnnually => 'Kila mwaka';

  @override
  String get recurringFrequencyCustom => 'Kila siku kadhaa';

  @override
  String get recurringStatusActive => 'Inaendelea';

  @override
  String get recurringStatusPaused => 'Imesimamishwa';

  @override
  String get recurringStatusCancelled => 'Imesitishwa';

  @override
  String get recurringStartLabel => 'Kuanzia';

  @override
  String get recurringEndLabel => 'Hadi';

  @override
  String get recurringEndHint => 'Endelea';

  @override
  String get recurringOpenEnded => 'Hakuna tarehe ya mwisho';

  @override
  String get recurringIntervalLabel => 'Siku kati yake';

  @override
  String get recurringIntervalHelper => 'Kwa mfano 14 kwa kila wiki mbili.';

  @override
  String get recurringIntervalRequired => 'Siku ngapi kati yake?';

  @override
  String get recurringDayOfMonthLabel => 'Siku ya mwezi';

  @override
  String get recurringDayOfWeekLabel => 'Siku ya wiki';

  @override
  String get recurringDayFromStart => 'Sawa na tarehe ya kuanza';

  @override
  String get recurringLastDayOfMonth => 'Siku ya mwisho';

  @override
  String get recurringAutoconfirmLabel => 'Irekodi kama imekwisha lipwa';

  @override
  String get recurringAutoconfirmWhy =>
      'Kiache hiki kimya na kila kipengele kitasubiri uthibitishe kuwa pesa ilihamishwa. Kiwashe kwa mshahara au malipo ya kudumu unayoyategemea.';

  @override
  String get recurringAutoconfirmOn => 'Ndiyo';

  @override
  String get recurringAutoconfirmOff => 'Inasubiri uthibitishe';

  @override
  String get recurringNoteLabel => 'Maelezo';

  @override
  String get recurringAboutSection => 'Maelezo zaidi';

  @override
  String get recurringWrittenLabel => 'Vilivyorekodiwa hadi sasa';

  @override
  String get recurringSaveFailed =>
      'Haikuweza kuhifadhi hiyo. Hakuna kilichobadilika.';

  @override
  String get recurringPause => 'Isimamishe';

  @override
  String get recurringResume => 'Ianzishe tena';

  @override
  String get recurringPaused =>
      'Imesimamishwa. Hakuna kingine kitakachorekodiwa hadi uianzishe tena.';

  @override
  String get recurringResumed =>
      'Imeanzishwa tena. Muda iliyosimamishwa hautarekodiwa.';

  @override
  String get recurringCancel => 'Isitishe';

  @override
  String get recurringCancelTitle => 'Usitishe kipengele hiki?';

  @override
  String get recurringCancelWhy =>
      'Itaacha kurekodi kipya chochote. Kila kilichorekodiwa kitabaki katika shughuli zako.';

  @override
  String get recurringCancelled => 'Imesitishwa';

  @override
  String get recurringCancelledWhy =>
      'Kipengele hiki kilisitishwa. Weka kipya ili kuanza tena.';

  @override
  String recurringNextOn(String date) {
    return 'Kinachofuata $date';
  }

  @override
  String recurringGeneratedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Vipengele $count vilirekodiwa',
      one: 'Kipengele 1 kilirekodiwa',
    );
    return '$_temp0';
  }

  @override
  String recurringWrittenCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Miamala $count',
      one: 'Muamala 1',
      zero: 'Hakuna bado',
    );
    return '$_temp0';
  }

  @override
  String get eventRecurringCreated => 'Uliweka kipengele kinachojirudia';

  @override
  String get eventPositionAccountCreated => 'Ulifungua akaunti';

  @override
  String get eventPositionAccountUpdated => 'Ulibadilisha akaunti';

  @override
  String get eventPositionAssetCreated => 'Ulirekodi mali';

  @override
  String get eventPositionAssetUpdated => 'Ulibadilisha mali';

  @override
  String get eventPositionAssetRevalued => 'Ulithamini upya mali';

  @override
  String get eventPositionLiabilityCreated => 'Ulirekodi deni';

  @override
  String get eventPositionLiabilityUpdated => 'Ulibadilisha deni';

  @override
  String get eventPositionLiabilityAdjusted =>
      'Ulirekebisha kilichobaki kulipwa';

  @override
  String get eventPositionOpeningRecorded => 'Ulirekodi salio la kuanzia';

  @override
  String get eventPositionEntryReversed => 'Ulitengua ingizo';

  @override
  String get eventPositionRateRecorded => 'Ulirekodi kiwango cha ubadilishaji';

  @override
  String get eventPositionRateRemoved => 'Uliondoa kiwango cha ubadilishaji';

  @override
  String get eventStatementExported => 'Ulihamisha taarifa';

  @override
  String get eventStatementSaved => 'Ulihifadhi taarifa';

  @override
  String get eventStatementRemoved => 'Uliondoa taarifa iliyohifadhiwa';

  @override
  String get positionTitle => 'Hali yangu ya kifedha';

  @override
  String get positionSubtitle => 'Ulivyo navyo, unavyodaiwa, na kinachobaki.';

  @override
  String get positionHubWhy => 'Akaunti, mali, madeni na thamani yako halisi';

  @override
  String get positionNetWorth => 'Thamani halisi';

  @override
  String get positionAssets => 'Ulivyo navyo';

  @override
  String get positionLiabilities => 'Unavyodaiwa';

  @override
  String get positionEmptyTitle => 'Bado hakuna kilichorekodiwa';

  @override
  String get positionEmptyBody =>
      'Weka akaunti zako, ulivyo navyo na unavyodaiwa, kisha LifePilot itaonyesha ulipo.';

  @override
  String get positionStartSetup => 'Weka hali yangu';

  @override
  String get positionFinishSetup => 'Maliza kuweka';

  @override
  String positionUnopened(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Rekodi $count bado hazina salio',
      one: 'Rekodi 1 bado haina salio',
    );
    return '$_temp0';
  }

  @override
  String get positionOutOfBalance =>
      'Vitabu hivi havilingani. Hakuna kilichopotea — eleza msaada ulichokuwa ukifanya.';

  @override
  String get positionDuplicateWarning =>
      'Umerekodi fedha au akiba kama mali na pia kama akaunti. Kama ni pesa ileile, inahesabiwa mara mbili.';

  @override
  String get positionLoadFailed => 'Imeshindwa kupakia hali yako';

  @override
  String get positionAccountsTitle => 'Akaunti zangu';

  @override
  String get positionAccountsWhy =>
      'Fedha taslimu, benki, pesa ya simu, akiba na uwekezaji';

  @override
  String get positionAccountsEmptyTitle => 'Bado hakuna akaunti';

  @override
  String get positionAccountsEmptyBody =>
      'Ongeza mahali pesa zako zilipo, na salio la siku unapoanza.';

  @override
  String get positionAddAccount => 'Ongeza akaunti';

  @override
  String get positionEditAccount => 'Hariri akaunti';

  @override
  String get positionAssetsTitle => 'Mali zangu';

  @override
  String get positionAssetsWhy =>
      'Ardhi, majengo, magari na kitu kingine chochote cha thamani';

  @override
  String get positionAssetsEmptyTitle => 'Bado hakuna mali';

  @override
  String get positionAssetsEmptyBody =>
      'Rekodi ardhi, gari au kitu kingine chenye thamani ya kufuatilia.';

  @override
  String get positionAddAsset => 'Ongeza mali';

  @override
  String get positionEditAsset => 'Hariri mali';

  @override
  String get positionLiabilitiesTitle => 'Madeni yangu';

  @override
  String get positionLiabilitiesWhy =>
      'Mikopo, rehani na chochote kilichobaki kulipwa';

  @override
  String get positionLiabilitiesEmptyTitle => 'Hakuna unachodaiwa';

  @override
  String get positionLiabilitiesEmptyBody =>
      'Rekodi mkopo, rehani au salio la kadi ili thamani yako halisi iwe sahihi.';

  @override
  String get positionAddLiability => 'Ongeza deni';

  @override
  String get positionEditLiability => 'Hariri deni';

  @override
  String get positionNameLabel => 'Lipe jina';

  @override
  String get positionNameHint => 'Akaunti ya CRDB';

  @override
  String get positionNameRequired => 'Lipe hili jina utakalolitambua';

  @override
  String get positionTypeLabel => 'Ni aina gani?';

  @override
  String get positionInstitutionLabel => 'Benki au mtoa huduma';

  @override
  String get positionLenderLabel => 'Mkopeshaji';

  @override
  String get positionDescriptionLabel => 'Maelezo';

  @override
  String get positionCurrencyLabel => 'Sarafu';

  @override
  String get positionOpeningBalanceLabel => 'Salio la leo';

  @override
  String get positionOpeningBalanceHelp =>
      'Kilichomo sasa hivi. Haya si mapato — ni mahali unapoanzia.';

  @override
  String get positionValueLabel => 'Ina thamani gani?';

  @override
  String get positionValueHelp =>
      'Makadirio yako yanatosha. Unaweza kuyasasisha baadaye na LifePilot huhifadhi takwimu zote mbili.';

  @override
  String get positionOriginalLabel => 'Kiasi kilichokopwa';

  @override
  String get positionOutstandingLabel => 'Kilichobaki kulipwa';

  @override
  String get positionRateLabel => 'Kiwango cha riba';

  @override
  String get positionRateHelp =>
      'Kwa mwaka, kwa asilimia. Iache wazi kama hakuna.';

  @override
  String get positionRepaymentLabel => 'Marejesho';

  @override
  String get positionRepaymentHint => '240,000 tarehe 5 kila mwezi';

  @override
  String get positionOpenedOnLabel => 'Katika hali hii tangu';

  @override
  String get positionValuedOnLabel => 'Ilithaminiwa tarehe';

  @override
  String get positionAcquiredOnLabel => 'Ilipatikana tarehe';

  @override
  String get positionSave => 'Hifadhi';

  @override
  String get positionSaved => 'Imehifadhiwa';

  @override
  String get positionNoBalanceYet => 'Bado hakuna salio lililorekodiwa';

  @override
  String get positionAddBalance => 'Ongeza salio';

  @override
  String get positionRevalue => 'Sasisha thamani';

  @override
  String get positionRevalueTitle => 'Ina thamani gani sasa?';

  @override
  String get positionAdjust => 'Sasisha kilichobaki';

  @override
  String get positionAdjustTitle => 'Kiasi gani kimebaki kulipwa?';

  @override
  String get positionRestateNote =>
      'Takwimu iliyotangulia huhifadhiwa, ili uweze kuona kilichobadilika.';

  @override
  String get positionMemoLabel => 'Kwa nini? (si lazima)';

  @override
  String get positionMemoHint => 'Makadirio ya dalali';

  @override
  String get positionAcquiredAfterValued =>
      'Hii ilithaminiwa kabla ya tarehe ilipopatikana';

  @override
  String get positionHistoryTitle => 'Yaliyorekodiwa';

  @override
  String get positionHistoryWhy =>
      'Kila mabadiliko ya hali yako, na yalipoanza kutumika';

  @override
  String get positionHistoryEmpty => 'Bado hakuna kilichorekodiwa.';

  @override
  String get positionReverse => 'Tengua hili';

  @override
  String get positionReverseConfirm =>
      'Utengue ingizo hili? La asili linabaki, na utenguzi unarekodiwa kando yake.';

  @override
  String get positionReversed => 'Ingizo limetenguliwa';

  @override
  String get positionReversesEntry => 'Inatengua ingizo la awali';

  @override
  String get positionSourceOpening => 'Salio la kuanzia';

  @override
  String get positionSourceValuation => 'Tathmini ya thamani';

  @override
  String get positionSourceAdjustment => 'Marekebisho';

  @override
  String get positionSourceReversal => 'Utenguzi';

  @override
  String get positionAccountCash => 'Fedha taslimu';

  @override
  String get positionAccountBank => 'Akaunti ya benki';

  @override
  String get positionAccountMobileMoney => 'Pesa ya simu';

  @override
  String get positionAccountSavings => 'Akaunti ya akiba';

  @override
  String get positionAccountInvestment => 'Akaunti ya uwekezaji';

  @override
  String get positionAssetCash => 'Fedha na mfano wake';

  @override
  String get positionAssetSavings => 'Akiba na uwekezaji';

  @override
  String get positionAssetLand => 'Ardhi';

  @override
  String get positionAssetBuilding => 'Jengo au mali isiyohamishika';

  @override
  String get positionAssetVehicle => 'Gari';

  @override
  String get positionAssetEquipment => 'Vifaa au vitu vya thamani';

  @override
  String get positionDebtBankLoan => 'Mkopo wa benki';

  @override
  String get positionDebtPersonalLoan => 'Mkopo binafsi';

  @override
  String get positionDebtMortgage => 'Rehani';

  @override
  String get positionDebtVehicle => 'Mkopo wa gari';

  @override
  String get positionDebtCreditCard => 'Kadi ya mkopo';

  @override
  String get positionKindOther => 'Nyingine';

  @override
  String get positionSetupTitle => 'Ulipo leo';

  @override
  String positionSetupStep(int number, int total) {
    return 'Hatua $number kati ya $total';
  }

  @override
  String get positionSetupIntro =>
      'Rekodi ulivyo navyo, unavyomiliki na unavyodaiwa. Hakuna kinachohesabika kama mapato au matumizi — ni mwanzo wako tu.';

  @override
  String get positionSetupStepAccounts => 'Akaunti zako';

  @override
  String get positionSetupStepAssets => 'Unavyomiliki';

  @override
  String get positionSetupStepLiabilities => 'Unavyodaiwa';

  @override
  String get positionSetupStepReview => 'Hali inayobaki';

  @override
  String get positionSetupSkip => 'Ruka kwa sasa';

  @override
  String get positionSetupSkipNote =>
      'Unaweza kurudi kuongeza hii wakati wowote.';

  @override
  String get positionSetupNext => 'Endelea';

  @override
  String get positionSetupFinish => 'Inaonekana sahihi';

  @override
  String get positionSetupDone => 'Hali yako imewekwa';

  @override
  String get positionSetupDoneBody =>
      'LifePilot itaiweka sawa unapoendelea kurekodi pesa zinazoingia na kutoka.';

  @override
  String get positionNotIncome =>
      'Salio la kuanzia si mapato. Halitaonekana katika ripoti wala bajeti zako.';

  @override
  String get positionBalanceDebit => 'Ndani';

  @override
  String get positionBalanceCredit => 'Nje';

  @override
  String get eventRecurringUpdated => 'Ulibadilisha kipengele kinachojirudia';

  @override
  String get eventRecurringCancelled => 'Ulisitisha kipengele kinachojirudia';

  @override
  String get eventRecurringGenerated => 'Vipengele vilivyopangwa vilirekodiwa';

  @override
  String get eventTransactionConfirmed => 'Ulithibitisha muamala';

  @override
  String get eventTransactionUnconfirmed =>
      'Uliweka muamala kama haujathibitishwa';

  @override
  String get eventCategoryRefiled =>
      'Ulihamisha kumbukumbu kwenda kundi lingine';

  @override
  String get activityTitle => 'Matukio ya karibuni';

  @override
  String get activityWhy => 'Yaliyotokea kwenye akaunti yako, mapya kwanza.';

  @override
  String get activityEmptyTitle => 'Hakuna kumbukumbu bado';

  @override
  String get activityEmptyBody =>
      'Kuingia, kufungua picha na kushirikisha hati — yote yanaandikwa hapa.';

  @override
  String get activityFailed => 'Hatukuweza kupakia matukio yako';

  @override
  String get activityRefusedWhy =>
      'Mtu aliingia kwa akaunti ya Google isiyo yako na akazuiwa. Kama hukuwa wewe, anwani imeandikwa pembeni.';

  @override
  String activityFrom(String address) {
    return 'kutoka $address';
  }

  @override
  String get navFinance => 'Fedha';

  @override
  String get financeSubtitle => 'Kila kitu kuhusu pesa, mahali pamoja.';

  @override
  String get financeActivityWhy => 'Kila muamala, unaoweza kutafutwa';

  @override
  String get financeBudgetsWhy => 'Ulichopanga, na kilichosalia';

  @override
  String get financeGoalsWhy => 'Unachowekea akiba';

  @override
  String get financeReportsWhy => 'Pesa zilipokwenda, mwezi kwa mwezi';

  @override
  String financeBudgetCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Bajeti $count mwezi huu',
      one: 'Bajeti 1 mwezi huu',
      zero: 'Hakuna bajeti mwezi huu',
    );
    return '$_temp0';
  }

  @override
  String financeGoalCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Malengo $count',
      one: 'Lengo 1',
      zero: 'Hakuna malengo bado',
    );
    return '$_temp0';
  }

  @override
  String get accountCopyTitle => 'Nakala ya taarifa zako';

  @override
  String get accountCopyNone =>
      'Kila kitu kwenye akaunti yako, kama faili moja unaloweza kulihifadhi.';

  @override
  String get accountCopyAsk => 'Tayarisha nakala';

  @override
  String get accountCopyWorking => 'Tunatayarisha nakala yako';

  @override
  String get accountCopyWorkingBody =>
      'Hii inaweza kuchukua dakika moja. Unaweza kuondoka kwenye skrini hii.';

  @override
  String get accountCopyReady => 'Nakala yako ipo tayari';

  @override
  String get accountCopyLink =>
      'Kiungo kilicho hapa chini kinafanya kazi kwa dakika kadhaa.';

  @override
  String get accountCopyAgain => 'Tayarisha nakala mpya';

  @override
  String get accountCopyWarning =>
      'Faili hili lina namba za hati zako na maandishi yote ya mikutano yako, kwa maandishi ya wazi. Liweke mahali salama.';

  @override
  String get accountCopyFailedAction => 'Jaribu tena';

  @override
  String get accountExportPending => 'Nakala yako inaendelea kutayarishwa.';

  @override
  String get accountExportNone => 'Hujaomba nakala bado.';

  @override
  String get accountExportFailed => 'Hatukuweza kutayarisha nakala yako.';

  @override
  String get accountDeletionStarted => 'Akaunti yako inafutwa tayari.';

  @override
  String get accountLeaveTitle => 'Futa akaunti yangu';

  @override
  String get accountLeaveBody =>
      'Kila kitu kitaondoka: miamala, bajeti, malengo, hati, madokezo na rekodi zako.';

  @override
  String get accountLeaveQuestion => 'Ufute akaunti yako?';

  @override
  String get accountLeaveExplain =>
      'Hakuna kinachofutwa leo. Akaunti yako inaendelea kufanya kazi, na unaweza kusitisha wakati wowote kabla ya tarehe tutakayokupa.';

  @override
  String get accountLeaveConfirm => 'Ndiyo, ifute';

  @override
  String get accountLeavingTitle => 'Akaunti yako imepangwa kufutwa';

  @override
  String accountLeavingOn(String date) {
    return 'Kila kitu kitafutwa tarehe $date.';
  }

  @override
  String get accountLeavingNoDate => 'Tarehe haijawekwa bado.';

  @override
  String get accountLeavingKeep => 'Nitunzie akaunti yangu';

  @override
  String get accountLeavingKept =>
      'Akaunti yako haipo tena kwenye mpango wa kufutwa.';

  @override
  String get accountLeavingNote =>
      'Hadi wakati huo hakuna kinachobadilika: akaunti yako inafanya kazi kama kawaida, na kusitisha hakuna gharama.';

  @override
  String get accountRightsFailed => 'Hatukuweza kufikia akaunti yako kwa sasa.';

  @override
  String get settingsNoticesScenario => 'Kikasha cha taarifa';

  @override
  String get settingsNoticesScenarioNormal => 'Kila kitu kinafanya kazi';

  @override
  String get settingsNoticesScenarioEmpty =>
      'Akaunti tulivu, hakuna taarifa yoyote';

  @override
  String get settingsNoticesScenarioSaving =>
      'Kuhifadhi mpangilio kunashindikana';

  @override
  String get settingsAccountScenario => 'Haki za taarifa';

  @override
  String get settingsAccountScenarioNormal => 'Kila kitu kinafanya kazi';

  @override
  String get settingsAccountScenarioSlow => 'Nakala haiwi tayari kamwe';

  @override
  String get settingsAccountScenarioFails =>
      'Kutayarisha nakala kunashindikana';

  @override
  String get settingsAccountScenarioPurging => 'Ufutaji umeanza tayari';

  @override
  String get walletStorageWhat => 'Hati na rekodi';

  @override
  String get meetNoSpace => 'Nafasi iliyobaki haitoshi kwa rekodi hii.';

  @override
  String get settingsMeetingsScenario => 'Kinasa Mikutano';

  @override
  String get settingsMeetingsScenarioNormal => 'Kila kitu kinafanya kazi';

  @override
  String get settingsMeetingsScenarioLoading => 'Orodha haifunguki';

  @override
  String get settingsMeetingsScenarioNoTranscriber =>
      'Seva hii haiwezi kuandika maneno';

  @override
  String get settingsMeetingsScenarioSilent => 'Rekodi haina maneno';

  @override
  String get settingsMeetingsScenarioAllowance => 'Kiasi cha siku kimetumika';

  @override
  String get settingsMeetingsScenarioNothing =>
      'Hakuna kinachoonekana kama uamuzi';

  @override
  String get settingsMeetingsScenarioUpload => 'Kupakia kunashindikana';

  @override
  String get settingsMeetingsScenarioNoSpace => 'Akaunti imejaa';

  @override
  String get organizeTitle => 'Panga';

  @override
  String get organizeSubtitle => 'Hati zako, madokezo yako na mikutano yako.';

  @override
  String get organizeWallet => 'Mkoba Wangu';

  @override
  String get organizeWalletWhy => 'Vitambulisho, leseni na vyeti';

  @override
  String get organizeNotes => 'Daftari';

  @override
  String get organizeNotesWhy => 'Madokezo, folda na vikumbusho';

  @override
  String get noteUntitled => 'Bila kichwa';

  @override
  String get noteSourceWritten => 'Iliyoandikwa';

  @override
  String get noteSourceMinutes => 'Kutoka kwenye mkutano';

  @override
  String get noteReminderNone => 'Hakuna ukumbusho';

  @override
  String get noteReminderScheduled => 'Ukumbusho umewekwa';

  @override
  String get noteReminderDue => 'Umefika';

  @override
  String get noteReminderSent => 'Umekumbushwa';

  @override
  String get noteReminderToday => 'Leo';

  @override
  String get noteReminderLabel => 'Nikumbushe';

  @override
  String get noteReminderChoose => 'Lini?';

  @override
  String get noteReminderClear => 'Bila ukumbusho';

  @override
  String get noteReminderThisEvening => 'Jioni hii';

  @override
  String get noteReminderTomorrow => 'Kesho asubuhi';

  @override
  String get noteReminderNextWeek => 'Wiki ijayo';

  @override
  String get noteReminderPick => 'Chagua siku na saa';

  @override
  String get noteReminderNotAllowed =>
      'LifePilot inahitaji ruhusa ili kukukumbusha. Unaweza kuruhusu kwenye mipangilio.';

  @override
  String get notesTitle => 'Daftari';

  @override
  String get notesSearchHint => 'Tafuta madokezo';

  @override
  String get notesEmptyTitle => 'Hakuna kilichoandikwa bado';

  @override
  String get notesEmptyBody =>
      'Weka wazo, namba ya simu, au kilichoamuliwa kwenye mkutano.';

  @override
  String get notesNoMatchesTitle => 'Hakuna kinacholingana';

  @override
  String get notesNoMatchesBody => 'Jaribu neno lingine, au onyesha yote.';

  @override
  String get notesShowAll => 'Onyesha yote';

  @override
  String get notesLoadFailedTitle => 'Haikuweza kupakia madokezo yako';

  @override
  String get notesFilterAll => 'Yote';

  @override
  String get notesFilterUnfiled => 'Hazipo kwenye folda';

  @override
  String get notesFilterReminders => 'Zenye ukumbusho';

  @override
  String get notesFilterBin => 'Tupio';

  @override
  String get noteNew => 'Dokeza jipya';

  @override
  String get notesFolders => 'Folda';

  @override
  String get noteTitleHint => 'Kichwa';

  @override
  String get noteBodyHint => 'Andika kitu';

  @override
  String get noteSave => 'Hifadhi';

  @override
  String get noteSaved => 'Imehifadhiwa';

  @override
  String get noteSaveFailed => 'Haikuhifadhiwa. Ulichoandika kingali hapa.';

  @override
  String get noteSaving => 'Inahifadhi…';

  @override
  String get noteUnsaved => 'Haijahifadhiwa bado';

  @override
  String get noteEmpty =>
      'Dokezo linahitaji kichwa au kitu kilichoandikwa ndani.';

  @override
  String get noteDelete => 'Futa dokezo';

  @override
  String get noteDeleteConfirm =>
      'Futa dokezo hili? Unaweza kulirudisha kutoka kwenye tupio.';

  @override
  String get noteDeleted => 'Dokezo limefutwa';

  @override
  String get noteRestore => 'Rudisha';

  @override
  String get noteRestored => 'Dokezo limerudishwa';

  @override
  String get noteInBin => 'Dokezo hili lipo kwenye tupio.';

  @override
  String get noteGoneTitle => 'Dokezo hili halipo tena';

  @override
  String get noteGoneBody => 'Inawezekana lilifutwa kwenye kifaa kingine.';

  @override
  String get noteDraftFoundTitle => 'Mabadiliko hayajahifadhiwa';

  @override
  String get noteDraftFoundBody =>
      'LifePilot ilihifadhi ulichokuwa unaandika. Ukitake, au urudi kwenye dokezo lililohifadhiwa?';

  @override
  String get noteDraftKeep => 'Endelea nacho';

  @override
  String get noteDraftDiscard => 'Tumia dokezo lililohifadhiwa';

  @override
  String get noteDraftKeptNote =>
      'Unachoandika huhifadhiwa kwenye simu hii hadi kihifadhiwe.';

  @override
  String get noteFolderLabel => 'Folda';

  @override
  String get noteFolderNone => 'Hakuna folda';

  @override
  String get noteFolderChoose => 'Chagua folda';

  @override
  String get noteTagsLabel => 'Lebo';

  @override
  String get noteTagsHint => 'Ongeza lebo';

  @override
  String get noteHistoryLabel => 'Matukio';

  @override
  String get noteHistoryNone => 'Hakuna kumbukumbu bado';

  @override
  String get noteAttachmentsLabel => 'Hati';

  @override
  String get noteAttach => 'Ambatisha hati';

  @override
  String get noteAttachNone => 'Hakuna kilichoambatishwa';

  @override
  String get noteAttachEmptyWallet =>
      'Mkoba wako ni mtupu. Ongeza hati kwanza.';

  @override
  String get noteDetach => 'Ondoa';

  @override
  String get foldersTitle => 'Folda';

  @override
  String get folderEmpty => 'Tupu';

  @override
  String get folderNew => 'Folda jipya';

  @override
  String get folderRename => 'Badilisha jina';

  @override
  String get folderMove => 'Hamisha';

  @override
  String get folderMoveToTop => 'Kiwango cha juu';

  @override
  String get folderDelete => 'Futa folda';

  @override
  String get folderDeleteConfirm =>
      'Futa folda hii? Vilivyomo vitapanda kiwango kimoja — hakuna kinachopotea.';

  @override
  String get folderDeleted => 'Folda imefutwa';

  @override
  String get folderNameLabel => 'Jina';

  @override
  String get folderNameHint => 'Kazi';

  @override
  String get foldersEmptyTitle => 'Hakuna folda bado';

  @override
  String get foldersEmptyBody =>
      'Folda ni za hiari. Dokezo lisilo na folda bado ni dokezo.';

  @override
  String noteReminderInDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Baada ya siku $count',
      one: 'Baada ya siku moja',
    );
    return '$_temp0';
  }

  @override
  String noteReminderWasDue(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Ulipaswa siku $count zilizopita',
      one: 'Ulipaswa jana',
    );
    return '$_temp0';
  }

  @override
  String folderNoteCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Madokezo $count',
      one: 'Dokezo 1',
      zero: 'Hakuna madokezo',
    );
    return '$_temp0';
  }

  @override
  String folderChildCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Folda $count',
      one: 'Folda 1',
    );
    return '$_temp0';
  }

  @override
  String noteAttachmentCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Hati $count',
      one: 'Hati 1',
    );
    return '$_temp0';
  }

  @override
  String notesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Madokezo $count',
      one: 'Dokezo 1',
      zero: 'Hakuna madokezo',
    );
    return '$_temp0';
  }

  @override
  String folderDepthReached(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Folda zinaweza kuwa na viwango $count.',
    );
    return '$_temp0';
  }

  @override
  String noteDraftSavedAt(String when) {
    return 'Imehifadhiwa saa $when';
  }

  @override
  String noteSavedAt(String when) {
    return 'Imehifadhiwa $when';
  }

  @override
  String noteReminderAt(String when) {
    return 'Nikumbushe $when';
  }

  @override
  String get actionMore => 'Zaidi';

  @override
  String get settingsNotesScenario => 'Tabia ya Daftari';

  @override
  String get settingsNotesScenarioNormal => 'Kila kitu kinafanya kazi';

  @override
  String get settingsNotesScenarioDraft => 'Mabadiliko yanasubiri';

  @override
  String get settingsNotesScenarioSaving => 'Kuhifadhi kunashindikana';

  @override
  String get payMethodCash => 'Taslimu';

  @override
  String get payMethodMobile => 'Pesa ya simu';

  @override
  String get payMethodBank => 'Benki';

  @override
  String get payMethodCard => 'Kadi';

  @override
  String get txnPaidTo => 'Imelipwa kwa';

  @override
  String get txnReceivedFrom => 'Imepokewa kutoka';

  @override
  String get txnMerchantHint => 'Duka, mtu au kampuni';

  @override
  String get txnPaymentMethod => 'Jinsi ilivyolipwa';

  @override
  String get txnPaymentMethodNone => 'Haijatajwa';

  @override
  String get txnNotes => 'Maelezo ya ziada';

  @override
  String get txnNotesHint => 'Chochote kingine cha kuhifadhi';

  @override
  String get txnAccount => 'Akaunti ipi?';

  @override
  String get txnAccountNone => 'Haifuatiliwi';

  @override
  String get txnMovedAgainst => 'Upande wa pili kulikuwa na nini?';

  @override
  String get txnCounterpartNothing => 'Hakuna kingine';

  @override
  String get txnCounterpartAccount => 'Akaunti yangu nyingine';

  @override
  String get txnCounterpartLiability => 'Mkopo au deni';

  @override
  String get txnCounterpartAsset => 'Kitu ninachomiliki';

  @override
  String get txnCounterpartPick => 'Kipi?';

  @override
  String get txnInterest => 'Sehemu ya riba';

  @override
  String get txnInterestHelper =>
      'Sehemu ya malipo haya ambayo ni riba. Iliyobaki inapunguza deni lako.';

  @override
  String get txnMovementTransfer =>
      'Itarekodiwa kama uhamisho kati ya akaunti zako — si mapato wala matumizi.';

  @override
  String get txnMovementLoanReceived =>
      'Itarekodiwa kama mkopo uliopokelewa. Si mapato: unachoshikilia na unachodaiwa vyote vinaongezeka.';

  @override
  String get txnMovementLoanRepaid =>
      'Mtaji unapunguza deni lako. Riba pekee ndiyo matumizi.';

  @override
  String get txnMovementAssetBought =>
      'Itarekodiwa kama ununuzi, si matumizi — kitu kimoja unachomiliki kinakuwa kingine.';

  @override
  String get txnMovementAssetSold =>
      'Itarekodiwa kama mauzo. Faida au hasara dhidi ya thamani iliyorekodiwa huhifadhiwa peke yake.';

  @override
  String get txnNotPosted =>
      'Hakuna akaunti iliyotajwa, kwa hiyo hii haitabadilisha salio lolote.';

  @override
  String get positionAsOfTitle => 'Ilivyokuwa';

  @override
  String get positionAsOfToday => 'Leo';

  @override
  String get positionAsOfPick => 'Chagua tarehe';

  @override
  String get positionAsOfNote =>
      'Inaonyesha hali ilivyokuwa tarehe hii. Chochote kilichorekodiwa kwa siku ya baadaye hakimo.';

  @override
  String positionOpenedAfter(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Rekodi $count hazikuwepo tarehe hii.',
      one: 'Rekodi moja haikuwepo tarehe hii.',
    );
    return '$_temp0';
  }

  @override
  String get positionReconcile => 'Kagua vitabu';

  @override
  String get positionReconcileTitle => 'Kukagua vitabu';

  @override
  String get positionReconcileIntro =>
      'Kila kilichorekodiwa kinalinganishwa na kila kilichoingizwa. Hakuna kinachobadilishwa.';

  @override
  String get positionReconciled => 'Kila kitu kinakubaliana';

  @override
  String get positionReconciledBody =>
      'Kila ingizo linalingana na mlingano wa uhasibu unashikilia kwa kila sarafu.';

  @override
  String positionReconcileProblems(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Vitu $count vinahitaji kuangaliwa',
      one: 'Kitu kimoja kinahitaji kuangaliwa',
    );
    return '$_temp0';
  }

  @override
  String positionReconcileChecked(int entries, int accounts) {
    return 'Maingizo $entries, akaunti $accounts';
  }

  @override
  String get positionUnbalanced => 'Maingizo yasiyolingana';

  @override
  String get positionOrphaned => 'Mistari isiyo na akaunti';

  @override
  String get positionUnposted => 'Zimerekodiwa lakini hazipo kwenye vitabu';

  @override
  String get positionDoubled => 'Zipo kwenye vitabu mara mbili';

  @override
  String get positionReconcileCurrencies => 'Sarafu zisizolingana';

  @override
  String get positionReconcileNoFix =>
      'Hakuna kinachorekebishwa hapa kiotomatiki. Takwimu isiyokubaliana inafaa kueleweka kabla ya kubadilishwa.';

  @override
  String get positionRates => 'Viwango vya ubadilishaji';

  @override
  String get positionRatesTitle => 'Viwango vya ubadilishaji';

  @override
  String get positionRatesIntro =>
      'Thamani ya sarafu siku fulani. Hutumika tu unapoomba kuona kila kitu katika sarafu moja.';

  @override
  String get positionRatesEmptyTitle => 'Hakuna viwango vilivyorekodiwa';

  @override
  String get positionRatesEmptyBody =>
      'Rekodi kimoja na hali yako ya kifedha itaonyeshwa katika sarafu moja.';

  @override
  String get positionRateAdd => 'Rekodi kiwango';

  @override
  String get positionRateFrom => 'Kutoka';

  @override
  String get positionRateTo => 'Kwenda';

  @override
  String get positionRateOn => 'Inatumika kuanzia';

  @override
  String get positionRateNote => 'Dokezo';

  @override
  String get positionRateNoteHint => 'Ilikotoka';

  @override
  String get positionRateRemove => 'Ondoa';

  @override
  String get positionRateRemoved => 'Kiwango kimeondolewa';

  @override
  String get positionRateSaved => 'Kiwango kimerekodiwa';

  @override
  String get positionRatesHistory =>
      'Kiwango hakibadilishwi kamwe — rekodi sahihi kwa tarehe yake na vyote viwili vitahifadhiwa.';

  @override
  String get positionReportIn => 'Onyesha kila kitu katika';

  @override
  String get positionReportEach => 'Kila sarafu peke yake';

  @override
  String get positionConvertedNote =>
      'Imebadilishwa kwa kiwango kilichorekodiwa kwa tarehe hii. Takwimu halisi zimeonyeshwa juu.';

  @override
  String positionUnconvertible(String code) {
    return '$code haina kiwango kilichorekodiwa, kwa hiyo hakuna jumla ya pamoja.';
  }

  @override
  String get positionCombined => 'Kila kitu pamoja';

  @override
  String get dashTypeIt => 'Iandike';

  @override
  String get settingsTrustedSave => 'Hifadhi mara moja rekodi zilizo wazi';

  @override
  String get settingsTrustedSaveHelp =>
      'Kila kitu tulichosikia kikiwa wazi, rekodi huhifadhiwa mara tu unapomaliza kuzungumza. Unapata sekunde chache za kutengua.';

  @override
  String get voiceSavedAutomatically => 'Imehifadhiwa kiotomatiki';

  @override
  String get actionUndo => 'Tengua';

  @override
  String get voiceUndone => 'Imeondolewa';

  @override
  String get voiceUndoFailed =>
      'Hilo halikuweza kutenguliwa. Fungua rekodi ili uiondoe.';

  @override
  String get voiceEnterBudgetManually => 'Weka bajeti kwa kuandika';

  @override
  String get voiceEnterGoalManually => 'Weka lengo kwa kuandika';

  @override
  String get statementsTitle => 'Taarifa za kifedha';

  @override
  String get statementsIntro =>
      'Ulichopata na kutumia, unachomiliki na unachodaiwa, na jinsi vyote vinavyobadilika.';

  @override
  String get statementsIncomeTile => 'Taarifa ya mapato';

  @override
  String get statementsIncomeTileBody =>
      'Mapato na matumizi kwa kundi, kwa kipindi chochote';

  @override
  String get statementsPositionTile => 'Taarifa ya hali ya kifedha';

  @override
  String get statementsPositionTileBody =>
      'Unachomiliki na unachodaiwa kwa tarehe moja';

  @override
  String get statementsComparativeTile => 'Ulinganisho';

  @override
  String get statementsComparativeTileBody => 'Kipindi kimoja dhidi ya kingine';

  @override
  String get statementsSavedTile => 'Taarifa zilizohifadhiwa';

  @override
  String get statementsSavedTileBody =>
      'Nakala ulizotoa, pamoja na takwimu zake';

  @override
  String get stmtPeriodMonth => 'Mwezi';

  @override
  String get stmtPeriodQuarter => 'Robo mwaka';

  @override
  String get stmtPeriodHalf => 'Nusu mwaka';

  @override
  String get stmtPeriodYear => 'Mwaka';

  @override
  String get stmtPeriodMonths => 'Miezi';

  @override
  String get stmtPeriodCustom => 'Tarehe kamili';

  @override
  String get stmtPeriodFrom => 'Kuanzia';

  @override
  String get stmtPeriodTo => 'Hadi';

  @override
  String get stmtPeriodIncomplete =>
      'Chagua tarehe zote mbili ili kuona taarifa hii.';

  @override
  String get stmtPeriodPrevious => 'Kipindi cha awali';

  @override
  String get stmtPeriodNext => 'Kipindi kinachofuata';

  @override
  String get stmtWholeMonths =>
      'Miezi kamili pekee — ya kwanza ya mmoja hadi ya mwisho ya mwingine.';

  @override
  String stmtAsAt(String date) {
    return 'Kufikia $date';
  }

  @override
  String get stmtPickDate => 'Chagua tarehe';

  @override
  String get stmtToday => 'Leo';

  @override
  String get stmtIncomeHeading => 'Mapato';

  @override
  String get stmtExpensesHeading => 'Matumizi';

  @override
  String get stmtAssetsHeading => 'Mali';

  @override
  String get stmtLiabilitiesHeading => 'Madeni';

  @override
  String get stmtTotalIncome => 'Jumla ya mapato';

  @override
  String get stmtTotalExpenses => 'Jumla ya matumizi';

  @override
  String get stmtTotalAssets => 'Jumla ya mali';

  @override
  String get stmtTotalLiabilities => 'Jumla ya madeni';

  @override
  String get stmtNet => 'Halisi';

  @override
  String get stmtNetSurplus => 'Ziada halisi';

  @override
  String get stmtNetDeficit => 'Upungufu halisi';

  @override
  String get stmtNetWorth => 'Thamani halisi';

  @override
  String get stmtSectionEarned => 'Mapato ya kazi';

  @override
  String get stmtSectionAssetIncome => 'Mapato ya mali';

  @override
  String get stmtSectionSupport => 'Msaada na mapokezi mengine';

  @override
  String get stmtSectionEveryday => 'Matumizi ya kila siku';

  @override
  String get stmtSectionHome => 'Nyumbani';

  @override
  String get stmtSectionPeople => 'Familia na afya';

  @override
  String get stmtSectionObligations => 'Wajibu';

  @override
  String get stmtSectionOther => 'Nyingine';

  @override
  String get stmtSectionCash => 'Fedha taslimu';

  @override
  String get stmtSectionBank => 'Benki na pesa ya simu';

  @override
  String get stmtSectionSavings => 'Akiba na uwekezaji';

  @override
  String get stmtSectionProperty => 'Ardhi na majengo';

  @override
  String get stmtSectionVehicles => 'Magari na vifaa';

  @override
  String get stmtSectionOtherAssets => 'Mali nyingine';

  @override
  String get stmtSectionLoans => 'Mikopo';

  @override
  String get stmtSectionMortgages => 'Rehani na mikopo ya magari';

  @override
  String get stmtSectionCards => 'Kadi za mkopo';

  @override
  String get stmtSectionOtherDebts => 'Madeni mengine';

  @override
  String get stmtNotesTitle => 'Ya kujua kuhusu takwimu hizi';

  @override
  String stmtNoteUnposted(int count) {
    return 'Miamala $count iliyorekodiwa haitaji akaunti, kwa hiyo haimo kwenye takwimu hizi.';
  }

  @override
  String stmtNoteStaleValuation(int count) {
    return 'Mali $count zilithaminiwa mara ya mwisho zaidi ya miezi kumi na minane iliyopita. Thamani yake leo inaweza kuwa tofauti.';
  }

  @override
  String stmtNoteUnconverted(String code) {
    return '$code haina kiwango cha ubadilishaji kilichorekodiwa, kwa hiyo inaonyeshwa peke yake na haimo kwenye jumla yoyote ya pamoja.';
  }

  @override
  String get stmtNoteOutOfBalance =>
      'Vitabu hivi havilingani. Takwimu zinaonyeshwa kama zilivyorekodiwa na zinapaswa kuchunguzwa badala ya kutegemewa.';

  @override
  String get stmtUnreliable => 'Chukulia taarifa hii kama ya muda';

  @override
  String get stmtNothingRecorded => 'Hakuna kilichorekodiwa kwa kipindi hiki.';

  @override
  String get stmtNothingHeld =>
      'Hakuna kilichorekodiwa kama kinachomilikiwa au kinachodaiwa kwa tarehe hii.';

  @override
  String stmtEntries(int count) {
    return 'Maingizo $count';
  }

  @override
  String get stmtEntriesTitle => 'Maingizo ya mstari huu';

  @override
  String get stmtEntriesNone =>
      'Hakuna maingizo ya mstari huu katika kipindi hiki.';

  @override
  String get stmtOpenTransaction => 'Fungua muamala';

  @override
  String stmtAgainst(String period) {
    return 'dhidi ya $period';
  }

  @override
  String get stmtWas => 'Ilikuwa';

  @override
  String get stmtNow => 'Sasa';

  @override
  String get stmtNoBaseline => 'hakuna kulinganisha';

  @override
  String get stmtNoBaselineWhy =>
      'Hakukuwa na kitu katika kipindi cha awali cha kulinganisha, kwa hiyo hakuna asilimia inayoonyeshwa. Kiasi bado ni kamili.';

  @override
  String get stmtUnchanged => 'hakuna mabadiliko';

  @override
  String get stmtBySection => 'Kwa sehemu';

  @override
  String get stmtSaveCopy => 'Hifadhi nakala';

  @override
  String get stmtKept => 'Nakala imehifadhiwa';

  @override
  String get stmtSavedNoneTitle => 'Hakuna nakala zilizohifadhiwa bado';

  @override
  String get stmtSavedNoneBody =>
      'Hifadhi nakala ya taarifa na itawekwa na takwimu zake za wakati huo, ili marekebisho ya baadaye yasiibadilishe bila wewe kujua.';

  @override
  String stmtIssuedOn(String date) {
    return 'Ilitolewa $date';
  }

  @override
  String get stmtAsIssued => 'Kama ilivyotolewa';

  @override
  String get stmtReadsNow => 'Inasomeka sasa';

  @override
  String get stmtOvertaken =>
      'Nakala hii ilitolewa awali. Marekebisho ya baadaye yanafanya kipindi hicho kisomeke tofauti sasa.';

  @override
  String get stmtStillTrue =>
      'Hakuna kilichobadilika tangu nakala hii itolewe.';

  @override
  String get stmtForget => 'Ondoa nakala hii';

  @override
  String get stmtForgotten => 'Nakala imeondolewa';

  @override
  String get stmtTrendIntro => 'Gusa ili kufungua taarifa ya mapato.';

  @override
  String get stmtWhereItWent => 'Yalikokwenda';

  @override
  String get stmtWhereItCame => 'Yalikotoka';

  @override
  String get stmtExportElsewhere =>
      'Nakala za PDF na lahajedwali huandaliwa na seva. Bado hazipatikani kwenye simu.';

  @override
  String get currencySearchHint => 'Tafuta kwa jina, msimbo au alama';

  @override
  String get currencySearchNone => 'Hakuna sarafu inayolingana na hiyo.';

  @override
  String get txnCurrency => 'Sarafu';

  @override
  String get countrySearchHint => 'Tafuta kwa jina, msimbo au msimbo wa simu';

  @override
  String get countrySearchNone => 'Hakuna nchi inayolingana na hiyo.';

  @override
  String get eventPositionExchanged => 'Sarafu imebadilishwa';

  @override
  String get exchangeTitle => 'Badilisha sarafu';

  @override
  String get exchangeIntro =>
      'Hamisha fedha kati ya akaunti zako mbili zenye sarafu tofauti. Weka kilichotoka na kilichoingia — kiwango kinafuata kutoka hizo.';

  @override
  String get exchangeFrom => 'Kutoka';

  @override
  String get exchangeTo => 'Kwenda';

  @override
  String get exchangeLeaving => 'Kiasi kinachotoka';

  @override
  String get exchangeArriving => 'Kiasi kinachoingia';

  @override
  String get exchangeFee => 'Ada';

  @override
  String get exchangeFeeHelper =>
      'Inatozwa kwenye akaunti fedha ilipotoka, na inarekodiwa kama matumizi.';

  @override
  String get exchangeOn => 'Tarehe';

  @override
  String get exchangeSave => 'Rekodi ubadilishaji';

  @override
  String get exchangeSaved => 'Ubadilishaji umerekodiwa';

  @override
  String get exchangeSameCurrency =>
      'Akaunti zote mbili ziko katika sarafu moja. Rekodi uhamisho badala yake.';

  @override
  String get exchangeWillRecord =>
      'Maingizo mawili yenye uwiano yatarekodiwa, moja kwa kila sarafu. Hakuna linalohesabiwa kama mapato au matumizi.';

  @override
  String get exchangeWillRecordWithFee =>
      'Maingizo mawili yenye uwiano yatarekodiwa, moja kwa kila sarafu, na ada peke yake kama matumizi. Ubadilishaji wenyewe hauhesabiwi kama mapato wala matumizi.';

  @override
  String get exchangeNeedsTwoTitle => 'Akaunti mbili zinahitajika';

  @override
  String get exchangeNeedsTwoBody =>
      'Ubadilishaji huhamisha fedha kati ya akaunti mbili zenye sarafu tofauti. Ongeza akaunti ya pili kwanza.';

  @override
  String get exchangeWhy => 'Badilisha sarafu yako moja kuwa nyingine';

  @override
  String get eventLiveTranscriptionStarted =>
      'Unakili wa moja kwa moja umeanza';

  @override
  String get eventSpeakerNamed => 'Mzungumzaji amepewa jina';

  @override
  String get meetStatusDraft => 'Rasimu';

  @override
  String get meetStatusRecording => 'Inarekodi';

  @override
  String get meetStatusUploading => 'Inapakia';

  @override
  String get meetStatusProcessing => 'Inanakili';

  @override
  String get meetStatusCompleted => 'Imekamilika';

  @override
  String get meetStatusFailed => 'Haikukamilika';

  @override
  String get meetStatusArchived => 'Imehifadhiwa';

  @override
  String get meetStatusDeleted => 'Kwenye takataka';

  @override
  String get liveStateRequested => 'Tayari kuanza';

  @override
  String get liveStateStreaming => 'Inasikiliza';

  @override
  String get liveStateFinished => 'Imemalizika';

  @override
  String get liveStateFailed => 'Haikufanya kazi';

  @override
  String get liveStateExpired => 'Iliachwa';

  @override
  String get liveTitle => 'Unakili wa moja kwa moja';

  @override
  String get liveIntro =>
      'Maneno yanaonekana watu wanapozungumza. Sauti huenda moja kwa moja kwenye huduma ya unakili na pia huhifadhiwa kwenye mkutano huu.';

  @override
  String get liveOffsiteWarning =>
      'Hii hutuma yanayosemwa chumbani kwa huduma ya unakili nje ya programu hii. Kila mtu anapaswa kuambiwa hivyo kabla hujaanza.';

  @override
  String get liveStart => 'Anza kusikiliza';

  @override
  String get liveStop => 'Simamisha';

  @override
  String get liveSaving => 'Inahifadhi nakala';

  @override
  String get liveSaved => 'Nakala imehifadhiwa';

  @override
  String get liveWaitingForWords => 'Inasikiliza. Hakuna kilichosemwa bado.';

  @override
  String get liveProvisionalNote =>
      'Maneno hafifu bado yanakaa na yanaweza kubadilika.';

  @override
  String get liveNothingHeard =>
      'Hakuna kilichosemwa wakati hii ilikuwa inasikiliza, kwa hiyo hakuna nakala ya kuhifadhi.';

  @override
  String get liveUnavailable =>
      'Unakili wa moja kwa moja haujawekwa kwenye seva hii. Bado unaweza kurekodi mkutano na kuunakili baadaye.';

  @override
  String get liveKeyRefused =>
      'Huduma ya unakili haikukubali kipindi hiki. Jaribu kukianzisha tena.';

  @override
  String get liveDropped =>
      'Muunganisho ulisimama katikati. Kilichosikika hadi wakati huo kimehifadhiwa.';

  @override
  String get liveTryAgain => 'Anza tena';

  @override
  String get liveAudioFailed =>
      'Nakala imehifadhiwa. Sauti haikuweza kupakiwa, kwa hiyo hakuna cha kusikiliza tena.';

  @override
  String get speakersTitle => 'Nani alikuwa anazungumza';

  @override
  String get speakersIntro =>
      'Huduma hutofautisha sauti na kuzipa namba. Weka jina kwenye sauti ukipenda — linabaki kwenye mkutano huu pekee.';

  @override
  String speakerUnnamed(String label) {
    return 'Mzungumzaji $label';
  }

  @override
  String get speakerName => 'Jina';

  @override
  String get speakerSave => 'Hifadhi jina';

  @override
  String get speakerClear => 'Ondoa jina';

  @override
  String get speakerSaved => 'Jina limehifadhiwa';

  @override
  String get speakersNone => 'Nakala hii haitofautishi sauti.';

  @override
  String get speakersNotIdentification =>
      'Hii ni wewe kuandika unayemjua alikuwa anazungumza. Hakuna kinachobaini sauti ni ya nani.';

  @override
  String get historyTitle => 'Mstari huu umesema nini';

  @override
  String get revisionByMachine => 'Kama ilivyonakiliwa';

  @override
  String get revisionByPerson => 'Marekebisho yako';

  @override
  String get historyNone =>
      'Hakuna aliyerekebisha mstari huu, kwa hiyo bado unasomeka kama ulivyonakiliwa.';

  @override
  String get historyFull =>
      'Mstari huu umerekebishwa mara nyingi kadri inavyowezekana. Matoleo ya awali yamehifadhiwa.';

  @override
  String get meetDescription => 'Ilihusu nini';

  @override
  String get meetDescriptionHint => 'Nani aliuitisha, na kwa ajili ya nini';

  @override
  String get meetEnded => 'Ilimalizika';

  @override
  String get meetArchive => 'Hifadhi hii';

  @override
  String get meetUnarchive => 'Rudisha kutoka kwenye hifadhi';

  @override
  String get meetArchived => 'Imehifadhiwa';

  @override
  String get meetArchivedNote =>
      'Mikutano iliyohifadhiwa inabaki kwenye akaunti yako na nje ya orodha kuu.';

  @override
  String get meetSentOffsite =>
      'Imenakiliwa na huduma iliyo nje ya programu hii';

  @override
  String get settingsMeetingsScenarioLiveOff =>
      'Unakili wa moja kwa moja haujawekwa';

  @override
  String get settingsMeetingsScenarioLiveLimit =>
      'Kiasi cha moja kwa moja kimeisha';

  @override
  String get meetTranscribeLive => 'Nakili inavyoendelea';

  @override
  String dictateFieldHint(String field) {
    return 'Nena ndani ya $field';
  }

  @override
  String get dictateTitle => 'Sema';

  @override
  String get dictatePrompt =>
      'Gusa kipaza sauti useme kwa maneno yako mwenyewe. Hakuna kitu kinachohifadhiwa hadi uongeze.';

  @override
  String get dictateStart => 'Anza';

  @override
  String get dictateStop => 'Simamisha';

  @override
  String get dictatePause => 'Pumzisha';

  @override
  String get dictateResume => 'Endelea';

  @override
  String get dictateCancel => 'Ghairi';

  @override
  String get dictateClear => 'Futa';

  @override
  String get dictateAdd => 'Ongeza kwenye sehemu';

  @override
  String get dictateReplace => 'Badilisha';

  @override
  String get dictateReplaceNote => 'Inabadilisha kilichomo kwenye sehemu';

  @override
  String get dictatePreparing => 'Inajiandaa…';

  @override
  String get dictateConnecting => 'Inaunganisha…';

  @override
  String get dictateListening => 'Inasikiliza';

  @override
  String get dictatePaused => 'Imepumzishwa';

  @override
  String get dictateSettling => 'Inamaliza…';

  @override
  String get dictateLinkOpening => 'Inasubiri maneno';

  @override
  String get dictateLinkOpen => 'Maneno yanafika';

  @override
  String get speechTitle => 'Utambuzi wa sauti';

  @override
  String get speechSubtitle =>
      'Jinsi LifePilot inavyogeuza unachosema kuwa maandishi';

  @override
  String get speechOnDeviceHeading => 'Ndani ya simu hii, si mahali pengine';

  @override
  String get speechOnDeviceBody =>
      'LifePilot hutambua sauti ndani ya simu yako. Sauti yako haipelekwi kwenye huduma yoyote ya sauti, na utambuzi hufanya kazi bila mtandao.';

  @override
  String speechMegabytes(int count) {
    return '$count MB';
  }

  @override
  String get speechModelHeading => 'Unukuzi wa mikutano';

  @override
  String get speechModelOffered =>
      'Unukuzi wa moja kwa moja wa mikutano unahitaji modeli ya lugha ndani ya simu hii. Kiingereza pekee kwa sasa.';

  @override
  String speechModelSize(String size) {
    return '$size kupakua, mara moja';
  }

  @override
  String get speechModelDownload => 'Pakua modeli ya Kiingereza';

  @override
  String get speechModelReady => 'Modeli ya Kiingereza imesakinishwa.';

  @override
  String get speechModelRemove => 'Ondoa modeli';

  @override
  String speechModelDownloading(String done, String total) {
    return 'Inapakua $done kati ya $total';
  }

  @override
  String get speechModelInstalling => 'Inasakinisha…';

  @override
  String get speechModelCancel => 'Simamisha upakuaji';

  @override
  String get speechModelCancelled => 'Imesimamishwa. Hakuna kilichohifadhiwa.';

  @override
  String get speechModelFailedRoom =>
      'Hakuna nafasi ya kutosha katika simu hii kwa modeli.';

  @override
  String get speechModelFailedNetwork =>
      'Upakuaji haukukamilika. Angalia mtandao kisha ujaribu tena.';

  @override
  String get speechModelFailedRefused =>
      'Modeli haikuweza kupatikana kwa sasa. Jaribu tena baadaye.';

  @override
  String get speechModelFailedTruncated =>
      'Upakuaji ulifika bila kukamilika na umetupwa. Jaribu tena.';

  @override
  String get speechModelFailedWrite =>
      'Modeli haikuweza kuhifadhiwa katika simu hii.';

  @override
  String get speechModelRetry => 'Jaribu tena';

  @override
  String get speechSwahiliHeading => 'Kiswahili';

  @override
  String get speechSwahiliBody =>
      'Kuandika kwa sauti hufanya kazi kwa Kiswahili kwa kutumia kitambuzi cha simu yako. Unukuzi wa moja kwa moja wa mikutano bado haufanyi kazi — mkutano wa Kiswahili hurekodiwa na kunukuliwa baada ya kuhifadhiwa.';

  @override
  String get dictateNoLocalRecogniser =>
      'Simu hii haiwezi kutambua sauti ndani ya kifaa. LifePilot haitasikiliza badala ya kupeleka sauti yako kwenye seva.';

  @override
  String get dictateTooOldForLocal =>
      'Kutambua sauti ndani ya kifaa kunahitaji Android 12 au mpya zaidi. LifePilot haitasikiliza badala ya kupeleka sauti yako kwenye seva.';

  @override
  String get dictateLanguageNotInstalled =>
      'Simu hii haina kifurushi cha lugha uliyochagua kwa matumizi bila mtandao. Sakinisha kimoja katika mipangilio ya simu, au chagua lugha nyingine.';

  @override
  String get dictateLinkLost => 'Muunganisho umekatika';

  @override
  String get dictateProvisionalNote => 'Maneno hafifu bado yanahakikiwa';

  @override
  String get dictateLanguage => 'Lugha';

  @override
  String dictateHeardAs(String language) {
    return 'Imesikika kama $language';
  }

  @override
  String get dictateHeardAsWrong => 'Si sahihi? Chagua lugha na useme tena.';

  @override
  String get dictateNothingHeard =>
      'Hakuna maneno yaliyofika. Jaribu tena, karibu na kipaza sauti.';

  @override
  String get dictateUnavailable =>
      'Kunena hakujawekwa kwenye seva hii. Bado unaweza kuandika.';

  @override
  String get dictateOffline =>
      'Hatukuweza kufikia LifePilot ili kusikiliza. Kunena kunahitaji muunganisho — unaweza kuandika badala yake.';

  @override
  String get dictateFailed =>
      'Kuna hitilafu ilitokea wakati wa kusikiliza. Yaliyosikika bado yapo.';

  @override
  String get dictateMicBlocked =>
      'LifePilot inahitaji kipaza sauti ili kukusikia. Iwashe kwenye Mipangilio.';

  @override
  String get dictateOffsiteNote =>
      'Sauti yako hutumwa kwa huduma ya usemi ili kugeuzwa kuwa maneno.';

  @override
  String get dictatePreferredLanguage => 'Lugha ya sauti';

  @override
  String get dictatePreferredLanguageNote =>
      'Lugha ambayo unenaji husikiliza. Unaweza kuibadilisha kwa rekodi moja kwa wakati.';

  @override
  String get noteSpeakTooltip => 'Sema dokezo';

  @override
  String get noteSpeakTitle => 'Sema';

  @override
  String get noteSpeakHeardMoney =>
      'Hilo lilisikika kama fedha ulizotumia au kupokea.';

  @override
  String get noteSpeakHeardBudget =>
      'Hilo lilisikika kama kikomo cha matumizi.';

  @override
  String get noteSpeakHeardGoal =>
      'Hilo lilisikika kama kitu unachowekea akiba.';

  @override
  String get noteSpeakHeardQuestion =>
      'Hilo lilisikika kama swali kuhusu kumbukumbu zako.';

  @override
  String get noteSpeakOpen => 'Fungua';
}
