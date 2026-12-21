"""Listening to a recording, and the job that does it.

Phase 2 Stage 9. The **fifth** provider seam in this project and shaped
exactly like the four before it — `api.extraction`, `api.assistant`,
`lifepilot_api.storage`, `wallet.ocr` — because the point of a seam is that
the next one is recognisable: a Protocol, named classes, a `PROVIDERS` map,
and a `provider()` factory that fails loudly on a name it does not know.

## Nothing is transcribed unless somebody asks

Confirming an upload does **not** start transcription. `POST
.../transcribe/` does. Same as OCR, and for a stronger reason: this is the
most expensive operation in the product. Transcription is billed by the
minute, and ninety minutes of audio is ninety minutes of billing against a
product priced at TZS 5,000–10,000 a month (**R5**). An automatic trigger
would be a bill nobody chose.

It is also what lets the allowance be a count of jobs rather than a quota
somebody has to manage: nothing is spent without a tap.

## The default needs a system binary and says so when it is missing

`local` is the only provider, and it is the Tesseract precedent exactly:

| Input | How | Needs |
|---|---|---|
| Any supported audio | a `whisper`-compatible CLI, in-process, nothing leaves the machine | **A system package** and a model file |

There is no zero-dependency path here, unlike OCR — a PDF's text layer has
no audio equivalent, and nothing in the standard library turns speech into
words. So a server with no binary answers `meetings.transcription.unavailable`,
which names the problem, rather than pretending.

A pip extra cannot install a system binary, so a provider that claimed it
could would be a provider that failed on somebody's first meeting.

**No cloud provider is in the map.** Deliberately absent rather than
stubbed, the same decision as `s3` in the storage map, `celery` in the
runner map and the cloud OCR engine that is also not there. Which one, and
what its privacy terms allow, is **R5 and R13** — and a meeting recording
is the most sensitive thing this product will ever hold, because unlike
every other row it contains *other people's* words. A name this server
accepted and then could not honour would fail on somebody's first meeting;
a name it accepted and *did* honour by sending a meeting to a third party
nobody had assessed would be worse.

`sends_file_offsite` exists on the Protocol for the day that changes, and
is surfaced to the client, because sending a room full of people's voices
to somebody else is a decision the owner is entitled to understand before
it happens.

## Kiswahili is unvalidated, and that is written down

**R16.** Whisper-family models support Kiswahili and their quality on it is
uneven, and the feature's value rests entirely on that quality. Nothing in
this stage can close that risk — it needs real meeting audio in both
languages — so what this stage does instead is make the answer cheap to
find out: the provider is a seam, the language is a hint rather than a
setting (`languages.py`), and `mixed` forces nothing.

## What is logged

That a recording was transcribed, by which provider, how long it took, how
many segments came out and how many minutes of audio went in. **Never the
words.** Somebody reading the server log must not learn what was said in
somebody's meeting — which is the same rule as OCR's, with more at stake.
"""

from __future__ import annotations

import json
import logging
import shutil
import subprocess
import tempfile
import time
from pathlib import Path
from typing import Protocol

from django.conf import settings
from django.db import transaction
from django.utils import timezone

from jobs.models import Kind
from jobs.registry import JobFailed, JobInterrupted, register
from lifepilot import refusals
from lifepilot_api import storage
from lifepilot_api.storage import StorageRefused

from . import audio as audio_file
from . import encrypted, languages, limits, segments
from .encrypted import FieldCryptUnavailable
from .models import (
    Recording,
    Transcript,
    TranscriptSegment,
    TranscriptionState,
)

log = logging.getLogger(__name__)

