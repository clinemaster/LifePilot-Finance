> **This is the pull-request description for Release 2 Phase Q, kept for the record.** It is a summary written for a
> reviewer, and it is **not** the authority on anything: `docs/RELEASE_2_PHASE_Q.md`
> is the design record, `docs/RELEASE_2_PHASE_Q_DELIVERY.md` is §14's report, and
> the code is the authority over all three. Where this file and a design record
> disagree, the design record is the one that was maintained.

# AI-powered meeting intelligence — Phase 3

`release-2/phase-q` → `release-2/phase-n`

Branched off Phase P, not `main`. **Review Phase N/O/P first** — every
screen and endpoint here extends something those built, and a PR against
`main` would carry L, M, N, O, P and Q together.

Four commits, and the first is the one to read closely: it carries the
decision the other three rest on.

```
4d9896f  the app reads what a meeting means, and a person says whether it is right
39eec14  the Notepad keeps a meeting, and the assistant answers about one
4d5e8e9  searching what was said, and the filter the database can answer
5dc9cd6  two more kinds of extracted item, and a review a model cannot give itself
```

**Two migrations**, both additive and neither needing a backfill:
`meetings/0008_phase_q_meeting_intelligence` (four columns, three of them
encrypted) and `meetings/0009_phase_q_meeting_notes` (one table).

---

## The first thing to know: the module already existed

The directive is written as though summaries, minutes, decisions and
action items are new. **They are not.** Phase 2 Stage 10 built all four —
`Minutes` with an editable body, `MinutesItem` with decisions, actions and
risks, each citing the segment it came from, the set approvable and
exportable.

So §1's *do not create duplicate modules* and §15's prohibitions are
honoured by extension rather than by restraint, and this PR is small
relative to what the directive reads like.

## The second: three things it assumed, and none of them existed

These were put to the owner **before any code was written**, and the
answers shaped the phase. A reviewer who disagrees with any of them is
disagreeing with a decision rather than with an implementation.

| Assumed | Reality | Chosen |
|---|---|---|
| An existing **Tasks** module (§6) | No app, no feature folder, no `class Task` anywhere | Scope §6 to the action items that already exist |
| An existing **subscription** system (§12) | `api/account.py`: *"this product bills, no plan exists… It arrives with the subscription phase"* | Reuse the daily allowances in place |
| A **model provider** (§2, §8) | Both seams run the in-process rule-based default | Seam only, no cloud provider |

The third has a visible consequence worth stating at the top rather than
in the small print: **both of §2's summaries ship empty**, for a person to
write. The engine that drafts minutes here is extractive — it finds
sentences a meeting said about itself and labels them, and composes no
prose. Two blank boxes is the honest state of a draft; two plausible
paragraphs would be read by nobody.

R5, R13 and R49 stay open rather than answered on the owner's behalf.

---

## The decision to review hardest

**A provider cannot mark its own homework, and that is structural.**

§5 says *if an owner or due date is unclear, request user input instead of
inventing one*. The same argument covers the two columns a draft could
otherwise fill — `priority` and `review` — and `minutes.resolve`
**discards both**. There is no path from a provider to a confirmed item or
to an urgent one.

Enforced in the framework-free rules as a table, and again end to end
through the API. The duplication is deliberate: this is the rule §11 rests
on, and a convention a future call site could forget is not a rule.

**`review` is not `state`.** An action nobody has verified and an action
nobody has started are both `open`. Two columns, two vocabularies sharing
no value, and `counts.unreviewed` on every payload — because telling
checked AI output from unchecked is the whole of §11.

`rejected` and `dropped` are the pair that look alike and are not: one
says the model was wrong, the other says the room changed its mind. Both
keep the row, because how often a model invents something is the figure
that decides whether it is fit to use. A rejected item is never searched,
never an assistant answer and never in a note.

---

## Topics and points are items, not fields

§2 asks for *main discussion topics* and *important points*; §3 for
*agenda items, where identifiable*. They could have been a list of strings
on the minutes row. They are rows with **citations** instead, because §11
asks that AI-generated content link to transcript evidence and an item is
the only shape here that carries any — `source_segment` is not nullable,
so a topic without evidence never reaches the table.

`PRECEDENCE` puts both **last**, and the direction is the safety property:
*"Let's discuss the budget — we agreed to cut it"* is a **decision**,
because a heading that swallowed it would lose the thing people act on. A
loose cue in either new list can only add a weak item, never relabel a
right one. `"kuhusu"` is deliberately not a cue — it means *about* and
fires on ordinary sentences, which is `"is to"`'s lesson applied before it
cost anything.

---

## Two things that were measured rather than reasoned

**The redraft needed its own idempotency key.** `enqueue`'s default key is
the *work*, and exists so that a retry of the request is not a retry of
the work. A regeneration is the one request in this product for which that
is backwards — the first version answered **202 and changed nothing**. The
key carries `generated_at`, so two taps before anything runs are still one
redraft.

**A 48-pixel overflow** at 1.0× on a 320px phone: a label plus three
priority buttons in a `Row` is four intrinsic children, which is this
repository's oldest layout lesson. All three control rows are `Wrap`s now.
The layout sweep found it; no screenshot would have.

---

## Where the new code lives, and why there

§10's search and §8's answers both read things that are **encrypted at
rest**, which is the constraint that shaped both.

