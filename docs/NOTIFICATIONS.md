# Notifications: the hard part is not sending, it is not sending again

A budget crossing 75% is a fact about a month, not an event. The same
read runs on every sync, so the whole design turns on one string — a
**key** naming the situation exactly — and a table that refuses a second
row for a key it already holds.

`API_REFERENCE.md` has the wire format. This is the model, the rules and
the costs.

---

## 1. No push, and what that buys

There is no Firebase project, no `google-services.json` in the APK and
no service-account key on the server.

The server works out what is worth saying and keeps it. The app collects
it on sync — at launch and whenever it resumes — and the device raises a
local notification for anything new.

| | With push | As built |
|---|---|---|
| A notice written while the app is open | arrives at once | arrives at once |
| …while the app is backgrounded | arrives at once | on next resume |
| …while the app has been closed for days | arrives at once | when it next opens |
| Google dependency | yes | none |
| Credential to protect | a server key | none |

The middle row is the honest cost, and it is written here rather than
left for someone to discover. For one account on a home server, a credential
that cannot leak is worth more than a notice that arrives four hours
earlier.

The device's own **reminders** are different: they are alarms the user
asked for, scheduled on the phone, and they fire whether the app is
running or not. A server cannot ring a phone that has not asked it
anything.

---

## 2. The key is the whole duplicate-prevention design

```
budget:food:2026-11:approaching
```

Four parts: what kind of notice, which thing it is about, which period,
and which threshold. Spending more food money produces the same key and
is dropped. Crossing the next threshold produces

```
budget:food:2026-11:near_limit
```

which is a different thing worth saying.

`INSERT OR IGNORE` against a unique index, not a `SELECT` and then an
`INSERT`: two syncs arriving together would both find nothing, both
write, and the user would be told twice.

Phase 2 Stage 8 added two more shapes of key, built on exactly the same
reasoning:

```
document_expiry:7:expiring      the state, not the day count
document_expiry:7:expired       a different thing to tell somebody
note_reminder:3:2026-11-29T09:00:00
```

A licence inside its thirty-day window is **one** notice rather than
thirty, because the key carries the state and not how many days are
left. Crossing into `expired` is a different key, because that is a
different thing to say. And a note reminder is keyed on the moment that
was asked for, so moving a reminder makes a new notice — a moved
reminder is a new request — while sweeping twice makes none.

### Dismissing does not reopen the hole

A dismissed notice is **soft-deleted** — `dismissed = 1`, the row and its
key stay. Deleting the row would free the key, and the next sync would
write the same notice again. Every read filters `dismissed = 0`.

---

## 3. Nothing is invented, and nothing scolds

A notice is written only when the figures behind it are real: a budget
that exists, a goal that exists, a month with records in it. No budget
is not a budget of zero.

The wording says what happened and what is left, never what the user
should have done.

> "You have used 90% of your Food budget" — a fact.
> "You are overspending again" — a judgement nobody asked this app for.

---

## 4. Two wordings, one notice

Every notice carries its plain text and a **quiet** version with every
figure removed.

| | |
|---|---|
| Plain | "You have used 90% of your Food budget." |
| Quiet | "Open LifePilot to see how your budgets are going." |

The inbox always shows the plain one — the phone is unlocked and in the
user's hand. The quiet one is what Android is handed, because what
someone spent on food is nobody else's business.

**Quiet is the default**, and that is the whole point of it. A
notification is read by whoever is holding the phone, and that is not
always its owner. Someone who wants the figure on their lock screen
turns *Hide amounts* off in one tap; someone who did not want it there
cannot un-see it.

It shipped the other way round. The switch defaulted to off, the
completion report said it defaulted to on, and nothing asserted either —
so the figures went to the lock screen of anybody who had never visited
the settings screen. Schema v8 flips the stored row as well as the
default, deliberately overriding anyone who turned it off by hand,
because that is the direction that can be undone in one tap.

The protection is in the *content*, not in Android's
`NotificationVisibility`. With quiet on, no figure is handed to the
platform at all, so no setting of the platform's can leak one. Setting
`visibility: private` instead would hide the quiet wording too, which is
written to be safe to show.

