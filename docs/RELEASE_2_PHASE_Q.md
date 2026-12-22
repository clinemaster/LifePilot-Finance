# Release 2 Phase Q — AI-powered meeting intelligence

The Phase 3 directive. `docs/RELEASE_2_PHASE_Q_DELIVERY.md` is §14's
report — the figures, the gates, and what is not done. This is the design
record: the decisions, and why each one is the way it is.

---

## D461 — topics and points are kinds of item, not fields on the minutes

§2 asks for *main discussion topics* and *important points*; §3 asks for
*agenda items, where identifiable*. Three of §2's seven shapes already
existed — agreements are decisions, outstanding issues are risks,
follow-up requirements are actions — so what was missing was those two,
and two summaries.

They could have been a list of strings on the `Minutes` row. They are rows
in `MinutesItem` instead, and the reason is §11: *link decisions and tasks
to supporting transcript evidence.* An item is the only shape in this
module that carries a citation, and `source_segment` is not nullable — so
a topic without evidence does not reach the table, by construction rather
than by care. A list of topic strings could have been checked against
nothing.

`READING_ORDER` puts them above the three that existed and leaves those
three in their Phase 2 order, so an existing set of minutes reads exactly
as it did with two new sections above it.

---

## D462 — a cue for a heading must lose to a cue for a decision

*"Let's discuss the budget — we agreed to cut it"* announces a topic and
settles something, and it is a **decision**. A topic is a heading, and a
heading that swallowed the decision under it would lose the thing people
act on.

So `PRECEDENCE` ends `… TOPIC, POINT`, and the direction is the whole
safety property: a loose cue in either new list can only add a weak item;
it cannot relabel a decision as a heading. That is the inverse of the
danger `ACTION_CUES` records — `"is to"` was removed from that list
because a loose cue there *relabelled a right item*.

**`"kuhusu"` is deliberately not a topic cue.** It means *about* and
appears in ordinary sentences all day: *"tulizungumza kuhusu bei"* is not
a chair opening an item. A cue that fires on ordinary sentence
construction is not a cue.

---

## D463 — a provider may not set a priority or a review

§5 says *if an owner or due date is unclear, request user input instead of
inventing one*. The same argument covers the two columns a draft could
otherwise fill, and `minutes.resolve` **discards both**.

A provider that sent `priority: high` would be deciding what matters to
somebody else. One that sent `review: confirmed` would be marking its own
homework, which makes §11 unanswerable: the whole point of a review status
is to tell checked output from unchecked.

Structural rather than conventional, and tested twice — in the rules
module as a table, and end to end through the API. The duplication is
deliberate, because this is the rule §11 rests on.

---

## D464 — `review` is a second column, not a widened `state`

An action nobody has verified and an action nobody has started are both
`open`. `state` says what happened to the thing an item describes;
`review` says whether a person has checked that the item is right at all.

The two vocabularies share no value, which is asserted rather than
assumed. `rejected` and `dropped` are the pair that look alike and are
not: one says the model was wrong, the other says the room changed its
mind. Both are kept rather than deleted — an item a model invented and a
person struck out is evidence about the model, and how often that happens
is the figure that decides whether a provider is fit to use.

---

## D465 — a redraft keeps what a person has touched

§2 asks that a summary be **regenerable**; §11 asks that user edits be
**preserved**. A redraft that discarded a reviewer's afternoon would
satisfy the first by breaking the second.

`rules.survives_a_redraft` is the answer: every item a person has edited,
confirmed or rejected stays exactly as it is, and whichever summaries they
have written are left alone. Everything untouched is replaced, which costs
nobody anything — it is a model's unverified output either way.

Three things about the endpoint are worth knowing:

- **Nothing is passed to the job.** `ProcessingJob` holds ids, states,
  counts and times and no content, so there is nowhere to put a list of
  item ids — and the handler, which sees both the old rows and the new
  draft, is the right place to decide anyway.
- **It carries its own idempotency key**, and that was measured rather
  than reasoned. `enqueue`'s default key is the *work*, and exists so that
  a retry of the request is not a retry of the work. A regeneration is the
  one request in this product for which that is backwards; the first
  version answered 202 and changed nothing.
