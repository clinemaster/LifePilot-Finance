# Release 2, Phase G — voice first

Phase F made speaking a transaction, a budget and a goal possible. This
phase makes it the **default**, which is a different claim: the request
asks for *"voice input as the primary and default method of entering
expenses, income and financial goals"*, with the keyboard kept as an
alternative rather than as the way in.

It also adds the three things §3 asks extraction to identify that nothing
in this product could hold — a **merchant**, a **payment method** and a
**note** — and the §4 path that lets a clear recording save itself with an
undo.

Three live defects came out of writing it. None was found by reasoning
about the code; all three were found by asking the engine for a sentence
somebody would actually say.

---

## 1. What was built

**The engine**

- **Named dates** in both languages and both word orders — *5 December*,
  *December 5*, *the 5th of December*, *tarehe 5 Desemba* — with
  ordinals, an explicit year, and the last-occurrence rule a transaction
  needs.
- **Named-month deadlines** for a goal — *next June*, *by December next
  year*, *Juni mwakani* — resolving to the **end** of the month.
- **A payment method**, a closed vocabulary of four over `payments.py`.
- **A merchant**, read only after a marker and only from words no other
  reading claimed.
- **A note**, which is the sentence, verbatim.
- **Schema v16**: `transactions.merchant` and `transactions.payment_method`,
  additive and defaulted.

**The API**

- The extraction payload carries all four, plus `payment_method_label`
  and a confidence for the merchant.
- `POST /transactions/` and `PATCH /transactions/{id}/` take and return
  them; `notes` was already accepted and was reachable by nothing.
- `transaction.payment_method.invalid`, worded in both languages.

**The app**

- **Two of the dashboard's three quick actions open a microphone.** *Add
  expense* and *Add income* land on the voice screen with that side
  carried through; the third is **Type it**.
- The activity list's action, the empty dashboard's two buttons and the
  goals screen's action all open a microphone.
- `/add/voice?type=` preselects a side without overriding one the
  sentence stated.
- The review card shows the merchant and the method; the form collects
  all three and files them.
- **Trusted save**: a setting, off by default, that saves a clear
  recording and offers six seconds to undo it.
- `AppSnackbar.undone`, the design system's first action-bearing message.

---

## 2. Three defects, each found by asking for a real sentence

### A date's day was added to the amount

> "I spent 20,000 on lunch on 5 December" → **20,005 shillings**

`_amount_in` sums every number group in the sentence, and a day is a
number like any other. This is the same defect `_span_in` exists to
prevent — the comment above `_SPAN_DAYS` records *"two million for a car
within 12 months came back as 2,000,012 shillings — measured, not
feared"* — arriving through a reading nobody had written yet.

The fix is the ordering that comment already prescribes: **a run of words
that is not the amount comes out before the amount is read.** The method
leaves first, then the date, and only then is anything counted.

Worth stating plainly: the sentence that produced this was not an edge
case. It is the shape of every sentence the directive's §3 asks to
support.

### "By bank transfer" destroyed the whole record

> "I paid 80,000 for electricity by bank transfer" → no type, no
> category, both marked uncertain

`transfer` is in `_MOVED` and `bank` is in `_HOLDINGS`, which together
are how *"nimetoa benki elfu hamsini"* is correctly recognised as a
withdrawal rather than filed as spending. So the commonest way there is
to pay a utility bill tripped the transfer guard: `_is_transfer` blanks
the kind, and a blanked kind makes the reader refuse to infer a category.
The user was handed an empty record.

The fix separates the two readings by the only thing that distinguishes
them. In *"by bank transfer"* the words say **how**; in *"nimetoa
benki"* they say **from where**. So `_METHOD_NEEDS_LEAD` holds the four
words that are only a payment method when a marker introduced them, and
`_is_transfer` is asked of the words with the method already removed.
Both properties are now held by tests that name each other.

This is risk **R112**, opened and closed in the same phase.

### A named month was eaten by the span reader

> "by December next year", said in December 2026 → **2026-12-31**

`year` is a span unit worth twelve months, so `_span_in` claimed *next
year* as a twelve-month duration and left *December* behind with nothing
to qualify it. The goal then had a deadline of *today + 12 months*, which
in December happens to land in December — so the first measurement looked
correct and was correct by coincidence.

The fix is an ordering, like the first defect: the **mention is read
before the span**, and the span is computed over what is left.

---

## 3. Voice-first, and what that did and did not change

What changed is which screen a tap lands on. What did not change:

- **No microphone opens until somebody presses the button on the voice
  screen.** A tile that started listening would be a permission prompt
  nobody asked for, which `docs/VOICE.md` §8 settled and this phase
  leaves alone.
