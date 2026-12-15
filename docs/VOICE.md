# Voice: speaking a transaction, a budget or a goal

Someone says *"nimetumia elfu kumi kwa chakula"* and a transaction gets
recorded — after they have looked at it and said yes. Since Release 2
Phase F they can also say *"bajeti ya chakula laki tatu kwa mwezi"* or
*"nataka kuweka akiba milioni mbili kwa ajili ya gari ndani ya mwaka
mmoja"*, and get a budget or a savings goal the same way.

Since Release 2 Phase G speaking is the **default** way in rather than an
alternative offered on a form: *Add expense*, *Add income* and *Create
goal* open a microphone, and **Type it** is beside them.

Everything below follows from two decisions: **the phone hears, the
server reads**, and **nothing is saved without the user confirming it** —
the second with one narrow, opt-in exception, added in Phase G and
described in §16.

Three readers, one module, one seam, one review discipline. Nothing
about hearing, language detection, amounts, currencies or privacy
differs between them, which is why there is no second pipeline.

---

## 1. The shape of it

```
  phone                              server
  ─────                              ──────
  microphone ──▶ words
                   │
                   └── POST /voice/transactions/extract/ ──▶ lifepilot.voice
                                                                  │
       suggestion ◀────────────────── a draft, with what it is unsure of
            │
       the user reviews and corrects it
            │
            └── POST /transactions/ ──▶ services.create_transaction
```

Two requests, with a person in between. The extraction endpoint **cannot
create a transaction**, and the transaction endpoint validates
everything again from scratch — it has no idea a model was involved, and
that is the point.

### Why hearing and reading are separate

The user sits between them. They see what was heard, fix a misheard
word, and only then is anything worked out from it. One combined
`speechToTransaction` call would make that correction impossible, and
correcting a word is far easier than correcting four fields derived from
it.

---

## 2. Speech recognition: what was chosen, and why

**`speech_to_text` 7.5.0**, driving the device's own recogniser.

| | |
|---|---|
| Published | 2026-09-14 — actively maintained |
| Requires | Dart ^3.12, Flutter >= 3.44. This repo is on 3.50 / 3.14 |
| Platforms | Android, iOS, macOS, web, Windows |
| Credentials | **None.** Nothing secret ships in the APK |
| Cost | None. No per-request charge to run up |
| Audio | Handled by the platform; this app never holds a recording |

Alongside it, **`permission_handler` 13.0.2**, for the one thing
`speech_to_text` cannot express: the difference between *denied* and
*denied permanently*. Without it the app cannot tell "ask again" from
"only Settings can fix this", and would show a button that does nothing.

### What was not chosen

A cloud speech service — Whisper, Google Cloud STT — was rejected.
It would mean shipping or proxying a credential, sending **audio** of
someone discussing their money to a third party, and a bill that grows
with use. The device recogniser costs nothing on all three counts.

The trade-off is honest: we get whatever the phone has, which differs by
phone. That is why availability is **asked**, never assumed.

---

## 3. Languages

English and Kiswahili.

**A package supporting many languages says nothing about whether this
phone has the one the user speaks installed.** Android's recogniser is
usually Google's, which does support Kiswahili — but which language
packs are present varies by device and region. So on every attempt,
`DeviceSpeechService.prepare` asks the device for its locale list and
reports which of the two it can actually hear.

Locale preference: `sw-TZ` first, then any other `sw-*` (`sw-KE` renders
different money words, but being heard in the wrong dialect beats not
being heard). English prefers `en-US`, then any other `en-*`.

If the user picks a language this phone cannot hear, the screen says so
by name, offers the language it **can** hear as a one-tap alternative,
and offers the keyboard. It never silently listens in the other
language — a user speaking Kiswahili and getting English words back
would have no idea why the amount was wrong.

`VoiceLanguage.automatic` asks for no locale at all and lets the device
use its own default, then the server reports which language it read the
sentence as.

### Offline