- **Approved minutes are never redrafted**, which is `Minutes.state`'s
  promise since Stage 10.

---

## D466 — §10's search cannot be a `WHERE` clause, so it is its own endpoint

Everything §10 asks to search except the title is encrypted at rest. The
words have to be decrypted before they can be matched, which is the exact
inverse of `notes/search.py`'s situation — a note's body is in the clear
*so that search can work* (D128), which is why that module leaves matching
to the ORM and talks about `tsvector`.

That makes this the most expensive read in the product, so it lives behind
its own path where a reader of `urls.py` can see it, and the ordinary list
— asked for on every screen — stays cheap.

**`considered` and `complete` are part of the contract.** A search that
quietly read half an account and answered *not found* would be wrong in
the one way a search must never be wrong. Narrowing by status, language or
date makes it both cheaper and *more complete*.

A **rejected** item is never searched, never an assistant answer and never
in a note made from the minutes. Somebody read it and said it was wrong.

---

## D467 — the link between a note and a meeting lives in `meetings`

§7 asks that the link between a note and its source meeting be preserved.
`meetings` already imports `notes` — `Minutes.note` has been a foreign key
since Stage 10 — so `MeetingNote` keeps the dependency pointing the way it
already does. A column on `Note` instead would make `notes` import
`meetings`, and a cycle between two feature apps is what `lifepilot_api/`
exists to prevent.

It also keeps the Notepad a place that knows nothing about meetings, which
is what lets a note made from a meeting use every folder, tag, attachment
and search it already has, with no special case.

**Duplicate prevention is a unique constraint, not an idempotency key.**
`(recording, keep, source_segment)` *is* what "the same thing saved twice"
means: saving the summary again rewrites one note, saving two different
lines makes two. The rewrite is deliberate — a summary somebody has since
edited is what they want in the Notepad, not the old one.

`minutes` is deliberately not one of the three `keep` values: approval
already writes that note, and a second path would be two answers to *where
did these minutes go*.

---

## D468 — one assistant, three modules

§8 says *reuse existing AI conversation and provider architecture* and *do
not introduce a completely separate AI assistant unnecessarily*. So there
is no second endpoint, no second conversation table and no second
allowance: `POST /assistant/chat/` answers meeting questions too, and asks
the meeting reading **first** because that one is narrower.

The division mirrors the financial assistant's own:

- `meetings/questions.py` reads **which** question was asked. No Django,
  so the phrase lists in two languages are a table.
- `lifepilot_api/meeting_answers.py` gathers **what the answer is made
  of**, across four Django tables through the owned manager. In that
  package for its stated reason: a read needing several features belongs
  where all of them are visible.
- `api/meeting_replies.py` turns citations into **sentences**.

**Every line of an answer names the meeting and the moment it came from.**
The assistant's oldest rule is *a provider may word figures it was given
and may not introduce one*; Stage 10 restated it for minutes. Here it is a
property of the data structure: `Cited` carries a timestamp and a segment
index, nothing composes a line without one, and the sentence above the
evidence card carries only counts.

`intent_of` returns **None** rather than falling back, which is unlike
every other reader in this product. A fallback here would mean answering a
question nobody asked with a meeting's contents — and the wrong answer
would still be real data, which is the failure mode §8's ownership rule is
least able to tolerate.

---

## What is not here

`docs/RELEASE_2_PHASE_Q_DELIVERY.md` §10 is the full list. The three that
are design decisions rather than unfinished work:

- **No Tasks module** (§6), because there was none to extend and building
  one is new product surface. Scoped to the action items that exist.
- **No subscription system** (§12), because there is none to reuse.
- **No model provider** in any seam, which leaves R5, R13 and R49 open
  rather than answered on the owner's behalf. Every structure §2 and §8
  ask for is built against the seam; the shipped answers are extractive,
  and both summaries start empty for a person to write.

And one that is unfinished: **§9's PDF and DOCX.** The PDF renderer this
product has is statement-shaped — rows, amounts, a currency — and minutes
are headings and cited sentences. D78 still stands, for a narrowed reason:
not *nobody wants a PDF*, but *the renderer this product has is not the
renderer this document needs.*
