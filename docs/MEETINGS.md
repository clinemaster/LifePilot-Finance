# Meetings: the only feature here that records other people

Phase 2 Stage 9 built the backend of Module C — a recording, its audio,
and what was said in it. Stage 10 added the minutes drawn from it, their
review and approval, and the export. Stage 11 built the app, and **Module
C is finished**.

Sections 1 to 11 are Stage 9; 12 to 17 are Stage 10; 18 is Stage 11.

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

## 7. The provider seam, and the cloud provider that is now in it

> **This section's title read *"the cloud provider that is not there"*
> from Stage 9 until Release 2 Phase M**, and was right for fifty stages.
> `soniox` is in the map now. What has not changed is the reason the
> absence existed — see *Which engine may hear a meeting* below, and
> `docs/RELEASE_2_PHASE_M.md` §4.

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

### Naming a voice is a third thing again (Release 2 Phase M)

`SpeakerAlias` lets the owner write *Asha Mwinamira* over `1`, and it does
**not** reverse the paragraph above. The distinction is who is doing the
knowing:

| | Who decides | Where it comes from |
|---|---|---|
| `speaker_label` | the provider | diarization — *who spoke when*, never *who they are* |
| `responsible_name` | the meeting | somebody said a name out loud |
| `SpeakerAlias.name` | **the owner** | a fact they already had |

Nothing is inferred, nothing is matched, and nothing is carried between
meetings — an alias is scoped to one recording, because the provider
numbers voices per session and `1` in two recordings is two unrelated
labels. Carrying a name across would be exactly the matching this section
refuses to do.

The name is encrypted, like `responsible_name` and for the same reason: it
is a person's name, and often a person who has never used this product.

---

## 11. What Stage 9 did not build

Everything below arrived in Stage 10 except the last three, which are
still open:

- ~~Minutes, and extraction of decisions and action items.~~ Section 12.
- ~~Export.~~ Section 16.
- ~~Approval creating a note.~~ Section 15.
- ~~The app.~~ Section 18.
- ~~`recording_part`.~~ Not needed: both platforms pause and resume on one
  file, so D71's fallback was never built. Section 18.
- **A purge that removes the audio.** Still the same scheduled job the
  wallet's deleted scans need.
---

## 12. Minutes: every item cites a segment

Phase 2 Stage 10. Two more tables, and one rule they exist to make true.

The assistant seam has had one since Phase 1 — *a provider may word
figures it was given and may not introduce one*. Minutes are the same
sentence about a different kind of claim:

> **A provider may summarise segments it was given, and every extracted
> item points at one.**

An item is therefore not a sentence a model produced. It is a sentence
**plus the segment it came from**, and `minutes.resolve` drops anything
that cannot produce the second half — before it reaches a table.

### Dropped, not flagged

A flagged item still appears in the minutes, and a reader scanning a list
does not read flags; they read items. The only version of *every item
cites a segment* that a reader can rely on is the one where an item that
does not, is not there.

Four reasons an item is dropped, and each is a model misbehaving:

1. **No citation at all.**
2. **A citation outside the transcript** — index 400 of a 12-segment
   meeting, which is a model counting rather than reading.
3. **An unknown kind** — a fourth category nothing in the product can
   draw.
4. **No text** — a citation with no claim attached.

`True` is specifically not a citation of segment 1, even though it is an
integer in Python. That is the same class of bug as `consent.given`
reading `1` as yes, and it is guarded the same way.

### Three layers, and the last one is the database

| | |
|---|---|
| `minutes.resolve` | drops a bad citation before anything is written |
| `MinutesItem.source_segment` | `NOT NULL` with no default — nothing can write a row without one |
| `on_delete=RESTRICT` | a cited segment cannot be deleted while the item exists |

Nothing in the product deletes a segment today. `RESTRICT` is there so that
if something ever does, the database refuses to leave a citation pointing
at nothing rather than somebody finding it in a review screen.

**It was `PROTECT` until Phase 2 Stage 34**, and that was a defect rather
than a preference. Django's `PROTECT` raises even when the citing row is
itself being deleted in the same operation, so deleting a *recording* —
which cascades to its transcript, the segments, the minutes and the items
— raised `ProtectedError`. Two things could not happen as a result: an
account that had ever drafted minutes **could not be deleted**, and
`sweep_retention` died on the first soft-deleted recording with minutes,
taking every other account's retention down with it. `RESTRICT` is the
one that means *not while it is cited, unless the citation is going too*.
`tests/test_purge_coverage.py` holds it by building one row in every table
and purging.

### How often a model lies is counted

`Drafted.uncited` is the number of items thrown away, and it is **logged
and not shown**. *How often a provider fabricates a citation* is the one
number that decides whether it is fit to use, and a number nobody records
is a question nobody can answer. The user has no action to take about it.

