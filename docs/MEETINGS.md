# Meetings: the only feature here that records other people

Phase 2 Stage 9 built the backend of Module C — a recording, its audio,
and what was said in it. Minutes are Stage 10; the app is Stage 11.

Everything in this product until now held one person's own information:
their money, their documents, their notes. A meeting recording holds
**other people's words**, and most of what follows is that one difference
worked through.

`API_REFERENCE.md` has the wire format. This is the model, the rules and
the costs.

---

## 1. No recording exists without consent

The directive is explicit: recording must be *transparent and
user-initiated, with clear indicators and consent notices; no covert
recording*. That is implemented as **four things, not a checkbox**:

| | What | Where |
|---|---|---|
| 1 | `consent_acknowledged_at` is `NOT NULL` with no default | `meetings/models.py` |
| 2 | A persistent indicator while capture is live, plus the platform's own notification | Stage 11 |
| 3 | A consent notice before the first recording, in both languages | Stage 11 |
| 4 | **No background start, no scheduled start, and no API that begins a recording** | an absence, guarded |

### The column, not the check

The view refuses a create with no acknowledgement, and that refusal is a
sentence somebody can read. The column is what makes the sentence
impossible to route around: *a schema constraint outlives a UI
intention*. There is deliberately **no `consent_declined` state** — a
recording that was declined is a recording that does not exist.

### The server stamps the time

The client sends `consent_acknowledged: true` — a flag, never a
timestamp. A client-supplied time would let a recording claim consent was
given last March, and **evidence written by the party being evidenced is
not evidence**. `PATCH` cannot rewrite it either.

`meetings/consent.py` is the rule, and it is deliberately not
`bool(acknowledged)`:

```python
if acknowledged is True:            # the JSON boolean
    return True
return isinstance(acknowledged, str) and acknowledged.strip().lower() == "true"
```

Three failures that guards against, each of which was a real bug or one
line away from being one:

- `bool("false")` is **True** in Python. A client sending the string
  `"false"` would have had its user recorded having declined.
- `1 == True` in Python, so `acknowledged in (True, "true")` reads the
  integer `1` as consent. The first version did exactly that, and
  `tests/test_meetings.py` lists `1` among the things that are not
  consent because of it.
- `"yes"`, `"maybe"` and `"1"` are all refused. The thing being
  acknowledged is a notice, and a client that cannot send `true` for it
  has not been written against this contract.

### The absence is guarded, not just intended

There is no endpoint that opens a microphone, and
`tests/test_api_recordings.py` reads the URL table and fails on a
recording path containing `start`, `begin`, `capture` or `listen`. That is
what makes the absence survive somebody adding a convenience endpoint in
a later stage.

`POST /recordings/` registers a recording the **phone has already made or
is making**. The row exists from the moment consent is given, which is
before there are any bytes — and that is the point.

---

## 2. Three tables, and why the transcript is not a column

```
recording   --1:1-->  transcript  --1:n-->  transcript_segment
```

A **recording** is the audio: when it started, how long it is, where the
bytes are. A **transcript** is one engine's answer about it. A **segment**
is one stretch of somebody talking, with a start, an end and a label.

Collapsing the transcript into a text column would lose the only thing
that makes Stage 10 honest. Minutes extract decisions and action items,
and **every extracted item will cite the segment it came from**
(`source_segment_id`), so a reviewer can tap an action item and hear the
sentence that produced it. A citation into a text blob can only point at a
character offset, which breaks the moment somebody edits a word.

**One transcript per recording** — a `OneToOneField`, not a foreign key. A
second engine's answer about the same audio would be a second truth about
one meeting, and nothing in the product could say which one the minutes
were drawn from.

### Child rows reach their owner through the recording

`transcript` and `transcript_segment` carry **no owner column**, following
§7.1: *"child tables reach their owner through their parent, so there is
one place to get it wrong instead of five."*

Which makes the join **the authorization**, and that is load-bearing for
one path: `PATCH /transcripts/{id}/segments/{index}/` names a transcript
by its own id. If that join were ever dropped, one account could rewrite
what was said in another account's meeting.
`tests/test_isolation.py` drives it as two accounts, in both directions,
for exactly that reason.

