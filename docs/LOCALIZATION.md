# Two languages, both complete

English and Kiswahili, in all four interfaces: the Android app, the API
that serves it, the command line, and the web dashboard. A language that
covers half of something is worse than not offering it, because a user
who switches and then meets an English error message has been told the
app speaks their language and found out it does not.

This is where the words live, how they get on screen, and what to do
when adding one.

| Interface | Words come from | Language comes from |
|---|---|---|
| The app | `mobile/lib/l10n/*.arb` | the profile, then the phone's locale |
| Server refusals | `src/lifepilot/refusals.py` | `Accept-Language` |
| The CLI | `src/lifepilot/phrases.py` | `--language`, `$LIFEPILOT_LANGUAGE`, the shell's locale |
| The dashboard | `src/lifepilot/phrases.py` | `?lang=`, then `Accept-Language` |

The last three share one mechanism, `src/lifepilot/wording.py`: a code,
its parts, two strings, `str.format`. No gettext, no `.po`, no build
step — which is what lets the same module serve a Django view, a
`print()` and an HTML template without any of them growing a
compilation stage.

---

## 1. Where a string lives

```
mobile/lib/l10n/app_en.arb     the English, and the template
mobile/lib/l10n/app_sw.arb     the Kiswahili
mobile/lib/l10n/generated/     written by `flutter gen-l10n`, committed

src/lifepilot/wording.py       the mechanism, and the shared tables
src/lifepilot/refusals.py      what the engine says no with
src/lifepilot/phrases.py       the CLI and the dashboard
```

Every user-facing string in the app is one key in both ARB files. 922 of
them at the time of writing.

`test/l10n/translations_test.dart` also fails on a key nothing reads. A
dead key is worse than a missing one — it looks translated, and the next
person who wants that word writes a second copy — and two of the ten it
first caught were the untranslated half of a pair: `voiceMoneyIn` and
`dashTableIn` sat unused while their "Out" counterparts were wired up, so
the voice review screen and the reports table each showed one column
heading in Kiswahili and the other in English. `flutter analyze` excludes the generated
directory: reviewing it is reviewing the Flutter tool, and the files
worth reading are the ARBs.

**Adding one:**

1. Put the key in `app_en.arb` and `app_sw.arb`.
2. `flutter gen-l10n`.
3. Use it: `context.strings.yourKey`.

`test/l10n/translations_test.dart` fails the build if a key exists in
one file and not the other, if a placeholder differs between them, if
anything is blank, or if too much of the Kiswahili is a straight copy of
the English.

**And a check that does not start from a key.** Every test above compares
the two ARB files, so all of them are blind to a sentence that never
became a key: the files agree perfectly, and the screen still shows
English. Eighteen had accumulated that way. The clearest was on the
Budgets screen, where the monthly card read "TSh 406,900 of TSh
1,400,000" while the category rows beneath it read "TSh 35,000 kati ya
TSh 30,000" — the same sentence twice, the rows calling `dashSavedOf`
and the card, 73 lines earlier in the same file, building the string in
Dart. The key existed and was translated; it was read from a different
file.

`test/l10n/untranslated_literals_test.dart` reads the presentation layer
instead of the ARBs. It takes the interpolations out of each string
literal — those hold values worded somewhere else — and fails on an
English word still standing beside a space. `'$label, $value'` is
punctuation joining two translated parts and passes; `'$spent of $limit'`
keeps "of" and does not. Its own five tests check that it still
recognises the defects it was written for, because a check that only
ever reports nothing is indistinguishable from one whose regex has
quietly stopped matching.

Its known gap is a bare single word used as display text — nothing in
the spelling of `'complete'` separates it from a route name, and the
`label:` it belongs to is three lines above. Catching that needs a
parse. Every one of the eighteen kept a word beside a space.

On the Python side the three catalogues are checked the same way, by
`tests/test_api_refusals.py` and `tests/test_phrases.py`: both
languages present, the same parts named in each, nothing blank, nothing
identical, no code used that the catalogue has never heard of, and no
entry nobody uses.

**Adding a phrase to the CLI or the dashboard:**

1. Put the code in `phrases.CATALOGUE`, with both languages.
2. Use it: `_("your.code", language)`.

Spell the code out in full at the call site. `render` returns an unknown
code verbatim rather than raising — a typo must not crash a report — so
the guarantee that it exists is a test that reads the source, and a code
assembled from pieces at runtime is a code that test cannot see.

---

## 2. Reaching the words

```dart
// In a widget — rebuilds when the language changes.
Text(context.strings.navHome)

// Outside the widget tree — a repository, a notifier.
ref.watch(appStringsProvider).navHome
```

A widget must use `context.strings`. A provider read inside a build
method would not rebuild the widget when the locale changed.