### Nothing may add an item by hand

`PATCH /minutes/{id}/` edits items — text, kind, who, when, done. It
cannot **create** one.

A hand-added item would be the one row in the minutes with nothing behind
it, and a reader cannot tell by looking which rows are evidenced.
Somebody who wants to add something writes it in the body, which is
markdown, freely editable, and obviously a person's own words.

---

## 13. Three kinds, and why `risk` is one

A **decision** is what the meeting settled. An **action** is what somebody
is to do. A **risk** is what was raised and not settled.

The third is there because a meeting whose minutes record four decisions
and no unresolved concerns is a meeting nobody will revisit — and the
thing left hanging is usually the thing worth finding later.

They read in that order: decisions, actions, risks. Decisions first
because they are what the meeting *was*, actions next because they are
what happens as a result, risks last because a list that opened with them
would read as a list of problems rather than a record of a meeting.

`dropped` is a state and not a deletion. An action somebody decided not to
do is part of the record; an item that vanished would leave the minutes
saying the thing was never raised.

### A responsible name is a name, never an account

*"Juma"* in a meeting is a name somebody said. Nothing in this product
resolves it to a user: being wrong about **which Juma** in a document
people act on is worse than leaving it as written. The same reason
`speaker_label` is `S1` and never a person (section 10).

The local provider finds one only after an explicit marker — *"action
for"*, *"jukumu la"* — and takes the capitalised words after it. There is
deliberately **no fallback to the speaker** and no guess from the first
capitalised word, which would make *"Friday"* the responsible party. A
reviewer who sees a blank fills it in from the citation in one tap.

---

## 14. The default drafter writes nothing it was not told

`local` is **extractive**. It does not compose prose: it picks the
sentences that announce themselves as decisions, actions or concerns
(`meetings/cues.py`, in both languages), labels them, and cites the
segment each one *is*.

That is a weaker feature than a language model summarising a meeting, and
it is a real one — the same bargain every other default in this project
makes. It is also the only kind of draft whose citations **cannot** be
wrong: an extractive item is a segment, so the thing `resolve` checks is
true by construction rather than by trust. Which makes `local` the
provider the citation gate can be tested against honestly.

### What it misses, said out loud

A decision reached by everybody nodding is a decision no cue phrase can
see. The honest claim for `local` is *the minutes it drafts are a start*,
not *these are your minutes*.

### The body is left empty on purpose

A paragraph saying *"this meeting produced three decisions and two
actions"* is true and useless. The provider can find what was said; only
somebody who was there can say what the meeting was about. An empty body
is also what makes the review screen obviously a draft.

### Kiswahili is not a translation of the English cue list

The phrases people actually use differ. *"Tumeamua"* and *"tumekubaliana"*
carry what *"we agreed"* carries; *"hatua"* is how an action gets named;
*"tatizo"* and *"changamoto"* are how a problem gets raised. Translating
the English list word for word would produce phrases that are grammatical
and that nobody says.

Both lists are tried against **every** segment, because a `mixed` meeting
switches mid sentence and the transcript does not say where.

### An action outranks a decision

*"We agreed Juma will send the quotation by Friday"* is both, and it is an
**action**: the decision is in the body either way, and an action with
nobody assigned is the thing that gets forgotten. A risk loses to both,
because a sentence that settles something is not an open concern however
worried it sounds.

A loose cue therefore does not merely add a wrong item — it **relabels a
right one**. `"is to"` was in the action list and was removed for exactly
that: *"The decision is to proceed in January"* came out as an action. A
cue that fires on ordinary sentence construction is not a cue.

### No language model is in the map

Deliberately absent rather than stubbed, the same decision as `s3`,
`celery`, and the cloud engine missing from the transcription seam. Here
the stakes are the highest in the product: a drafting provider is handed
**the whole transcript of a meeting**. Which model may read it, and what
its terms allow, is **R5, R13 and R49**. `sends_text_offsite` is on the
Protocol so that the day one arrives, the answer is on the row rather
than in somebody's memory.

---

## 15. Approval is a signature, and it writes a note

`POST /minutes/{id}/approve/` stamps `approved_at`, sets the state, and
writes a `notes.Note` with `source=minutes` — which `notes.models.Source`
was given a second value for in Stage 6, for exactly this.

### Why the Notepad and not a third place to look

Decision D73 settled that the Notepad is where somebody's own writing
lives, and minutes are writing somebody has now taken responsibility for.
A separate *approved minutes* list would be a second inbox for documents,
searchable by different rules and reached from a different screen — and
the one thing a person wants to do with approved minutes is find them
later, which is what the Notepad already does.