#: How long one recording may be transcribed for before the attempt is
#: abandoned.
#:
#: How much wall clock one second of audio may have.
#:
#: Phase 2 Stage 45, risk **R88**. This was a constant — twenty minutes —
#: under a comment that stated its own undoing: *"whisper on CPU runs
#: slower than real time, a few times the audio's own length is
#: ordinary"*, and then *"twenty minutes of wall clock for up to ninety
#: minutes of audio assumes a machine with some acceleration"*.
#:
#: Those two sentences cannot both be lived with, and the arithmetic
#: settles it without benchmarking anything: D72 permits **5400 seconds**
#: of audio and the budget was **1200**, which is **0.22x realtime**. A
#: transcriber has to read the audio at least once, so 1.0x is the floor
#: for any implementation there could be. The longest recording this
#: product accepts could not be transcribed by anything, on any machine,
#: and the person who waited got `meetings.transcription.timeout`.
#:
#: A constant was always the wrong shape. The work is proportional to the
#: input and the input ranges from ten seconds to ninety minutes, so the
#: budget is proportional too: a short recording still fails fast, which
#: is what a timeout is for.
REALTIME_FACTOR = 3

#: Enough for the model to load and the container to be demuxed, before
#: any audio is looked at. The floor, so a ten-second voice note is not
#: given thirty seconds and killed during startup.
TIMEOUT_FLOOR_SECONDS = 5 * 60


def timeout_for(duration_ms: int | None) -> int:
    """How long [duration_ms] of audio may take, in seconds.

    **None is the ceiling's budget, not the floor's.** A container that
    does not say how long it is may still be ninety minutes — the byte
    cap does not bound it, which is the whole of Stage 16's finding — so
    an unmeasurable file gets the most this product would ever allow
    rather than the least. Being generous to a file nobody can measure
    costs a worker that is already reclaimable; being stingy kills work
    that was going to succeed.
    """
    from lifepilot_api import storage

    if not duration_ms or duration_ms <= 0:
        duration_ms = storage.MAX_DURATION_MS

    return max(
        TIMEOUT_FLOOR_SECONDS, int(duration_ms / 1000 * REALTIME_FACTOR)
    )

#: What the audio is measured in for the cost column.
#:
#: `ProcessingJob.cost_units` is minutes of audio here, because that is
#: what transcription is actually billed in and `cost_units` exists to make
#: *"expensive AI operations explicit"* measurable. A count of jobs cannot
#: tell a two-minute voice note from an eighty-minute board meeting.
MILLISECONDS_PER_UNIT = 60_000


class TranscriptionUnavailable(Exception):
    """This server cannot transcribe at all, or cannot transcribe this.

    A server problem rather than a property of the audio: retrying after
    somebody installs the missing piece will work, which is why this is not
    `unsupported`.
    """

    def __init__(
        self, code: str = "meetings.transcription.unavailable", /, **params: object
    ) -> None:
        self.code = code
        self.params = params
        self.message = refusals.written(code, refusals.ENGLISH, **params)
        super().__init__(self.message)


class NothingSpoken(Exception):
    """The audio was opened and holds no speech anybody can lift.

    A property of the file, so retrying will not help — which is exactly
    what `TranscriptionState.UNSUPPORTED` means, and why this is not a
    failure. Silence, music, or ninety minutes of a microphone in a bag.
    """


class TranscriptionProvider(Protocol):
    """Anything that can turn a recording into segments."""

    #: Reported on the transcript so a reviewer can tell which engine
    #: produced it. Never a key, a model identifier or a URL.
    name: str

    #: Whether the audio leaves this server to be transcribed. Disclosed,
    #: because sending a room full of people's voices to a third party is
    #: the owner's decision to understand.
    sends_file_offsite: bool

    def listen(
        self, handle, *, content_type: str, language: str | None
    ) -> segments.Transcribed:
        """The segments, or `NothingSpoken`, or `TranscriptionUnavailable`.

        [language] is `en`, `sw`, or **None** meaning *you decide* — which
        is what `mixed` and `unknown` both become. A provider given None
        must detect rather than assume; one that cannot detect must raise
        `TranscriptionUnavailable` rather than picking a language, because
        a model told the wrong one produces confident nonsense.
        """