---

## 5. A notice is stored as a shape, not a sentence

Each row carries `template` — which sentence this is — and `params` —
what it is about: a category id, a percentage, a month key. The app
writes the words from those.

```json
{
  "template": "budget_near",
  "params": { "category": "food", "percent": 90 },
  "title": "Food budget nearly used",
  "body": "You have used 90% of your Food budget."
}
```

`title` and `body` are still there, still English, and still what the
CLI and the web dashboard show: a server with no app attached must be
able to say what happened.

But a notice is written once and read later, possibly in a different
language from the one in force when it was written. Storing only the
sentence would freeze the first reader's language into the row. With the
shape stored, someone who switches to Kiswahili finds their whole
history in Kiswahili, including notices written months ago in English.

A template this build has never heard of falls back to the stored
sentence — a newer backend growing a tenth notice shape should show its
words in English rather than show nothing. See `LOCALIZATION.md`.

### The shapes

| `template` | `params` |
|---|---|
| `budget_over`, `budget_past` | `category`, `percent` |
| `budget_near`, `budget_approaching` | `category`, `percent` |
| `savings_complete` | `goal` |
| `savings_progress` | `goal`, `percent` |
| `summary_plain` | `month`, `income`, `expense` |
| `summary_with_top` | …and `top` |
| `period_budgets` | `month`, `count` |
| `document_expiring`, `document_expired` | `title`, `kind`, `days` |
| `note_reminder_due` | `title` |

`category` and `top` are category **ids**, so the app names them in the
reader's language. `goal` is the user's own words and is carried as
written — translating what somebody called their own savings goal would
be presumptuous as well as wrong. `income` and `expense` arrive already
formatted, because formatting money is the engine's job.

A document's `title` and a note's `title` are the user's own words too,
and travel as written. `kind` is a document-kind **id** (`passport`,
`driving_licence`), so the app uses its own word for it — and so that a
document filed with no title still produces a whole sentence. `days` is
a **magnitude**, always positive: whether it is before or after is in
the template, so that nothing in the app ever has to work out what a
negative day count means. The figure itself is the server's
(`wallet.expiry.days_until`), which is Rule 1 applied to a date — *a
Dart file subtracting two dates to colour an expiry badge is the same
defect as one adding two amounts*.

---

## 6. Thresholds come from one place

Budget notices reuse `budgets.STANDARD`, the same thresholds the budget
bars and chips use. A notice saying 92% that links to a screen saying
93% is a notice nobody trusts twice — and the two disagreeing was a real
bug, caught by a test that compares a notice's figure against the
budgets endpoint's.

Savings milestones are a quarter, a half, three quarters and the whole
thing — and the notice uses two different numbers on purpose.

The **key** carries the milestone, so saving more does not produce a
second notice and crossing the next quarter does. The **wording**
carries the balance, so a goal at 60% reads "60% there".

They used to be the same number, which made a goal at 60% announce
itself as "50% there" — true about the milestone it had qualified on,
and wrong about the only figure the reader could check it against,
which is the one on the goal's own screen one tap away. Found by
putting the two side by side on a device.

Wording with the balance makes the balance's rounding this notice's
problem: 999,999 of 1,000,000 rounds to 100%, and a goal one shilling
short must not say it is finished. Progress wording is capped at 99%,
and only `is_complete` produces the completion sentence — which
carries no figure at all, so saving past the target reads as complete
rather than "120% there".

---

## 7. Preferences live on the server, alarms live on the phone

| Setting | Where it lives | Why |
|---|---|---|
| Which channels are on | server | follows the account to a second device |
| Hide amounts | server | same |
| Reminder time and days | server | same |
| The alarm itself | the phone | a phone cannot schedule an alarm on another phone |

Changing any setting cancels every scheduled reminder and lays down what
the settings now ask for. Partial updates are how a reminder survives
being switched off.