- `meetings/questions.py` and `meetings/search.py` — no Django, so two
  more two-language word lists are tested as tables.
- `lifepilot_api/meeting_answers.py` — the fifth module in that package,
  for its stated reason: a read needing several features belongs where
  all of them are visible.
- `api/meeting_replies.py` — `replies.py`'s sibling. What that module is
  to figures, this is to citations.

§10 is its own endpoint rather than another list parameter **because of
what it costs**: nothing it searches except the title can be a `WHERE`
clause, which is the exact inverse of D128 keeping a note's body readable
*so that search can work*. `considered` and `complete` are part of the
contract — a search that quietly read half an account and said *not found*
would be wrong in the one way a search must never be wrong.

§8 adds **no endpoint at all**. `POST /assistant/chat/` answers meeting
questions too, in the same conversation and out of the same allowance,
which is §8's own instruction. Every line of an answer names the meeting
and the moment it came from; the sentence above the evidence card carries
only counts.

---

## Seven gates fired, and every one was right

1. **`OwnedManager` refused an unscoped query** — `Minutes.objects.filter`
   has no unscoped queryset, so the first version of the search failed at
   runtime rather than reading across accounts.
2. **The app's vocabulary had to learn the two new kinds**, enum and
   reading order both, held to the server's by a test that reads both
   sides.
3. **Every text column in `meetings` must be classified** with a reason.
   The topic label was the one worth a second's thought — short, and a
   heading, which makes it look like metadata. It is not.
4. **The key rotation must reach every cipher** (R82). Three new ones,
   three `Column` entries, same commit.
5. **The purge must leave no row behind.** `MeetingNote` is two joins from
   the account in two directions with an owner column through neither.
6. **Every endpoint classified and documented.** Three new paths.
7. **The rule modules import no Django.** Two new pure modules.

And **D391 from the other direction**: the item cards grew two rows, so
scrolling to the last heading now *unbuilds* the first items — a lazy
`ListView` drops what goes off the top, and `findsNWidgets(3)` was
counting a tree that no longer holds them all at once. The citation gate
asserts per section instead, which is the stronger statement.

---

## Three defects in my own new readers

All three found by tests rather than by reading:

1. **`speaker_in` ate the subject in Kiswahili.** It skipped the first
   word, on the reasoning that every question opens with a capitalised
   *"What"* — true of English, wrong about a language that puts its
   question word at the end. *"Asha Mwinamira alisema nini?"* answered
   about somebody called Mwinamira.
2. **A Kiswahili question got an English answer.** `respond` lets the
   question's language win; this path does not go through `respond`, so
   the rule had to be repeated rather than inherited.
3. **A speaker question was not recognised**, because the word list had
   *said* and not *say*.

And one correction to tests rather than code: **three §10 tests were
skipping**, because the transcription fake says *"habari za asubuhi"* —
a greeting, not a decision. They seed a transcript that announces things.
A test that skips reads as covered and is not.

---

## The figures

```
pytest                               3995 passed, 23 skipped   (+108)
flutter test --exclude-tags golden   4039 passed               (unchanged)
flutter analyze                      No issues found
makemigrations --check               No changes detected
```

New: `tests/test_meeting_questions.py` (38), plus 17 in
`tests/test_minutes.py`, 40 in `tests/test_api_minutes.py` across five
classes, and 14 in `tests/test_api_recordings.py`.

**The Flutter count is unchanged and that is not nothing happening.** Two
assertions were *consolidated* as the cards grew — the citation gate
became a loop over each section rather than one count of three, and the
reading-order test became one list of five. Both are stronger statements
than what they replaced.

---

## What is not done

`docs/RELEASE_2_PHASE_Q_DELIVERY.md` §10 is the full list. The two a
reviewer should weigh:

1. **§9's PDF and DOCX are not built.** `documents.py` writes PDF and
   XLSX from a `Document` of rows with amounts, a currency and totals;
   minutes are headings and cited sentences. Bending one into the other
   would render a financial statement layout holding meeting text, with a
   meaningless currency field — worse than the markdown that already
   works. DOCX does not exist at all. **D78 still stands, for a narrowed
   reason**: not *nobody wants a PDF*, but *this is not the renderer this
   document needs*. §6 of the delivery report says what building it would
   take.

2. **The app does not surface §2's regenerate, §7's save-to-Notepad or
   §10's cross-meeting search.** The server has all three and the data
   layer reads them; the screens are not built. §4–§6's review controls
   **are** on screen, which is what §6 asked for.

   That is the honest boundary of this phase: **the backend is complete
   for §§2–8 and §10, and the Flutter work is complete for §§4–6.**

Smaller ones: no token tracking (nothing speaks to a model, so the column
would be zeroes); `MAX_MEETINGS` is 20 for the assistant and 50 for search
and **neither figure was measured**; no debounce on the search field, so a
client typing fast asks repeatedly; and Kiswahili quality is still
unmeasured (R16), now across three more phrase tables.

---

## Deployment

Nothing new is required, which follows from the owner's three decisions
rather than from luck. No new setting, no new credential, no new
dependency. Two additive migrations.

One thing to know: **`LIFEPILOT_FIELD_KEYS` is now load-bearing for three
more columns.** A server with no field key already failed to store a
transcript; it now also fails to store a description, a topic label or a
short summary. The same refusal, reaching further.