class LocalWhisper:
    """A `whisper`-compatible CLI, in-process, nothing leaving the machine.

    ## Why a subprocess and not a library

    The Python packages in this family pull PyTorch, which is a two-gigabyte
    dependency on a server whose entire point is that `pip install -e .`
    needs nothing. The CLI — `whisper`, or `whisper-cli` from whisper.cpp —
    is a system package like Tesseract, declared as such, and absent
    without apology on a machine that has not installed it.

    It also means the heavy thing is not in the worker's address space. A
    model that falls over takes its own process with it and leaves a
    non-zero exit code, which is a failure this handler can report.

    ## The parsing is not here

    `--output_format json` produces the shape `segments.from_whisper` reads,
    and that function is pure. Which is the point: every malformed thing a
    model can emit — a segment ending before it starts, one block holding
    the whole meeting, a missing `language` — is tested as a dict, with no
    binary and no audio.
    """

    name = "local"
    sends_file_offsite = False

    #: The CLI names this provider will use, in order of preference.
    #:
    #: `whisper-cli` is whisper.cpp's, which needs no Python at all and is
    #: what a small server is most likely to have; `whisper` is the
    #: reference implementation's.
    BINARIES = ("whisper-cli", "whisper")

    #: What each content type is written to disk as. The CLI reads a path,
    #: not a stream, and the suffix is how it picks a demuxer.
    SUFFIXES = {"audio/mp4": ".m4a", "audio/wav": ".wav"}

    def listen(
        self, handle, *, content_type: str, language: str | None
    ) -> segments.Transcribed:
        binary = self._binary()

        kind = (content_type or "").split(";")[0].strip().lower()
        suffix = self.SUFFIXES.get(kind)
        if suffix is None:
            # Not something this provider can demux. A property of the
            # file, so retrying will not help.
            raise NothingSpoken(f"nothing transcribes {kind}")

        with tempfile.TemporaryDirectory(prefix="lifepilot-asr-") as workspace:
            audio = Path(workspace) / f"meeting{suffix}"
            handle.seek(0)
            # Copied in chunks rather than read whole: 150 MB in a worker's
            # memory is 150 MB that machine cannot use for anything else.
            with audio.open("wb") as out:
                shutil.copyfileobj(handle, out, length=1024 * 1024)

            # Measured from the bytes, with the reader Stage 16 built for
            # exactly this reason: a duration read from the file is a
            # figure, and one taken from the client is a claim. The
            # provider is holding the file, so it needs nobody's word.
            with audio.open("rb") as measuring:
                length = audio_file.measure(measuring, content_type)

            payload = self._run(
                binary,
                audio,
                workspace,
                language,
                timeout=timeout_for(length),
            )

        found = segments.from_whisper(payload)
        if not found.segments:
            raise NothingSpoken("no speech in the audio")
        return found

    # --- the two halves --------------------------------------------------

    def _binary(self) -> str:
        for candidate in self.BINARIES:
            found = shutil.which(candidate)
            if found:
                return found
        # Named precisely, because the remedy is one install and the person
        # who can do it is reading the log.
        log.warning(
            "transcription was asked for and none of %s is installed",
            ", ".join(self.BINARIES),
        )
        raise TranscriptionUnavailable()

    def _run(
        self,
        binary: str,
        audio: Path,
        workspace: str,
        language: str | None,
        *,
        timeout: int,
    ):
        command = [
            binary,
            str(audio),
            "--output_format",
            "json",
            "--output_dir",
            workspace,
        ]
        # Told only when the owner said so. `mixed` and `unknown` both
        # arrive here as None, and a multilingual model given no language
        # detects — where one told the wrong language produces confident
        # nonsense, which is the worst available failure.
        if language in languages.SPOKEN:
            command += ["--language", language]

        try:
            finished = subprocess.run(  # noqa: S603 - a resolved absolute path
                command,
                capture_output=True,
                timeout=timeout,
                check=False,
            )
        except subprocess.TimeoutExpired:
            log.info("transcription timed out after %ds", timeout)
            raise TranscriptionUnavailable("meetings.transcription.timeout") from None
        except OSError:
            # The binary vanished between `which` and here, or cannot be
            # executed. A server problem, which is what `unavailable` says.
            log.warning("the transcription binary could not be run")
            raise TranscriptionUnavailable() from None

        if finished.returncode != 0:
            # stderr is **not** logged: a model's diagnostics on failure
            # routinely include the partial text it had produced, and that
            # is the one thing this module must never write down.
            log.info("transcription exited %d", finished.returncode)
            raise NothingSpoken(f"the engine exited {finished.returncode}")

        return self._json_from(workspace, finished.stdout)

    def _json_from(self, workspace: str, printed: bytes):
        """The JSON, from the output directory or from stdout.

        Both, because the two implementations differ: the reference CLI
        writes `<name>.json` beside the audio, and whisper.cpp's prints to
        stdout under some builds. Trying the file first and falling back
        costs one `glob` and means a server with either one works.
        """
        for found in sorted(Path(workspace).glob("*.json")):
            try:
                return json.loads(found.read_text(encoding="utf-8"))
            except (OSError, ValueError):
                continue

        try:
            return json.loads(printed.decode("utf-8", "replace"))
        except ValueError:
            raise NothingSpoken("the engine produced nothing readable") from None