### Why some things take the table as a parameter

A domain object that produces a sentence takes `AppStrings`:

```dart
String label(AppStrings strings) => switch (this) { … };
```

rather than holding English. `BudgetStatus`, `TransactionType`,
`MovementKind`, `GoalIcon`, `ReportPeriod` and the validators all work
this way. Which language a budget status is written in is not a property
of a budget status.

The exception is a *rule*: `ProfileValidator.canSubmitProfile` answers
"is this form valid", which is language-free, so it takes no table. Only
the message-producing half does.

---

## 3. The choice, and where it comes from

```
no choice yet  →  the device's locale, if it is one of the two
a choice       →  the profile's language, which wins
```

The welcome screen is the one place a user meets the app before choosing
a language, so it reads in whichever one their phone is set to. Greeting
a Tanzanian user in English and then asking which language they read
would be the wrong way round.

The choice lives in the user's profile — already persisted, already sent
to the server. A second copy would be a second thing to keep in step,
and the one that drifted would be the one on screen.

Changing it is a profile edit. Riverpod rebuilds `localeProvider`,
`MaterialApp` is handed a new locale, and every screen redraws. No
restart, nothing to remember to save.

### `deviceLanguageProvider` exists to break a cycle

Sign-in happens before there is a profile to read a language from, and
the code that reports a sign-in failure sits *below* the profile:

```
authRepository → onboarding → profile → language → authRepository
```

Riverpod says so, loudly. `deviceStringsProvider` reads the phone
instead, which breaks it — and is the honest answer anyway, because a
sign-in error is read by someone who has not yet told the app which
language they read.

---

## 4. Dates, numbers and money

| | Who does it | Where |
|---|---|---|
| Month and day names | `intl` | `DateLabels` |
| "Today", "Yesterday" | the ARB | `DateLabels` |
| Date order | fixed, day-first | `DateLabels` |
| Amounts | the engine | `money.dart` |
| Currency | never converted | — |

**The order is ours, the words are the locale's.** The patterns are
written out (`d MMM`, `d MMMM y`) rather than taken from `intl`'s
per-locale skeletons, which render English as the American "Nov 23".
Tanzania reads a date day-first in both languages, so the order is fixed
and only the month's name changes.

**`DateLabels` is an instance, not a pile of statics**, because every
method that produces a word needs the locale. A repository that labels
dates has to be *given* one — which is exactly the honest position for
something that builds display text. `dateLabelsProvider` supplies the
real one; `DateLabels.fallback` is English, for a unit test checking
arithmetic rather than wording.

**Money is never localised.** A shilling is a shilling: the amount, the
symbol and the grouping come from the engine, and nothing in the
translation layer touches them.

---

## 5. Categories are named here, not by the server

Rule 1 keeps arithmetic in the Python engine. What the word "food" is in
Kiswahili is not arithmetic — it is a label on a button — so the id is
the key and `CategoryLabels` names it:

```dart
CategoryLabels.of(strings, 'food')            // Food / Chakula
CategoryLabels.of(strings, 'crypto', fallback: 'Crypto')
```

The server still sends `category_label`, and it is still used: a
category this build has never heard of arrives with the server's own
wording rather than a blank chip.

This is why a record created on the device stores its **id** in
`categoryLabel`. A record belongs to no particular language, and storing
"Chakula" would freeze one reader's language into the ledger.

`tests/test_api_categories.py` checks that the two catalogues agree on
ids, and that every id has a name in both ARBs.

---

### The server has a copy, and a test keeps them equal

Phase 20 needed a category *name* on the server too, for the one
refusal that says a category in prose rather than echoing an id —
"There is already a Food budget for 2026-11" — and Phase 21 reused it
for the dashboard. So `wording.CATEGORY_NAMES` is a second copy of this
table, and two copies drift.

They did. `freelance` was "Kazi za ujira" on the server against "Kazi
za kujitegemea" in the app — wage work against self-employment — and
the server's was simply wrong.

`tests/test_api_categories.py` now reads `app_sw.arb` and fails when
the two disagree, beside the tests that already read the Dart category
list and the Dart currency table. Only the ids the *server* defines are
compared: the app carries `savings` defensively, against an id it might
one day be sent, and being ready for a category the catalogue has not
got is not a disagreement.

## 6. What the server writes

Some words come from the server, and the app sends `Accept-Language` on
every request so they come back in the right one.

| | How |
|---|---|
| Assistant answers | the server writes them, in both languages |
| Server refusals | a code and its parts; the **server** writes the words |
| Notification wording | a template and its parts; the **app** writes the words |
| Category labels | an id; the app names it |

The middle two look contradictory and are not. Both store a *shape*
rather than a sentence; they differ in who is better placed to word it.