**Reported, not promised.** Android uses the network for recognition
unless the user has installed the offline language pack. The app asks
for on-device recognition as a preference rather than a requirement —
forcing it would make a phone without the pack refuse to listen at all,
which is a worse answer than listening — and surfaces what actually
happened in `SpeechAvailability.isOnDevice`.

The *extraction* half is fully offline with respect to third parties:
the rule reader runs in this project's own Python process.

---

## 4. The extraction engine

`src/lifepilot/voice.py`. A rule reader: a few hundred English and
Kiswahili words, the number systems of both languages, and the things
people in the launch market actually spend on.

### Numbers run in opposite directions

English puts the multiplier before the scale — *ten thousand*. Kiswahili
puts it after — *elfu kumi*. One pass handles both: a scale seen with
nothing in front of it is held *pending* until its multiplier arrives; a
scale seen with a number in front of it applies immediately.

The hard case is `na`, which joins both the parts of one number and two
separate groups:

| Spoken | Means | Why |
|---|---|---|
| `elfu kumi na tano` | 15,000 | `na` joins 10 and 5 into the multiplier of *elfu* |
| `laki mbili na elfu kumi` | 210,000 | `na` separates two groups |

One token of lookahead tells them apart: a **scale word** after `na`
starts a new group, anything else continues the number. Getting this
wrong is a factor-of-a-thousand error on a sentence people really say,
which is why it has its own test.

| Spoken | Minor units |
|---|---|
| elfu tano | 5,000 |
| elfu kumi | 10,000 |
| elfu hamsini | 50,000 |
| laki moja | 100,000 |
| laki mbili | 200,000 |
| laki tano | 500,000 |
| milioni moja | 1,000,000 |
| laki mbili na elfu kumi | 210,000 |

### What it extracts

Side of the ledger (from the verb — *nimetumia* spent, *nimepokea*
received), amount, currency, category, date, description — and the set
of fields it could **not** place.

Nothing is invented. No amount in the sentence means `amount_minor:
null` and `amount` in `uncertain`, not a zero the user might not look
twice at. A category word from the other side of the ledger is not a
match: "salary" in a sentence about spending says nothing about what on.

A vague day — *last week*, *Jumatatu* — is marked for review rather than
quietly set to today. *Today*, *leo*, *yesterday*, *jana*, *juzi* and a
written `2026-11-02` are all read. A date in the future is a misheard
date, not a plan.

**A named day, since Phase G**: *5 December*, *December 5*, *the 5th of
December*, *tarehe 5 Desemba*, with an ordinal or an explicit year. The
year is the one that makes it the most recent such day on or before
today, because a transaction is something that already happened. A month
with **no** day — "in December" — is marked, not guessed at: this reader
does not get to choose the 1st.

Three further things Phase G reads, and one it refuses to:

- **How it was paid** — cash, mobile money, a bank, a card. A closed
  vocabulary over `payments.py`, so it is recognised or absent and never
  a question. The *provider* — M-Pesa, NMB — is a **merchant**, because
  a method people can filter by has to be a closed list and the name of
  the thing they paid through does not.
- **Who it was paid to**, after a marker (`at`, `from`, `to`, `kwa`,
  `kwenye`, `kutoka`, `dukani`), starting at a word the **speaker
  capitalised** — up to two words past the marker, stepping only over
  words that belong to nothing else or that make up Kiswahili's
  associative construction. This is §14's problem again and gets §14's
  whole answer, measurement included: forty sentences, five invented
  merchants on the first run, and **forty of forty** once a capital letter
  was required. §17 has the table.
- **A note**, which is the sentence verbatim. A rule reader cannot
  summarise, and the one thing it can write that is certainly not
  invented is what was said.
- **No subcategory.** §2 of the Phase G request writes its examples as
  *Transport / Fuel*, and this taxonomy reads that as a category and a
  description — which is what comes back: `transport`, described as
  "Fuel".

**A run of words that is not the amount comes out before the amount is
read**, and that rule is the whole reason these three readings are
ordered the way they are. `_amount_in` sums every number group it finds,
so "I spent 20,000 on lunch on 5 December" came back as **20,005
shillings** until the date left first — the same shape as the 2,000,012
that made the span removal necessary.

