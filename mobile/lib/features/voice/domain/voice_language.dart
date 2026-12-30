/// [VoiceLanguage] moved to `core/speech/` when a second feature needed it.
///
/// Phase 2 of the on-device speech work. The Smart Meeting Recorder,
/// Notepad dictation and global voice input all name a language now, and
/// `core/` cannot import a feature — so the type moved to where all three
/// can see it, the way `LinkOpener` moved the day three features needed
/// to hand somebody a link.
///
/// This file stays as a re-export rather than being deleted, because
/// twenty-six files name this path and rewriting every one of them would
/// be a change with no behaviour in it. New code should import
/// `core/speech/domain/voice_language.dart` directly.
library;

export '../../../core/speech/domain/voice_language.dart';
