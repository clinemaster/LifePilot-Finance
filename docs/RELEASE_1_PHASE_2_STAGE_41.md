# Release 1, Phase 2 — Stage 41: a ticket is spent when its file is confirmed

**Status: complete.** Risk **R84**, found by inspection, measured on a
real database, and the first defect in several stages that is about the
product rather than the tests.

---

## 1. How it was found

I set out to answer a question the suite does not ask: **which endpoints
does this server answer without a credential?** `tests/test_isolation.py`
holds the *scoping* — every path is swept, detail-checked or exempt with
a reason — and nothing held the *authentication* surface.

A throwaway probe hit all 75 paths anonymously, both verbs. The result
was clean and worth recording:

| | |
|---|---|
| `health/` | 200 — unauthenticated by design |
| `account/export/<token>/`, `files/<token>/`, `shares/<token>/` | 404 — they looked up a token and found nothing |
| everything else | 401/403/405 |

Nothing is accidentally open, and the three 404s are the signed
capabilities: there is no credential to be missing, because the
signature *is* the credential. **No defect.**

But one of those capabilities is a **PUT**, and that raised the next
question: `files/upload/{token}/` takes bytes from whoever holds the
token. For how long, and under what conditions?

---

## 2. What was wrong

`FileUpload.put` unsigned the token, took the owner from inside the key,
and wrote. **It never asked whether that key's file had already been
confirmed.** So for the five minutes a ticket lives, the same token could
be replayed after the confirm step and the object replaced, while the row
kept every figure taken from the first upload.

Measured, before the fix:

```
a document scan
  PUT 22 bytes          201   checksum d20f6ffd…
  confirm               200   row: 22 bytes, d20f6ffd…
  PUT 382 other bytes   201   ← accepted
  row still says        22 bytes, d20f6ffd…
  the store holds       382 bytes, 950af2bb…

a recording
  PUT a 60-second file  201
  confirm               200   row: measured_duration_ms = 60000
  PUT a 3-hour file     201   ← accepted
  row still says        measured_duration_ms = 60000
  the store holds       a file measuring 10,800,000 ms
```

The first case means the checksum an owner verifies a download against,
the byte size the quota counts, the page count, the dimensions, and —
once OCR has run — the **text** all describe a file that is gone.

The second is the one that matters. **Stage 16 exists** to make a
recording's length *a figure read from the file* rather than *a claim
made by the uploader* (risk R50), and D72's ninety-minute ceiling is
enforced against that figure. A replay puts a three-hour meeting behind
a row that says one minute: the ceiling is bypassed, the transcription
provider is handed three hours of audio, and the quota under-counts by
the difference.

### What it is not

Not a cross-account hole. `storage.owner_of` takes the owner from inside
the key, so one account's token cannot reach another's object, and the
key's containment is checked against the owner's own directory. And the
token is a five-minute capability normally held only by the owner's own
client.

What it is, is an **integrity** hole against the oldest rule in this
module's design (D16, rule 1): *a row holds metadata and a key* — and
the metadata has to describe what the key points at.

---

## 3. The rule, and the thing it must not break

**A ticket is spent when its file is confirmed.**

Step 2 may be repeated as often as a bad connection requires — a client
whose upload failed half way sends the bytes again, and
`test_a_ticket_still_takes_the_bytes_twice_before_a_confirm` is that
property. A fix that forbade the retry would have traded one defect for
a worse one: a scan somebody cannot upload at all. So the rule is *spent
at confirm*, not *spent at first use*.

**The row is the state.** Nothing new is stored: no token blacklist to
sweep, no second source of truth about a file that could disagree with
the file's own row. `lifepilot_api/uploads.py` asks before any bytes are
read, so a replay costs the store nothing.

### Why the module lives where it does

`api/files.py` is deliberately generic — it moves bytes and knows
nothing about documents or meetings — so teaching it the wallet's tables
would make the one endpoint both features depend on depend on both
features. `lifepilot_api/` is where a read that crosses features goes,
and CLAUDE.md states the rule: *a read that needs two features is the
signal to move it here.* This is the sixth module in that package, after
`sweeps`, `retention`, `export`, `quota` and `rotation`.

---

## 4. The registry, and the gate

`TICKETED` names the two tables a ticket writes into;
`NEVER_TICKETED` names the one that holds a storage key and is written by
the server itself (`accounts.AccountExport` — nobody holds a token for
it).

The gate is the shape Stage 38 settled: **the models are read**, and a
`storage_key` column that neither table accounts for fails the build.
That matters more here than tidiness, because a third feature that
starts storing bytes would otherwise get the *old* behaviour by default
— the behaviour this module exists to remove.

The second half checks the registry against reality, including something
easy to get wrong: **`open_state` has to be a value the column can
hold.** A typo there would make the rule *refuse everything* while
wearing a reason, and the dataclass cannot tell.

---

## 5. The gates