A channel that is off is **never written**, not written-and-hidden: an
inbox filling with things the user said they did not want is the same
intrusion by a quieter route.

### Preferences are per account

They were not, until Phase 1B step 5a. The original table held **one row for
the whole installation** — its primary key was `CHECK (id = 1)` — so the first
person to turn a channel off turned it off for everybody. With one account
that is invisible; with two it is somebody else changing your settings.

A one-row table cannot be given an owner additively, so `notification_settings`
replaced it: keyed by account, with the existing row copied across on upgrade.
The original stays, read by nothing, because Rule 4 forbids dropping a table
that holds someone's data. That was decision D40.

---

## 8. Permission is asked at the moment the user says yes

Never at launch. A prompt before anyone has asked for the feature is how
people learn to tap Deny by reflex. The notification settings screen
asks when a switch is turned on, and only then.

A phone that is blocking notifications says so on that screen, and
offers the one action that can fix it — Allow, or Settings when Android
has made it permanent. The choices are saved either way: a blocked phone
is a phone that cannot interrupt, not one whose preferences should be
thrown away.

---

## 9. Android specifics

* Two channels, `lifepilot_alerts` and `lifepilot_reminders`, so a user
  can silence one without silencing the other. The **ids are fixed and
  never translated** — Android keys a channel on its id, and a changed
  id silently creates a second channel with the user's choices reset.
  Only the names change with the locale.
* `POST_NOTIFICATIONS` (Android 13+) and `RECEIVE_BOOT_COMPLETED`, so a
  reminder survives a restart.
* **Core library desugaring is required.** The scheduler uses
  `java.time`, which is API 26+; without desugaring the Android build
  does not assemble at all. `android/app/build.gradle.kts` switches it
  on and pulls in `desugar_jdk_libs`.

---

## 10. Tapping one

Every notification carries a `target:targetId` payload, and a tap on it
opens what it was about: a budget alert lands on Budgets, a savings
milestone on that goal, a summary on Reports, a reminder on
Transactions. A target this build does not recognise opens nothing
rather than something unrelated — landing somewhere else is worse than
not moving, because the user cannot tell the tap worked.

The mapping is `NoticeDestination.of`, and it is shared with the inbox:
a notification and its inbox row are the same notice and must not lead
to different places.

A tap that *launches* the app arrives before there is a router to
navigate with, so it waits in `PendingNotice` until the app shell can
take it — which is also why the device notifier is built in
`initState` rather than on first use.

This did not work until Phase 19's audit. The payload was written into
every notification from the start and the callback that reads it was
never supplied, so a tap opened the dashboard whatever it was about.

---

## 11. The two notices that are not about money

Phase 2 Stage 8. A document running out of time and a reminder somebody
set on a note. Decision **D68** put both through this pipeline rather
than through anything new: the same inbox, the same preferences, the
same keys, the same quiet wording.

They are the first notices here about something other than the ledger,
and three things follow from that.

### The sweep cannot live in the engine

Documents and notes are Django tables, and Rule 3 keeps
`src/lifepilot/` unable to import Django. So the division is:

| | Where | Why |
|---|---|---|
| The sentence and the key | `lifepilot.notifications` | the two things that must not be invented twice |
| Preferences and the dedup write | `lifepilot.services.record_notices` | extracted in this stage; two callers now |
| Reading the two tables | `backend/lifepilot_api/sweeps.py` | not `wallet` (it reads notes), not `notes` (same), not `api` (it is not HTTP) |

`sweeps.py` decides nothing. Whether a document is close enough to its
expiry is `wallet.expiry`'s answer, how a reminder's state reads is
`notes.reminders`', the sentence is `notifications`', and whether the
user wants to hear it at all is `record_notices`'.

### It can run without being asked

Every other notice is about something the user just did, so the next
sync is soon enough. A licence expiring is the opposite case: the person
whose passport quietly runs out is exactly the person who has not opened
the app in three weeks.

So there are two ways in, and they do the same work:

```bash
# the app, every time it opens — the one that always runs
POST /api/v1/notifications/sync/

# a nightly timer, optional
0 7 * * *  python manage.py sweep_reminders
```