#: Every engine this server knows how to listen with.
#:
#: Two entries since Release 2 Phase M, and the second is the first cloud
#: provider in any seam in this project. The module docstring above still
#: describes why there was none for fifty stages; what changed is that one
#: was **asked for by name** in a directive, with its documentation
#: consulted and its behaviour pinned — not that the concern went away.
#:
#: `soniox` sends the audio offsite and says so (`sends_file_offsite`),
#: which is the disclosure this seam has carried since Stage 9 for exactly
#: this day. R5 and R13 are narrowed and not closed: what a vendor's terms
#: allow is a question about a contract, and no code here can answer it.
#:
#: A plain name-to-class map, which is the shape every other seam in this
#: project has and which `tests/test_api_recordings.py` holds this one to.
#: `soniox` is imported at the foot of this module rather than here,
#: because it is defined below and the import has to come after the two
#: exceptions it raises.
PROVIDERS: dict[str, type] = {LocalWhisper.name: LocalWhisper}


def provider() -> TranscriptionProvider:
    """The configured listener.

    An unknown name is a configuration mistake and fails here rather than
    falling back: a server quietly transcribing meetings with something
    other than what it was told to use is worse than one that says it
    cannot.
    """
    configured = getattr(
        settings, "LIFEPILOT_TRANSCRIPTION_PROVIDER", LocalWhisper.name
    )
    built = PROVIDERS.get(configured)
    if built is None:
        raise TranscriptionUnavailable()
    return built()


# --- the job --------------------------------------------------------------