| Gate | Broken by | What it said |
|---|---|---|
| **a confirmed scan cannot be replaced** | `check_open` removed | *assert 201 == 409* |
| **a confirmed recording cannot be replaced** | the same | *assert 201 == 409* |
| **every table holding a storage key is accounted for** | `meetings.Recording` dropped from the registry | *a table holding a storage key that nothing accounts for … ['meetings.Recording']* |
| **`open_state` is a value the column can hold** | `"ticketed"` → `"awaiting"` | *wallet.DocumentFile.upload_state cannot be 'awaiting'* |
| **the retry still works** | — | the property the fix must not break |
| **a key no row claims is not this rule's business** | — | silence, deliberately |

---

## 6. The client

**No app change, and I checked rather than assumed.** The upload queue's
retry calls `WalletRepository.upload`, which runs the whole
ticket → PUT → confirm sequence from the start, so a retry asks for a
**new ticket** and a new key; the abandoned one stays `ticketed` and the
retention sweep removes it. The app can never meet this refusal.

The 409 is for a client doing its own two-step against the documented
API, which is why the code and the sentence both exist and why
`docs/API_REFERENCE.md` now says what a *spent* token answers beside
what a dead one does.

---

## 7. Acceptance checks

| Check | Result |
|---|---|
| `pytest` | **2661 passed, 22 skipped** (2655 before: 6 new) |
| `flutter` | not run — no Dart file changed |
| Migrations | none — the rule reads a column that has existed since Stage 2 |
| Both languages | one new refusal, worded in both |
| Line endings | LF, no doubled CR |

---

## 8. Architectural decisions

### D310 — A ticket is spent at confirm, not at first use

The retry is a feature. What ends the token's life is the step that
*measures* the bytes, because that is the moment the row starts making
claims about them.

### D311 — The row is the state

A token blacklist would be a second source of truth about a file, and
the two could disagree. The file's own `upload_state` already answers
the question.

### D312 — 409 for a request that arrived too late

Nothing about it is malformed. A client that read 400 as *fix the
request and retry* would retry for ever.

### D313 — A table holding a storage key is classified or the build fails

`TICKETED` or `NEVER_TICKETED`, with a reason. The default behaviour for
an unclassified table is the defect.

---

## 9. Findings

### The question that found it was not the question that mattered

I went looking for an unauthenticated endpoint and found none — the
surface is exactly four, all deliberate. The defect was one layer in:
not *who may call this* but **for how long, and in what state**. A
capability model answers the first question well and says nothing about
the second, and this product has four of them.

The two I have now checked end to end are the export download (Stage 17
fenced it: a signature over something that is not an export opens
nothing) and this one. The other two are in §10.

### Stage 16's rule had a second door

That stage is one of the better pieces of work in this repository: it
read `moov/mvhd` out of the container to stop trusting a client's claim
about a recording's length, with the ceiling enforced against the
measurement. The measurement was still correct here — it was taken from
the right bytes. The bytes were then replaced.

> **A figure read from a file is only as good as the file's immutability
> after it was read.**

That sentence is new to this project and it generalises past audio: the
checksum, the page count and the pixel dimensions were all measured
honestly and all described something gone.

### A probe that finds nothing is still worth writing

The anonymous sweep found no defect, and writing it is what led here —
it put the four signed capabilities in front of me as a list, and one of
them was a PUT. I have not kept the probe as a test, which is a judgement
I should name: `test_isolation.py` already classifies every path, and a
second walk asserting *this one is open and these are not* would
duplicate that table's purpose while being easier to satisfy by
exempting a row. The §1 result is recorded here instead.

---

## 10. Outstanding

- **The other two capabilities are unexamined in this way.**
  `files/<token>/` serves any key in the owner's store for five minutes,
  so a token minted for a scan will also fetch a recording's audio — one
  owner, so not a leak, and Stage 36 settled that the audit entry is
  written when the link is *issued*. `shares/<token>/` is the one handed
  to a stranger and has the most written about it already
  (`docs/WALLET.md`). Neither has been probed for *state* the way this
  stage probed the upload.
- **A replay is still possible between PUT and confirm**, which is
  deliberate: that window is the retry. The worst it can do is change
  which bytes the confirm step then measures, and it measures whatever is
  there.
- `check_open` is silent about a key no row claims. That is right — an
  orphan belongs to the retention sweep — but it means the rule protects
  only keys a feature has a row for, which is all of them today.
- R65, R67, R71, R76 (the notify half), R81, R83's second half unchanged.

---

## 11. Decision log additions

D310 — a ticket is spent at confirm, not at first use.
D311 — the row is the state; no token blacklist.
D312 — 409 for a request that arrived too late.
D313 — a table holding a storage key is classified or the build fails.

---

## 12. Risk register

### Closed

**R84** — a confirmed file's bytes cannot be replaced through its
upload token. Held by two tests written as the sequence that produced
the defect, and by a registry gate that reads the models so a third
feature storing bytes cannot inherit the old behaviour.

### Added

None.
