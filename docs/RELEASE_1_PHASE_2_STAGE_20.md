# Release 1, Phase 2 — Stage 20: a refusal in the language that asked

**Status: complete.** The catalogue was complete; six endpoints did not
use it.

> `POST /api/v1/documents/` with `expires_on: "nope"`, asked for in
> Kiswahili, answered:
>
> **“Date has wrong format. Use one of these formats instead:
> YYYY-MM-DD.”**

That is risk **R42**, opened in Stage 4 with the note *"small, real, and
in code this stage was not asked to touch"* — a scoping reason, not a
technical one, in a project whose own summary says *English and Kiswahili
are both complete everywhere, and that is enforced by tests*.

---

## 1. Why the tests did not catch it

Three suites guard the words: `test_phrases.py`, `test_api_refusals.py`
and `test/l10n/translations_test.dart`. Between them they fail on a key in
one language and not the other, a placeholder that differs, a blank
string, Kiswahili that copies the English, a code no catalogue has, and a
key nothing reads.

Every one of them asks **is the catalogue complete?**

None of them asked **does this endpoint use it?**

---

## 2. The two halves of a field refusal

A field refusal is the one kind this project does not write start to
finish. DRF raises it first, and two different mechanisms translate it:

| DRF's code | Who words it | Why |
|---|---|---|
| `required`, `blank`, `null` | `errors.exception_handler` via `DRF_CODES` | The sentence needs nothing but the code |
| `max_length`, `invalid`, `invalid_choice` | `serializers.Refusing` | A length limit knows its number; *not a date* and *not a whole number* are different sentences; a refused choice must be quoted |

So a view has to do **two** things:

1. put the language in the form's **context**, or `Refusing` writes
   English however the request asked;
2. **raise** rather than return, or `Response(form.errors)` skips the
   handler entirely.

`api.serializers.validated` does both, and is now the only way a view may
read a body.

---

## 3. What was actually wrong

The helper existed. **Three times.**

`notes_views.py`, `minutes_views.py` and `recordings.py` each carried a
private `_read` — byte-for-byte the same function, with three different
docstrings each explaining the same rule, one of them saying *"the same
helper `notes_views` and `recordings` use"*. Written down three times and
enforced nowhere.

And the modules that did not have it:

| Site | Endpoint |
|---|---|
| `documents.py:418` | `POST /documents/` |
| `documents.py:528` | `PATCH /documents/{id}/` |
| `documents.py:708` | `POST /documents/{id}/files/` |
| `account.py:189` | `PATCH /account/` |
| `shares.py:152` | `POST /documents/{id}/shares/` |

The fifth was found **by the gate**, not by me. `shares.py` is the most
security-bearing module in the product and it was written *after* the rule
was documented twice.

---

## 4. The acceptance gate, in two halves

### The sweep: every write endpoint, both languages, two bodies

> **A refusal that reads the same in English and Kiswahili was never
> translated.**

That is the whole invariant, and it needs no catalogue lookup —
`test_phrases.py` already forbids a Kiswahili string that copies the
English, so two identical answers mean the sentence came from somewhere
else. It survives rewording, it covers endpoints nobody thought about, and
it reads the **URL conf** rather than a list, so an endpoint added later is
swept without anybody remembering.

Two bodies, because one was not enough:

- **an empty body** reaches `required` and `blank`;
- **a wrong type in every typed field this API has** reaches `invalid` —
  and that is the half R42 actually leaked on. An empty body would have
  missed it: `DocumentWrite` has no required fields, so `{}` is a
  perfectly valid patch.

Three things it had to learn to be honest:

| | |
|---|---|
| **Only refusals** | An empty `PATCH /account/` is a valid no-op, and a 200 carrying somebody's email address is *supposed* to read the same in both languages |
| **A code is not prose** | `errors.detail` sends the code beside the sentence (Stage 11). A code that changed with `Accept-Language` would be the defect |
| **Clear the rate limiter between calls** | A hundred requests in one test, and the endpoints at the end were answering **429** — which is translated, so the sweep would have passed while checking the throttle over and over |

### The source gate: nothing returns DRF's own errors

An `ast` walk over `backend/api/*.py` fails the build on
`Response(…errors)`. It covers what the sweep cannot reach: an endpoint
behind an id refuses at the **lookup** before it validates anything, so
behaviour alone can never see its form.

It is an `ast` walk and not a grep because the first version matched **its
own docstring** — the sentence explaining the rule contains the line that
breaks it.

**Both halves verified by reverting a fix**: the source gate catches every
site, the sweep catches the two the seeded fixtures can reach.

---

## 5. Files

| File | What |
|---|---|
| `backend/api/serializers.py` | `validated` — one helper, with the rule in one place |
| `backend/api/{notes_views,minutes_views,recordings}.py` | three private copies deleted, imported under the name their call sites already use |
| `backend/api/documents.py` | three sites |
| `backend/api/account.py` | one site |
| `backend/api/shares.py` | one site, found by the gate |
| `tests/test_api_language.py` | the sweep, the source gate, and the seeding that lets the sweep reach a form |
| `CLAUDE.md`, `docs/LOCALIZATION.md` | the rule, and §6a |

