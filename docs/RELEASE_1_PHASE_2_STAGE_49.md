# Release 1, Phase 2 — Stage 49: a copy that does not have to fit in one object

**Status: complete.** Risk **R91** closed. The artefact is framed, every
end of its journey is O(one frame), and the reader that was supposed to
make this work was **wrong for most inputs while seventeen tests were
green**.

---

## 1. Scope

Stage 48 gave the export a ceiling it could actually enforce and said
plainly what that did not buy: *the copy*. A large account was refused
the thing strategy §7 promises everybody, and the reason was structural
rather than a number — **one Fernet token needs its whole plaintext in
memory**, so an artefact sealed as one envelope can never be bigger than
a worker can hold three copies of.

So: one object still, written and read in sealed frames.

| | |
|---|---|
| `lifepilot_api/storage.py` | `SEALED_FRAMED_MAGIC`, both magics accepted, `Streamed`, the two ceilings |
| `lifepilot_api/sealed.py` | `FRAME_BYTES`, `can_seal`, `seal_frames`, `frames_of`, `opened_stream`, `resealing`, `is_framed` |
| `lifepilot_api/export.py` | `rendered_fragments`, with `rendered` kept as it was |
| `lifepilot_api/export_job.py` | counts and hashes in flight; stores before it removes |
| `lifepilot_api/rotation.py` | one reader, streamed, at a new key |
| `api/account.py` | the download streams |
| `tests/test_export_frames.py` | new, 17 tests |
| `tests/conftest.py` | `downloaded(response)` |

No migration. No Dart changed: the bytes a client receives are the same
document with the same checksum.

---

## 2. The format

    LPSEAL2\n   [4-byte length][envelope]   [4-byte length][envelope] ...

The version digit in `LPSEAL1` was put there in Stage 17 so that *"a
second envelope can arrive without guessing"*. This is that second
envelope. Both open, only the second is written, and
`rotate_field_keys` upgrades an old object the next time it walks one.

`FRAME_BYTES` is a megabyte: small enough that a worker, the store and a
reader each hold one, large enough that a 256 MB copy is two hundred and
fifty frames rather than a quarter of a million.

**The frames carry text, not bytes**, which is the one subtle thing in
the writer. A boundary chosen in bytes can fall inside a UTF-8
character, so `seal_frames` batches the `str` fragments
`json.JSONEncoder.iterencode` produces and a frame is always a whole run
of characters.

---

## 3. The defect this stage found in its own work

I applied the format, ran `tests/test_export_privacy.py`, and got **17
passed, 1 failed** — the one failure being a test that asserts the first
bytes are `LPSEAL1`. Which was suspicious, because `sealed.opened` had
not yet been taught the framed format at all, and four of those seventeen
download the file and check its checksum.

They passed because `base64` **silently discards bytes outside its
alphabet**.

`opened` stripped `len(SEALED_MAGIC)` bytes and decrypted the rest.
Against a framed object that leaves the first frame's four-byte length
prefix glued to the token — and whether the token survived depended on
whether those four bytes happened to contain a letter, a digit, `-`, `_`
or `=`:

| document | first token | its length prefix | `opened` |
|---|---|---|---|
| the fixtures' export, 2,198 bytes | 3,020 bytes | `00 00 0b cc` | **worked** |
| `hello world`, 11 bytes | 120 bytes | `00 00 00 78` → `x` | raised |

So the reader was wrong for a large share of all possible inputs, and
the one document the suite builds happened to be in the share that
worked. Every assertion about the bytes, the checksum, the content type
and the trail was true. The thing being tested was not.

> **A green check is a statement about the input it was given.** This is
> the fourth stage to find that, and the first where the input's
> *length* was the hidden variable.

And it was wrong in two places, because `rotation._reseal` held its own
copy of the same two lines — the one an operator runs against a store
full of objects, where it would have reported a framed artefact as
*unreadable* (so `--check` never passes and the old key can never be
dropped) or silently rewritten it as one envelope, depending on four
bytes.

> **A parser written by eye gets written several times.** Stage 47 wrote
> that about source-reading gates. It is truer of byte formats.