The note is rendered with the **export** renderer, so the note and a
downloaded file say the same thing. Two renderers would be two documents
that drift.

### Idempotent, and that is not a nicety

A second call returns the **same note**. Unlike most retries, this one
writes into a feature the user browses, so a duplicate would be visible
and confusing rather than merely wrong.

### Approved minutes are read-only, and never re-drafted

A note has been made from them and people may have acted on it. Silently
changing the text behind that would leave the note and the minutes saying
different things with nothing to say which was signed off. The drafting
job refuses to touch an approved set for the same reason.

Deleting the note does **not** undo the approval: `approved_at` and `note`
are separate columns because the approval happened either way.

### `Minutes` carries an owner column, unlike the transcript

Which looks like the duplication section 7.1 warns about, and is not.
Approval files a row in another feature, so the one question this row has
to answer without a join is *whose note would this become* — and
answering that through two foreign keys at the moment of writing a third
table's row is how a record ends up filed under the wrong person.

`tests/test_isolation.py` drives the approval as two accounts, because a
failure of scope there would be visible to the victim as somebody else's
meeting in their own notepad.

### There is no endpoint that drafts and approves at once

The directive asks for *review-and-approve*, and what that means in
practice is that nothing a model wrote becomes a record until a person has
read it. A client that wants one call is a client that wants to skip the
reading.

---

## 16. The export

Markdown or plain text — decision **D78**: a PDF needs a rendering
dependency, and this install's posture is that `pip install -e .` needs
nothing. Markdown and text need nothing, open everywhere, and are what
somebody pastes into an email.

The two differ by less than it looks: markdown has headings and bullets,
text has the same structure with underlines and dashes. A record of a
meeting is a structured document either way, and a wall of prose would be
a worse plain-text file, not a simpler one.

### Every item carries its timestamp

Which is the exported form of the citation: a reader with the recording
can find the moment, and a reader without it can at least see that there
was one.

### The transcript is off by default

An export is the document somebody **forwards**, and ninety minutes of
verbatim speech attached to a one-page summary is how other people's
words end up in an email thread nobody meant to send them to.
`?transcript=true` is a deliberate act.

### The headings come from `phrases.py`

The same catalogue the CLI and the dashboard use, because an exported file
— like those two — **has no translation files of its own**. That makes it
the third interface on that catalogue and the reason the mechanism was
built the way it was: *one module serves a DRF view, a `print()`, an HTML
template* and now a file somebody keeps.

A heading is prose and is translated. The body, the items and the
transcript are what was written and said, and are never touched —
translating an action item would be rewriting what somebody said.

### `?format=` had to be taken back from DRF

DRF's `URL_FORMAT_OVERRIDE` is `"format"`, so it reads that query
parameter before a view runs and raises **404** for a value that is not
one of its renderers. `?format=pdf` therefore answered *"that recording
does not exist"*, and `?format=json` quietly selected DRF's JSON renderer
and never reached the view.

Overridden on that one view and **not** globally: turning the setting off
would change how every other endpoint negotiates, and the export is the
one view in the product that answers with a raw `HttpResponse` and uses no
renderer, so there is nothing for negotiation to decide.

An **empty** `?format=` takes the default, because that is an absent value
rather than an unrecognised one — the same line `languages.normalised`
draws.

---

## 17. What Stage 10 did not build

- **A language model drafter.** Section 14. R5, R13, R49.
- **PDF export.** D78.
- **Searching transcripts or minutes.** Section 8.
- **Items that are not evidenced.** Section 12, and deliberately.
- **Resolving a responsible name to an account.** Section 13, and
  deliberately.
- **The app.** Stage 11: the recorder with its indicator, the transcript
  editor, the minutes review screen.
- **A purge that removes the audio.** Still the same scheduled job the
  wallet's deleted scans need.
---

## 17c. You can listen to it (Phase 2 Stage 19)

Risk **R55**, closed. Stage 11 recorded the reason for leaving it: *"a
player is a platform capability; the signed URL is offered instead"* —
which describes a cost rather than an obstacle, and the app already had
four platform seams, one of them for the microphone.

What it permitted is the part worth stating: **a transcript could be
corrected word by word and approved without anybody hearing the
meeting.** The directive asks for an editable timestamped transcript and
a review-and-approve step, and both are guesswork without the audio.

`AudioPlayer` is the fifth seam, with `DeviceAudioPlayer` over
`just_audio` and `FakeAudioPlayer` for tests and mock builds. Three
things about it are decisions rather than details:

| | |
|---|---|
| **Nothing is fetched until a tap** | Opening a screen is not consent to spend mobile data on a ninety-minute stream. The same instinct that keeps `AudioRecorder.start` to one caller |
| **The timestamp is the play control** | Tapping `0:04` plays from there. Forty play buttons on a forty-line transcript is the overcrowding §4 asks us to avoid, and a time already means *this moment* |
| **An expired link is replaced once** | The capability lives five minutes and the meeting runs ninety. Refused twice is a sentence; *try again* appears only where it would work |

The line being spoken is marked on its **time**, not behind its words: a
highlight under text somebody is about to edit makes it harder to read,
and this screen is for editing. Nothing scrolls on its own, for the same
reason — a list that moved itself would take the screen away from the
person using it.

**It plays from a URL and never from a file**, so decision D174 stands
and `architecture_test.dart` still fails the build if anything in this
module touches `File`. What a platform player buffers while streaming is
outside the app's reach, which is risk **R71** rather than a silence.

---

## 17b. The duration stops being a claim (Phase 2 Stage 16)

Risk **R50**, closed. `RecordingAudioConfirm` used to say so in its own
docstring: *"nothing in this install can decode audio to measure it … the
check moves to a measurement the day a provider reports one."*

What that permitted is the part worth stating: **a three-hour meeting
declared as sixty seconds passed every check.** D72's ninety-minute
ceiling was enforced against the client's own number, and the byte ceiling
does not catch it — three hours at the recorder's 32 kbps is about 43 MB
against a 150 MB cap.

**No decoder was needed.** A container declares its own length:

| Format | Where it says |
|---|---|
| `audio/mp4` (ISO-BMFF) | `moov/mvhd` — a duration and the timescale it is counted in |
| `audio/wav` (RIFF) | `fmt `'s byte rate and `data`'s size |

`meetings/audio.py` reads either from the header the confirm step is
already walking for the checksum. That avoids `ffprobe`, which would have
been the third system binary a deployment must install after Tesseract and
a Whisper CLI — and would have made *"we cannot check"* the answer on most
installs.

**Two checks, not one.** The ticket still enforces the ceiling on the
declared figure, because that is cheap and happens before a minute of
mobile data is spent. The confirm enforces it on the file. Same shape as
the byte size, which has been checked twice since Stage 2 for the same
reason.

**Unknown is a real answer.** A file whose header says nothing keeps the
declared figure and `measured_duration_ms` stays null, so a reader can
always tell which it has. A parser that invented a duration would be worse
than the claim it replaced.

**It is reading bytes somebody else wrote**, so every loop is bounded, the
descent has a depth limit, a size that runs past the end of the file ends
the walk, and a duration longer than a day is treated as a broken
container rather than believed. `tests/test_audio_duration.py` builds each
of those cases by hand.

---

## 17a. What a meeting says is encrypted (Phase 2 Stage 15)

Risk **R49**, closed. Four columns hold what was said or concluded, and all
four are now encrypted with the envelope a document number has used since
Stage 2 (`lifepilot_api/fieldcrypt.py`, decisions D76 and D112):

| What | Where |
|---|---|
| Every segment of the transcript | `TranscriptSegment.text_cipher` |
| The reviewer's own summary | `Minutes.body_cipher` |
| Every extracted statement | `MinutesItem.text_cipher` |
| Every responsible name | `MinutesItem.responsible_cipher` |

**Why it took six stages, and why it was wrong to wait.** The transcript was
in the clear *by the same argument as a note's body* — D128, which keeps a
note readable because the directive asks for search and a database cannot
search what it cannot read. That argument never applied here: §8 says
plainly that nothing searches a transcript, on the server or in the app. So
plaintext was buying convenience, against the most sensitive text in the
product — **other people's words**, including the things they would not have
written down.

**Read it through `meetings/encrypted.py` and nowhere else.** Four named
readers — `said`, `summary`, `statement`, `responsible` — because each is a
different kind of sensitive, and one place that decides *when* a transcript
is decrypted.

**A server with no key keeps nothing.** The transcription job fails with
`meetings.transcript.unstorable`, which is the third time this product has
given that answer: a document number without a key is refused, an OCR
reading fails its job, and now so does a transcription.
`LIFEPILOT_FIELD_KEYS` is required for Module C from this stage.

**What is still in the clear, and why.** A recording's title (as every
title in this product is), the speaker label (`S1` names nobody — §9), the
language, the provider, and the states. `tests/test_meeting_privacy.py`
walks the models and fails on a text column that is neither encrypted nor
named there with a reason.

**The one place it leaks on purpose.** Approving minutes writes them into
the Notepad as a note (D167), and a note's body is in the clear so it can
be searched. So an approved set of minutes exists twice: encrypted here,
readable there. That is a **user action with a visible consequence** rather
than a server decision — the approval sheet says the minutes will be saved
to notes — but it is the honest limit of this stage, and it is risk **R66**.

---