@register(Kind.TRANSCRIPTION)
def transcribe_a_recording(job) -> None:
    """Listen to one recording. Idempotent, owner-scoped, and quiet.

    The four obligations from `jobs/registry.py`:

    **Idempotent.** A worker restarted mid-job leaves the row `running` and
    another worker re-claims it. A transcript that already exists is left
    alone and the state corrected, so a re-run costs nothing and cannot
    produce a second answer about one meeting — checked by looking for the
    output, not by trusting the state. This matters more here than
    anywhere: a repeated transcription is a repeated *bill*.

    **Owner-scoped.** The recording is found through `job.owner_id`, so a
    job carrying somebody else's `target_id` finds nothing rather than
    transcribing their meeting and writing the words where they can see
    them.

    **Loud about failure, in a code.** `JobFailed` carries a refusal code
    and the edge words it in the reader's language.

    **Quiet.** The log line below has a provider, a duration, a segment
    count and how many minutes of audio went in. Not a word of what was
    said.
    """
    recording = _recording_for(job)
    if recording is None:
        # Deleted between the request and the job. Not a failure: the work
        # is moot and nothing is wrong.
        log.info("Job %s: the recording is gone; nothing to transcribe", job.pk)
        return

    if Transcript.objects.filter(recording=recording).exists():
        # Already transcribed. The state may say otherwise if a crash
        # landed between the two writes, so the state is corrected and the
        # work — and the bill — is not repeated.
        _set_state(recording, TranscriptionState.DONE)
        log.info("Job %s: already transcribed; nothing to do", job.pk)
        return

    if not recording.is_stored:
        # The bytes never arrived. A failure rather than a silent return:
        # somebody asked for this and is waiting for an answer.
        _set_state(recording, TranscriptionState.FAILED)
        raise JobFailed("meetings.audio.not_stored")

    _set_state(recording, TranscriptionState.RUNNING)

    engine = provider()
    started = time.monotonic()

    try:
        heard = _listen(recording, engine)
    except TranscriptionUnavailable as unavailable:
        # The server cannot do this. The audio is untouched and the state
        # says `failed` rather than `unsupported`, because installing the
        # missing piece and retrying will work.
        _set_state(recording, TranscriptionState.FAILED)
        raise JobFailed(unavailable.code, **unavailable.params) from None
    except NothingSpoken as nothing:
        # The audio was opened and holds no speech. The *job* succeeded —
        # it did the work and the answer is "nothing was said" — and the
        # state says retrying will not help.
        log.info("Job %s: nothing to transcribe (%s)", job.pk, nothing)
        _set_state(recording, TranscriptionState.UNSUPPORTED)
        return
    except StorageRefused as refused:
        # A cap, measured for the first time now that something can open
        # the file. The recording is **kept**: it is somebody's meeting,
        # and refusing to transcribe it is not a reason to lose it.
        log.info("Job %s: refused before listening (%s)", job.pk, refused.code)
        _set_state(recording, TranscriptionState.FAILED)
        raise JobFailed(refused.code, **refused.params) from None
    except Exception:
        # Unknown cause, so another attempt is worth making. Every other
        # failure in this handler says something definite about the audio
        # or about the server, and ends there.
        log.exception("Job %s: transcribing failed", job.pk)
        _set_state(recording, TranscriptionState.FAILED)
        raise JobInterrupted("meetings.transcription.failed") from None

    _store(recording, heard, provider_name=engine.name)
    _set_state(recording, TranscriptionState.DONE)
    _charge(job, recording)

    # A provider, a duration, a count, and the minutes that went in. Never
    # the words.
    log.info(
        "Job %s: transcribed %d minutes into %d segments with %s in %.1fs",
        job.pk,
        recording.duration_ms // MILLISECONDS_PER_UNIT,
        len(heard.segments),
        engine.name,
        time.monotonic() - started,
    )


def _listen(recording: Recording, engine: TranscriptionProvider):
    """Open the audio and hand it to the engine.

    The duration is **re-checked** here, which is the second half of the
    two-step `storage.check_duration` describes: the ticket believed what
    the client said, and this is the first moment anything could have
    measured it. There is no decoder in this install, so what is checked is
    the stored figure rather than a measured one — the check moves to a
    measurement the day a provider reports one, and the rule does not have
    to move with it.
    """
    storage.check_duration(recording.duration_ms)

    store = storage.provider()
    with store.open(recording.storage_key, owner_id=recording.owner_id) as handle:
        return engine.listen(
            handle,
            content_type=recording.content_type,
            language=languages.for_provider(recording.language_hint),
        )