A **notice** is written once and read later, possibly after the user has
switched language, so only the reader's app knows what language to use
at the moment it is read. `NOTIFICATIONS.md` §5 has the detail.

A **refusal** is the opposite. It is read immediately, by the request
that caused it — and wording it in the app would mean the app knowing
every rule the engine enforces: which currencies are supported, how far
ahead a goal may sit, what counts as a spending category. That is two
copies of each rule, and one of them eventually wrong. So the server
words it.

### How a refusal gets its words

The rule stays where it lives and raises a code:

```python
# src/lifepilot/savings.py — no HTTP here, and no language
raise InvalidGoal("currency", "currency.unsupported", code=currency)
```

`src/lifepilot/refusals.py` holds both sentences, and `api/errors.py`
picks one using `Accept-Language`:

```json
400 {"currency": ["Sarafu hii haitumiki: XYZ."]}
```

Four things that matter about it:

* **The field key is never translated.** A form attaches each message to
  the control that produced it, by name. Translating `category` to
  `kundi` would be a far worse bug than the English sentence this
  replaced.
* **The English did not change, to the byte.** A refusal someone has
  read before should not change its mind about how it is phrased, and
  the CLI and web dashboard still read `str(exception)`.
* **A part is worded only when it is a word.** `{kind}` is `income` on
  the wire and *mapato* in a sentence; `{category}` is an id the client
  got wrong and is echoed untouched, because the id is the thing they
  have to correct. `WORDED_PARTS` keys that decision on the part's
  *name*, so a category whose id happened to be `expense` could not be
  silently reworded.
* **The framework's own refusals go through the same table.** A missing
  field, an unparseable date, a wrong method, a throttle — DRF words
  those, and attaches a code to each; `api/errors.py` maps the code
  rather than the text, so a DRF upgrade that rewords a message cannot
  quietly turn a Kiswahili sentence back into English.

Where a message needs a number the code does not carry — "no more than
500 characters" — the form words it, because `self.fields[name]` is the
only thing that knows the limit. `serializers.Refusing` does that, and
stamps its own code so the edge knows not to translate it twice.

### What a static test guarantees

`written()` returns an unknown code verbatim rather than raising, so a
typo cannot turn a 400 into a 500. The cost is that a typo could ship as
the sentence `budget.amont.required`.

`tests/test_api_refusals.py` closes that: it parses every source file,
collects each literal code handed to a refusal, and fails on one the
catalogue has never heard of. It reads both `InvalidGoal(...)` and
`savings.InvalidGoal(...)` — the first version read only the first, and
ten sites in `db.py` and `services.py` kept their English sentences
through a suite that claimed to be checking for exactly that.

### The assistant reads both languages

`assistant.language_of()` detects the language from the question itself,
so a Kiswahili question gets a Kiswahili answer whatever the header
says. The intent reader knows both vocabularies — including that
Kiswahili marks person and tense on the verb, so "spend" arrives as
*nimetumia*, *nilitumia* or plain *tumia*, and all three are the same
question.

The suggestion chips are translated too, because a chip is what the user
*sends*. A chip someone cannot read is not a suggestion, it is
decoration.

---

### 6a. A field refusal, and the two halves it needs (Stage 20)

Risk **R42**, closed. The catalogue was complete and six endpoints did
not use it: they answered *"Date has wrong format. Use one of these
formats instead: YYYY-MM-DD."* to a client that asked in Kiswahili.

A field refusal is the one kind of refusal this project does **not**
write start to finish. DRF raises it first — `required`, `blank`,
`null`, `invalid` — and two different mechanisms turn it into the
reader's language:

| DRF's code | Who words it | Why |
|---|---|---|
| `required`, `blank`, `null` | `errors.exception_handler`, from `DRF_CODES` | The sentence needs nothing but the code |
| `max_length`, `invalid`, `invalid_choice` | `serializers.Refusing` | A length limit knows its number; *not a date* and *not a whole number* are different sentences; a refused choice has to be quoted |

So a view has to do two things, and doing one is worse than obvious: put
the language in the form's **context**, and **raise** rather than return.
Miss the first and `Refusing` writes English; miss the second and the
handler never runs. `api.serializers.validated` is both, and is the only
way a view may read a body.

What makes this a risk rather than a bug is that nothing noticed for
nineteen stages. Every localization test in the project asks *is the
catalogue complete?* `tests/test_api_language.py` is the one that asks
*does this endpoint use it?* — by refusing every write endpoint in both
languages and failing on an answer that reads the same, which needs no
catalogue lookup at all: `test_phrases.py` already forbids a Kiswahili
string that copies the English, so two identical answers mean the
sentence never came from the catalogue.

---

## 7. Longer sentences break layouts