---

## 3. Segments are normalised, never trusted

`meetings/segments.py` takes whatever a provider said and produces
something the rest of the product can rely on. It imports no Django, so
every awkward case is a line in a table.

| What a provider does | What happens |
|---|---|
| Returns segments out of order | Sorted by time, then by text so two in the same millisecond are stable |
| Emits `end < start` (real engines do this on silence) | Collapsed to zero-length at its start — the words were spoken somewhere, and the start is the half that is usually right |
| Emits a broken or missing timestamp | Becomes 0 rather than raising. A transcript starting at zero is wrong in a way somebody can see |
| Emits one "segment" holding the whole meeting | **Split**, not cut, with the time divided in proportion to the characters |
| Numbers its own segments, with gaps | Indexes are **assigned** contiguously from zero |
| Claims speaker labels and labels nothing | `has_speaker_labels` is false: claimed *and* evidenced |
| Returns more than the ceiling | **Truncated**, and `was_truncated` says so |

### Why indexes are assigned

The API addresses a segment by index, so a gap would be a 404 on
something that exists. And stable ordering matters more than it looks: a
transcript that reordered itself between two runs over the same audio
would move every one of Stage 10's citations.

### Why a long segment is split rather than cut

The words are there; the only problem is where the boundaries fell. The
time is divided in proportion to the characters, which is a guess — and
the honest kind: the alternative is every piece claiming the whole span,
so a citation into the third piece would play from the beginning.

### Truncating rather than refusing

Every ceiling is reached by cutting and saying so. Ninety minutes of
somebody's meeting is not worth losing because its last four minutes
would not fit.

### Editing is the opposite

A **person's** edit that is too long is **refused**, not split: silently
splitting what somebody typed would renumber everything after it and move
every citation. An empty edit is refused too — hollowing out a segment
would leave a citation target with no evidence in it.

---

## 4. The language hint is a hint

Four values, not two, because real meetings in Dar es Salaam are held in
**both languages at once**:

| Hint | Told to the provider |
|---|---|
| `en` | `en` |
| `sw` | `sw` |
| `mixed` | **nothing** |
| `unknown` | **nothing** |

A multilingual model given no language detects. One told the wrong
language transcribes Kiswahili as nonsense English words, **confidently**,
which is the worst of the available failures: wrong and plausible.

**The default is `unknown`, not `en`.** Defaulting to English would make
the common Kiswahili meeting the one that needs configuring, in a product
built for a market where that is the wrong way round.

The hint is what the owner says before the work starts; `transcript.language`
is what the provider **found**. The two are allowed to disagree, and a
transcript saying `sw` for a recording hinted `en` is information rather
than an error — the hint was a guess and the audio is the evidence. The
same distinction `wallet/ocr.py` draws, and §10 of the inspection is
explicit that an interface must not assume the interface language and the
content language agree.

An unrecognised hint is a **400 and not silence**: a client sending
`sw-TZ` and being quietly given `unknown` would be a client whose
Kiswahili meetings were transcribed as English for a year.

---

## 5. Audio: the ceiling has to bite before the upload

The same two-step ticket as everything else (decision D18), and
**ninety minutes is checked at ticket time**, from what the client says,
because that is the only moment refusing is cheap — before 150 MB crosses
a mobile connection.

| | Where it lives | Value |
|---|---|---|
| Formats | `storage.MAX_BYTES` | `audio/mp4`, `audio/wav` only (D72) |
| Size | `storage.MAX_BYTES` | 150 MB |
| Length | `storage.MAX_DURATION_MS` | 90 minutes |

All three live in the **storage seam**, not in `meetings/limits.py`,
because a wallet scan and a meeting recording go through the same ticket
and must not disagree about what too big means.

### A recording holds audio and nothing else

The ticket checks the type against the store's allow-list, which
legitimately includes scans and PDFs — so before Stage 9's own tests
caught it, an `image/jpeg` sailed into a meeting's audio slot.
`storage.audio_types()` is **derived** from `MAX_BYTES` rather than a
second copy of it, and the recording endpoint refuses anything outside it
with `meetings.audio.type.unsupported`.