def _store(recording: Recording, heard, *, provider_name: str) -> Transcript:
    """Write the transcript and its segments, all of it or none of it.

    One transaction, because a transcript row claiming 1,200 segments with
    400 rows behind it is worse than no transcript: a client would draw
    four hundred and nobody would know the rest were missing.

    `bulk_create` rather than a loop, because a ninety-minute meeting is
    over a thousand rows and a thousand round trips is the difference
    between a second and a minute.
    """
    with transaction.atomic():
        transcript = Transcript.objects.create(
            recording=recording,
            language=heard.language,
            provider=provider_name,
            has_speaker_labels=heard.has_speaker_labels,
            was_truncated=heard.was_truncated,
            character_count=min(
                heard.character_count, limits.MAX_TRANSCRIPT_CHARACTERS
            ),
            segment_count=len(heard.segments),
            confidence=heard.confidence,
        )
        # Encrypted before it is stored (Stage 15, risk R49). A server
        # with no field key cannot keep a transcript, which is a failure
        # rather than a quiet plaintext fallback — the same answer the
        # document-number and OCR paths give, for the same reason.
        try:
            rows = [
                TranscriptSegment(
                    transcript=transcript,
                    index=one.index,
                    start_ms=one.start_ms,
                    end_ms=one.end_ms,
                    speaker_label=one.speaker_label,
                    **_sealed(one.text),
                )
                for one in heard.segments
            ]
        except FieldCryptUnavailable:
            log.warning(
                "A transcript cannot be stored: no field key is configured"
            )
            raise JobFailed("meetings.transcript.unstorable") from None

        TranscriptSegment.objects.bulk_create(rows)
    return transcript


def _sealed(text: str) -> dict:
    """The two columns one segment's words are stored in."""
    cipher, key_id = encrypted.write(text)
    return {"text_cipher": cipher, "text_key_id": key_id, "text": ""}


def _charge(job, recording: Recording) -> None:
    """Record what this cost, in minutes of audio.

    Not money: a minute is the unit transcription is billed in, and what
    the money per minute is depends on a provider nobody has chosen yet
    (**R5**). Minutes are the honest figure, and the one `cost_units` was
    put on the job table to hold.

    Rounded **up**, because a provider billing by the minute charges for a
    part minute, and a cost column that under-reports is worse than no
    cost column.

    Charged from the **longest** figure available, which since Stage 16 is
    usually the measured one: a provider bills for the audio it processed,
    not for what a client declared, so a cost taken from the smaller
    number would under-report by exactly the amount somebody had an
    incentive to shave off (R50).
    """
    claimed = recording.duration_ms or 0
    measured = recording.measured_duration_ms or 0
    minutes = -(-max(claimed, measured) // MILLISECONDS_PER_UNIT)
    job.provider = provider().name
    job.cost_units = minutes
    job.save(update_fields=["provider", "cost_units"])


def _recording_for(job) -> Recording | None:
    """The recording this job is about, reached through its owner."""
    if job.target_kind != "recording" or not job.target_id:
        return None
    return (
        Recording.objects.owned_by(job.owner_id)
        .filter(pk=job.target_id, deleted_at__isnull=True)
        .first()
    )


def _set_state(recording: Recording, state: str) -> None:
    recording.transcription_state = state
    recording.save(update_fields=["transcription_state"])


# --- the cloud provider ---------------------------------------------------
#
# Registered at the **foot** of this module, which is the one unusual
# thing about this seam and is forced rather than chosen: `soniox.Soniox`
# raises `TranscriptionUnavailable` and `NothingSpoken`, both defined
# above, so the import cannot sit at the top beside the others.
#
# `soniox` imports this module back, but only *inside* the functions that
# need those two names — so nothing circular happens at import time. If a
# future edit moves that import to its module scope, this line is what
# will break, and it will break at startup rather than on somebody's first
# meeting.

from .soniox import Soniox  # noqa: E402  (see above)

PROVIDERS[Soniox.name] = Soniox

