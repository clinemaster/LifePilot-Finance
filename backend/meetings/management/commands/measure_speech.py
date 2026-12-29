"""Measure a speech provider against clips whose words are known.

The runner half of risk **R16**. `meetings/accuracy.py` is the arithmetic
and has no network; this is the part that reads a folder, calls a
provider and prints the figures.

## Running it

    python manage.py measure_speech recordings/sw          # reports, calls nothing
    python manage.py measure_speech recordings/sw --run    # actually transcribes
    python manage.py measure_speech recordings/sw --run --language sw

A folder of pairs, one clip and its words:

    recordings/sw/
        rent.wav      rent.txt       "nimelipa laki moja ya kodi ya nyumba"
        lunch.m4a     lunch.txt      "nimekula elfu tano mgahawani"

The `.txt` is the **reference**: what was actually said, written by a
person who listened. There is no way around that file. Accuracy is a
comparison, and without it there is nothing to compare against — which is
why R16 has stayed open through four phases that could all have produced
a transcript.

## Why it refuses to transcribe unless told twice

The default here is `local` — a whisper-compatible CLI, offline and free.
But `LIFEPILOT_TRANSCRIPTION_PROVIDER=soniox` is one environment variable
away, and that one is **paid** and **sends the audio offsite**. (The
`soniox` default belongs to the live-streaming seam in
`speech/engine.py`, not to this one; they are two seams and confusing
them is easy.) Both of those are decisions somebody should take
deliberately,
so a bare invocation reports what it found, names the provider, says
whether the audio would leave the machine, and stops. `--run` is the
second word.

That is not politeness. Every directive this feature was built under says
the same thing — *mock the provider in tests, do not make paid calls* —
and a measurement tool is exactly the shape of thing somebody runs
against a folder of ninety-minute meetings by accident.

## What it reports, and what it will not

Word error rate, its three components, and — when `--extract` is given —
whether the reading the app would produce from the transcript matches the
reading it would produce from the reference. See `accuracy.py` for why
the second number is the one that decides whether this is shippable.

It prints **no verdict**. Whether 12% is good enough for somebody's
ledger is a product judgement, and a threshold compiled in here would be
that judgement taken quietly.
"""

from __future__ import annotations

import json
from datetime import date
from pathlib import Path

from django.core.management.base import BaseCommand, CommandError

from meetings import accuracy, transcribe

#: What the store accepts, and what a phone produces.
AUDIO = (".wav", ".m4a", ".mp3", ".aac", ".ogg", ".flac")

#: Guessed from the extension, because the provider wants one and a
#: measurement folder has no upload ticket to carry it.
CONTENT_TYPES = {
    ".wav": "audio/wav",
    ".m4a": "audio/mp4",
    ".mp3": "audio/mpeg",
    ".aac": "audio/aac",
    ".ogg": "audio/ogg",
    ".flac": "audio/flac",
}