## 18. The app (Phase 2 Stage 11)

`mobile/lib/features/meetings/`. The screens somebody taps, and the two
things that are genuinely new in them: a microphone, and an indicator that
must never be wrong.

### A recording is visibly in progress at all times

The stage's gate, and everything about the recorder is arranged around it.

`CaptureState` has six values and **two of them are live** —
`recording` and `paused`. The indicator is drawn from
`CaptureState.isLive` and from nothing else, so the property to hold is
that no state exists in which the platform holds the microphone and
`isLive` is false. `test/meetings/recorder_test.dart` holds it as a table.

`paused` is live, deliberately: a paused recorder is still a recorder in
the room. The clock stops; the indicator does not.

The indicator also follows the recording **off** the recorder screen — it
is the first thing on the recordings list while capture is running, above
the search field, because leaving a screen does not stop the phone
listening.

### Consent is a state of the screen, not a dialog's return value

`CaptureState.askingConsent` records nothing. The notice is drawn from
that state, and `consentGiven` is the only thing in the app that calls
`AudioRecorder.start`.

A dialog would have been the obvious shape and is the wrong one: a dialog
can be dismissed by a back gesture with its `await` never resolving, and a
screen whose indicator depended on that would have a path where the
microphone is open and nothing says so.

Two tests keep the absence rather than trusting it:
`architecture_test.dart` reads the whole app and fails unless
`AudioRecorder.start` has **exactly one caller**, and reads
`consentGiven`'s own source for the guard that refuses unless the notice
was shown. `tests/test_api_recordings.py` checks the same thing from the
Python side, so it fails for somebody who only runs `pytest`.

### What the notice says

The four sentences §8.6 asks for, in both languages: what is captured,
where it goes, who can hear it, and how to delete it. Before **every**
recording and not once in settings — the people in the room are different
each time, and the person recording is the one who has to tell them.

### Permission is asked at the moment of confirming

`status()` asks the platform what it can do **without prompting**, so a
screen can say *the microphone is blocked* before anybody taps.
`prepare()` is called from `consentGiven` and nowhere else. A dialogue
raised by opening a screen is how people learn to tap Deny by reflex.

Four blockers, three different offers: ask again, open Settings, or
nothing at all for a phone with no microphone.

### The audio is never written to the phone

Decision **D123** for a wallet scan, and a stronger case here: a meeting
holds other people's voices. The plugin writes a temporary file,
`DeviceAudioRecorder` reads it into memory and **deletes it**, and the
bytes live in `RecorderController` between stopping and uploading and
nowhere else.

`architecture_test.dart` fails the build if anything in the module
touches `File`, `writeAsBytes` or a key-value store — the one exemption
being the recorder implementation that deletes what it read.

The honest cost: a killed process loses an unuploaded recording. Which is
why the upload starts the moment capture stops rather than waiting for a
tap, and why a failed upload keeps the bytes and says *the recording is
still here; closing the app will lose it*.

### One file, not parts

Decision **D71** confirmed: `pause` and `resume` on a single output,
`stop` never called in between. `recorder_test.dart` asserts that the
platform saw one `start` and no `stop` across a pause. No
`recording_part` table was needed.

### The one figure the app is allowed to work out

The elapsed clock while recording — which is the number the app *sends*,
and since Stage 16 no longer the number the server *believes*. The phone
is still the only thing that can report a length while capture is running,
so the ticket is checked against it; the confirm reads the container's own
header instead (§17b), and `measured_duration_ms` is what came out of the
file. **R50 is closed**, and the figure the app computes is now a claim
the server checks rather than one it takes.

Everything else comes down the wire computed, and
`architecture_test.dart` fails the build for a `-` or a `/` over
`durationMs`, `startMs`, `endMs` or `byteSize` anywhere above the
repository. Four files are exempt and each says why.

### A transcript edit persists

The second gate. Saving a segment sends it and replaces the row with
**what came back** — not with what was typed, because the server collapses
whitespace and marks the segment edited, and a screen showing the typed
version would diverge from the stored one on the first double space.

Nothing is autosaved. A note's body is (Stage 7) because somebody is
composing it; a transcript segment is a *correction*, and one half-typed
and saved would be worse than one not saved at all. A refused edit leaves
the field open, so it is never mistaken for a saved one.

The segment row is a `Column` and not a `Row` — a timestamp and a sentence
on one line have nowhere to go at 2.0× text, which is the third gate:
*large text does not break the editor*. `layout_test.dart` sweeps nine
size-and-scale combinations across both languages.

### Every item shows its evidence

On screen, not behind a tap, not collapsed. The citation is the only thing
standing between an extracted action and an unverifiable claim, and an
item whose evidence is one tap away is an item most people never check.
Tapping it opens the transcript.