The command queues a `Kind.SWEEP` job per account that has something
due (`accounts_with_anything_due`, deliberately `across_accounts`) and
`run_jobs` runs them. Nothing breaks on an installation that never adds
the timer; the notices arrive on the next sync instead. That is why it
is a command and not a dependency — and why the pull-only design in §1
is unchanged rather than quietly abandoned.

### Once, across all of that

Four mechanisms, because they stop four different duplicates:

1. **The notice key** (§2), which is what makes a sweep idempotent and
   therefore what makes two ways in safe.
2. **The job's idempotency key**, `sweep:<date>` per account, so a timer
   that fires twice queues one sweep.
3. **`Note.reminded_at`**, set by a conditional `UPDATE` as each note's
   notice is written — this project's race-safe primitive, the same one
   `jobs.queue.claim` uses. It takes the note out of the next sweep's
   query *and* takes the phone's alarm away, because the app only
   schedules an alarm for a reminder whose state still wants one.
   Deliberately set only when the notice was actually written: marking a
   note whose channel is switched off would be the quietest possible
   data loss.
4. **The app not ringing for a note reminder.** The phone has already
   rung for it — a note's reminder is a local alarm, set the moment the
   reminder was (decision **D138**), because a server cannot ring a
   phone about a moment somebody chose and nothing triggered. The
   server's notice is the *record*: the inbox row, and the copy that
   reaches somebody whose phone was off. `NoticeKind.alreadyRang` is the
   one kind the sync handler does not show, and it does not even ask the
   phone whether it could — asking is itself what raises a dialogue on
   some Android versions. That was risk **R45**, closed in the app
   because the alarm is the app's.

### Both channels default **on**

Unlike the two reminder channels, which default off. The difference is
who is asking whom: a transaction reminder is the app asking the user to
come and do some bookkeeping, and an expiring passport is the user's own
earlier request being answered. Somebody who filed a document with an
expiry date and a reminder window has already said they want to hear
about it, and defaulting that off would mean the feature does nothing
until a settings screen is found.

The default exists in two places — `notifications.DEFAULT_CHANNELS` and
`NotificationSettings.initial` — because the app has to show something
before the first fetch answers. `tests/test_api_notifications.py` reads
the Dart and fails if they disagree, along with the kinds, the channels,
the templates and the targets.

### One switch, one meaning

`note_reminders` governs **both** halves: the server stops writing the
record, and the phone stops ringing. The scheduler cancels its alarms
when the channel goes off and does not even ask the server what has a
reminder. A switch that silenced the inbox while the phone kept ringing
would be a switch that lies.

The reverse is also deliberate: neither new channel is
`isDeviceScheduled`. That flag selects the two channels that fire at the
daily reminder time, and a note's reminder is a moment chosen per note —
it has no business making a time picker appear.

### The lock screen

Both have more to hide than a budget does. *"Amina's passport expires
tomorrow"* names a person and a document; a note's title is whatever
somebody wrote at the top of their own writing. The quiet wording drops
the title in both cases and says *"A document needs renewing"* /
*"A note is waiting"*, in the reader's language.

---

## 12. What is served but not yet used

`DELETE /api/v1/notifications/` clears the inbox and nothing calls it.
The inbox offers *mark all read* and no *clear*, so the endpoint, its
`dismissAll()` provider method, and the soft-delete behind them are all
reachable only from a client somebody writes later.

Said here because the endpoint's docstring used to read "the app asks
first", which described a confirmation dialog that was never written.

---

## 13. What is logged

Counts, never content.

```
notification sync: new=3
```

A title says what someone spent money on. The count is what a log needs
to answer "is the sync running", and it is all it gets.

Since Stage 8 a title can also name somebody's identity document, which
makes the rule stricter rather than different: the sweep's job logs a
notice count and an account id, the management command prints how many
accounts and how many sweeps, and neither has ever been handed a title.
`tests/test_sweeps.py` asserts that by putting a name in a document and
reading the log back.