### One recording, one audio file

A second would be a second meeting wearing the first one's consent stamp.
A `409` once one is stored.

### Confirm measures, confirm does not transcribe

The size and checksum become the **store's** figures, for the reason the
wallet's confirm gives: a client could otherwise declare one megabyte,
upload nine, and be charged for one.

The **duration** stays the client's, and that is the honest position:
nothing in this install can decode audio to measure it. What the server
can do is enforce the rule again on the declared figure, and
`storage.check_duration` is already the single place that rule lives, so
the check moves to a measurement the day a provider reports one.

---

## 6. Transcription is explicit, costed and polled

**`POST /recordings/{id}/transcribe/` is the only thing that ever starts
it.** Confirming an upload does not. That absence is the directive's
*"make expensive AI operations explicit and controllable by the user"*,
implemented as a trigger that has to be pulled rather than a setting that
can be forgotten — and `tests/test_api_recordings.py` holds the absence,
so a later stage cannot quietly make confirm queue a transcription.

It matters more here than it did for OCR. Transcription is billed **by the
minute**, and ninety minutes of audio is ninety minutes of billing
against a product priced at TZS 5,000–10,000 a month (**R5**). An
automatic trigger would be a bill nobody chose.

### 202, and a job to poll

The answer is not ready: Whisper on a ninety-minute meeting is minutes to
tens of minutes. The client polls `GET /jobs/{id}/`.

Asking twice is **one job** — the idempotency key is derived from the work
— so a second request returns the first job with a `200` rather than
paying for the same audio twice.

### The cost is minutes of audio

`ProcessingJob.cost_units` holds minutes, not a count of jobs: a count
cannot tell a two-minute voice note from an eighty-minute board meeting.
Rounded **up**, because a provider billing by the minute charges for a
part minute and a cost column that under-reports is worse than none.

A **daily allowance** of ten (`LIFEPILOT_TRANSCRIPTION_DAILY_LIMIT`),
counted from the job table the way OCR's fifty and the assistant's are. A
cost ceiling, not a product tier — and much lower than OCR's, because a
transcription is minutes of billing where a reading is seconds of CPU.

### Four answers a client can act on

*Visible and recoverable* is this stage's third gate, and it means
`GET /recordings/{id}/transcript/` has to distinguish four things:

| State | Answer | Why it differs |
|---|---|---|
| `queued` / `running` | **409** + `Retry-After: 15` | Wait. Fifteen seconds and not the wallet's three: transcription is minutes, and polling every three would make four hundred requests for one answer |
| `unsupported` | **409**, no `Retry-After` | Silence, music, ninety minutes of a microphone in a bag. The *job succeeded* — the answer is "nothing was said" — and retrying will not help |
| `failed` | **409** | Retrying **will** help once whatever was missing is installed, and asking again does something |
| `none` | **404** | There is nothing here, as opposed to something that is not ready |

A failure **keeps the audio**. It is somebody's meeting, and refusing to
transcribe it is not a reason to lose it.

---

## 7. The provider seam, and the cloud provider that is not there

The **fifth** seam in this project and shaped exactly like the four before
it — `api.extraction`, `api.assistant`, `lifepilot_api.storage`,
`wallet.ocr`: a Protocol, named classes, a `PROVIDERS` map, and a
`provider()` factory that fails loudly on a name it does not know.

`local` is `LocalWhisper`: a `whisper`-compatible CLI, in-process, nothing
leaving the machine. It is the **Tesseract precedent exactly** — a system
package, absent without apology on a machine that has not installed it,
answering `meetings.transcription.unavailable` rather than pretending. A
pip extra cannot install a system binary.

Unlike OCR there is **no zero-dependency path**: a PDF's text layer has no
audio equivalent, and nothing in the standard library turns speech into
words.

### Why a subprocess and not a library

The Python packages in that family pull PyTorch — two gigabytes on a
server whose entire point is that `pip install -e .` needs nothing. It
also keeps the heavy thing out of the worker's address space: a model that
falls over takes its own process with it and leaves an exit code the
handler can report.