The approve button sits at the **bottom** of the list of items, so
somebody has to scroll past what they are signing to reach it. There is no
approve action in the app bar, and no path from draft to approved that
does not pass through the screen showing them.

### Four refusals the app acts on differently

Everything else in this product shows a refusal's sentence. Four of Module
C's need a different *screen*:

| code | what happens |
|---|---|
| `meetings.transcription.pending` | the screen polls, every 15 s |
| `meetings.minutes.pending` | the screen polls, every 5 s |
| `meetings.transcription.nothing` | stops, and offers nothing |
| `meetings.minutes.no_transcript` | offers *transcribe* instead |

**The account's storage allowance is spent** is the fifth thing the ticket
can say, and it was missing until Stage 14: audio did not count against the
quota at all (R51), so this endpoint would issue a ticket for 150 MB to an
account whose hundred megabytes were already gone. It refuses with
`storage.quota.exceeded` — the same code a scan is refused with, because it
is the same allowance — and the sentence names how much room is left.

A fifth answer is not in that table and matters as much:
`meetings.minutes.none`, the 404 that means **nobody has asked yet**. It
was `meetings.minutes.nothing` too until this stage, which is the same
code for *there is nothing to find* and *nothing has looked* — one wants
a **Draft the minutes** button and the other must not offer one, and the
app reads the code rather than the status. Two situations, two codes
(D177).

Which is why `backend/api/errors.py` now sends the **code** beside the
sentence. The first version of `ApiMeetingsRepository` matched on phrases
from the sentence in both languages — a second copy of the refusal
catalogue living in Dart, which is the one thing `CLAUDE.md` says no
interface may hold. `MeetingCode` names the codes in one place and
`tests/test_api_recordings.py` reads that list against `refusals.py`.

`EmptyState`'s *Try again* is offered only where asking again could change
the answer. For *no speech found* it is absent: the audio holds none, and
a button there would spend somebody's allowance on the same answer.

### What the app does not do

- **Play the audio.** *Get a link* produces the signed expiring URL and
  shows it; a player is a platform capability this stage did not add.
- **Save or share an exported file.** The document is rendered and shown
  to copy. Writing a file needs a path, a permission and a plugin.
- **Upload a recording made elsewhere.** `source: upload` exists on the
  model and the server accepts it; no screen offers it.
- **Search transcripts.** Section 8, and the server does not either.

---

## How long a transcription may take (Phase 2 Stage 45)

`transcribe.timeout_for(duration_ms)` is the budget a provider gets, and
it is proportional to the audio: `REALTIME_FACTOR` (3) times the file's
own length, floored at five minutes for the model to load.

It was a constant — twenty minutes — and the comment above it said why
that was fine and then why it was not, in consecutive sentences:
*"whisper on CPU runs slower than real time, a few times the audio's own
length is ordinary"*, and *"twenty minutes of wall clock for up to
ninety minutes of audio assumes a machine with some acceleration"*. D72
permits 5400 seconds of audio; the budget was 1200. **0.22x realtime**,
which is below the floor for any transcriber, because one has to read
the audio at least once. The longest recording this product accepts
could not be transcribed on any machine.

Three properties worth keeping:

- **The provider measures the file it is holding.** Not the row, not the
  client: `meetings/audio.py`'s reader, on the temporary file it has
  just written for the subprocess. The same reason Stage 16 exists.
- **An unmeasurable container gets the ceiling's budget.** It may still
  be ninety minutes — the byte cap does not bound it — and being
  generous to a file nobody can measure costs a worker that is already
  reclaimable, where being stingy kills work that was going to succeed.
- **The budget must fire before the queue gives up.**
  `timeout_for(MAX_DURATION_MS)` is 4h30m and
  `queue.stale_after(TRANSCRIPTION)` is 6h. If that ordering inverted, a
  transcription still inside its own timeout would be reclaimed and run
  a second time, which is the defect Stage 43 measured.


---

## 19. A cloud provider, and a meeting transcribed as it happens (Phase M)

`docs/RELEASE_2_PHASE_M.md` is the full record. What belongs here is the
part a person reading about meetings needs to know.

### Which engine may hear a meeting

`soniox` is the **first provider in any of this project's seven seams that
sends a file offsite**. Everything above about `local` still holds, and
the default is still `local`: turning a cloud provider on is a decision
about where a room full of people's voices may go, and a default that made
it for every deployment would be the thing R5 exists to stop.

`sends_file_offsite` has been on the Protocol since Stage 9 for exactly
this day, and it reaches the client — `transcript.sends_file_offsite` on
the payload — because *was this meeting sent somewhere* is a question the
owner is entitled to answer without looking a provider name up in a table.