Kiswahili runs about a third longer than its English original, and a
layout that fits one does not automatically fit the other.

`test/l10n/kiswahili_layout_test.dart` opens every screen in Kiswahili
at 393px and 320px, scrolls it, and fails on any overflow. It is not
belt-and-braces: the first Kiswahili render of the notification inbox
overflowed its own app bar by 41 pixels, and the income/expense toggle
overflowed by 21 on a small phone. The English suite tested both screens
for overflow and passed.

When it does overflow, the fix is the layout, not the translation.
Choosing shorter Kiswahili to fit a widget is how an interface ends up
reading like a telegram:

* the dashboard header moved its actions to their own line, giving the
  greeting the full width;
* the income/expense toggle scales down rather than ellipsising, so
  "Matumizi" stays a word rather than "Matumi…";
* "Mark all read" became "Soma zote" — shorter in *both* languages, and
  better English for a top-bar action.

---

## 8. What is deliberately not translated

| | Why |
|---|---|
| "Kiswahili", "English" | a language is named in itself, which is how a speaker finds their own in a list they cannot otherwise read |
| Currency codes and symbols | TZS is TZS |
| A goal's name | the user's own words |
| `lib/showcase/` | a design-system gallery for developers, not a user screen |
| Android channel ids | Android keys a channel on its id |
| `ApiFailure.toString()` | that is what a log wants; `apiMessage()` is what a person wants |
| A refusal's field key | a form attaches the message to a control by name |
| Command and option names | `lifepilot add`, `--month`: an interface contract, see §9 |
| Category ids, column keys, currency codes | the same — a *heading* is prose, a *key* is not |
| SQL, log lines, Android channel ids | nobody reads these as prose |

This table used to carry a row reading "The CLI and the web dashboard —
English-only interfaces, for one developer on one machine". That was a
decision about the developer rather than about the product: a Tanzanian
running the CLI on their own laptop is the normal case, not the exotic
one. §9 is what replaced it.

---

## 9. The CLI and the web dashboard

### Where each gets its language

**The CLI**, in order: `--language` (or `-L`), then
`$LIFEPILOT_LANGUAGE`, then `LC_ALL` / `LC_MESSAGES` / `LANG` /
`LANGUAGE`, then English. The environment variable is where a
preference lives, because a shell already has somewhere to keep one —
the alternative, a row in the database, would mean `lifepilot init`
could not print its own output in the right language, since the setting
would live inside the thing it was about to create.

The locale is read because being asked your language by software that
could have looked is a small insult. It is read *last* because a
machine's locale is a weaker signal than a flag someone just typed.

**The dashboard**, in order: `?lang=`, then `Accept-Language`, then
English. The query parameter wins because it is a choice someone just
made — the switch in the page header — while a browser setting was
configured once, possibly years ago, in a different program. The header
is parsed exactly as `api/language.py` parses it, `sw-TZ` and weighted
lists included, because a browser and a phone are entitled to the same
answer.

The switch keeps your place: it carries the month or the year in its
link, so changing language does not send you back to the newest month.

### What stays English in both

Everything you *type*. `lifepilot add`, `--month`, `--from`,
`?month=2026-11`, `--category food`. A command name is an interface
contract in the same way a JSON field name is: a script that worked
yesterday has to work today, and a flag that changed with a locale
would make every example in every README wrong for half its readers.

The line runs between prose and keys, and it runs through the middle of
a table: the *heading* `KUNDI` is translated, the *value* `food` is the
stored id, because `--category food` has to keep finding it.

### Where it stops

`argparse` words its own grammar through `gettext`: `usage:`, the
section titles, and what it writes when an argument is missing or
unparseable. Translating those means shipping a compiled `.mo`, which
is the one thing this design exists to avoid.

What `cli.py` can reach, it does — the two section titles are plain
attributes, and `Parser.error` words its own prefix:

```
usage: lifepilot [-h] [--db DB] [-L {en,sw}]
                 {init,add,import,list,...} ...

Fuatilia fedha zako binafsi kwa kutumia mstari wa amri.

hoja za mpangilio:
    init                tengeneza hifadhidata
    add                 hifadhi muamala mmoja

machaguo:
  -h, --help            onyesha msaada huu na utoke
```

`usage:` is English, in both languages. That is the whole of what is
left, and it is said here rather than left to be discovered.

### The three labels JavaScript swaps in

`app.js` changes a button's text after a click — "Table" to "Hide
table", "Dark" to "Light". A script cannot import a Python catalogue,
and a second copy of those strings in JavaScript is a second copy that
drifts, so the page carries them as attributes on the buttons that use
them (`data-label-hide`, `data-label-light`) and the script reads them
back. The English fallbacks in `app.js` are only for a page rendered by
an older build.
