# Release 1, Phase 2 — Stage 50: a log that says too much, under a comment that was wrong

**Status: complete.** Risk **R90** closed — and **corrected**, because the
claim it was raised on is false. The defect is not the one the register
described; it is the opposite one, and it touches the paths that handle an
ID token.

---

## 1. How it was found

R90 was raised by Stage 47, in its own words:

> *"a forgotten failure leaves no trace in a release build, because
> `debugPrint` is compiled out. The intent is recorded in the call; the
> event is not recorded anywhere."*

That came straight from the comment Stage 47 wrote beside the line:

> *"`debugPrint` rather than `print`: it is rate-limited and **compiled
> out of a release build**, which is the right trade for a line nobody is
> waiting for."*

Before building anything on it, I went and read Flutter's own source.
`debugPrint` is a top-level variable:

```dart
DebugPrintCallback debugPrint = debugPrintThrottled;
```

holding a function that calls `print`. There is no `kReleaseMode` within
sight of it, and the docstring three lines above says:

> *"The `debugPrint` function logs to console **even in release mode**. As
> per convention, calls to `debugPrint` should be within a debug mode
> check or an assert."*

So the trade the comment described was never made, the risk I recorded
from it was wrong in the direction that matters, and nine call sites in
`lib/` were relying on a line not being printed in the build where it is.

---

## 2. The defect

Not a missing trace. **Eight of the nine sites interpolated an error
object this app did not write**, and printed it in every build:

| Where | What goes in the line |
|---|---|
| `google_auth_repository` ×6 | a `GoogleSignInException`, a `CredentialStoreFailure`, a `PlatformException` — and on one, `'$error\n$stack'` |
| `credential_store.read` | the keystore backend's own error, plus the key's name |
| `forget` (seven call sites) | whatever any plugin threw |

Those are the two files in this app that handle a **Google ID token**:
`google_auth_repository` logs on the path that writes it to the keystore,
and `credential_store` on the path that reads it back. What a
`PlatformException`'s message contains is decided by the platform, not by
us — and the directive asks this product to *protect sensitive
information in logs*.

**Nothing provably printed a credential.** I looked:
`CredentialStoreFailure.toString()` is `'CredentialStoreFailure(op):
$cause'` and the cause is a plugin error that does not quote the value.
What was true is that nothing *stopped* it, in a build that reaches a real
device's log, and that the file's own comment said the opposite.

That is the shape this project keeps finding, and it is worth naming once
more in its sharpest form yet:

> **A comment that states a consequence is a test that has not been
> written** — and a comment that states a *fact about the toolchain* is a
> fact nobody checked.

Stage 48 found it twice in a row with comments that were *correct* and
unenforced. This one was simply false, and I had copied it into the risk
register rather than reading the source it described.

---

## 3. The fix

`lib/core/platform/diagnostics.dart` is the only thing in `lib/` that
prints. One rule, and it is structural rather than careful:

> **The only text this app logs about a failure is text it wrote itself.**

- a **release** line is the call site's literal label plus the error's
  **runtime type** — `'reading a stored credential did not work
  (PlatformException)'`;
- a **debug** line is everything, including the stack, because that is
  what makes a log worth reading while developing;
- the decision is `failureLine(what, error, {required bool verbose})`,
  with the mode as an **argument** rather than read from `kDebugMode`
  inside, because *what a release build says* is the property worth a test
  and the mode cannot be flipped inside one.

The nine sites now call `noteFailure(label, error, [stack])`.

And R90's other half — *"the event is not recorded anywhere"* — is
`failures`, a bounded log of the last twenty, holding **exactly what the
release line holds**: a time, the label, the error's type. Profile &
settings → Review controls shows them, which is what makes the record
worth keeping: a buffer nobody can reach would be the same mistake in a
new place. So *reaching* it is what `test/settings/settings_test.dart`
tests — note a failure, open the panel, find the label and the type —
rather than only that the record fills up. Without that, "reachable"
would have been a sentence in this report and nothing else. In memory and never in `KeyValueStore`, for decision D123's
reason — a record of what failed names what the app was doing, and a
queue of those on disk outlives the session that could explain them.

---

## 4. The gates

Each verified by reverting the fix it holds.

