# Decisions only you can make

Everything in this file has been built around rather than built, because
each one is a choice about what the product *is* or where it runs — not a
defect, and not something I should decide on your behalf.

Each item has the question, what is at stake, **my recommendation**, and
what changes in the code when you answer. You can work through it in one
sitting; several answers are one word.

If you agree with every recommendation, saying so is enough — I have
written them so that they can be acted on directly.

---

## A. These block deployment

Nothing can be deployed until **Q4** is answered. Four other items depend
on it.

### Q4 — Where does this run, and in which region?

**At stake.** It decides: whether `LIFEPILOT_JOB_RUNNER` can be `celery`
(today only `inline` and `thread` exist), whether the `s3` storage
provider gets written (declared in the Protocol since Stage 2 and still
unimplemented), whether `statement_timeout` can be set on the database
connection, whether crash reporting exists at all, and whether a proxy
can be configured not to log share links (**R36**).

It is also a legal question: this product holds Tanzanian identity
documents and recordings of other people's voices, so the region decides
which data-protection regime applies.

**My recommendation.** Choose the region first and the host second, and
write the choice into `docs/BACKEND_SETUP.md` as a constraint rather than
a preference. I will not recommend a jurisdiction — that depends on
obligations I cannot see from here.

**Then I can:** write the `s3` provider, add the `celery` runner, set
`statement_timeout`, and document the proxy configuration that keeps
share links out of access logs.

---

### R5 + R16 — Which transcription provider, and has anyone tested it on Kiswahili?

**At stake.** The whole of Module C. A transcription provider **hears a
room**, and no cloud provider is implemented in any of the six seams —
that absence is the open question, not tidiness. Two unvalidated numbers
sit under it:

- **cost**: premium at TZS 5,000–10,000/month must cover transcription,
  OCR, AI drafting and storage per user;
- **quality**: Kiswahili long-form ASR is uneven, and the feature's value
  rests entirely on it.

**My recommendation.** Do not pick a provider from a datasheet. Record
three real meetings — one English, one Kiswahili, one mixed, each about
thirty minutes — and run them through two candidates. Measure word error
rate by hand on a five-minute sample of each, and cost per hour from the
bill. Decide on those six numbers.

On privacy, my recommendation is a **self-hosted** `whisper`-compatible
model for transcription: nobody else hears the room, and it needs no
contract. A cloud provider is cheaper to operate and is a different
promise to the people in the meeting.

**Then I can:** implement the chosen provider behind
`LIFEPILOT_TRANSCRIPTION_PROVIDER`, with the timeout already scaled to
the audio (Stage 45).

---

### R13 — Which drafting provider may read a whole transcript, and under what terms?

**At stake.** The drafting provider is handed the **most sensitive text
this product holds** — a room's entire conversation. The extractive
drafter that ships today introduces nothing and misses anything nobody
announced (**R52**).

**My recommendation.** If a model provider is used, require in writing
that input is not retained and not trained on; if that cannot be had,
keep the extractive drafter and say plainly in the UI that it only finds
what was said explicitly. The consent copy already in the app covers
recording, not third-party processing — that sentence needs adding
either way.

**Then I can:** implement it behind `LIFEPILOT_MINUTES_PROVIDER`, and add
the processing sentence to the consent screen in both languages.

---

### D50 — Does anybody else get to sign in?

**At stake.** `permitted_to_sign_in` admits only `LIFEPILOT_OWNER_EMAIL`.
The product is multi-user underneath and finished that way — every query
is owner-scoped and the isolation suite drives two accounts.

**My recommendation.** Keep it closed. Opening registration adds an abuse
surface (and a support burden) to a product with one user, and the code
is ready whenever there is a second. An allow-list of a few addresses is
one function if you want to add family.

**Then I can:** remove that function, or widen it to a list.

---

## B. These change what the product promises

### R41 — Notes are searchable because they are not encrypted. Keep that?