The payment method leaves **before `_is_transfer` is asked**, which is
load-bearing rather than tidy: `transfer` is in `_MOVED` and `bank` is in
`_HOLDINGS`, so "I paid 80,000 for electricity by bank transfer" came
back with no type and no category at all. See
`docs/RELEASE_2_PHASE_G.md` §2.

Amounts are **integer minor units**, as everywhere else in this API, and
the currency's own decimal digits decide what a written decimal means:
`12.50` is twelve and a half dollars but twelve hundred and fifty
shillings, because TZS has no subunit and a dot there is digit grouping.

### What a budget adds

An expense category, a limit, and whether a particular month was named.
There is no side of the ledger to work out — `budgets.validate` covers
expenses only — so a budget is the simplest of the three readings.

`budget_type` is never null. A sentence that named no category is a
**category budget whose category has still to be chosen**, which is a
marked field and a picker on the form, not a different kind of budget.
*Overall* is read only when it is said in so many words (*total*,
*jumla*).

**Silence about the month means a budget that stands every month**,
which is what `BudgetPlan.is_recurring` already treats as the default.
*This month* and *next month* are read; a named month is not, because
the form has a month picker and a second date vocabulary would exist for
one sentence shape.

An account's **own** categories are never produced. They have no
keywords — risk R106, and the managing screen says so — so they are
chosen on the form by name.

### What a goal adds

A name, a target, and a deadline expressed as a duration.

**A deadline is a duration or a named month.** *Within 12 months*, and —
since Phase G — *by December next year*, *next June*, *Juni mwakani*. A
named month with no day is the **end** of that month, because "by
December" is a promise about a month and the last day of it is the latest
moment that promise is still kept. *Next year* resolves to the calendar
year after this one, absolutely: said in December, that is the only
reading that gets both of those sentences right.

The mention is read **before the span**, because `year` is a span unit
worth twelve months — so "by December next year" resolved to *this*
December until it was.

**A duration is read in both word orders**, as amounts are: *within 12
months*, *in six months*, and *ndani ya miezi kumi na mbili*, *kwa miaka
miwili*. Kiswahili agrees the number with the class of the noun it
counts, and a duration is the one place this reader meets the agreeing
forms — *mwaka mmoja*, *miaka miwili*, *miezi minane* — which the
amount tables do not have, because a shilling takes *mbili* and never
*miwili*.

Whole months are added and **clamped into the month they land in**, by
`recurrence.plus_months` rather than by a second copy of the rule: one
month from 31 January is 28 February, never 3 March.

**A span that says how often is not a deadline.** "50,000 every month",
*kila mwezi* — that is a rhythm, and it produces no date at all.

**Silence about a deadline is not uncertainty.** A goal with no date is
a goal all the same; *"when I can"* is how most emergency funds are
actually saved, which `savings.SavingsGoal.target_date` already says. A
deadline that was *spoken* and could not be placed — *eventually*,
*baadaye* — is marked, and is not mistaken for the thing being saved for.

**The name is the weak field and says so.** See §14.

---

## 5. The provider seam

`backend/api/extraction.py` defines `ExtractionProvider`:

```python
class ExtractionProvider(Protocol):
    name: str
    sends_text_offsite: bool
    def extract(self, transcription, *, today, language, currency) -> voice.Extraction: ...
```

| Setting | Default | Meaning |
|---|---|---|
| `LIFEPILOT_EXTRACTION_PROVIDER` | `rules` | Which engine reads a sentence |
| `LIFEPILOT_VOICE_RATE` | `30/min` | Per-account ceiling on extraction requests |

`rules` is `lifepilot.voice`, in-process. It is the default because it
needs no credentials, has no per-request cost, and the user's sentence
never leaves this server — which is the only option that can promise the
privacy this feature needs.

### Adding an AI provider

1. Write a class with the protocol above, reading its credential from
   `os.environ` **in its own constructor** and raising
   `ProviderUnavailable` with a sentence naming the missing setting.
2. Register it in `PROVIDERS`.
3. Set `LIFEPILOT_EXTRACTION_PROVIDER` to its name and give the server
   the credential through its environment.