- **No path changed.** `/transactions/new` is the path it always was; it
  is simply no longer what *Add expense* points at. The same rule the
  tabs obeyed in Phase 2 Stage 12.
- **The keyboard is never more than one tap further away**, and from the
  voice screen's first stage it is a button on screen.
- **`requires_review` is still a constant.** See §5.

### The escape hatch was below the fold, and on a small phone it did not exist

Making the voice screen the landing place for *Add expense* and *Create
goal* promoted a layout cost that had been harmless. The manual-entry
button was the last child of a scrolling list, under the examples:

- on a 393x851 phone a tap derived an offset **25 logical pixels outside
  the render tree**;
- on a 320x568 phone there was **no element at all** — a `ListView`
  builds lazily, so the button was absent from the widget tree rather
  than merely off screen.

That is decision D391's lesson (*"a field pushed past the viewport is
absent from the widget tree"*) on a different screen, and the sweeps
could not see it: a list that scrolls throws no layout exception, which
is exactly what R81 is about.

It is now **pinned** below the scrolling content. It is not the footer
D418 warns against — that was a footer pushing a *save button* off a
form, and this stage has no save button.

---

## 4. Where the three new fields live, and why not in `description`

Decision **D419**: two new columns rather than free text.

`description` is what a transaction *was* — "Fuel", "Groceries" — and
overwriting it with "Puma" loses the half the row is filed under. `notes`
is free text and would make a payment method unfilterable, which is the
whole point of a closed vocabulary.

More plainly: a review screen that shows a merchant and a payment method,
and a save that throws both away, is the dishonest shape this project
keeps refusing elsewhere. Either the fields are extracted and kept, or
they are not extracted.

The migration is additive in **meaning** as well as in schema, which is
v13's test: every row written before this phase was recorded without
anybody being asked who it was paid to or how, and the empty string is
the one value that says so. `payments.UNSTATED` names it, so a reader
does not have to guess whether a blank method means cash.

The **fingerprint is untouched**. `Transaction.fingerprint` hashes date,
description, amount and account, and neither column joins it — a CSV
import knows neither, so folding them in would hash every imported row
differently from the same row re-imported after somebody filled in a
merchant by hand.

### The merchant is D402's problem again

Pulling a noun phrase out of free speech is not rule-reader work. So it
gets the goal name's answer, including the part of that answer that is a
**measurement** — see §10, which is where the shipped rule comes from.

It is read only after a marker (`at`, `from`, `to`, `kwa`, `kwenye`,
`kutoka`, `dukani`), starting at a word the **speaker capitalised**, at
most two words past the marker and stepping only over words that belong to
nothing else, capped at three words, and reported as **placed** rather
than certain.

Two differences from a goal's name. Silence is **not** uncertainty — most
sentences about money name no shop, so asking would invent a question the
sentence did not raise. And absence is reported as **high** confidence,
because *nobody said* is a thing this reader is entirely sure of.

### The note is the sentence

The directive asks for *additional notes*. A rule reader cannot
summarise, and the one thing it can write that is certainly not invented
is what was said. It is kept because the transcript exists only while the
review screen is open: after a save, this column is the only place the
user's own words survive.

There is deliberately **no note row on the review card** — `TranscriptCard`
is already showing exactly that text, two rows above.

---

## 5. Trusted save, and the constant that did not move

Decision **D420**: the faster path is **opt-in and off by default**.

The directive permits it *"where all required information is clear and
the user has enabled an appropriate trusted recording workflow"*, and
every word of that is a condition:

| Condition | Who decides | Read from |
|---|---|---|
| the user is willing | the **user** | `trustedVoiceSaveProvider` |
| the reading is clear | the **server** | `confidence.overall == "high"` |
| there is enough to save | the draft | `isReadyToSave` |

`requires_review` stays `true` and stays a constant, which is not a
contradiction. That field is the **server** declining to authorise a save
it did not watch anybody approve, and no reading is ever good enough for
it to say otherwise. What this phase added is a **device** setting the
server knows nothing about and must not appear to — so a client offering
it gates on the confidence the server already reports, never on that
field.

Two things make the undo real rather than decorative. The record is
**shown for a frame before it is saved**, so the message is about
something the user saw. And everything the undo needs is captured
**before the screen pops** — `ScaffoldMessenger` sits above the
navigator, so the message and its action outlive the screen that posted
them, which is what lets the undo be offered where the user actually is.

A goal can never take this path, and that falls out of D402 rather than
being a rule of its own: a goal's overall confidence is never `high`,
because its name is read out of free speech every time.

---

## 6. A wording defect this phase inherited

