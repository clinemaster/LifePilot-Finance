> **This is the pull-request description for Release 2 Phases Q and R reviewed together, kept for the record.** It is a summary
> written for a reviewer and it is **not** the authority on anything.
> `docs/RELEASE_2_PHASE_Q.md` and `docs/RELEASE_2_PHASE_R.md` are the design
> records, `docs/RELEASE_2_PHASE_Q_PR.md` and `docs/RELEASE_2_PHASE_R_PR.md`
> are each phase's own description in full, and the code is the authority
> over all of them.

# Meeting intelligence, and both faces of a document — Phases Q and R

`release-2/phase-q` → `main`

> **This PR targets `main`, so it carries the whole of Release 2** — every
> commit on this branch since `main`, phases I through R, because none of
> the earlier phase branches were merged down and each sits in this one's
> history. GitHub's own count is the one to trust; a number written here
> would be wrong by one the moment somebody amends this paragraph, which it
> was. What is **new**, and all this description covers, is Phases Q and R:
> the thirteen commits listed below.
>
> The earlier phases were reviewed on their own branches. Four have a
> description of their own — `docs/RELEASE_2_PHASE_K_PR.md`, `_L_PR.md`,
> `_M_PR.md`, `_N_PR.md` — and the rest are covered only by their design
> records, `docs/RELEASE_2_PHASE_I.md` through `_P.md`. Read those for
> anything below the Q and R commits; re-reviewing them here would be a
> second pass over work that already had one.

Two phases, thirteen commits, **three migrations**, and no new endpoint in
the second of them. They are unrelated features reviewed together because
they sit on one branch; read them as two reviews rather than one.

```
── after review — found while filing a document ──────────────────────
4c4388b  a null-aware spread over something that is never null
9be5323  a signed link carries its host, so a browser can open it

── Phase R — both faces of a document, and showing them ──────────────
b99f475  its description catches up with its own branch
5e4f0c3  a demo wallet keeps what somebody put in it        ← after review
788075e  its pull-request description
90df2ef  a scan opens inside the app, and says which face it is
1a107c8  a scan knows which face of the document it is

── between the two ───────────────────────────────────────────────────
9b73495  the empty minutes state said the same thing twice

── Phase Q — AI-powered meeting intelligence ─────────────────────────
1d8d1db  its pull-request description
4d9896f  the app reads what a meeting means, and a person says whether it is right
39eec14  the Notepad keeps a meeting, and the assistant answers about one
4d5e8e9  searching what was said, and the filter the database can answer
5dc9cd6  two more kinds of extracted item, and a review a model cannot give itself
```

**Migrations**, all additive, none needing a backfill:
`meetings/0008_phase_q_meeting_intelligence` (four columns, three
encrypted), `meetings/0009_phase_q_meeting_notes` (one table), and
`wallet/0006_phase_r_scan_side` (one column).

---

## Read Phase Q first

It is the larger of the two and the one with decisions in it.

### Three things the directive assumed, and none of them existed

Put to the owner **before any code was written**, so a reviewer who
disagrees is disagreeing with a decision rather than an implementation.

| Assumed | Reality | Chosen |
|---|---|---|
| An existing **Tasks** module (§6) | No app, no feature folder, no `class Task` anywhere | Scope §6 to the action items that already exist |
| An existing **subscription** system (§12) | The product bills nothing; no plan exists | Reuse the daily allowances in place |
| A **model provider** (§2, §8) | Both seams run the in-process rule-based default | Seam only, no cloud provider |

The third has a consequence that belongs at the top rather than in the
small print: **both of §2's summaries ship empty**, for a person to write.
The engine that drafts minutes here is extractive — it finds sentences a
meeting said about itself and labels them, and composes no prose. Two blank
boxes are the honest state of a draft; two plausible paragraphs would be
read by nobody. R5, R13 and R49 stay open rather than answered on the
owner's behalf.

### The decision to review hardest

**A provider cannot mark its own homework, and that is structural.**
`minutes.resolve` discards any priority or review state a draft arrives
with, so a model cannot decide what matters to somebody else and cannot
declare its own output verified. §11 rests on this, which is why it is
tested in the rules *and* end to end.

Three more that shape the rest: topics and points are **kinds of item, not
fields**, because an item is the only shape here that carries a citation
into the transcript; a cue for a heading **loses** to a cue for a decision,
so a loose match can only add a weak item and never relabel a right one;
and §10's search **cannot be a `WHERE` clause**, because everything it
searches except the title is encrypted — the exact inverse of why a note's
body is readable.

`docs/RELEASE_2_PHASE_Q_PR.md` has the rest, including the seven gates that
fired and the three defects in the phase's own new readers.

---

## Then Phase R

**Asked for, in one sentence:** *"let the app upload the ID and document in
the wallet, when a user want to view those document he just click on show
then the document is viewable to the user both sides"*

The upload already existed and was not touched. What was missing was *which
face* a scan is — a NIDA card was two indistinguishable rows of `822 KB` and
`772 KB` — and a screen that shows one.