4. Set `sends_text_offsite = True`. The app shows the user that their
   sentence left the server; it is not a detail to bury.

An unknown provider name fails loudly with a **503** rather than
silently falling back — a server reading with something other than what
it was told to use is worse than one that says it cannot.

**No provider is implemented against a third-party model in this phase.**
The seam, the configuration, the validation and the failure path all
exist and are tested; no vendor was chosen and no key was available.

### Credentials

Never in Flutter source, Flutter assets, the APK, Android config, an API
response, or a log line. The app has no idea which engine answered
beyond its `name`, and `name` is never a key, a model, or a URL.

---

## 6. Provider output is untrusted

`extraction.validate` re-checks everything a provider returns, including
the rule reader's own output:

| Checked | Why |
|---|---|
| `kind` is `income` or `expense` | |
| `amount` is a positive int under a ceiling | A booled or absurd amount is not an amount |
| `category` exists **for that kind** | The field a model would invent |
| `currency` is supported | |
| `date` parses and is not in the future | |
| `description` is cut to 120 characters | |
| `merchant` is cut to what the save would store | Free text, so cut rather than refused — and not marked, because a cut name is the right name with a tail missing |
| `payment_method` is one of `payments.IDS` | The one field here a model could invent outright: there is no such thing as a nearly-right method id. Cleared, and not marked — *nothing was said about how this was paid* is a complete answer |

Anything that fails is **cleared *and* marked uncertain** — never
dropped silently, because a blank the user had no reason to look at is
worse than a question.

And then `services.create_transaction` validates it all again when the
user confirms. Nothing is trusted because it came from our own backend.

---

## 7. The endpoint

```http
POST /api/v1/voice/transactions/extract/
{"transcription": "Nimetumia shilingi elfu tano kwa chakula leo",
 "language": "sw", "today": "2026-11-29"}
```

```json
{
  "transcription": "Nimetumia shilingi elfu tano kwa chakula leo",
  "language": "sw",
  "transaction": {
    "type": "expense",
    "amount_minor": 5000,
    "currency": "TZS",
    "currency_digits": 0,
    "category": "food",
    "category_label": "Food",
    "date": "2026-11-29",
    "description": "Chakula",
    "merchant": "",
    "payment_method": null,
    "payment_method_label": null,
    "notes": "Nimetumia shilingi elfu tano kwa chakula leo"
  },
  "uncertain": [],
  "questions": {},
  "confidence": {"overall": "high", "type": "high", "amount": "high",
                 "category": "high", "date": "high"},
  "requires_review": true,
  "warnings": [],
  "engine": "rules",
  "text_left_server": false
}
```

`language` is optional and accepts a locale (`sw-TZ`); `today` is the
device's date, because *today* and *yesterday* have to mean the user's
day. `currency` may be sent to say what the account uses.

`uncertain` is what the app acts on. `questions` is what to show a
person — plain sentences, never a score. `confidence` is the same
judgement in three words for any other client.

**`requires_review` is a constant**, and it stayed one through the phase
that added a way to save without stopping. It is the **server** declining
to authorise a save it did not watch anybody approve, and no reading is
ever good enough for it to say otherwise; a client reading this field
must never find it false. What Phase G added is a **device** setting this
server knows nothing about, and the thing a client offering it may
consult is `confidence.overall`. See §16.

`payment_method` is **null** rather than `""` when nothing was said, the
way `schedule_id` is null for a hand-entered row: the empty string is the
column's sentinel for *nobody was asked*, and a client reading `""` would
have to be told what it means. The merchant stays a string, because it is
free text and `""` is simply short.

### Refusals

| Status | When |
|---|---|
| 400 | Empty text, over 500 characters, a language this does not read, a malformed `today`, an unsupported currency |
| 401/403 | Not the account owner |
| 429 | Over the rate limit |
| 503 | Provider not configured, or the provider failed |

A 503 carries a sentence ending "...you can still enter the transaction
yourself", never a stack trace and never a provider's own error text.

---