Phase F2b folded three screens into one scaffold and left the
transaction's own sentence hard-coded in all four places that render the
way out. So the **goal** screen offered *"Enter transaction manually"* —
in both languages, on four stages, including the one somebody sees when
the microphone will not work at all.

`translations_test.dart` could not see it: the key exists, both languages
have it, and something reads it. A route and the words for it are one
decision, so `SpokenEntryKind` now carries both.

---

## 7. Decisions

**D419** — a merchant and a payment method are **columns**, not free text
folded into `description` and `notes` (§4).

**D420** — trusted save is **opt-in, off by default**, and gates on the
server's own confidence rather than on `requires_review` (§5).

**D421** — a payment method is a **closed list of four**, and the
provider — M-Pesa, NMB — is a **merchant**. A method people can filter by
has to be closed; the name of the thing they paid through does not.

**D422** — a named month with no day is the **end** of the month for a
goal's deadline, and a **question** for a transaction's date. "By
December" is a promise about a month; "in December" is not a day.

**D423** — *next year* resolves to the **calendar** year after this one,
absolutely, rather than as a year added to whatever was resolved. Said in
December, that is the only reading that gets both "December next year"
and "Juni mwakani" right.

**D424** — the way out of a spoken-entry screen is **pinned** below the
scrolling content (§3).

---

## 8. Tests and gates

`pytest`: **3209 passed, 22 skipped** (3117 before). `flutter analyze`: 0
issues.

New:

- `tests/test_voice_details.py` — 72 tests. The directive's eight
  transaction examples and three goal examples as tables, the three
  defects above each held by a test that names them, the readings
  themselves, and §10's forty-sentence merchant corpus with the
  combination table beside it.
- `tests/test_api_payment_details.py` — the payload, the write, the edit
  that must not wipe them, and **seven gates**: the app's payment words
  against the server's, the app's phrases against the server's, the app's
  merchant markers against the server's, its associative particles
  against the server's, the lookahead against the server's, a word in both languages for every method the server can
  send, and no method in the app the server does not have.
- `mobile/test/voice/trusted_save_test.dart` — 13 tests, mostly about the
  **absence** of a save.
- `mobile/test/transactions/transaction_crud_test.dart` — four tests for
  the three fields on the form.

Two test-only findings worth keeping:

- **`find.byType(TextField).last` stopped being the description.** Three
  files used it; the form grew two fields below it. A test that writes a
  description into the note field and then asserts the row shows it fails
  for a reason nowhere near the change, so those finders now read a hint.
- **A gate wanted a const map.** `Routes.addVoiceOfType` is a builder, so
  `kiswahili_layout_test.dart`'s screen map cannot be `const` — the same
  thing `transactionNewOfType` already implied and nothing had needed.

---

## 9. Risks

### New

**R112** — *a payment-method word can collide with a verb.* Closed for
the four known cases by requiring a marker, and held by two tests that
name each other. A fifth word added to `_METHOD_WORDS` that also means
something to `_kind_of` or `_is_transfer` would reopen it, and nothing
reads the two vocabularies against each other.

**R113** — *a merchant is read from what is left.* **Measured and
closed** — see §10. Forty sentences, five invented merchants on the first
run, and a capital letter as the fix: 38 of 40 exactly right with none
invented, none wrong and none approximate. What remains open is narrower
and is recorded as **R114**.

**R114** — *a capitalised name behind a Kiswahili associative particle is
missed.* **Closed** — see §10. *duka **la** Kariakoo* and *shule **ya**
Mlimani* were the corpus's last two, and the fix is the construction
rather than a looser guard: a word may be stepped over when it belongs to
nothing else, **or** when it is an associative particle or the noun
immediately in front of one. 38 of 40 to **40 of 40**, with nothing
invented either way.

### Updated

**R110** — *the mock's readings are one language behind the server's.*
Two of the three vocabularies are now held to each other
(`test_api_payment_details.py`), which is the gate F2b said was missing.
`categoryWords` still is not.

### Unchanged

**R81**, **R95**, **R97**, **R99**–**R109**, **R111**.

---

## 10. R113, measured

Decision **D402** set the standard for this: when a reader is asked to
pull a noun phrase out of free speech, the question is settled by
**measurement**, not by argument. A goal's name got forty sentences in
both languages with the expected name written down first. A merchant is
the same kind of field and had been shipped on a table of hand-picked
cases, which is what R113 said.

So: forty sentences somebody would actually say, in both languages, with
the merchant a person would expect written beside each — written before
the reader was run against them, and none edited afterwards to agree with
what came out. The corpus is in `tests/test_voice_details.py` and the
sentences that name no merchant are deliberately half of it.