**The audio does not stay there.** Their files are kept thirty days and
must be deleted by the caller, so `listen` removes the upload and the
transcription in a `finally` whatever happened. A failed deletion is
logged loudly and swallowed: a transcript that was produced is worth more
than a tidy remote account.

**Kiswahili is in their language table, which is not the same as good.**
R16 is narrowed and open. A vendor's table is a claim about coverage; what
the feature's value rests on is accuracy on Tanzanian meeting audio, and
nobody has measured that.

### Live transcription, and why the audio does not come through here

This backend is WSGI. A relay needs ASGI, a channel layer and a second
process, so the app streams **directly** to the provider under a
short-lived key this server mints: temporary, single-use, and capped at
the ninety minutes D72 already allows a recording. The server's own key
never leaves the server.

**`LiveSession` has no column for the minted key and must never have
one.** A row holding one would turn a database read into provider
credentials.

Two consequences, both deliberate and both costs:

- **This server never holds the live audio.** A live meeting is not stored
  unless the client also uploads it.
- **The finalised transcript arrives from the client**, which is the one
  transcript here the server did not fetch itself. The same parser, the
  same `is_final` filter and the same ceilings apply, and the session row
  says it came from a live stream — but nothing proves the words came from
  the provider rather than from a client that invented them. The owner can
  already edit every segment by hand, so this grants no new authority; it
  is still worth knowing.

Diarization is **less accurate live than on an upload**, by the provider's
own documentation. The upload path is still there, which is the answer.

### A sentence now has a history

`PATCH .../segments/{index}/` used to overwrite the words and set
`is_edited`, so the product could say *somebody changed this* and not what
it used to say. `SegmentRevision` keeps both: revision zero is the
machine's, written lazily on the first edit.

A transcript is evidence, and evidence somebody can silently rewrite is
worth less than evidence nobody can.

---

## 20. The app catches up (Phase N)

`docs/RELEASE_2_PHASE_N.md` is the record. What belongs here is the one
sentence a person reading about meetings needs: **everything §19 describes
is now reachable from the app** — the live screen, the speakers sheet, the
history of a corrected line, and the four fields a meeting gained.

Two things about it bear on the feature rather than on the code:

- **A live meeting also keeps its audio**, so playback and re-transcribing
  work on one. The ceiling is lower than the product's, though: PCM16 at
  16 kHz mono is 32,000 bytes a second, so the store's 150 MB cap is about
  **78 minutes** against the ninety D72 permits. Past it the transcript
  still completes and the audio is dropped, and the screen says so.
- **A live meeting could not be paused** until Phase P, and the reason
  given here was *the provider's session is a continuous connection and a
  paused one is still billed*. The first half is true and the second was
  the wrong conclusion: what is billed is **audio processed**, so a pause
  that stops sending audio costs nothing beyond the open socket. §21 has
  what it does and the one limitation it comes with.

And one that bears on reviewing it: the live screen is fully reviewable in
a build with **no backend**. `FakeTranscriptionStream` replays a bilingual
two-speaker meeting, and Review controls reach the states a working
provider never produces — a refused key, no network, a stream cut part
way, and a room that said nothing.

---

## 21. Offline, searchable, and counted (Phase P)

Release 2 Phase P closed the six sections of the app directive that Phase N
left with gaps. `docs/RELEASE_2_PHASE_P.md` is the design record and holds
the decisions; this is what a reader of the feature now gets.

### A meeting cannot be lost to a bad connection

**This is the change that reverses a decision.** D123 said a meeting's
audio is never written to the phone and accepted the cost — *a killed
process loses an unuploaded recording.* §7 of the directive does not
accept it, so the audio is now **sealed** into `AudioVault` the moment
capture stops, with a key that lives in the platform keystore.

What that buys:

- a meeting recorded with **no connection at all** is kept, and registered
  and uploaded when there is one;
- an upload that fails is retried on a backoff from five seconds to five
  minutes, and again when the app is next opened;
- the local copy is removed **only** once the server confirms it — and the
  one exception is the owner deciding to delete it, which they are asked
  to confirm;
- a meeting the server already has is dropped from the queue without a
  byte crossing the network, which is what a crash between the confirm
  landing and the queue being written looks like.

What it does not change: a meeting's audio is still unreadable at rest by
anything that can read the filesystem, and exactly one file in the module
may write one.

The meetings screen says how many are waiting, and the sheet behind that
row says what each is doing and offers *try now* and *delete*.

### Four figures above the list, and a filter under it

How many meetings there are, how much has been recorded, how many are
waiting to be transcribed and how many have been. All four are the
**server's** (`GET /recordings/summary/`), because the app holds one page
of a list and cannot add up what it has not been sent.