## 8. Permissions

`RECORD_AUDIO`, and a `<queries>` entry for
`android.speech.RecognitionService` — without the latter, Android 11+
hides the recogniser and the feature reports itself unavailable on
phones where it works perfectly.

The permission is requested **the first time the user taps the
microphone**, never at launch. The app is fully usable by typing, and a
prompt before anyone has asked for the feature is how people learn to
tap Deny by reflex.

| Outcome | What the user is shown |
|---|---|
| Granted | The microphone opens |
| Denied | What it is for, and a button to ask again |
| Permanently denied | What happened, and **Open Settings** — asking again would do nothing, so it is not offered |
| No recogniser | Said plainly; nothing the user does in this app will change it |
| Language missing | Named, with the language the phone *does* have offered as one tap |

Every one of those five also offers **Enter transaction manually**.

---

## 9. Audio privacy

- **No audio is recorded by this app**, ever. The platform recogniser
  handles the microphone and returns words; nothing is written to disk,
  so there is no temporary file to leak and none to clean up.
- **No audio is uploaded.** Only the transcribed text is posted, and
  only to this project's own server.
- **The microphone closes when the screen goes away** — popped,
  replaced, or taken off the stack by something else entirely. The
  screen's `dispose` cancels it, not just the back button, because one
  route change should not be able to leave a microphone listening behind
  a screen nobody is looking at.
- **Cancelling throws away what was heard.** Stop keeps it; Cancel does
  not.
- **A recording too short to contain speech is cancelled, not stopped** —
  a recogniser asked about a second of silence will sometimes offer its
  best guess at it.
- **Nothing sensitive is logged.** The server logs the provider name,
  the text length and how many fields were unsure. Never the
  transcription, never the amount, never a credential. Two tests assert
  this by searching the log output.
- **Android's recogniser may still use the network**, which is the
  platform's behaviour and not something this app can hide.
  `isOnDevice` reports what actually happened rather than claiming
  privacy we cannot verify.
- **No audio history.** There is nothing to browse, because nothing is
  kept.

---

## 10. Review, and confirmed saving

The review card shows the transcript beside every extracted field, so
the user can compare what they said with what was understood. Each of
type, amount, category, date, description and currency can be edited
before saving, through the ordinary transaction form.

Uncertain fields are marked and carry the server's question. The save
button is a confirmation — **Save transaction** — and the screen says
"Nothing is saved yet" until it is pressed.

On confirm, the app posts an ordinary transaction through the existing
`transactionActionsProvider`: the same model, the same endpoint, the
same validation as a typed one. There is no separate voice transaction
shape.

A second tap is a no-op: `VoiceController.saving()` returns false if a
save is already in flight, which is what makes a fast double tap
harmless even before the button's disabled state has rebuilt.

After a confirmed save, the transaction list, dashboard, reports and
budgets all refresh — they already watch the transaction list. Savings
goals do not, because a transaction does not touch them.

---

## 11. Manual fallback

Available from every failure state and from the idle screen. Voice
failing must never block the ordinary way of recording a transaction,
and nobody has to grant the microphone to use LifePilot. A test walks
every blocked state and asserts the way out is present.

**It is pinned rather than scrolled to**, since Phase G made this screen
the place *Add expense* and *Create goal* land. It used to be the last
child of the idle stage's scrolling list, which was harmless while
speaking was the thing a user chose — and measured once it was not: a tap
derived an offset 25 logical pixels outside the render tree on a 393x851
phone, and found **no element at all** on a 320x568 one, because a
`ListView` builds lazily and the button was absent from the widget tree
rather than merely off screen.

**It is named for what it leads to.** Phase F2b shared the eight stages
between three screens and left the transaction's sentence hard-coded in
all four places that draw the button, so the goal screen offered *"Enter
transaction manually"* in both languages. `SpokenEntryKind` now carries
the route and the words for it together.

---

## 12. Rate limiting and cost

`VoiceExtractionThrottle`, keyed by the account's email hashed into the
cache key — `AccountOwner` has no primary key, because this service has
no ORM, and DRF's own `UserRateThrottle` reaches for one.