The fix: `sealed.opened_stream` is the **only** thing that decides what
format an object is in. `opened` is `b"".join` over it, `resealing` is
the rotation's one-pass view of it, and
`test_only_one_module_takes_a_magic_number_off_an_artefact` fails the
build if anything outside `sealed.py` measures a magic number in order
to step past it.

---

## 4. What had to change around it

### The ordering, reversed

The ceiling is now checked **as the document goes into the store**, so
`account.export.too_large` is raised from inside the generator `put` is
pulling. With Stage 13's order — remove the old copy, then write the new
one — the previous artefact would already be gone by then, and Stage
48's property *a previous copy survives a refusal* would have been lost
to the streaming.

So the job writes the new copy, records its row, and **then** removes the
old one. Two copies overlap for the length of one write instead of never;
in exchange, a refusal or a crash never costs the owner the copy they
already had. `put` is atomic over a key and unlinks its staging file on
any exception, so the store is left exactly as it was.

### The rotation re-seals at a new key

Stage 38 wrote the new object *at its own key* and leaned on that
atomicity. A framed object is re-sealed by reading and writing in one
pass, and that cannot be done at one key:

```
REPLACE over an open handle: PermissionError [WinError 5] Access is denied
```

Measured, not assumed. So `rotate_field_keys` now does
`put(new key) → save(storage_key, key_id) → delete(old key)`. Every
window that leaves is an object nothing names — bytes, in a table whose
rows live a day — and never a row naming bytes that are not there.

### The download streams

`GET /account/export/{token}/` was the last place still holding the whole
document, in a request worker. It opens a frame at a time now, with the
**first frame opened before the response begins** — because a key that is
no longer configured has to be a 409, and a status cannot be changed once
bytes are on the wire.

`Content-Length` is still declared: the row knows the plaintext's size,
which is exactly what is streamed. So a browser still gets a progress bar
and a truncated download is detectable rather than looking like a smaller
file.

### `export.rendered` was deliberately left alone

My first version redefined it as `b"".join` over the fragments. That made
`test_the_fragments_are_the_document` a **tautology**, which is how it was
found: the gate was broken on purpose (`sort_keys=False`) and did not
fail, because both sides changed together.

`rendered` is a plain `json.dumps` again, `rendered_fragments` is the
streaming renderer, and the test holds two implementations against each
other in both directions.

---

## 5. The gates

Every one was verified by reverting the fix it holds.