| | Exactly right | Approximately | Wrong | **Invented** | Missed |
|---|---|---|---|---|---|
| First run | 30 | 1 | 1 | **5** | 3 |
| Capital letter required | 36 | 0 | 0 | **0** | 4 |
| `kwa` re-admitted | 37 | 0 | 0 | **0** | 3 |
| Lookahead 2 | 38 | 0 | 0 | **0** | 2 |
| Associative particles (R114) | **40** | 0 | 0 | **0** | 0 |

**Invented** is the column that matters. A merchant the speaker never
mentioned is a shop on somebody's record that they will save without
noticing; an empty optional field is not. Four things came out of the
measurement, and all four are in the code.

### All five invented merchants were one defect

*end* from "at the end of the month", *time* from "from time to time",
*work*, *town*, *nyumbani*. Every one is a marker followed by a **common
noun**, which is the one shape a stop-list can never finish enumerating —
and the reader was a stop-list. The same shape as D402's *"all four
first-run failures were one defect"*.

**Capitalisation is the only thing in the text that marks a proper noun**,
and it is the *speaker's*, not the reader's: a recogniser capitalises what
it heard as a name. The trade is deliberate and asymmetric — where the
capital is absent this reads **no merchant** rather than a shop called
*end*. That cost is written down in the code and in `VOICE.md` §15 rather
than left for somebody to rediscover from an empty field.

### The capital is what let `kwa` back in

`kwa` was excluded from the markers with a good reason: it marks a
purpose, a method and a rate as well as a place — *kwa chakula*, *kwa
M-Pesa*, *kwa mwezi* — and the note in the code said a marker meaning four
things cannot be used to recognise a name.

That was true of a word list and is not true of a capital letter, because
none of *chakula*, *mwezi* or *taslimu* is ever capitalised in the middle
of a sentence and *Tanesco* is. Re-admitting it gained two Kiswahili
sentences and invented nothing.

### The lookahead was measured, not chosen

A name often starts one common noun past the marker — *my **sister**
Neema*, *dada **yangu** Neema*. One step scores 37, two scores **38**, and
three scores 38 as well, so two is where it stops paying. It may only step
over words that belong to nothing else.

### A name can sit behind a particle that means nothing

The last two were *duka **la** Kariakoo* and *shule **ya** Mlimani* — the
Kiswahili associative construction, where a common noun, a particle and a
name make one phrase. Both were unreachable, and for two different
reasons: `la` is claimed by the name trimmer and `shule` by the education
category, so the scan refused to step over either.

The fix is **not** a looser guard. Stepping over a word that means
something is how a scan finds a capital letter belonging to a different
clause, which is the whole thing the capital rule exists to prevent. So
`_steppable` admits the construction and nothing else: a word may be
stepped over when it belongs to nothing else, **or** when it is an
associative particle, **or** when the next word is one.

English's *of* is deliberately not on that list, and it is what still
stops "at the end **of** the month" from reaching past itself. That is
risk R114 closed, and it took the corpus from 38 to **40 of 40**.

### And the corpus had a blind spot of its own

Forty realistic sentences found the reader's defect and **missed the
plumbing's**. `_merchant_in` reads capitals off a second token list; the
reader removes a payment method and a date from the first one; nothing was
removing them from the second. The two came out different lengths, the
length guard fired, and **every sentence carrying both a merchant and a
payment method read no merchant at all**.

Not one of the forty had both, because sentences people say do not cross
two features on purpose. What caught it was
`test_api_payment_details.py`, which asserts on *"I spent 15,000 on fuel
at Puma using cash"* — a sentence written to exercise three fields at once
rather than to sound natural.

The lesson is not that the corpus was too small. It is that **a corpus
measures a reader and a table measures a seam**, and this feature needed
both: `MERCHANT_WITH_REMOVALS` is now the second table, and the alignment
is defended in `_Opening.cased` rather than re-derived where it is used.

---

## 11. What was deliberately not built

- **No subcategory level.** §2 writes its examples as *Transport / Fuel*
  and *Food / Groceries*, which this taxonomy reads as a category and a
  description — and that is what it produces: `transport` filed under
  "Fuel". A real second level would be a schema change, a second picker,
  and a rule in every report, budget and filter; it is a product decision
  rather than a voice one.
- **No per-side titles on the voice screen.** *Add expense* lands on a
  screen that still says "Say it". The side it carries changes the draft
  and the keyboard fallback, which is what it is for.
- **No clarifying dialogue.** §4 asks for *"a short clarification when
  essential details are missing"*, and that is what the review already
  is: the field is marked, the server's question is beside it, and the
  primary button becomes *Add the missing details*. A modal asking one
  question at a time would be a second way to say the same thing.
- **Budgets were left out of the voice-first routing.** The directive
  names expenses, income and goals. `/add/voice/budget` still exists and
  the budget form still offers it.