Default 30/min: generous for a person, and a ceiling on what a loop in a
client or a stolen token could spend against a provider that charges per
request. Transcriptions over 500 characters are refused; the microphone
closes itself after 30 seconds, or 4 seconds of silence.

---

## 13. What is still mocked

On a build with no server, `MockVoiceRepository` reads the transcript
with `TranscriptReader` — the Dart original the Python reader was ported
from. Fewer words, no currency handling, no written dates, same shape of
answer. It exists so a demo build does something real.

`FakeSpeechService` opens no microphone and is used by the widget tests
and that same demo build. On a connected build with a real device,
neither is reachable.

---

## 14. A goal's name, measured

**Decision D402**, and the one field in this feature where the reader is
asked to do something it is not good at. Turning *elfu arobaini na tano*
into 45,000 is arithmetic; pulling a noun phrase out of free speech is
not rule-reader work, and pretending otherwise would be the kind of
confident wrong answer this module exists to avoid.

Risk **R101** said so when the phase was proposed, and said it would be
**measured before the feature was written** rather than reasoned about —
which is the lesson of R90 and R83 from the last release. So it was:
forty sentences somebody would actually say, in both languages, with the
name a person would expect written down **before** the extractor was.

| | Exactly right | Approximately | Wrong |
|---|---|---|---|
| First run, 26 sentences | 22 | 0 | 4 |
| Adversarial, 14 more | 11 | 3 | 0 |
| After the fix, all 40 | 37 | 3 | 0 |

Three things came out of it, and all three are in the code.

**All four first-run failures were one defect**, and it is the whole
trick of the thing: *ya* is structural in front of an amount (*akiba
**ya** milioni mbili*) and part of the phrase inside a name (*ada **ya**
shule*). A word list applied anywhere in the sentence cannot tell those
apart. Trimming filler from the **edges only** took 22 to 26.

**The three approximations are all one trailing filler word** — "a car,
maybe", "data bundles every", "nyumba mitano" — never a wrong name. A
trailing word is one tap to fix; a wrong name is a record somebody saves
without noticing. The last of those three is why the agreeing number
forms exist: nothing recognised *mitano* as a number, so it stayed.

**The name is never invented.** Every word of it came out of the
sentence, which `test_it_is_never_invented` holds for the whole corpus.

So the answer to **Q10** is *prefill and mark*, as proposed — with one
refinement the measurement earned. A name that was found is not reported
as **uncertain**; it is reported as **placed**, which is
`confidence_for`'s middle level and the one `other` has used for a
category since Phase 1: *put somewhere, but only because nothing else
fitted*. Marking it uncertain would make `is_ready` false for every goal
there could ever be — a property no client could use for anything. A
goal's `overall` confidence is therefore **never `high`**, which is the
honest answer rather than a modest one.

---

## 15. Known limitations

- **No AI provider is implemented.** The seam and its failure path are
  built and tested; no vendor is wired up.
- **The reader is rules, not a model.** It handles the sentences this
  feature is for and marks what it cannot place. It will not understand
  an unusual phrasing, and it does not learn.
- **Kiswahili recognition depends on the phone.** Where the pack is
  absent, the feature says so rather than guessing.
- **`isOnDevice` is a best-effort report**, not a guarantee: the
  platform does not always say which path it took.
- **One record per utterance.** "I spent five thousand on lunch and ten
  thousand on transport" produces one suggestion, not two. The same
  holds for two budgets or two goals in one breath.
- **A goal's name is approximate by design.** §14 measures how
  approximate; the user edits one field.
- **A budget's month is *this* or *next* only.** "For March" is not
  read, and the form's month picker is where that is chosen. A
  *transaction's* date and a *goal's* deadline do read a named month —
  see §4.
- **A merchant needs the speaker's capital letter.** Where a recogniser
  returns no capitals this reads **no merchant** — an empty optional
  field, which is what most sentences produce anyway, rather than a shop
  called *end*. That is the deliberate half of the trade §17 measures.