| Gate | Broken by | What it said |
|---|---|---|
| **every length prefix opens** | `opened` strips a fixed prefix | *assert ... == 'x'* at the first length whose prefix carries a base64 byte |
| **the prefix a reader must not simply skip** | the same | the specific `00 00 00 78` case |
| **only one module takes a magic number off an artefact** | one line added to `rotation.py` | *these step past an artefact's magic number themselves instead of asking `sealed`: ['rotation.py: len(storage.SEALED']* |
| **the fragments are the document** | `sort_keys=False` in the streaming renderer | the joined fragments differ from `rendered` |
| **…and the other way round** | `indent=4` in `rendered` | the same test, from the other side |
| **a frame never splits a character** | frames cut in bytes | the round trip comes back mangled |
| **a truncated object is refused** | the short-read check removed | a cut object opened |
| **the job never renders the whole document** | the job calls `export.rendered` | *the job rendered the whole document* |
| **a refused copy leaves a row whose object is there** | the previous copy removed first | the row's object is gone |
| **a previous copy survives a refusal** (Stage 48) | the same | *the previous copy was taken away* |
| **the rotation upgrades an old object** | the rotation writes `seal` | *it was not upgraded* |
| **the rotation re-seals at a new key** | `fresh = key` | `PermissionError [WinError 5]` |
| **the store refuses an unknown magic** | the framed magic removed from `check_contents` | the export is refused by its own store |
| **the download reads the object whole** | `HttpResponse(b"".join(...))` | *the view read it whole* |

Three of these did not fail on the first attempt, and each taught
something:

- **the fragments gate** was a tautology (above);
- **the frame-splitting gate** needed a break that actually cut bytes —
  my first attempt only loosened a type annotation, which changed no
  behaviour;
- **the frame-length sanity check** (`size > ARTEFACT_PLAINTEXT_BYTES`)
  turned out to be held by *nothing*: truncation is caught by the short
  read below it. Rather than write a test that pretends otherwise, the
  comment now says which line holds which property — that one bounds an
  allocation, and nothing else.

### And two gates from earlier stages caught me

`tests/test_jobs.py::test_every_job_failure_is_classified` (Stage 18)
failed on the new `can_seal()` raise site — *"a job failure nobody has
said is worth retrying or not"*. Classified as **final**, with the
reason: it is Stage 17's refusal asked before anything is written, and
the point of asking early is that the copy from yesterday survives.
That gate has now caught **four** stages' work.

`tests/test_rotation.py` caught the format change twice — once for the
magic number and once for the key moving — which is the gate Stage 38
wrote to make the artefact reachable by a rotation at all.

---

## 6. Acceptance checks

| Check | Result |
|---|---|
| `pytest` | **2706 passed, 22 skipped** (2689 before: 17 new) |
| `flutter` | not run — no Dart file changed |
| Migrations | none |
| Both languages | no new refusal |
| Line endings | LF, no doubled CR |

The end-to-end case is at the **real** frame size and nothing is
patched: twenty-five notes at the body limit is about 1.3 MB of
document, which is a genuinely multi-frame artefact built by the job,
stored by the store, and handed over by the endpoint with its checksum
intact.

---

## 7. Architectural decisions

### D338 — One module decides what format a stored object is in

Not *"the sealing module owns sealing"*, which was already true and did
not prevent this. The rule is that the arithmetic — how many bytes to
step over, and what is behind them — exists once, and a gate fails the
build on a second copy.

### D339 — A streamed write finishes before the previous copy is removed

Which inverts Stage 13's order. When the refusal moved into the write,
keeping the old object became the only way to keep Stage 48's promise.

### D340 — A ceiling states what it bounds

`ARTEFACT_PLAINTEXT_BYTES` used to bound *what a worker can hold*. It now
bounds *how much of an account `export.build` can assemble*, and the
comment says so, because the next person to raise it needs to know which
constraint they are arguing with.

---

## 8. Findings

### The lottery

Worth stating as a general caution rather than as a fact about base64:
**a decoder that ignores what it does not understand turns a format
error into a data-dependent one.** `base64.b64decode` without
`validate=True` discards non-alphabet bytes, so a wrong offset is not an
exception — it is an exception *sometimes*, decided by the content.

Everything about the test suite was reasonable. One document, built by a
fixture, is the normal way to test an export. It was 2,198 bytes.

### The comment knew, again — this time mine

Stage 48's finding was that *a comment that states a consequence is a
test that has not been written*, and `sealed.py`'s own docstring had
said since Stage 17 that the version digit existed so a second envelope
could arrive. That was the correct prediction. What nothing had written
down was that the **reader** assumed there would never be one.

---

## 9. Outstanding

- **R92** (new). `export.build` materialises every row of every table as
  Python objects before anything is rendered, so the ceiling is now a
  statement about that rather than about the artefact. Building the
  document incrementally — table by table, into the fragment stream —
  is what removes the last ceiling, and it changes `export.build`'s
  signature and every test that reads a document.
- **R93** (new, small). A crash between the rotation's `put` and its
  `save` leaves an object nothing names. Harmless and self-limiting
  today — the only artefact is an export, which lives a day — but there
  is no sweep for store objects with no row, and `forget_everything_for`
  only runs on account deletion.
- A later frame that will not open cannot happen to an object written in
  one pass with one key. If it ever does, the response ends aborted
  rather than apparently complete; the `Content-Length` is what makes
  that visible to a client.
- `storage.check_size` still cannot be used for artefact types (Stage
  48's note) — unchanged.
- R65, R67, R71, R76 (the notify half), R81, R83's second half, R87, R90
  unchanged.

---

## 10. Decision log additions

D338 — one module decides what format a stored object is in.
D339 — a streamed write finishes before the previous copy is removed.
D340 — a ceiling states what it bounds.

---

## 11. Risk register

### Closed

**R91** — *an account can hold more than one copy can carry.* The copy no
longer has to fit in one object, or in one envelope, or in a worker's
memory: it is framed, and rendering, sealing, storing, serving and
opening are each one frame at a time. The ceiling that remains is about
assembling the document, which is R92.

### Added

**R92** — the document is still built whole before it is rendered.

**R93** — a crash during a key rotation can leave a store object that no
row names, and nothing sweeps those.