The filter narrows by the state a meeting is in and by when it happened.
Six of the eight states are offered: the bin is not shown anywhere in this
product, and *recording* is a meeting being talked into right now, which
the indicator at the top of the screen is already showing.

A narrowed list that matches nothing says so **beside the figures**, which
is what tells somebody the filter is the problem rather than their
account being empty.

### Searching what was said

A transcript can be searched, and the matching happens on the **server** —
because a segment is encrypted at rest and the only thing in this product
that can read the words is the thing that can decrypt them. The whole
transcript is searched rather than the page somebody is looking at, and a
line found by searching keeps its own number, so it can be corrected
exactly where it was found.

### Pause, and whether the words are getting through

A live meeting can be **paused** now. The microphone stays open, the
indicator stays on screen — a paused recorder is still a recorder in the
room — and no audio is sent while it is paused, so nothing is transcribed
and nothing is billed for that stretch.

The honest limitation: **nothing reconnects a dropped stream.** A provider
may close a socket that has been idle for long enough, and a live session
cannot be resumed once it has ended. What was heard up to that point is
kept, which is the same promise a stream cut by a lost signal already had.

Beside the clock there is now a line saying whether the words are getting
through — *connecting*, *connected*, *connection lost*. Three states and
not five: they are the three things the app actually knows. And each line
of the live transcript carries its timestamp, the same figure that becomes
a play control once there is audio to play.

---

## 22. What a meeting means (Phase Q)

Release 2 Phase Q answered the AI-powered meeting intelligence directive.
`docs/RELEASE_2_PHASE_Q.md` holds the decisions and
`docs/RELEASE_2_PHASE_Q_DELIVERY.md` is §14's report, including what is
not done. This is what a reader of the feature now gets.

### Two summaries, and both start empty

A meeting has a **short** summary and a **detailed** one. Both are
editable, both survive a regeneration once a person has written them, and
**both start blank** — because the engine that drafts minutes on this
server is extractive: it finds sentences the meeting said about itself and
labels them, and it composes no prose at all.

Two blank boxes is the honest state of a draft, and it is deliberate. Two
plausible paragraphs would be read by nobody.

### Five kinds of extracted item, each citing a line

Topics and points joined decisions, actions and risks. A **topic** is the
meeting turning its attention to something — *"next item, the budget"* —
and every item said after one is filed under it, which is not an inference
about meaning but the order things were said in.

Every one of the five carries the segment it came from, which is what
makes it checkable. An item whose citation cannot be resolved is dropped
before it reaches the database, as it has been since Stage 10.

### Somebody has to say whether it is right

Each item now carries a **review status** — not checked, confirmed, or
rejected — beside the state it already had. The two are different
questions: an action nobody has verified and an action nobody has started
are both *open*.

**No provider can set it.** The server discards a review a draft arrives
with, so a confirmed item was confirmed by a person. The same is true of
an action's **priority**: deciding what matters to somebody else is not a
model's to do.

A rejected item keeps its row and disappears from the minutes, from
searches, from assistant answers and from notes. It is kept because how
often a model invents something is the figure that decides whether that
model is fit to use.

### Regenerating without losing an afternoon

A draft can be redrafted. Everything somebody has **edited, confirmed or
rejected** stays exactly as it is, along with whichever summaries they
have written; everything untouched is replaced. Approved minutes are never
redrafted — a note has been made from them and people may have acted on
it.

### Filing a meeting into the Notepad

A meeting's summary, its items, or an excerpt of its transcript can be
saved as an ordinary note — the same note the notepad screen lists, with
the same folders, tags and search, marked as having come from a recording.

Saving the same thing twice updates one note rather than making two, and
an excerpt carries the line before and the four after: a single sentence
is rarely what somebody means, and a page of it is the transcript again.

### Asking about a meeting

The assistant answers questions about meetings as well as about money, in
the same conversation and out of the same daily allowance: what was
discussed, what was decided, what was assigned, what a named speaker said,
what is unresolved, what to follow up on, and what the meeting was about.

**Every line of an answer carries a timestamp**, and the sentence above
them carries only counts — the evidence is the answer, and nothing here
writes a paragraph about what a meeting meant.

An empty answer says *why*: draft the minutes, put names to the voices, or
accept that nothing was settled.

### Searching everything

Meeting titles, transcript content, speaker names, summaries, topics,
decisions and action items. Every word typed must appear somewhere in the
meeting, though not all in one field — *"Asha budget"* finds the meeting
where Asha talked about the budget.

It reads the fifty most recent meetings and the first two hundred lines of
each, and **says when it stopped looking**, because a search that quietly
read half an account and answered *nothing found* would be wrong in the
one way a search must never be wrong. Narrowing by date, language or
status makes it both faster and more complete.