- **A merchant is still read from a construction, not from meaning.** The
  forty sentences §17 measures are all right; a shape none of them has may
  not be. The failure is an empty field rather than a wrong name, which is
  what the capital letter buys.
- **No partial-result reading.** Only the final transcript is sent for
  extraction; interim words are shown but never acted on.
- **Automatic language is the device's default**, not true detection —
  the server identifies the language of the *text*, which is the part
  that affects the reading.

---

## 16. Saving without stopping, and taking it back

**Decision D420**, and the one exception to *nothing is saved without the
user confirming it*. The Phase G request asks for it in those terms:
streamlined saving *"where all required information is clear and the user
has enabled an appropriate trusted recording workflow"*, with *"an easy
undo option"*.

So it is **off until somebody turns it on**, under Profile & settings →
Preferences, and three conditions have to hold before anything saves
itself — none of which this screen decides:

| Condition | Who decides | Read from |
|---|---|---|
| the user is willing | the **user** | the setting |
| the reading is clear | the **server** | `confidence.overall == "high"` |
| there is enough to save | the draft | `isReadyToSave` |

A goal can never take this path, and that falls out of §14 rather than
being a rule of its own: a goal's overall confidence is never `high`,
because its name is read out of free speech every time.

Two things make the undo real rather than decorative. The record is
**shown for a frame before it is saved**, so the message is about
something the user actually saw. And everything the undo needs is
captured **before the screen pops**: `ScaffoldMessenger` sits above the
navigator, so the message and its action outlive the screen that posted
them — which is what lets the undo be offered where the user has landed
rather than on a screen they have left.

Undo **deletes the record**. It is not a soft state, and there is nothing
to reconcile: the transaction existed, and then it does not.

---

## 17. A merchant, measured

Risk **R113**, answered the way §14 answered a goal's name, because it is
the same kind of field: a noun phrase pulled out of free speech, which a
rule reader cannot do the way it turns *elfu arobaini na tano* into
45,000.

Forty sentences somebody would actually say, in both languages, with the
merchant a person would expect written down **before** the reader was run
against them — and none edited afterwards to agree with what came out.
Half of them name no merchant at all, which turned out to be the half that
mattered.

| | Exactly right | Approximately | Wrong | **Invented** | Missed |
|---|---|---|---|---|---|
| First run | 30 | 1 | 1 | **5** | 3 |
| Capital letter required | 36 | 0 | 0 | **0** | 4 |
| `kwa` re-admitted | 37 | 0 | 0 | **0** | 3 |
| Lookahead 2 | 38 | 0 | 0 | **0** | 2 |
| Associative particles | **40** | 0 | 0 | **0** | 0 |

**Invented** is the column that matters: a merchant the speaker never
mentioned is a shop on somebody's record that they save without noticing,
where an empty optional field is nothing at all.

**All five were one defect** — *end*, *time*, *work*, *town*, *nyumbani*,
every one a marker followed by a common noun, which is the shape a
stop-list can never finish enumerating. Capitalisation is the only thing
in the text that marks a proper noun, and it is the speaker's rather than
this reader's.

**The capital is what let `kwa` back in.** It had been excluded because it
marks a purpose, a method and a rate as well as a place — true of a word
list, and not true of a capital letter, because none of *chakula*,
*mwezi* or *taslimu* is ever capitalised mid-sentence and *Tanesco* is.

**The lookahead was measured rather than chosen**: one step scores 37, two
scores 38, three scores 38 as well.

**A name can sit behind a particle that means nothing.** *duka **la**
Kariakoo*, *shule **ya** Mlimani* — a common noun, an associative particle
and a name, all one phrase. Admitting that construction, and nothing
else, took it to forty. English's *of* is not a particle here, which is
what stops "at the end **of** the month" reaching past itself.

And the corpus had a blind spot of its own. Not one of the forty carried a
merchant **and** a payment method, because sentences people say do not
cross two features on purpose — and that combination was broken, because
the capitals are read off a second token list and nothing was removing the
method's words from it. A corpus measures a reader; a table measures a
seam. `tests/test_voice_details.py` now holds both.