**At stake.** Decision D128: a note's body is stored in the clear so the
database can search it. A document number and a transcript are both
encrypted; a note is the one place that is not.

**My recommendation.** Keep it, and **say so in the app**. The trade is
right — search is the feature — but the user cannot consent to something
they have not been told. One line under the note editor, in both
languages.

**The alternative:** encrypt note bodies, and search narrows to titles
and tags.

---

### R66 — An approved set of minutes becomes a note, in the clear

**At stake.** Saving minutes to the Notepad copies an approved document
into a body that is deliberately readable (above). The user initiates it,
which the directive requires; what they are not told is what changes
about the copy.

**My recommendation.** Keep the action and add the sentence: *saved notes
are searchable, so this copy is not encrypted.* Same fix as R41 and the
same reason.

---

### R68 — Your copy of your own data masks your own document number

**At stake.** The export's header promises *"your document numbers"* and
the field is masked to its last four digits. The full value is in the
file only by way of a scan's OCR text. It is a portability gap, not a
leak — and the artefact is sealed at rest since Stage 17.

**My recommendation.** Send the full number. It is the owner's own data,
in a sealed object, fetched over one five-minute link, recorded on their
own audit trail. A copy of your data that withholds part of it is not a
copy.

**Then I can:** one argument to `document_payload`, and the header stops
being a half-truth.

---

### R7 — Is offline in scope for Release 1?

**At stake.** The app is online-only for API data. A wallet and a notepad
*imply* they are there without signal, and that expectation is the
problem rather than the architecture.

**My recommendation.** Out of scope for Release 1, and **said** rather
than discovered: the empty states should read *needs a connection*, not
*nothing here*. Release 6 is where offline belongs.

---

### R76 (the notify half) — Should a refused sign-in interrupt you?

**At stake.** A stranger presenting a verified Google token for your
account is recorded on your trail, with their address and nothing else.
You can read it on the Activity screen; nothing tells you.

**My recommendation.** Yes, as an **inbox notice only** — no push, no
alarm. It is information you want and not news worth waking for, and the
inbox already exists with templates in both languages.

**Then I can:** add the notice kind, its two templates, and a settings
channel.

---

### R81 — At 2.0× text, the welcome screen's only button is below the fold

**At stake.** The screen scrolls, so it is reachable. But it is the first
screen anybody meets and the first impression at a text size real users
set.

**My recommendation.** A sticky footer holding the sign-in button, so the
promise scrolls and the action does not.

---

### R67 — An audio file's header can lie about its length

**At stake.** `meetings/audio.py` reads the duration out of the container
header rather than trusting the uploader (Stage 16). A deliberately
crafted file could carry a header that disagrees with the audio behind
it, which would get a transcription budget computed from the lie.

**My recommendation.** Accept it. Catching it needs a decoder — a
dependency Stage 16 was built to avoid — and it takes a crafted file in a
product with one account. Revisit if registration opens (D50).

---

### R52 / R53 / R58 — Three accepted costs, listed so they are not forgotten

| | |
|---|---|
| **R52** | The extractive drafter misses decisions nobody announced. Stated in the docs; the reason a model provider is wanted |
| **R53** | `responsible_name` is matched by capitalisation — an English-and-Kiswahili-shaped assumption about names |
| **R58** | An unuploaded recording is lost if the process dies. The deliberate cost of D174 (*a meeting's audio is never written to the device*), mitigated by starting the upload the moment capture stops |

**My recommendation.** Leave all three as they are. Each is a stated
cost of a decision that is still the right one.

---

## What I would do first

1. **Q4**, because five things wait on it.
2. **R5 + R16** — the six measurements. Nothing about Module C's economics
   or quality is known until somebody runs real Kiswahili audio through a
   real provider.
3. The four one-line disclosure fixes (**R41**, **R66**, **R7**, **R68**),
   which are the cheapest honesty in the product.
4. Everything else when it suits you.