**No migration, no app change, no new string.** Every sentence this stage
makes reachable was already written in both languages; nothing could read
them.

---

## 6. Architectural decisions

### D236 — A view reads a body through one function, or not at all

The alternative is a convention, and this stage is what a convention
written in three docstrings is worth. A function can be *the only way*,
and a six-line `ast` test can hold that.

### D237 — The helper lives beside `Refusing`, not in a module that uses it

`api/serializers.py` already owns the half that words `max_length` and
`invalid`. Putting the reader beside the writer keeps the two halves of
one rule in one file; `api/errors.py` would have been the other
defensible home, and it owns the *other* half — the handler — so either
choice splits something. `Refusing` won because `validated`'s whole job is
to construct one.

### D238 — The three copies were replaced under their own name

`from .serializers import Refusing, validated as _read` — so thirty-odd
call sites in three modules are untouched, and the diff is the deletion of
three functions rather than a rename across three files. A rename is a
separate change and would have hidden this one.

---

## 7. Findings

### A rule documented three times was enforced zero times

The three copies of `_read` were not an accident of parallel work: each
docstring **refers to the others**. Somebody wrote the rule, somebody
copied it, somebody copied it again and said so — and nobody made it the
only way, so the two older modules kept their own version and `shares.py`,
written later, never got either half.

Worth stating as a review heuristic: **a docstring that says "the same
helper X uses" is a defect report.** It means the helper is not shared,
and the next module will get it wrong.

### The gate found a site I had already finished looking for

I had read every `Response(…errors)` in `backend/api/` by hand and found
four. The gate found five. `shares.py` was the one I missed, and sharing
is where a wrong-language refusal matters most — somebody is deciding how
long a stranger may see their identity document.

### I broke sharing, and neither gate caught it

Replacing the fifth call site left a `form.validated_data` reference two
lines below it, so `POST /documents/{id}/shares/` raised a `NameError` and
answered **500**. Thirty tests failed — all of them in the modules' own
suites, none of them in either new gate.

The source gate cannot see it: there is no `Response(…errors)` to find.
The sweep cannot reach it: that line runs only once validation has
**passed**, and this sweep sends an empty body and a wrong-typed one on
purpose, so nothing it sends gets that far. A *"nothing may answer 500"*
assertion was added anyway — it is cheap and a 500 is otherwise invisible
to the comparison, since its sentence is translated like any other — and
it was then **verified not to catch this one**, which is why the comment
beside it says so.

The honest shape: **a sweep that refuses everything can only check the
refusing.** What happens after a valid body is the module's own suite's
job, and this is the stage that found out how firmly those two divide.

### An invariant can be cheaper than a catalogue lookup

The first design for the sweep compared each sentence against the
Kiswahili catalogue. That fails on every refusal composed with parameters,
needs updating whenever a sentence is reworded, and would have been
abandoned within two stages.

*The two answers must differ* needs none of that. It is weaker in theory —
a translation that is wrong but different passes — and the other three
suites already cover that. Picking the invariant the other tests leave
uncovered is the whole trick.

---

## 8. Acceptance checks

| Check | Result |
|---|---|
| `pytest` | **2607 passed, 22 skipped** — green after thirty failures of my own making, all in the modules' own suites |
| `flutter analyze` / `flutter test` | **not run and not needed** — no Dart changed and no payload changed shape |
| Migrations | none |
| Both languages | no new strings; six endpoints now reach the ones that existed |
| Gates verified by reverting | both halves, each failing the assertion that should catch it |

---

## 9. Outstanding

- **The sweep cannot reach every form.** An endpoint that refuses at the
  lookup — an unstored recording cannot be transcribed, whatever the body
  says — never validates, so its wording is covered by the source gate and
  by its own module's tests rather than by the sweep.
- **`WRONG_TYPES` is a list somebody has to extend** when a serializer
  declares a typed field with a new name. It is in the test with a comment
  saying so; the alternative was reading each view's serializer, which
  ties the sweep to how views are written.
- **`DELETE /account/` is not swept**, because it would start deleting the
  account half way through. Its refusals are in `test_data_rights.py`.
- **A bug after validation is out of the sweep's reach**, which this stage
  demonstrated on itself. See the finding.

---

## 10. Decision log additions

D236 — a view reads a body through one function, or not at all.
D237 — the helper lives beside `Refusing`.
D238 — the three copies were replaced under their own name.

---

## 11. Risk register

### Closed

**R42** — every field refusal in the API is worded in the language the
request asked for, held by a sweep over the URL conf and by an `ast` gate
that fails the build on the one line that breaks it.

### Added

None. This stage removed code and added tests.