**Blank means nobody said.** `sides.UNSTATED` is the empty string, which is
the truth about every scan uploaded before the column existed and what makes
the migration additive in meaning as well as schema. Nothing is inferred
from the image: the edge **refuses** a side it does not recognise, because
showing somebody the back of their ID labelled as the front is the one
outcome this feature must never produce.

**The viewer takes bytes, never a URL.** One code path for mock and API
builds, and no signed URL — which *is* the authorisation — landing in
Flutter's image cache. The provider is `autoDispose` where its neighbour is
not: a photograph of a NIDA card does not stay in memory after its screen
closes.

**Three defects here were found by running the app, not by the suite**, and
two of them are worth a reviewer's time more than the fix:

- a `Canvas`-drawn placeholder **hung nine layout sweeps**, because a widget
  test's fake clock never completes an engine future — so the placeholder is
  a PNG composed byte by byte in pure Dart;
- **the viewer could not be swiped**, and the first diagnosis was wrong. An
  `InteractiveViewer` eating the drag was plausible and false; the cause was
  a `PageController` swapping identity after the first frame. *A plausible
  cause that is not re-measured after the fix is a guess that gets written
  down.*
- **the mock wallet forgot everything on relaunch** (`5e4f0c3`), reported
  from a device as *"uploaded documents are not saved"*. Not an upload
  defect: a demo build that forgets is indistinguishable from a feature that
  does not work. D126 is reversed narrowly — the document number, the OCR
  text and the share token are still never written down.

`docs/RELEASE_2_PHASE_R_PR.md` has all of it.

---

## The three commits belonging to neither

`9b73495` fixes a minutes empty state that said the same thing twice — two
defects, one in the screen preferring a message over an explanation, one in
the mock throwing a title where a sentence belonged. Small, and reviewable
on its own.

`9be5323` is the one worth reading, and it is **Phase R's own limitation
failing to hold**. That phase shipped *a PDF shows what it is and offers
the link out* — and the link out could not work. `downloadUrl`, `audioUrl`
and the account export's `url` returned what the server sent, which with
the `local` provider is a **path**; `launchUrl` hands `url.toString()` to
`ACTION_VIEW`, no scheme resolves to no activity, and `openLink` fell
through to copying a path naming no host. Four call sites: the scan viewer,
the file screen, a meeting's audio, and strategy §7's exported copy.

`fetchBytes` already resolved both shapes and was the only thing that did;
that resolution is now `ApiClient.absolute`, which it calls — **one
reader**, so a second place cannot come to disagree with it. An address
carrying a scheme is returned untouched, which is what keeps an `s3`
presigned URL intact, since resolving one would break its signature as well
as point at the wrong host. Each of the three gains a case for a path, a
case for a presigned URL, and a case for a link the server did not send.

Found by putting a scanned PDF into the wallet and trying to read it, and
verified the same way: on an emulator Chrome receives
`10.0.2.2:8000/api/v1/…` and fetches the file.

`4c4388b` removes a `...?` over a `??` chain that cannot produce null.
`flutter analyze` had reported it since `5e4f0c3`, and CI runs analyze bare
— so `flutter analyze and test` was **red on this branch for three
commits**, failing at its first step and never reaching the tests. The
other four jobs were green throughout. Nothing changes but the analyzer's
opinion.

---

## The figures

| | |
|---|---|
| `pytest` | 4,035 passed, 23 skipped |
| `flutter test test/wallet/ test/core/` | 807 passed |
| `flutter test --exclude-tags golden` | 4,091 passed |
| `flutter analyze` | 0 issues |
| `makemigrations --check` | No changes detected |
| Migrations | three, additive, no backfills |
| New endpoints | Phase Q's; none in Phase R |

Both phases were driven on a device as well as tested, which is where four
of the defects above came from — and `9be5323` is a fifth, found the same
way after review.

`flutter analyze` reads 0 issues **as of `4c4388b`**; it read 1 from
`5e4f0c3` onwards, and CI was red on that step for three commits. The run
on `4c4388b` is the first green one on this branch.

---

## What is not done

- **§9's PDF and DOCX** (Phase Q). D78 stands, narrowed: the renderer this
  product has is statement-shaped — rows, amounts, a currency — and minutes
  are headings and cited sentences.
- **No PDF renderer in the viewer** (Phase R), for the same reason narrowed
  to one case; a PDF shows what it is and offers the link out. That offer
  only began working in `9be5323` — a reviewer reading this before that
  commit would have found it did nothing.
- **No cloud or model provider** in any seam. The defaults run in process.
- **Kiswahili quality is still unmeasured** (R16), now across more tables.

## Deployment

Three additive migrations and nothing else — no new setting, no new
credential, no new dependency. One thing to know from Phase Q:
**`LIFEPILOT_FIELD_KEYS` is now load-bearing for three more columns.** A
server with no field key already failed to store a transcript; it now also
fails to store a description, a topic label or a short summary. The same
refusal, reaching further.