class Command(BaseCommand):
    help = "Measure a speech provider against clips with known words."

    def add_arguments(self, parser):
        parser.add_argument("folder", help="Clips and their .txt references.")
        parser.add_argument(
            "--run",
            action="store_true",
            help="Actually transcribe. Without it nothing is sent anywhere.",
        )
        parser.add_argument(
            "--language",
            default=None,
            help="'sw', 'en', or omitted to let the provider detect.",
        )
        parser.add_argument(
            "--extract",
            action="store_true",
            help=(
                "Also read each transcript as a transaction and compare it "
                "with the reading from the reference."
            ),
        )
        parser.add_argument(
            "--json",
            dest="as_json",
            action="store_true",
            help="Print the figures as JSON instead of a table.",
        )

    def handle(self, *args, **options):
        folder = Path(options["folder"])
        if not folder.is_dir():
            raise CommandError(f"{folder} is not a folder.")

        pairs = self._pairs(folder)
        if not pairs:
            raise CommandError(
                f"No clip/.txt pairs in {folder}. A clip without a reference "
                f"cannot be scored — see this command's docstring."
            )

        engine = transcribe.provider()
        self.stdout.write(f"Folder:   {folder}")
        self.stdout.write(f"Clips:    {len(pairs)}")
        self.stdout.write(f"Provider: {engine.name}")
        self.stdout.write(
            f"Offsite:  {'YES — the audio leaves this machine' if engine.sends_file_offsite else 'no'}"
        )

        if not options["run"]:
            self.stdout.write("")
            self.stdout.write(
                "Nothing was sent. This provider may be paid and may send "
                "the audio offsite, so transcribing is a second decision: "
                "re-run with --run."
            )
            for clip, _ in pairs:
                self.stdout.write(f"  would transcribe  {clip.name}")
            return

        try:
            clips = [self._measure(c, r, engine, options) for c, r in pairs]
        except transcribe.TranscriptionUnavailable as error:
            # A measurement tool that answers with a stack trace has told
            # the operator nothing they can act on. `local` needs a
            # whisper-compatible CLI on PATH and `soniox` needs a key;
            # either way the remedy is configuration, not a bug report.
            raise CommandError(
                f"{engine.name} cannot transcribe on this machine: {error}. "
                f"Install the provider's engine or set "
                f"LIFEPILOT_TRANSCRIPTION_PROVIDER to one that is "
                f"configured, then run again."
            ) from None
        figures = accuracy.summarise(clips)

        if options["as_json"]:
            self.stdout.write(json.dumps(figures, indent=2))
            return

        self._report(clips, figures, options)

    # ------------------------------------------------------------------

    def _pairs(self, folder: Path) -> list[tuple[Path, Path]]:
        """Clips that have a reference beside them.

        A clip without one is **skipped and named**, rather than scored
        against an empty string — which would report a perfect 100% error
        rate and look like a finding.
        """
        found = []
        for clip in sorted(folder.iterdir()):
            if clip.suffix.lower() not in AUDIO:
                continue
            reference = clip.with_suffix(".txt")
            if not reference.exists():
                self.stdout.write(
                    self.style.WARNING(
                        f"  skipped {clip.name}: no {reference.name} beside it"
                    )
                )
                continue
            found.append((clip, reference))
        return found

    def _measure(self, clip: Path, reference: Path, engine, options):
        said = reference.read_text(encoding="utf-8").strip()

        with clip.open("rb") as handle:
            heard = engine.listen(
                handle,
                content_type=CONTENT_TYPES.get(clip.suffix.lower(), "audio/wav"),
                language=options["language"],
            )

        transcript = " ".join(segment.text for segment in heard.segments).strip()
        errors = accuracy.word_errors(said, transcript)

        agreed = None
        if options["extract"]:
            from lifepilot import voice

            today = date.today()
            agreed = accuracy.agreement(
                voice.extract(said, today=today, language=options["language"]),
                voice.extract(transcript, today=today, language=options["language"]),
            )

        return accuracy.Clip(clip.name, said, transcript, errors, agreed)

    def _report(self, clips, figures, options):
        self.stdout.write("")
        self.stdout.write(f"{'clip':<24}{'WER':>8}{'S':>5}{'D':>5}{'I':>5}  reading")
        for c in clips:
            reading = ""
            if c.agreement is not None:
                reading = "same" if c.agreement.agrees else ", ".join(
                    f"{f}: {want!r} -> {got!r}"
                    for f, (want, got) in c.agreement.differences.items()
                )
            self.stdout.write(
                f"{c.name:<24}{c.errors.rate:>7.1%}"
                f"{c.errors.substitutions:>5}{c.errors.deletions:>5}"
                f"{c.errors.insertions:>5}  {reading}"
            )

        self.stdout.write("")
        self.stdout.write(
            f"Word error rate: {figures['word_error_rate']:.1%} "
            f"over {figures['reference_words']} reference words "
            f"({figures['perfect']}/{figures['clips']} clips perfect)"
        )
        if figures["readings_compared"]:
            self.stdout.write(
                f"Readings agreeing: {figures['readings_agreeing']}"
                f"/{figures['readings_compared']}"
                f"  —  amounts agreeing: {figures['amounts_agreeing']}"
                f"/{figures['readings_compared']}"
            )
        self.stdout.write("")
        self.stdout.write(
            "No verdict is printed. Whether this is good enough for a "
            "ledger is a product judgement, not this command's."
        )