The **parsing** is not in the provider. `--output_format json` produces
the shape `segments.from_whisper` reads, and that function is pure — which
is why every malformed thing a model can emit is tested as a dict, with no
binary and no audio.

### No cloud provider is in the map

Deliberately absent rather than stubbed, the same decision as `s3` in the
storage map and `celery` in the runner map.

Which one, and what its privacy terms allow, is **R5 and R13**. A name
this server accepted and then could not honour would fail on somebody's
first meeting; a name it accepted and *did* honour by sending a meeting to
a third party nobody had assessed would be worse.

`sends_file_offsite` is on the Protocol for the day that changes, because
sending a room full of people's voices to somebody else is a decision the
owner is entitled to understand before it happens.

### Kiswahili quality is unvalidated

**R16**, and nothing in this stage can close it — it needs real meeting
audio in both languages. What the stage does instead is make the answer
cheap to find out: the provider is a seam, the language is a hint rather
than a setting, and `mixed` forces nothing.

---

## 8. What is not encrypted, and why that is written down

The one place Module C departs from the wallet's instinct.

- **The audio** is a file in the store, protected the way every stored
  file is: a private store, server-generated keys, signed expiring URLs.
- **The transcript** is searchable text, by the same argument a note's
  body is (decision D128): a database cannot search what it cannot read.

That is a real exposure and it is stated rather than hidden. **A
transcript is the most sensitive text in this product**, because unlike a
note it contains other people's words. It is **risk R49**, it belongs in
the same assessment as R10 and R13, and if the answer is that it must be
encrypted then **search over transcripts is what gets dropped** — not the
encryption.

Nothing in this stage searches a transcript, and that is deliberate for a
second reason too: searching one means deciding how a hit is shown, which
means quoting somebody else's words in a list. `?search=` covers titles
only.

---

## 9. What is never written down

The strictest case of a rule this project already had.

**Logs** carry a recording id, a provider, a duration, a segment count and
how many minutes of audio went in. Never a word of what was said, and
never a title — *a meeting's name says who was in it*. Not even a failing
engine's stderr, because a model's diagnostics on failure routinely
include the partial text it had produced.

**The audit trail** has no free-text column by design, and this is that
design paying off in the feature with the most to leak. Five events are
raised:

| Event | Why it is its own event |
|---|---|
| `recording_created` | *When it was created and on what acknowledgement* is the thing somebody may later need to show |
| `recording_updated` | |
| `recording_deleted` | |
| `recording_downloaded` | An owner asking *"what has been taken out of my account"* means the bytes as well as the row |
| `transcription_requested` | The most expensive operation in the product, and the one that sends the most sensitive content to whatever is configured to listen |
| `transcript_edited` | A transcript is evidence, and an edited transcript is evidence somebody changed |

There is deliberately **no event for a consent notice being declined** — a
declined recording is a recording that does not exist, so there is no row
to audit.

**No storage key ever reaches a client.** A client that held one is a
client that could be asked for one.

---

## 10. Speaker labels are identifiers, never people

`S1`, `S2`, `Speaker 3` — or blank, which is most providers. **Nothing in
this product tries to work out who `S1` is.** A voice is biometric data,
and matching one to a person is a different product with a different
assessment behind it.

Stage 10's `responsible_name` on an action item is a name **as spoken** in
the meeting, which is a different thing entirely: it is what somebody
said, not an identification the server made.

---

## 11. What Stage 9 did not build

- **Minutes, and extraction of decisions and action items.** Stage 10,
  with `source_segment_id` on every item.
- **Export.** Stage 10. Markdown and plain text first; PDF only if asked
  for (D78).
- **Approval creating a note.** Stage 10.
- **The app.** Stage 11: the recorder with its indicator, the transcript
  editor, minutes review.
- **`recording_part`.** The fallback for pause/resume, and only if the
  platform cannot produce one file (D71). Stage 11 finds out.
- **Searching transcripts.** §8.
- **A purge that removes the audio.** The same scheduled job the wallet's
  deleted scans need; both wait for it together, and it belongs where the
  bytes are removed.