| Gate | Broken by | What it said |
|---|---|---|
| **debugPrint is not compiled out of anything** | the claim written back into `forget.dart` | *Expected: false* |
| **a release line is the label and the type, never the message** | `failureLine` returning `'$error'` when not verbose | the line carried the token-shaped string the fake error puts in its message |
| **a debug line says all of it** | — | the other direction, so the fix cannot be "print less, everywhere" |
| **the record holds what the release line holds** | — | the same assertion on the stored row |
| **the record is bounded** | `take(keep)` removed | *Expected: an object with length of <3>* |
| **a discarded future reports to it** | `forget` swallowing again | *Some tests failed* |
| **nothing else in `lib/` prints** | a `debugPrint` added to `upload_queue.dart` | *Expected: empty* |
| **every label is written, not assembled** | `what: 'playing a recording $hashCode'` | *Expected: empty* |
| **…including a label the gate cannot read** | the label moved to a line of its own | *Expected: empty* |
| **the record is reachable** | the Review controls row's `onTap` set to null | *Expected: exactly one matching candidate* |

### The gate had a hole, and breaking it is what showed me

The label gate matched `"what: '"` — marker and opening quote together —
so `_firstLiteral` was handed a string that never started with a quote and
returned null for **every** call site. It passed on the clean tree by
looking at nothing.

Then with the marker corrected to `'what:'` and a `trimLeft`, the second
break — the label on a line of its own — still did not fail, because a
marker containing a trailing space matches nothing on a line that ends
after the colon. So the gate now reports a label it **cannot read**
instead of skipping it, which is the difference between a gate and a gate
that is also a parser:

> A source-reading gate must fail on what it cannot read. Silence is the
> same answer as "fine", and only one of those is true.

That is the third time in four stages that a gate passed for the wrong
reason and only breaking it said so (Stage 47's `exempt`-by-file, Stage
49's tautological equivalence, this).

---

## 5. Acceptance checks

| Check | Result |
|---|---|
| `flutter analyze` | 0 issues |
| `flutter test --exclude-tags golden` | **3016 passed**, eleven of them new |
| `pytest` | not run — no Python changed |
| Both languages | three new keys, one an ICU plural, in both ARBs |
| Migrations | none |
| Line endings | LF, no doubled CR |

---

## 6. Architectural decisions

### D341 — One place decides what the app says about itself

Nine sites each deciding what is safe to print is how one of them came to
print a stack trace. The release/debug split is made once.

### D342 — A log label is written, never assembled

The type comes from Dart and the label from the author, so the label is
the only half a future call site controls. Holding it to a literal is
what makes "no uncontrolled text in a release log" a property rather
than a habit.

### D343 — Diagnostic text is not translated

The Review controls panel shows `12:04:31  signing in  (PlatformException)`
— a time, a code path and a class name. Translating a code path would be
a second copy of its name, and the section's own subtitle says it goes
away with the mock data. The panel's *chrome* is in both languages.

---

## 7. Findings

### I copied a claim into the register instead of checking it

The register is supposed to be the one place a reader can trust about
what is wrong with this product. R90 sat in it for three stages saying
something false, and every stage report since has carried it forward in
its *"unchanged"* line — which is how a wrong entry gets laundered into a
fact. Worth a habit: a risk whose statement rests on how a dependency
behaves gets that behaviour read, and the reading quoted, when the risk
is written.

### The register's wording was also the fix's shape

Having read it properly, the honest version of R90 is nearly the inverse:
*a forgotten failure leaves a trace in every build, and the trace is
written by whoever threw the error.* The fix follows from that sentence
and not from the original one, which would have had me adding a logger
rather than taking text out of a log.

---

## 8. Outstanding

- `FlutterError.onError` is still Flutter's default, which dumps an
  exception and its stack to the console in release too. That is the
  framework's own channel rather than this app's nine lines, and
  overriding it is a decision about crash reporting — which is a product
  question (does this product send anything anywhere?) and not one to
  take inside a logging stage.
- The record is per session and per install. Nobody can ask for it
  remotely, which is deliberate and also means a failure on somebody
  else's phone is still invisible to a maintainer. That is the same open
  question as above.
- R83's second half is unchanged and is the neighbour of this one: an
  error that lands after a test body ends is reported by nothing, and
  `noteFailure` does not change what the test framework notices.
- R65, R67, R71, R76 (the notify half), R81, R87, R92, R93 unchanged.

---

## 9. Decision log additions

D341 — one place decides what the app says about itself.
D342 — a log label is written, never assembled.
D343 — diagnostic text is not translated.

---

## 10. Risk register

### Closed

**R90** — corrected and closed. The claim it rested on (*`debugPrint` is
compiled out of a release build*) is false; the real defect was an
uncontrolled error string printed in every build on the paths that handle
a credential. A release line now carries only text this app wrote, one
module decides it, and the event is recorded where somebody can reach it.

### Added

Nothing. The two items in §8 are the existing open question about crash
reporting, which belongs to the deployment decision (Q4) rather than to a
new risk.
