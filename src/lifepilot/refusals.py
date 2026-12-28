"""Every sentence the server says no with, in both languages.

## Why a refusal is a code and not a sentence

A refusal is decided in one place and read in another. `savings.py`
knows that a target date in the past cannot become a goal; it does not
know who is reading, or in which language, and it must not have to —
Architecture Rule 3 keeps this layer free of anything resembling a
request.

So a refusal carries a *code* and the *parts* of its reason, and the
words are written here. It is the same move Phase 19 made for
notifications (`docs/NOTIFICATIONS.md` §5): the engine states the
shape, the reader's language decides the words. A notice is written
once and read later; a refusal is decided deep and read at the edge.
Neither can afford to have the sentence baked in at the point it is
raised.

## Why the Kiswahili lives here and not in the app

The app cannot word these. It would have to know every rule the engine
enforces — which currencies are supported, how far ahead a goal may
sit, what counts as a spending category — and the moment it did, there
would be two copies of each rule and one of them would be wrong. That
is Architecture Rule 1 in the shape it actually bites.

The mechanism — the two language codes, the part tables, and `render`
— is `wording.py`, shared with `phrases.py`, which does the same job
for the CLI and the web dashboard. This module is the catalogue and the
exception, and nothing else.

## What this does not do

It does not touch money. An amount reaching a message is already a
formatted figure or a raw integer the user sent back to them, and
nothing here converts, rounds or re-scales anything.
"""

from __future__ import annotations

from .wording import (
    CATEGORY_NAMES,
    ENGLISH,
    LANGUAGES,
    SIDES,
    SWAHILI,
    WHENS,
    WORDED_PARTS,
    render,
    spoken,
)

#: Re-exported so `from lifepilot import refusals` keeps reading as one
#: place. The tables themselves live in `wording.py`, because the CLI
#: and the dashboard word the same categories and the same two sides.
__all__ = [
    "CATALOGUE",
    "CATEGORY_NAMES",
    "ENGLISH",
    "LANGUAGES",
    "Refused",
    "SIDES",
    "SWAHILI",
    "WHENS",
    "WORDED_PARTS",
    "spoken",
    "written",
]

CATALOGUE: dict[str, dict[str, str]] = {
    # -- shared ---------------------------------------------------------
    "currency.unsupported": {
        ENGLISH: "Unsupported currency: {code}.",
        SWAHILI: "Sarafu hii haitumiki: {code}.",
    },
    "date.format": {
        ENGLISH: "A date looks like {example}.",
        SWAHILI: "Tarehe inaonekana kama {example}.",
    },
    "month.format": {
        ENGLISH: "A month looks like 2026-11.",
        SWAHILI: "Mwezi unaonekana kama 2026-11.",
    },
    "amount.required": {
        ENGLISH: "An amount is required.",
        SWAHILI: "Kiasi kinahitajika.",
    },
    "amount.not_whole": {
        ENGLISH: "An amount must be a whole number of minor units.",
        SWAHILI: "Kiasi ni lazima liwe namba kamili ya vipimo vidogo.",
    },
    "amount.not_number": {
        ENGLISH: "An amount must be a number.",
        SWAHILI: "Kiasi ni lazima liwe namba.",
    },
    "amount.not_positive": {
        ENGLISH: "Enter an amount greater than zero.",
        SWAHILI: "Weka kiasi kinachozidi sifuri.",
    },
    "amount.too_large": {
        ENGLISH: "That amount looks too large — check the figure.",
        SWAHILI: "Kiasi hiki kinaonekana kikubwa mno — angalia tarakimu.",
    },
    "nothing_to_change": {
        ENGLISH: "Nothing to change.",
        SWAHILI: "Hakuna kinachobadilika.",
    },
    "status.unknown": {
        ENGLISH: "Unknown status: {status}.",
        SWAHILI: "Hali hii haijulikani: {status}.",
    },
    "not_found": {
        ENGLISH: "Not found.",
        SWAHILI: "Haijapatikana.",
    },
    "server_error": {
        ENGLISH: "Something went wrong on the server.",
        SWAHILI: "Hitilafu imetokea kwenye seva.",
    },
    # -- reading a value that was typed ---------------------------------
    #
    # Raised by the most primitive modules - `money`, `models`,
    # `reports`, `importers` - and surfaced by the CLI, which prints
    # `str(exception)`. The API never shows these: it wraps them in a
    # field-keyed refusal of its own first.
    "parse.amount.empty": {
        ENGLISH: "empty amount",
        SWAHILI: "kiasi hakipo",
    },
    "parse.amount.invalid": {
        ENGLISH: "not a valid amount: {value}",
        SWAHILI: "hiki si kiasi sahihi: {value}",
    },
    "parse.date.invalid": {
        ENGLISH: "unrecognized date: {value}",
        SWAHILI: "tarehe hii haijulikani: {value}",
    },
    "parse.month.invalid": {
        ENGLISH: "expected a month as YYYY-MM, got {value}",
        SWAHILI: "ilitarajiwa mwezi kwa muundo YYYY-MM, ikapatikana {value}",
    },
    "parse.year.out_of_range": {
        ENGLISH: "year out of range: {year}",
        SWAHILI: "mwaka uko nje ya kipimo: {year}",
    },
    "parse.csv.missing_columns": {
        ENGLISH: (
            "could not find column(s) {columns} in {headers}. Pass "
            "--date-column/--description-column/--amount-column to say "
            "which to use."
        ),
        SWAHILI: (
            "safu {columns} hazikupatikana katika {headers}. Tumia "
            "--date-column/--description-column/--amount-column kueleza "
            "zipi zitumike."
        ),
    },
    "parse.csv.both_sides": {
        ENGLISH: "row has both a debit and a credit amount",
        SWAHILI: "safu hii ina kiasi cha debit na cha credit",
    },
    "parse.csv.no_amount": {
        ENGLISH: "row has no amount",
        SWAHILI: "safu hii haina kiasi",
    },
    # -- transactions ---------------------------------------------------
    "transaction.type.invalid": {
        ENGLISH: 'Type must be "income" or "expense".',
        SWAHILI: 'Aina ni lazima iwe "income" au "expense".',
    },
    "transaction.amount.not_whole": {
        ENGLISH: "Amount must be a whole number of minor units.",
        SWAHILI: "Kiasi ni lazima kiwe namba kamili ya vipimo vidogo.",
    },
    "transaction.amount.not_positive": {
        ENGLISH: "Amount must be greater than zero.",
        SWAHILI: "Kiasi ni lazima kizidi sifuri.",
    },
    # One per side of the ledger rather than one with a `{kind}` part.
    # The part would have to carry its own article — the old wording
    # read "is not a expense category" — and a sentence that needs
    # grammar assembled from pieces is a sentence that will be assembled
    # wrongly in some language.
    "transaction.category.not_expense": {
        ENGLISH: "{category} is not an expense category.",
        SWAHILI: "{category} si kundi la matumizi.",
    },
    "transaction.category.not_income": {
        ENGLISH: "{category} is not an income category.",
        SWAHILI: "{category} si kundi la mapato.",
    },
    "transaction.payment_method.invalid": {
        ENGLISH: "That is not a way of paying this app knows about.",
        SWAHILI: "Hiyo si njia ya kulipa ambayo programu hii inaifahamu.",
    },
    "transaction.store_failed": {
        ENGLISH: "The transaction could not be stored.",
        SWAHILI: "Muamala huu haukuweza kuhifadhiwa.",
    },
    # -- budgets --------------------------------------------------------
    "budget.type.invalid": {
        ENGLISH: 'Type must be "overall" or "category".',
        SWAHILI: 'Aina ni lazima iwe "overall" au "category".',
    },
    "budget.type.unknown": {
        ENGLISH: "Unknown budget type: {kind}.",
        SWAHILI: "Aina hii ya bajeti haijulikani: {kind}.",
    },
    "budget.amount.required": {
        ENGLISH: "A budget amount is required.",
        SWAHILI: "Kiasi cha bajeti kinahitajika.",
    },
    "budget.amount.not_positive": {
        ENGLISH: "A budget has to be more than zero to mean anything.",
        SWAHILI: "Bajeti inapaswa kuzidi sifuri ili iwe na maana.",
    },
    "budget.category.not_for_overall": {
        ENGLISH: "An overall budget covers every category, so it takes none.",
        SWAHILI: (
            "Bajeti ya jumla inahusu makundi yote, kwa hiyo haichagui kundi."
        ),
    },
    "budget.category.unknown": {
        ENGLISH: "{category} is not a spending category.",
        SWAHILI: "{category} si kundi la matumizi.",
    },
    "budget.month.unknown": {
        ENGLISH: "{number} is not a month.",
        SWAHILI: "{number} si mwezi.",
    },
    "budget.year.unsupported": {
        ENGLISH: "{year} is not a year this holds budgets for.",
        SWAHILI: "{year} si mwaka ambao bajeti zake zinatunzwa hapa.",
    },
    "budget.duplicate.overall": {
        ENGLISH: (
            "There is already an overall budget for {where}. Edit that one "
            "instead."
        ),
        SWAHILI: (
            "Tayari kuna bajeti ya jumla kwa {where}. Hariri ile badala ya "
            "kuweka nyingine."
        ),
    },
    "budget.duplicate.category": {
        ENGLISH: (
            "There is already a {category_label} budget for {where}. Edit "
            "that one instead."
        ),
        SWAHILI: (
            "Tayari kuna bajeti ya {category_label} kwa {where}. Hariri ile "
            "badala ya kuweka nyingine."
        ),
    },
    # -- savings goals --------------------------------------------------
    "goal.name.required": {
        ENGLISH: "Give this goal a name.",
        SWAHILI: "Lipe lengo hili jina.",
    },
    "goal.name.too_long": {
        ENGLISH: "Keep the name under {limit} characters.",
        SWAHILI: "Weka jina chini ya herufi {limit}.",
    },
    "goal.name.taken": {
        ENGLISH: (
            'You already have a goal called "{name}". Open that one, or pick '
            "another name."
        ),
        SWAHILI: (
            'Una lengo linaloitwa "{name}" tayari. Fungua lile, au chagua jina '
            "lingine."
        ),
    },
    "goal.missing": {
        ENGLISH: "That goal no longer exists.",
        SWAHILI: "Lengo hilo halipo tena.",
    },
    "goal.opening.over_target": {
        ENGLISH: "That is more than the target.",
        SWAHILI: "Hicho ni zaidi ya lengo lenyewe.",
    },
    "goal.movement.nothing_held": {
        ENGLISH: "There is nothing in this goal to take out.",
        SWAHILI: "Hakuna kitu katika lengo hili cha kutoa.",
    },
    "goal.movement.over_held": {
        ENGLISH: "That is more than this goal holds.",
        SWAHILI: "Hicho ni zaidi ya kilichopo katika lengo hili.",
    },
    "goal.target.required": {
        ENGLISH: "A target amount is required.",
        SWAHILI: "Kiasi cha lengo kinahitajika.",
    },
    "goal.icon.unknown": {
        ENGLISH: "{icon} is not one of the pictures on offer.",
        SWAHILI: "{icon} si moja ya picha zinazopatikana.",
    },
    "goal.note.too_long": {
        ENGLISH: "Keep it under {limit} characters.",
        SWAHILI: "Weka chini ya herufi {limit}.",
    },
    "goal.target_date.past": {
        ENGLISH: "Choose a date in the future.",
        SWAHILI: "Chagua tarehe ya baadaye.",
    },
    "goal.target_date.too_far": {
        ENGLISH: "That is further ahead than this app plans for.",
        SWAHILI: "Hiyo ni mbali kuliko app hii inapanga.",
    },
    "goal.date.not_past": {
        ENGLISH: "Choose today or a past date.",
        SWAHILI: "Chagua leo au tarehe iliyopita.",
    },
    "goal.movement.invalid": {
        ENGLISH: 'A movement is a "contribution" or a "withdrawal".',
        SWAHILI: 'Muamala ni "contribution" au "withdrawal".',
    },
    "goal.movement.unknown": {
        ENGLISH: "Unknown movement type: {kind}.",
        SWAHILI: "Aina hii ya muamala haijulikani: {kind}.",
    },
    "transaction.status.invalid": {
        ENGLISH: 'A transaction is either "confirmed" or "scheduled".',
        SWAHILI: 'Muamala ni "confirmed" au "scheduled".',
    },
    # -- an account's own categories ------------------------------------
    #
    # Release 2 Phase E2. `duplicate` deliberately does not distinguish a
    # clash with one of this account's own from a clash with a system
    # category: from where the user is standing, "you already have a
    # category called Food" is the same sentence and the same fix either
    # way, and a second code would only let the app say which of the
    # product's internals it was.
    "category.custom.unreadable": {
        ENGLISH: "Give the category a name with letters or numbers in it.",
        SWAHILI: "Lipe kundi jina lenye herufi au namba.",
    },
    "category.custom.too_long": {
        ENGLISH: "A category name can be up to {limit} characters.",
        SWAHILI: "Jina la kundi linaweza kuwa na herufi {limit} kwa juu.",
    },
    "category.custom.duplicate": {
        ENGLISH: "You already have a category called {label}.",
        SWAHILI: "Una kundi linaloitwa {label} tayari.",
    },
    "category.custom.limit": {
        ENGLISH: "You can have up to {limit} categories of your own on each side.",
        SWAHILI: "Unaweza kuwa na makundi yako {limit} kwa juu kwa kila upande.",
    },
    "category.custom.in_use": {
        ENGLISH: (
            "{count} of your records are filed under {label}. Choose where "
            "to move them, then delete it."
        ),
        SWAHILI: (
            "Kumbukumbu {count} zako zimewekwa kwenye {label}. Chagua "
            "zihamie wapi, kisha lifute."
        ),
    },
    # -- repeating income and expenses ----------------------------------
    #
    # Release 2 Phase A. Four of these name no value on purpose: the value
    # would be an id like "monthly", and an English id in the middle of a
    # Kiswahili sentence is the thing this whole module exists to prevent.
    # `budget.type.invalid` set that precedent -- list the ids in quotes,
    # identically in both languages, and the sentence around them
    # translates cleanly.
    # -- a financial position: accounts, assets, liabilities, the ledger --
    #
    # Release 2 Phase I. The four record types share one refusal class and
    # therefore one block of wording, because they refuse for the same
    # kinds of reason and the code says which record it was about.
    #
    # The four `ledger.*` codes are the ones a user should never see. They
    # are raised when an entry would not balance, which is a defect in
    # whatever built it rather than something somebody typed -- but they
    # are worded anyway, in both languages, because the alternative is a
    # 500 and the rule is that every refusal reaches the edge as a
    # sentence.
    "position.name.required": {
        ENGLISH: "Give this a name you will recognise.",
        SWAHILI: "Kipe hiki jina utakalolitambua.",
    },
    "position.name.too_long": {
        ENGLISH: "A name can be up to {limit} characters.",
        SWAHILI: "Jina linaweza kuwa na herufi {limit} kwa juu.",
    },
    "position.text.too_long": {
        ENGLISH: "That is longer than the {limit} characters this field holds.",
        SWAHILI: "Hayo ni marefu kuliko herufi {limit} ambazo sehemu hii inachukua.",
    },
    "position.account.type_unknown": {
        ENGLISH: (
            'An account is one of "cash", "bank", "mobile_money", '
            '"savings", "investment" or "other".'
        ),
        SWAHILI: (
            'Akaunti ni mojawapo ya "cash", "bank", "mobile_money", '
            '"savings", "investment" au "other".'
        ),
    },
    "position.asset.category_unknown": {
        ENGLISH: "That is not a kind of asset this can be filed under.",
        SWAHILI: "Hiyo si aina ya mali ambayo hii inaweza kuwekwa chini yake.",
    },
    "position.liability.category_unknown": {
        ENGLISH: "That is not a kind of debt this can be filed under.",
        SWAHILI: "Hiyo si aina ya deni ambalo hili linaweza kuwekwa chini yake.",
    },
    "position.rate.negative": {
        ENGLISH: "An interest rate cannot be less than zero.",
        SWAHILI: "Kiwango cha riba hakiwezi kuwa chini ya sifuri.",
    },
    "position.rate.too_high": {
        ENGLISH: "An interest rate can be up to {limit} basis points.",
        SWAHILI: "Kiwango cha riba kinaweza kufika pointi msingi {limit}.",
    },
    "position.date.required": {
        ENGLISH: "An effective date is required.",
        SWAHILI: "Tarehe ya kuanza kutumika inahitajika.",
    },
    "position.date.too_old": {
        ENGLISH: "An effective date can be at most {limit} years in the past.",
        SWAHILI: "Tarehe ya kuanza kutumika inaweza kuwa nyuma kwa miaka {limit}.",
    },
    "position.date.in_future": {
        ENGLISH: "An effective date cannot be in the future.",
        SWAHILI: "Tarehe ya kuanza kutumika haiwezi kuwa ya baadaye.",
    },
    "position.acquired.after_valued": {
        ENGLISH: "This was valued before the date it was acquired.",
        SWAHILI: "Hii ilithaminiwa kabla ya tarehe ilipopatikana.",
    },
    "position.amount.not_a_number": {
        ENGLISH: "That amount is not a number.",
        SWAHILI: "Kiasi hicho si namba.",
    },
    "position.amount.negative": {
        ENGLISH: "That amount cannot be less than zero.",
        SWAHILI: "Kiasi hicho hakiwezi kuwa chini ya sifuri.",
    },
    # Release 2 Phase L, §10. An exchange of nothing is not an exchange,
    # and zero would post two empty entries that balance and say nothing.
    "position.amount.not_positive": {
        ENGLISH: "An amount has to be greater than zero.",
        SWAHILI: "Kiasi kinapaswa kuwa zaidi ya sifuri.",
    },
    "position.unknown": {
        ENGLISH: "That record is not one of yours.",
        SWAHILI: "Rekodi hiyo si yako.",
    },
    "position.currency.mixed": {
        ENGLISH: (
            "An entry has to be in one currency. "
            "This one mixes {first} and {second}."
        ),
        SWAHILI: (
            "Ingizo linapaswa kuwa katika sarafu moja. "
            "Hili linachanganya {first} na {second}."
        ),
    },
    "position.opening.already_set": {
        ENGLISH: (
            "This already has an opening balance. "
            "Correct it with an adjustment so the change is recorded."
        ),
        SWAHILI: (
            "Hii tayari ina salio la kuanzia. "
            "Lirekebishe kwa marekebisho ili mabadiliko yarekodiwe."
        ),
    },
    "position.entry.already_reversed": {
        ENGLISH: "That entry has already been reversed.",
        SWAHILI: "Ingizo hilo tayari limetenguliwa.",
    },
    "position.entry.not_reversible": {
        ENGLISH: "A reversal cannot itself be reversed.",
        SWAHILI: "Utenguzi hauwezi kutenguliwa wenyewe.",
    },
    # --- Release 2 Phase J: posting a transaction to the ledger ---------
    "position.counterpart.unknown": {
        ENGLISH: "That is not something a transaction can be recorded against.",
        SWAHILI: "Hilo si kitu ambacho muamala unaweza kurekodiwa dhidi yake.",
    },
    "position.account.required": {
        ENGLISH: "Say which account this money moved through.",
        SWAHILI: "Taja akaunti ambayo fedha hizi zilipitia.",
    },
    "position.account.same": {
        ENGLISH: "A transfer has to be between two different accounts.",
        SWAHILI: "Uhamisho unapaswa kuwa kati ya akaunti mbili tofauti.",
    },
    # Release 2 Phase L, §10. Two accounts in one currency is a
    # **transfer**, which this product already records and which needs no
    # rate and no clearing account. Routing it through an exchange would
    # post two entries where one is right and leave a rate on a thing that
    # had none.
    "position.exchange.same_currency": {
        ENGLISH: (
            "Both accounts are in the same currency. Record a transfer "
            "instead."
        ),
        SWAHILI: (
            "Akaunti zote mbili ziko katika sarafu moja. Rekodi uhamisho "
            "badala yake."
        ),
    },
    "position.account.currency": {
        ENGLISH: (
            "This account is in {first} and the amount is in {second}. "
            "Record it in the account's own currency."
        ),
        SWAHILI: (
            "Akaunti hii iko katika {first} na kiasi kiko katika {second}. "
            "Kirekodi katika sarafu ya akaunti yenyewe."
        ),
    },
    "position.interest.unaccounted": {
        ENGLISH: "Interest needs an expense category to be recorded against.",
        SWAHILI: "Riba inahitaji kundi la matumizi ili irekodiwe.",
    },
    "position.interest.over_payment": {
        ENGLISH: "The interest is more than the whole payment.",
        SWAHILI: "Riba ni kubwa kuliko malipo yote.",
    },
    "position.disposal.unaccounted": {
        ENGLISH: "A sale above or below the recorded value needs somewhere to record the difference.",
        SWAHILI: "Mauzo juu au chini ya thamani iliyorekodiwa yanahitaji mahali pa kurekodi tofauti.",
    },
    "position.as_of.in_future": {
        ENGLISH: "A position can only be read for a date that has happened.",
        SWAHILI: "Hali ya kifedha inaweza kusomwa kwa tarehe iliyotokea tu.",
    },
    # --- Release 2 Phase K: financial statements ------------------------
    "period.date.invalid": {
        ENGLISH: "That date is not one this understands. Use YYYY-MM-DD.",
        SWAHILI: "Tarehe hiyo haieleweki. Tumia YYYY-MM-DD.",
    },
    "statement.kind.unknown": {
        ENGLISH: "That is not a kind of statement this can keep.",
        SWAHILI: "Hiyo si aina ya taarifa inayoweza kuhifadhiwa.",
    },
    "statement.disclosure.unknown": {
        ENGLISH: "That is not something a statement can disclose.",
        SWAHILI: "Hilo si jambo ambalo taarifa inaweza kulitangaza.",
    },
    "statement.export.unavailable": {
        ENGLISH: (
            "This server cannot write {code} files. "
            "The figures are fine; the writer is not installed."
        ),
        SWAHILI: (
            "Seva hii haiwezi kuandika faili za {code}. "
            "Takwimu ziko sawa; kiandishi hakijasakinishwa."
        ),
    },
    "statement.format.unknown": {
        ENGLISH: "{code} is not a format a statement can be exported as.",
        SWAHILI: "{code} si muundo ambao taarifa inaweza kuhamishiwa.",
    },
    "statement.period.unsuitable": {
        ENGLISH: (
            "A statement covers a month or longer. "
            "Choose a month, a quarter, a half year, a year or a range."
        ),
        SWAHILI: (
            "Taarifa inahusu mwezi au zaidi. "
            "Chagua mwezi, robo mwaka, nusu mwaka, mwaka au kipindi."
        ),
    },
    "rate.not_positive": {
        ENGLISH: "An exchange rate has to be greater than zero.",
        SWAHILI: "Kiwango cha ubadilishaji kinapaswa kuwa zaidi ya sifuri.",
    },
    "rate.same_currency": {
        ENGLISH: "A currency does not need a rate against itself.",
        SWAHILI: "Sarafu haihitaji kiwango dhidi yake yenyewe.",
    },
    # Release 2 Phase L, §5. Nothing fetched a rate, which is not the same
    # as a rate being wrong: the way forward is to type one, and the
    # sentence says so rather than leaving somebody to guess.
    "rate.fetch.unavailable": {
        ENGLISH: (
            "This server cannot look up a rate for {pair}. "
            "Record one yourself and it will be used."
        ),
        SWAHILI: (
            "Seva hii haiwezi kutafuta kiwango cha {pair}. "
            "Rekodi kimoja mwenyewe na kitatumika."
        ),
    },
    "rate.provider.unknown": {
        ENGLISH: (
            "This server is configured to fetch rates from something it "
            "does not have ({code})."
        ),
        SWAHILI: (
            "Seva hii imewekwa kuchukua viwango kutoka kitu isichokuwa "
            "nacho ({code})."
        ),
    },
    "ledger.entry.empty": {
        ENGLISH: "There is nothing to post.",
        SWAHILI: "Hakuna cha kuingiza.",
    },
    "ledger.entry.unbalanced": {
        ENGLISH: (
            "That entry does not balance: {debits} on one side "
            "and {credits} on the other."
        ),
        SWAHILI: (
            "Ingizo hilo halilingani: {debits} upande mmoja "
            "na {credits} upande mwingine."
        ),
    },
    "ledger.line.one_sided": {
        ENGLISH: "Each line of an entry carries one figure, on one side.",
        SWAHILI: "Kila mstari wa ingizo unabeba kiasi kimoja, upande mmoja.",
    },
    "ledger.line.negative": {
        ENGLISH: "A figure in an entry cannot be less than zero.",
        SWAHILI: "Kiasi katika ingizo hakiwezi kuwa chini ya sifuri.",
    },
    "ledger.opening.zero": {
        ENGLISH: "An opening balance of zero records nothing.",
        SWAHILI: "Salio la kuanzia la sifuri halirekodi chochote.",
    },
    "recurring.kind.invalid": {
        ENGLISH: "A repeating entry is either income or an expense.",
        SWAHILI: "Kipengele kinachojirudia ni mapato au matumizi.",
    },
    "recurring.name.required": {
        ENGLISH: "Give this repeating entry a name.",
        SWAHILI: "Kipe kipengele hiki kinachojirudia jina.",
    },
    "recurring.name.too_long": {
        ENGLISH: "A name can be up to {limit} characters.",
        SWAHILI: "Jina linaweza kuwa na herufi {limit} kwa juu.",
    },
    "recurring.category.unknown": {
        ENGLISH: "{category} is not a category this can be filed under.",
        SWAHILI: "{category} si kundi ambalo hiki kinaweza kuwekwa.",
    },
    "recurring.amount.required": {
        ENGLISH: "An expected amount is required.",
        SWAHILI: "Kiasi kinachotarajiwa kinahitajika.",
    },
    "recurring.amount.not_positive": {
        ENGLISH: "An expected amount has to be more than zero.",
        SWAHILI: "Kiasi kinachotarajiwa kinapaswa kuzidi sifuri.",
    },
    "recurring.frequency.unknown": {
        ENGLISH: (
            'Repeat must be one of "daily", "weekly", "monthly", '
            '"quarterly", "annually" or "custom".'
        ),
        SWAHILI: (
            'Marudio ni lazima yawe "daily", "weekly", "monthly", '
            '"quarterly", "annually" au "custom".'
        ),
    },
    "recurring.status.unknown": {
        ENGLISH: 'State must be "active", "paused" or "cancelled".',
        SWAHILI: 'Hali ni lazima iwe "active", "paused" au "cancelled".',
    },
    "recurring.start.required": {
        ENGLISH: "A start date is required.",
        SWAHILI: "Tarehe ya kuanza inahitajika.",
    },
    "recurring.start.too_old": {
        ENGLISH: "A start date can be at most {limit} days in the past.",
        SWAHILI: "Tarehe ya kuanza inaweza kuwa nyuma kwa siku {limit} kwa juu.",
    },
    "recurring.window.backwards": {
        ENGLISH: "The end date comes before the start date.",
        SWAHILI: "Tarehe ya kumaliza inatangulia tarehe ya kuanza.",
    },
    "recurring.window.empty": {
        ENGLISH: "Nothing would ever fall due between those two dates.",
        SWAHILI: "Hakuna kitu ambacho kingewahi kufika kati ya tarehe hizo mbili.",
    },
    "recurring.schedule.cancelled": {
        ENGLISH: (
            "This repeating entry was cancelled. Create a new one to start "
            "it again."
        ),
        SWAHILI: (
            "Kipengele hiki kinachojirudia kilisitishwa. Tengeneza kipya ili "
            "kuanza tena."
        ),
    },
    "recurring.interval.required": {
        ENGLISH: "A custom repeat needs the number of days between occurrences.",
        SWAHILI: "Marudio maalum yanahitaji idadi ya siku kati ya matukio.",
    },
    "recurring.interval.custom_only": {
        ENGLISH: 'A gap in days belongs to a "custom" repeat and to no other.',
        SWAHILI: 'Pengo la siku ni la marudio ya "custom" pekee.',
    },
    "recurring.interval.out_of_range": {
        ENGLISH: "The gap can be from 1 to {limit} days.",
        SWAHILI: "Pengo linaweza kuwa kutoka siku 1 hadi {limit}.",
    },
    "recurring.day_of_month.monthly_only": {
        ENGLISH: (
            "A day of the month applies to a monthly, quarterly or annual "
            "repeat."
        ),
        SWAHILI: (
            "Siku ya mwezi inahusu marudio ya kila mwezi, robo mwaka au "
            "mwaka."
        ),
    },
    "recurring.day_of_month.invalid": {
        ENGLISH: "A day of the month is from 1 to 31.",
        SWAHILI: "Siku ya mwezi ni kutoka 1 hadi 31.",
    },
    "recurring.day_of_week.weekly_only": {
        ENGLISH: "A day of the week applies to a weekly repeat.",
        SWAHILI: "Siku ya wiki inahusu marudio ya kila wiki.",
    },
    "recurring.day_of_week.invalid": {
        ENGLISH: "A day of the week is from 1 (Monday) to 7 (Sunday).",
        SWAHILI: "Siku ya wiki ni kutoka 1 (Jumatatu) hadi 7 (Jumapili).",
    },
    "recurring.month_of_year.annually_only": {
        ENGLISH: "A month of the year applies to an annual repeat.",
        SWAHILI: "Mwezi wa mwaka unahusu marudio ya kila mwaka.",
    },
    "recurring.month_of_year.invalid": {
        ENGLISH: "A month of the year is from 1 to 12.",
        SWAHILI: "Mwezi wa mwaka ni kutoka 1 hadi 12.",
    },

    # -- periods and comparison -----------------------------------------
    "period.unknown": {
        ENGLISH: "Unknown period: {kind}.",
        SWAHILI: "Kipindi hiki hakijulikani: {kind}.",
    },
    "period.unknown_with_options": {
        ENGLISH: "Unknown period: {kind}. Try one of: {options}.",
        SWAHILI: "Kipindi hiki hakijulikani: {kind}. Jaribu moja ya: {options}.",
    },
    "period.custom.incomplete": {
        ENGLISH: "A custom period needs both a start and an end.",
        SWAHILI: "Kipindi maalum kinahitaji mwanzo na mwisho.",
    },
    "period.range.backwards": {
        ENGLISH: "The end of the range is before its start.",
        SWAHILI: "Mwisho wa kipindi uko kabla ya mwanzo wake.",
    },
    "period.range.too_long": {
        ENGLISH: "A range cannot be longer than {days} days.",
        SWAHILI: "Kipindi hakiwezi kuzidi siku {days}.",
    },
    "period.compare.incomplete": {
        ENGLISH: "Comparing needs two dates, one in each window.",
        SWAHILI: "Kulinganisha kunahitaji tarehe mbili, moja kwa kila kipindi.",
    },
    "period.compare.unsupported": {
        ENGLISH: "Cannot compare by {kind}.",
        SWAHILI: "Haiwezi kulinganisha kwa {kind}.",
    },
    # -- the assistant --------------------------------------------------
    "question.blank": {
        ENGLISH: "Ask me something about your money.",
        SWAHILI: "Niulize kitu kuhusu fedha zako.",
    },
    "question.too_long": {
        ENGLISH: "That is longer than a question. Keep it under {limit} characters.",
        SWAHILI: "Hilo ni refu kuliko swali. Weka chini ya herufi {limit}.",
    },
    "conversation.unknown": {
        ENGLISH: "That is not a conversation.",
        SWAHILI: "Hayo si mazungumzo.",
    },
    "assistant.unavailable": {
        ENGLISH: (
            "I couldn't analyse your finances just now. "
            "Please try again in a moment."
        ),
        SWAHILI: (
            "Sikuweza kuchambua fedha zako kwa sasa. "
            "Tafadhali jaribu tena baada ya muda mfupi."
        ),
    },
    # -- what a provider cannot do right now -----------------------------
    #
    # 503, not 500: nothing is broken, the server simply cannot do this
    # one thing, and the screen should offer the form rather than a
    # retry loop.
    "assistant.unconfigured": {
        ENGLISH: "The assistant is not configured on this server.",
        SWAHILI: "Msaidizi hajawekwa kwenye seva hii.",
    },
    "assistant.unverified": {
        ENGLISH: (
            "I could not verify those figures, so I would rather not guess. "
            "Please ask again."
        ),
        SWAHILI: (
            "Sikuweza kuthibitisha tarakimu hizo, kwa hiyo sipendi kubahatisha. "
            "Tafadhali uliza tena."
        ),
    },
    "voice.unreadable": {
        ENGLISH: (
            "We couldn't read that just now. Please try again, or enter the "
            "transaction yourself."
        ),
        SWAHILI: (
            "Hatukuweza kusoma hilo kwa sasa. Tafadhali jaribu tena, au weka "
            "muamala mwenyewe."
        ),
    },
    "voice.unconfigured": {
        ENGLISH: (
            "Voice extraction is not configured on this server. You can "
            "still enter the transaction yourself."
        ),
        SWAHILI: (
            "Usomaji wa sauti haujawekwa kwenye seva hii. Bado unaweza kuweka "
            "muamala mwenyewe."
        ),
    },
    # -- voice ----------------------------------------------------------
    "transcription.blank": {
        ENGLISH: "There is nothing here to read.",
        SWAHILI: "Hakuna kitu hapa cha kusoma.",
    },
    "transcription.required": {
        ENGLISH: "Send the text that was spoken.",
        SWAHILI: "Tuma maandishi ya kile kilichosemwa.",
    },
    "transcription.too_long": {
        ENGLISH: (
            "That is longer than one transaction. Keep it under {limit} characters."
        ),
        SWAHILI: (
            "Hilo ni refu kuliko muamala mmoja. Weka chini ya herufi {limit}."
        ),
    },
    "voice.language.unsupported": {
        ENGLISH: "This reads English and Kiswahili. {raw} is not one of them.",
        SWAHILI: "Hii inasoma Kiingereza na Kiswahili. {raw} si mojawapo.",
    },
    "voice.ask.type": {
        ENGLISH: (
            "We couldn't tell whether that was money in or money out. "
            "Please choose."
        ),
        SWAHILI: (
            "Hatukuweza kujua kama hizo zilikuwa fedha zilizoingia au "
            "zilizotoka. Tafadhali chagua."
        ),
    },
    "voice.ask.amount": {
        ENGLISH: "We couldn't confidently identify the amount. Please enter it.",
        SWAHILI: "Hatukuweza kubaini kiasi kwa uhakika. Tafadhali kiweke.",
    },
    "voice.ask.category": {
        ENGLISH: "We couldn't work out a category for this. Please choose one.",
        SWAHILI: "Hatukuweza kupata kundi la hili. Tafadhali chagua moja.",
    },
    "voice.ask.date": {
        ENGLISH: "We couldn't tell which day you meant. Please check the date.",
        SWAHILI: "Hatukuweza kujua siku uliyokusudia. Tafadhali angalia tarehe.",
    },
    "voice.ask.currency": {
        ENGLISH: "Please check which currency you meant.",
        SWAHILI: "Tafadhali angalia sarafu uliyokusudia.",
    },
    "voice.currency.ambiguous": {
        ENGLISH: (
            "More than one currency was mentioned. Please check which one "
            "you meant."
        ),
        SWAHILI: (
            "Sarafu zaidi ya moja zilitajwa. Tafadhali angalia uliyokusudia."
        ),
    },
    "voice.transfer.direction": {
        ENGLISH: (
            "That sounds like a transfer between your own accounts. "
            "Please confirm whether it was money in or money out."
        ),
        SWAHILI: (
            "Hilo linaonekana ni uhamisho kati ya akaunti zako mwenyewe. "
            "Tafadhali thibitisha kama ni pesa iliyoingia au iliyotoka."
        ),
    },
    "voice.amount.unclear": {
        ENGLISH: "We couldn't make sense of that amount. Please enter it.",
        SWAHILI: "Hatukuelewa kiasi hicho. Tafadhali kiweke mwenyewe.",
    },
    "voice.ask.name": {
        ENGLISH: "Please check what this goal is called.",
        SWAHILI: "Tafadhali angalia jina la lengo hili.",
    },
    "voice.ask.target": {
        ENGLISH: (
            "We couldn't confidently identify how much you are saving "
            "towards. Please enter it."
        ),
        SWAHILI: (
            "Hatukuweza kubaini kwa uhakika kiasi unachokilenga. Tafadhali "
            "kiweke."
        ),
    },
    "voice.ask.month": {
        ENGLISH: "Please check which month this budget is for.",
        SWAHILI: "Tafadhali angalia bajeti hii ni ya mwezi upi.",
    },
    "voice.ask.deadline": {
        ENGLISH: "We couldn't tell when you want this by. Please check the date.",
        SWAHILI: (
            "Hatukuweza kujua unataka hili lifikiwe lini. Tafadhali angalia "
            "tarehe."
        ),
    },
    "voice.deadline.too_far": {
        ENGLISH: (
            "That date is further ahead than a goal can be set for. Please "
            "choose a nearer one."
        ),
        SWAHILI: (
            "Tarehe hiyo ni ya mbali zaidi kuliko lengo linavyoweza kuwekwa. "
            "Tafadhali chagua ya karibu zaidi."
        ),
    },
    "assistant.daily_limit": {
        ENGLISH: (
            "You have reached today's limit for questions. It resets tomorrow."
        ),
        SWAHILI: (
            "Umefikia kikomo cha maswali kwa leo. Kitaanza upya kesho."
        ),
    },
    "auth.wrong_account": {
        ENGLISH: "This server belongs to another account.",
        SWAHILI: "Seva hii ni ya akaunti nyingine.",
    },
    # -- notification preferences ---------------------------------------
    "preference.flag.invalid": {
        ENGLISH: "{field} is either on or off.",
        SWAHILI: "{field} ni washa au zima.",
    },
    "preference.channels.not_object": {
        ENGLISH: "Channels must be an object.",
        SWAHILI: "Channels ni lazima iwe object.",
    },
    "preference.channel.unknown": {
        ENGLISH: "Unknown setting: {name}.",
        SWAHILI: "Mpangilio huu haujulikani: {name}.",
    },
    "preference.reminder_minute.invalid": {
        ENGLISH: "A reminder time is a minute of the day.",
        SWAHILI: "Muda wa kumbusho ni dakika ya siku.",
    },
    "preference.reminder_days.not_list": {
        ENGLISH: "Days are a list.",
        SWAHILI: "Siku ni orodha.",
    },
    "preference.reminder_days.invalid": {
        ENGLISH: "A day is a number from 0 to 6.",
        SWAHILI: "Siku ni namba kutoka 0 hadi 6.",
    },
    "preference.is_read.invalid": {
        ENGLISH: "Read is either true or false.",
        SWAHILI: "Read ni true au false.",
    },
    # -- query parameters ------------------------------------------------
    "query.required": {
        ENGLISH: "{name} is required.",
        SWAHILI: "{name} inahitajika.",
    },
    "query.not_whole": {
        ENGLISH: "{name} must be a whole number.",
        SWAHILI: "{name} ni lazima iwe namba kamili.",
    },
    "query.minimum": {
        ENGLISH: "{name} must be at least {minimum}.",
        SWAHILI: "{name} ni lazima iwe angalau {minimum}.",
    },
    "query.date.format": {
        ENGLISH: "{name} must be an ISO date, e.g. 2026-11-20.",
        SWAHILI: "{name} ni lazima iwe tarehe ya ISO, kwa mfano 2026-11-20.",
    },
    "query.year.format": {
        ENGLISH: "{name} must be a year, e.g. 2026.",
        SWAHILI: "{name} ni lazima iwe mwaka, kwa mfano 2026.",
    },
    "query.year.unsupported": {
        ENGLISH: "{year} is not a year this holds records for.",
        SWAHILI: "{year} si mwaka ambao kumbukumbu zake zinatunzwa hapa.",
    },
    "query.type.invalid": {
        ENGLISH: 'type must be "income" or "expense".',
        SWAHILI: 'type ni lazima iwe "income" au "expense".',
    },
    "query.ordering.unknown": {
        ENGLISH: "Cannot order by {order}. Try one of: {options}.",
        SWAHILI: "Haiwezi kupanga kwa {order}. Jaribu moja ya: {options}.",
    },
    # -- the door --------------------------------------------------------
    #
    # Deliberately indistinguishable from one another in both languages
    # where the English was: telling a stranger "that account is valid,
    # just not the right one" confirms whose server this is.
    "auth.token.invalid": {
        ENGLISH: "Invalid or expired Google token.",
        SWAHILI: "Tokeni ya Google si sahihi au muda wake umeisha.",
    },
    "auth.email.unverified": {
        ENGLISH: "The Google account has no verified email.",
        SWAHILI: "Akaunti hii ya Google haina barua pepe iliyothibitishwa.",
    },
    "auth.owner.unset": {
        ENGLISH: "This server has no account owner configured.",
        SWAHILI: "Seva hii haina mmiliki wa akaunti aliyewekwa.",
    },
    # An unrecognised `LIFEPILOT_REGISTRATION`. Refused rather than treated
    # as the closed policy, because a typo that silently keeps every new
    # person out looks exactly like a working server to its operator.
    "auth.registration.unknown": {
        ENGLISH: "This server's registration policy is not configured correctly.",
        SWAHILI: "Sera ya usajili ya seva hii haijawekwa sawasawa.",
    },
    # A real account that exists and may not be used: deactivated, or
    # deletion requested and the purge not yet run. Distinct from
    # `auth.not_authorised` because the credential was right and the person
    # can act on this one — there is something to restore.
    # --- storing a file ---------------------------------------------------
    #
    # Phase 1B step 6. The engine stores no files — byte custody lives in
    # `backend/` (Rule 3 as amended) — but a rule is worded once, here, and
    # read at the edge in whichever language asked.
    "storage.file.too_large": {
        ENGLISH: "A file may be at most {megabytes} MB.",
        SWAHILI: "Faili linaweza kuwa na ukubwa wa hadi MB {megabytes}.",
    },
    "storage.file.empty": {
        ENGLISH: "That file is empty.",
        SWAHILI: "Faili hilo ni tupu.",
    },
    "storage.file.type.unsupported": {
        ENGLISH: "That kind of file cannot be stored here.",
        SWAHILI: "Aina hiyo ya faili haiwezi kuhifadhiwa hapa.",
    },
    # The declared type and the actual bytes disagree. Worded as a problem
    # with the file rather than an accusation: the ordinary cause is a
    # client that guessed the type wrongly, not somebody probing.
    "storage.file.content.mismatch": {
        ENGLISH: "This file is not the kind of file it says it is.",
        SWAHILI: "Faili hili si aina ya faili linavyodai kuwa.",
    },
    "storage.file.missing": {
        ENGLISH: "That file has not finished uploading.",
        SWAHILI: "Faili hilo halijakamilika kupakiwa.",
    },
    # A key that is malformed, and a key belonging to somebody else, say
    # the same thing on purpose: a caller holding another account's key
    # learns only that it is no good here.
    "storage.key.malformed": {
        ENGLISH: "That file reference is not valid.",
        SWAHILI: "Kirejeo hicho cha faili si sahihi.",
    },
    "account.export.too_large": {
        ENGLISH: (
            "Your records are larger than one copy can hold "
            "({megabytes} MB). Nothing has been lost — please ask again "
            "once this is fixed."
        ),
        SWAHILI: (
            "Kumbukumbu zako ni kubwa kuliko nakala moja inavyoweza "
            "kuhifadhi (MB {megabytes}). Hakuna kilichopotea — tafadhali "
            "omba tena baada ya hili kurekebishwa."
        ),
    },
    "storage.upload.closed": {
        ENGLISH: "This file has already been saved. Start a new upload.",
        SWAHILI: "Faili hili limehifadhiwa tayari. Anza upakiaji mpya.",
    },
    "storage.link.expired": {
        ENGLISH: "This link has expired. Open the file again.",
        SWAHILI: "Muda wa kiungo hiki umeisha. Fungua faili tena.",
    },
    "storage.link.invalid": {
        ENGLISH: "This link is not valid.",
        SWAHILI: "Kiungo hiki si sahihi.",
    },
    "storage.unconfigured": {
        ENGLISH: "File storage is not configured on this server.",
        SWAHILI: "Hifadhi ya mafaili haijawekwa kwenye seva hii.",
    },
    # Phase 2 Stage 1. A recording is bounded by time as well as by size:
    # an hour of audio is a legitimate meeting and an illegitimate upload,
    # and the two limits catch different mistakes.
    # The account's whole allowance, spent. Phase 2 Stage 14 moved this
    # out of the `wallet.` namespace, where it had been since Stage 2:
    # the quota is the **store's**, a recording spends it as a scan does,
    # and a meetings endpoint refusing with a `wallet.` code would have
    # been one rule wearing another feature's name.
    "storage.quota.exceeded": {
        ENGLISH: "There is not enough space left. You have {megabytes} MB free.",
        SWAHILI: "Nafasi iliyobaki haitoshi. Umebaki na MB {megabytes}.",
    },
    "storage.file.duration.too_long": {
        ENGLISH: "A recording may be at most {minutes} minutes long.",
        SWAHILI: "Rekodi haiwezi kuzidi dakika {minutes}.",
    },
    # Checked before any OCR or thumbnail work rather than during it: the
    # threat is a small file that costs a great deal to open.
    "storage.file.pages.too_many": {
        ENGLISH: "A document may have at most {pages} pages.",
        SWAHILI: "Hati haiwezi kuzidi kurasa {pages}.",
    },
    "storage.file.dimensions.too_large": {
        ENGLISH: "An image may be at most {megapixels} megapixels.",
        SWAHILI: "Picha haiwezi kuzidi megapikseli {megapixels}.",
    },
    # --- background work -----------------------------------------------
    #
    # Phase 2 Stage 1. A job's failure is stored as a code and worded here,
    # so a transcription that failed last night is read this morning in
    # whichever language the reader has since chosen — the same reason a
    # notification stores its shape rather than its sentence.
    "jobs.job.unknown": {
        ENGLISH: "No such piece of work.",
        SWAHILI: "Hakuna kazi kama hiyo.",
    },
    "jobs.job.failed": {
        ENGLISH: "That did not work. You can ask for it again.",
        SWAHILI: "Haikufanikiwa. Unaweza kuomba tena.",
    },
    # Phase 2 Stage 52. No number in it, like its neighbours: the length
    # a job may run differs by kind, and *six hours* means nothing to
    # somebody who asked for a transcript and has been watching a spinner.
    "jobs.job.stalled": {
        ENGLISH: (
            "That work ran for too long without finishing, so it was "
            "stopped. You can ask for it again."
        ),
        SWAHILI: (
            "Kazi hiyo ilichukua muda mrefu kupita kiasi bila kumalizika, "
            "hivyo ilisitishwa. Unaweza kuomba tena."
        ),
    },
    # No placeholder for the state on purpose: a machine value like
    # `succeeded` dropped into a Kiswahili sentence reads like a stack
    # trace, and the client already has the state in the payload.
    "jobs.job.not_retryable": {
        ENGLISH: "Only work that failed can be asked for again.",
        SWAHILI: "Kazi iliyoshindikana pekee inaweza kuombwa tena.",
    },
    "jobs.kind.unknown": {
        ENGLISH: "Unknown kind of work: {kind}.",
        SWAHILI: "Aina ya kazi haijulikani: {kind}.",
    },
    "jobs.kind.unhandled": {
        ENGLISH: "This server cannot do that kind of work yet: {kind}.",
        SWAHILI: "Seva hii haiwezi kufanya kazi ya aina hiyo bado: {kind}.",
    },
    "jobs.runner.unconfigured": {
        ENGLISH: "Background work is not configured on this server.",
        SWAHILI: "Kazi za nyuma hazijawekwa kwenye seva hii.",
    },
    "jobs.state.unknown": {
        ENGLISH: "Unknown state: {state}.",
        SWAHILI: "Hali hii haijulikani: {state}.",
    },
    # --- the account's own profile --------------------------------------
    #
    # Phase 2 Stage 1. The currency a profile may choose is refused with
    # `currency.unsupported` rather than a copy of it: it is the same rule
    # the transactions endpoint applies to the same value, and a rule is
    # worded once.
    "account.language.unsupported": {
        ENGLISH: "LifePilot speaks English and Kiswahili, not {language}.",
        SWAHILI: "LifePilot inazungumza Kiingereza na Kiswahili, si {language}.",
    },
    "account.country.invalid": {
        ENGLISH: "A country is two letters, like TZ.",
        SWAHILI: "Nchi ni herufi mbili, kama TZ.",
    },
    # --- taking your data, and leaving --------------------------------
    #
    # Phase 2 Stage 13, strategy section 7. Both answers are refusals of
    # timing rather than of permission: the account may always ask, and
    # what it cannot do is ask for the same copy twice in a day or be two
    # places at once in its own deletion.
    "account.export.pending": {
        ENGLISH: "Your copy is still being prepared. We will have it shortly.",
        SWAHILI: "Nakala yako inaendelea kutayarishwa. Tutaipata hivi karibuni.",
    },
    "account.export.none": {
        ENGLISH: "You have not asked for a copy of your data yet.",
        SWAHILI: "Hujaomba nakala ya taarifa zako bado.",
    },
    "account.export.failed": {
        ENGLISH: "We could not prepare your copy. Please ask again.",
        SWAHILI: "Hatukuweza kutayarisha nakala yako. Tafadhali omba tena.",
    },
    # Phase 2 Stage 17, risk R62. Both are about the envelope the copy is
    # sealed in, and both are refusals a person can act on: the first
    # needs somebody to configure the server, the second needs one more
    # tap. Neither says the word "encryption", because what the reader
    # needs to know is whether to wait, ask again, or tell somebody.
    "account.export.unprotected": {
        ENGLISH: (
            "This server cannot protect a copy of your data, so it will "
            "not make one. Please ask whoever runs it."
        ),
        SWAHILI: (
            "Seva hii haiwezi kulinda nakala ya taarifa zako, kwa hivyo "
            "haitaitayarisha. Tafadhali mjulishe anayeiendesha."
        ),
    },
    "account.export.unreadable": {
        ENGLISH: "This copy can no longer be opened. Please ask for a new one.",
        SWAHILI: "Nakala hii haiwezi kufunguliwa tena. Tafadhali omba nyingine.",
    },
    "account.deletion.in_progress": {
        ENGLISH: (
            "Your account is already being deleted and can no longer be "
            "changed."
        ),
        SWAHILI: (
            "Akaunti yako inafutwa tayari na haiwezi kubadilishwa zaidi."
        ),
    },
    # --- the wallet -----------------------------------------------------
    #
    # Phase 2 Stage 2. A document is the first thing this product stores
    # that is not about money, and every rule about one is worded here for
    # the same reason every financial rule is: the rule is enforced once,
    # in the app that owns it, and read at the edge in whichever language
    # asked.
    "wallet.document.unknown": {
        ENGLISH: "No such document.",
        SWAHILI: "Hati hiyo haipo.",
    },
    # Phase 2 close-out. The same shape as the kind's refusal above and
    # for the same reason: the set is closed, it ships with the app, and a
    # client sending something outside it has a bug worth naming.
    "wallet.document.level.unknown": {
        ENGLISH: "This server does not know that level of education: {level}.",
        SWAHILI: "Seva hii haitambui kiwango hicho cha elimu: {level}.",
    },
    "wallet.document.kind.unknown": {
        ENGLISH: "That is not a kind of document LifePilot knows: {kind}.",
        SWAHILI: "Hiyo si aina ya hati ambayo LifePilot inaijua: {kind}.",
    },
    "wallet.document.title.required": {
        ENGLISH: "A document needs a name you will recognise it by.",
        SWAHILI: "Hati inahitaji jina utakaloitambua kwalo.",
    },
    "wallet.document.files.too_many": {
        ENGLISH: "A document may hold at most {count} files.",
        SWAHILI: "Hati inaweza kuwa na mafaili {count} pekee.",
    },
    # Worded as a question about the dates rather than an accusation about
    # one of them: a client cannot know which of the two the user mistyped.
    "wallet.document.expiry.before_issue": {
        ENGLISH: "A document cannot expire before it was issued.",
        SWAHILI: "Hati haiwezi kuisha kabla ya kutolewa.",
    },
    "wallet.document.remind.too_long": {
        ENGLISH: "A reminder may be at most {days} days before expiry.",
        SWAHILI: "Ukumbusho unaweza kuwa siku {days} kabla ya kuisha, si zaidi.",
    },
    "wallet.file.unknown": {
        ENGLISH: "No such file on this document.",
        SWAHILI: "Faili hilo halipo kwenye hati hii.",
    },
    # The bytes arrived and are not the bytes the client said it was
    # sending. Phrased as a transfer problem because that is the ordinary
    # cause — a dropped connection, not somebody substituting a file.
    "wallet.file.checksum.mismatch": {
        ENGLISH: "This file did not arrive whole. Send it again.",
        SWAHILI: "Faili hili halikufika likiwa kamili. Lipakie tena.",
    },
    "wallet.file.not_stored": {
        ENGLISH: "That file has not been uploaded yet.",
        SWAHILI: "Faili hilo halijapakiwa bado.",
    },

    # The document number cannot be stored because this server has no key
    # for it. Named as a server problem, because it is one, and the rest of
    # the document saves regardless.
    "wallet.number.unavailable": {
        ENGLISH: "This server cannot keep document numbers safely, so it will not keep this one.",
        SWAHILI: "Seva hii haiwezi kutunza namba za hati kwa usalama, hivyo haitatunza hii.",
    },
    "wallet.number.unreadable": {
        ENGLISH: "This document number cannot be read on this server.",
        SWAHILI: "Namba ya hati hii haiwezi kusomwa kwenye seva hii.",
    },
    # --- sharing a document ---------------------------------------------
    #
    # Phase 2 Stage 4. The owner's refusals are specific; the stranger's is
    # one sentence for every way a link can be dead, because telling them
    # which lets somebody learn which tokens were once real.
    "wallet.share.unknown": {
        ENGLISH: "This link is not valid.",
        SWAHILI: "Kiungo hiki si sahihi.",
    },
    "wallet.share.duration.too_long": {
        ENGLISH: "A link may last between an hour and {hours} hours.",
        SWAHILI: "Kiungo kinaweza kudumu kati ya saa moja na saa {hours}.",
    },
    "wallet.share.views.invalid": {
        ENGLISH: "A link has to allow at least one opening.",
        SWAHILI: "Kiungo lazima kiruhusu kufunguliwa angalau mara moja.",
    },
    # --- reading a document ---------------------------------------------
    #
    # Phase 2 Stage 3. Nothing reads a document unless somebody asks, so
    # every one of these is the answer to a request a person made.
    "wallet.ocr.pending": {
        ENGLISH: "This document is still being read. Try again shortly.",
        SWAHILI: "Hati hii inaendelea kusomwa. Jaribu tena baada ya muda mfupi.",
    },
    # The server cannot read documents at all, or cannot read this kind of
    # file. A server problem, worded as one: the remedy is somebody's, not
    # the reader's.
    "wallet.ocr.unavailable": {
        ENGLISH: "This server cannot read documents of that kind yet.",
        SWAHILI: "Seva hii haiwezi kusoma hati za aina hiyo bado.",
    },
    # The **unknown** cause, and only that one since Stage 22 (risk R70).
    # It used to be the answer for every failed reading, including a
    # missing Tesseract and a missing key — so it said *the document could
    # not be read* about four different situations, three of which were
    # the server's. The wording no longer calls the scan unreadable,
    # because nothing established that.
    "wallet.ocr.unreadable": {
        ENGLISH: "We could not finish reading that scan. You can ask again.",
        SWAHILI: "Hatukuweza kumaliza kusoma picha hiyo. Unaweza kuomba tena.",
    },
    # Asked for, and there is nothing to read — an audio file, or a scan
    # with no text in it. Distinct from a failure, because asking again
    # will not change it.
    "wallet.ocr.nothing": {
        ENGLISH: "There is no text to read in this file.",
        SWAHILI: "Hakuna maandishi ya kusoma katika faili hili.",
    },
    # The reading worked and cannot be kept: this server has no key for it
    # (decision D112). A server problem, and the text is discarded rather
    # than stored in the clear.
    "wallet.ocr.unstorable": {
        ENGLISH: "This server cannot keep document text safely, so it will not keep this reading.",
        SWAHILI: "Seva hii haiwezi kutunza maandishi ya hati kwa usalama, hivyo haitatunza usomaji huu.",
    },
    "wallet.ocr.limit": {
        ENGLISH: "You have asked for {count} documents to be read today, which is the limit.",
        SWAHILI: "Umeomba hati {count} zisomwe leo, ambayo ni kikomo.",
    },
    # -- the notepad -----------------------------------------------------
    #
    # Phase 2 Stage 6, Module B. Worded here for the same reason every
    # financial rule is: the rule is enforced once, in the app that owns
    # it, and read at the edge in whichever language asked.
    "notes.folder.unknown": {
        ENGLISH: "No such folder.",
        SWAHILI: "Folda hiyo haipo.",
    },
    "notes.folder.name.required": {
        ENGLISH: "A folder needs a name.",
        SWAHILI: "Folda inahitaji jina.",
    },
    # Worded as the thing somebody did rather than as graph theory. The
    # commonest way to meet this is dragging a folder into one of its own
    # subfolders, which is a mistake rather than an attempt.
    "notes.folder.cycle": {
        ENGLISH: "A folder cannot be moved inside itself.",
        SWAHILI: "Folda haiwezi kuhamishwa ndani yake yenyewe.",
    },
    "notes.folder.too_deep": {
        ENGLISH: "Folders can be {count} levels deep, no more.",
        SWAHILI: "Folda zinaweza kuwa na viwango {count}, si zaidi.",
    },
    "notes.folder.too_many": {
        ENGLISH: "You already have {count} folders, which is the limit.",
        SWAHILI: "Una folda {count}, ambayo ni kikomo.",
    },
    "notes.note.unknown": {
        ENGLISH: "No such note.",
        SWAHILI: "Dokezo hilo halipo.",
    },
    # Not "a note needs a title": a quick jot has no title and should not
    # need one. What it cannot be is nothing at all.
    "notes.note.empty": {
        ENGLISH: "A note needs a title or something written in it.",
        SWAHILI: "Dokezo linahitaji kichwa au kitu kilichoandikwa ndani.",
    },
    "notes.note.too_long": {
        ENGLISH: "A note can hold {count} characters. Start a second one.",
        SWAHILI: "Dokezo linaweza kuwa na herufi {count}. Anzisha lingine.",
    },
    "notes.note.source.unknown": {
        ENGLISH: "Notes are either written or from a meeting.",
        SWAHILI: "Madokezo ni yale yaliyoandikwa au yaliyotoka kwenye mkutano.",
    },
    "notes.tag.too_many": {
        ENGLISH: "You already have {count} tags, which is the limit. Reuse one.",
        SWAHILI: "Una lebo {count}, ambayo ni kikomo. Tumia moja iliyopo.",
    },
    "notes.document.too_many": {
        ENGLISH: "A note can hold {count} documents.",
        SWAHILI: "Dokezo linaweza kuwa na hati {count}.",
    },
    "notes.reminder.past": {
        ENGLISH: "A reminder cannot be set for a time that has passed.",
        SWAHILI: "Ukumbusho hauwezi kuwekwa kwa wakati uliopita.",
    },
    "notes.reminder.too_far": {
        ENGLISH: "A reminder can be at most {days} days from now.",
        SWAHILI: "Ukumbusho unaweza kuwa siku {days} kuanzia sasa, si zaidi.",
    },
    # --- meetings (Phase 2 Stage 9) ---------------------------------------
    #
    # Module C. The first of these is the one that matters most: a
    # recording cannot exist without an acknowledged consent notice, and
    # the sentence has to say *why* rather than report a missing field,
    # because the person reading it is about to record other people.
    "meetings.recording.unknown": {
        ENGLISH: "That recording is not in your account.",
        SWAHILI: "Rekodi hiyo haipo katika akaunti yako.",
    },
    "meetings.recording.too_many": {
        ENGLISH: "You already have {count} recordings, which is the limit.",
        SWAHILI: "Una rekodi {count}, ambayo ni kikomo.",
    },
    "meetings.consent.required": {
        ENGLISH: (
            "Everyone in the meeting has to be told it is being recorded. "
            "Confirm you have done that before recording starts."
        ),
        SWAHILI: (
            "Kila mtu kwenye mkutano anapaswa kuambiwa kuwa unarekodiwa. "
            "Thibitisha umefanya hivyo kabla kurekodi kuanza."
        ),
    },
    "meetings.language.unknown": {
        ENGLISH: "{hint} is not a language this can be recorded in.",
        SWAHILI: "{hint} si lugha ambayo hii inaweza kurekodiwa kwayo.",
    },
    "meetings.audio.type.unsupported": {
        ENGLISH: "A recording has to be audio. {kind} is not.",
        SWAHILI: "Rekodi inapaswa kuwa sauti. {kind} si sauti.",
    },
    "meetings.audio.already_stored": {
        ENGLISH: "This recording already has audio.",
        SWAHILI: "Rekodi hii ina sauti tayari.",
    },
    "meetings.audio.not_stored": {
        ENGLISH: "The audio has not arrived yet. Upload it, then confirm.",
        SWAHILI: "Sauti haijafika bado. Ipakie, kisha thibitisha.",
    },
    "meetings.audio.checksum.mismatch": {
        ENGLISH: "The audio that arrived is not the audio that was sent.",
        SWAHILI: "Sauti iliyofika si sauti iliyotumwa.",
    },
    "meetings.transcription.pending": {
        ENGLISH: "This recording is still being transcribed.",
        SWAHILI: "Rekodi hii bado inanakiliwa.",
    },
    "meetings.transcription.unavailable": {
        ENGLISH: "This server cannot transcribe recordings yet.",
        SWAHILI: "Seva hii haiwezi kunakili rekodi bado.",
    },
    "meetings.transcription.timeout": {
        ENGLISH: "Transcribing took too long and was stopped. Try again.",
        SWAHILI: "Kunakili kulichukua muda mrefu na kukasimamishwa. Jaribu tena.",
    },
    "meetings.transcription.failed": {
        ENGLISH: "We could not transcribe this recording.",
        SWAHILI: "Hatukuweza kunakili rekodi hii.",
    },
    # The transcript cannot be stored because this server has no key for
    # it. Phase 2 Stage 15: a transcript held in the clear is risk R49,
    # so a server that cannot encrypt one does not keep it. Named as a
    # server problem, because it is one — the same answer
    # `wallet.ocr.unstorable` gives about a reading.
    "meetings.transcript.unstorable": {
        ENGLISH: (
            "This server cannot keep transcripts safely, so it will not "
            "keep this one."
        ),
        SWAHILI: (
            "Seva hii haiwezi kutunza maandishi ya mikutano kwa usalama, "
            "hivyo haitatunza haya."
        ),
    },
    "meetings.transcription.nothing": {
        ENGLISH: "There is no speech in this recording to transcribe.",
        SWAHILI: "Hakuna maneno katika rekodi hii ya kunakili.",
    },
    "meetings.transcription.limit": {
        ENGLISH: (
            "You have transcribed {count} recordings today, which is "
            "today's limit. It resets at midnight."
        ),
        SWAHILI: (
            "Umenakili rekodi {count} leo, ambayo ni kikomo cha leo. "
            "Kinaanza upya usiku wa manane."
        ),
    },
    "meetings.transcript.unknown": {
        ENGLISH: "That transcript is not in your account.",
        SWAHILI: "Nakala hiyo haipo katika akaunti yako.",
    },
    "meetings.transcript.segment.unknown": {
        ENGLISH: "That part of the transcript does not exist.",
        SWAHILI: "Sehemu hiyo ya nakala haipo.",
    },
    "meetings.transcript.segment.empty": {
        ENGLISH: "A part of a transcript cannot be left empty.",
        SWAHILI: "Sehemu ya nakala haiwezi kuachwa wazi.",
    },
    "meetings.transcript.segment.too_long": {
        ENGLISH: "One part of a transcript can be {characters} characters at most.",
        SWAHILI: "Sehemu moja ya nakala inaweza kuwa herufi {characters} kwa upeo.",
    },
    # Minutes (Phase 2 Stage 10). The sentences a reviewer meets while
    # checking what a model said about their meeting.
    "meetings.minutes.unknown": {
        ENGLISH: "Those minutes are not in your account.",
        SWAHILI: "Muhtasari huo haupo katika akaunti yako.",
    },
    "meetings.minutes.pending": {
        ENGLISH: "The minutes for this recording are still being drafted.",
        SWAHILI: "Muhtasari wa rekodi hii bado unaandikwa.",
    },
    "meetings.minutes.nothing": {
        ENGLISH: "Nothing in this recording reads as a decision or an action.",
        SWAHILI: "Hakuna kitu katika rekodi hii kinachoonekana kama uamuzi au hatua.",
    },
    # Distinct from the one above, and the difference matters to a client:
    # *nobody has asked* is an offer to make, and *the engine looked and
    # found nothing* is not. One code answering both left the app unable
    # to tell which button to draw.
    "meetings.minutes.none": {
        ENGLISH: "No minutes have been drafted for this recording yet.",
        SWAHILI: "Hakuna muhtasari uliandikwa kwa rekodi hii bado.",
    },
    "meetings.minutes.unavailable": {
        ENGLISH: "This server cannot draft minutes yet.",
        SWAHILI: "Seva hii haiwezi kuandika muhtasari bado.",
    },
    "meetings.minutes.failed": {
        ENGLISH: "We could not draft minutes for this recording.",
        SWAHILI: "Hatukuweza kuandika muhtasari wa rekodi hii.",
    },
    "meetings.minutes.no_transcript": {
        ENGLISH: "Transcribe the recording first; minutes come from the transcript.",
        SWAHILI: "Nakili rekodi kwanza; muhtasari unatoka kwenye nakala.",
    },
    "meetings.minutes.limit": {
        ENGLISH: (
            "You have drafted minutes for {count} recordings today, which is "
            "today's limit. It resets at midnight."
        ),
        SWAHILI: (
            "Umeandika muhtasari wa rekodi {count} leo, ambayo ni kikomo cha "
            "leo. Kinaanza upya usiku wa manane."
        ),
    },
    "meetings.minutes.too_long": {
        ENGLISH: "Minutes can be {count} characters at most.",
        SWAHILI: "Muhtasari unaweza kuwa herufi {count} kwa upeo.",
    },
    "meetings.minutes.already_approved": {
        ENGLISH: "These minutes have already been approved and cannot be changed.",
        SWAHILI: "Muhtasari huu umeidhinishwa tayari na hauwezi kubadilishwa.",
    },
    "meetings.minutes.item.unknown": {
        ENGLISH: "That item is not in these minutes.",
        SWAHILI: "Kipengele hicho hakipo katika muhtasari huu.",
    },
    "meetings.minutes.item.empty": {
        ENGLISH: "An item cannot be left empty.",
        SWAHILI: "Kipengele hakiwezi kuachwa wazi.",
    },
    "meetings.minutes.item.too_long": {
        ENGLISH: "One item can be {count} characters at most.",
        SWAHILI: "Kipengele kimoja kinaweza kuwa herufi {count} kwa upeo.",
    },
    "meetings.minutes.item.state.unknown": {
        ENGLISH: "{state} is not a state an item can be in. Use one of: {options}.",
        SWAHILI: "{state} si hali ambayo kipengele kinaweza kuwa. Tumia moja ya: {options}.",
    },
    "meetings.minutes.item.kind.unknown": {
        ENGLISH: "{kind} is not a kind of item. Use one of: {options}.",
        SWAHILI: "{kind} si aina ya kipengele. Tumia moja ya: {options}.",
    },
    # Release 2 Phase Q. The three things a reviewer may now say about an
    # extracted item, and the codes for saying one of them wrongly.
    "meetings.minutes.review.unknown": {
        ENGLISH: "{review} is not a review status. Use one of: {options}.",
        SWAHILI: "{review} si hali ya ukaguzi. Tumia moja ya: {options}.",
    },
    "meetings.minutes.priority.unknown": {
        ENGLISH: "{priority} is not a priority. Use one of: {options}.",
        SWAHILI: "{priority} si kipaumbele. Tumia moja ya: {options}.",
    },
    # Release 2 Phase R. Which face of a document a scan is.
    "wallet.scan.side.unknown": {
        ENGLISH: "{side} is not a side of a document. Use one of: {options}.",
        SWAHILI: "{side} si upande wa hati. Tumia moja ya: {options}.",
    },
    "meetings.note.kind.unknown": {
        ENGLISH: "{keep} is not something that can be saved to the Notepad. Use one of: {options}.",
        SWAHILI: "{keep} si kitu kinachoweza kuhifadhiwa kwenye Daftari. Tumia moja ya: {options}.",
    },
    "meetings.note.nothing": {
        ENGLISH: "There is nothing here to save yet.",
        SWAHILI: "Hakuna kitu hapa cha kuhifadhi bado.",
    },
    "meetings.segment.unknown": {
        ENGLISH: "That line is not in this transcript.",
        SWAHILI: "Mstari huo haupo katika nukuu hii.",
    },
    "meetings.minutes.detail.too_long": {
        ENGLISH: "A description can be {count} characters at most.",
        SWAHILI: "Maelezo yanaweza kuwa herufi {count} kwa upeo.",
    },
    # Release 2 Phase M. Live transcription, the speakers somebody names,
    # and a sentence's history.
    #
    # The first of these is the one that matters most. A live session is
    # the only thing in this product that hands a credential to a client,
    # and when it cannot be arranged the owner has to be told something
    # that is true of *this server* rather than of their meeting -- they
    # are about to record other people and the question is whether to
    # press record at all.
    "meetings.live.unavailable": {
        ENGLISH: (
            "Live transcription is not set up on this server. You can still "
            "record the meeting and transcribe it afterwards."
        ),
        SWAHILI: (
            "Unakili wa moja kwa moja haujawekwa kwenye seva hii. Bado unaweza "
            "kurekodi mkutano na kuunakili baadaye."
        ),
    },
    "meetings.live.limit": {
        ENGLISH: (
            "You have started {count} live transcriptions today, which is the "
            "limit. Record the meeting and transcribe it afterwards."
        ),
        SWAHILI: (
            "Umeanzisha unakili wa moja kwa moja {count} leo, ambayo ni kikomo. "
            "Rekodi mkutano na uunakili baadaye."
        ),
    },
    "meetings.live.unknown": {
        ENGLISH: "That live session is not in your account.",
        SWAHILI: "Kipindi hicho cha moja kwa moja hakipo katika akaunti yako.",
    },
    "meetings.live.closed": {
        ENGLISH: "That live session has already finished.",
        SWAHILI: "Kipindi hicho cha moja kwa moja kimeshamalizika.",
    },
    "meetings.live.nothing": {
        ENGLISH: "No words came through from that live session.",
        SWAHILI: "Hakuna maneno yaliyofika kutoka kipindi hicho cha moja kwa moja.",
    },
    # Naming a voice, which is the owner stating something they knew --
    # never this product working out who somebody is. See
    # `meetings/models.py`, `SpeakerAlias`.
    "meetings.speaker.unknown": {
        ENGLISH: "There is no speaker {label} in this transcript.",
        SWAHILI: "Hakuna mzungumzaji {label} katika nakala hii.",
    },
    "meetings.transcript.segment.history_full": {
        ENGLISH: (
            "This sentence has been corrected as many times as it can be. "
            "The earlier versions are kept."
        ),
        SWAHILI: (
            "Sentensi hii imesahihishwa mara nyingi kadri inavyowezekana. "
            "Matoleo ya awali yamehifadhiwa."
        ),
    },
    "meetings.capture.unknown": {
        ENGLISH: "{state} is not something a recording can be doing.",
        SWAHILI: "{state} si jambo ambalo rekodi inaweza kuwa inafanya.",
    },
    "meetings.status.unknown": {
        ENGLISH: "{status} is not a state a meeting can be in. Use one of: {options}.",
        SWAHILI: "{status} si hali ambayo mkutano unaweza kuwa nayo. Tumia moja ya: {options}.",
    },
    "meetings.export.format.unsupported": {
        ENGLISH: "{format} is not a format this can be exported as. Use one of: {options}.",
        SWAHILI: "{format} si muundo ambao hii inaweza kuhamishwa kwake. Tumia moja ya: {options}.",
    },
    # -- the shared speech engine (Phase 1) -------------------------------
    #
    # A speech session is the second thing in this product that hands a
    # credential to a client, and the first that does it for something other
    # than a meeting. The wording follows `meetings.live.*`'s lead: say what
    # is true of *this server* rather than of the request, and say what the
    # person can do instead -- somebody is standing there with a microphone
    # open and needs to know whether to carry on by hand.
    "speech.unavailable": {
        ENGLISH: (
            "Speech recognition is not set up on this server. You can still "
            "type what you wanted to say."
        ),
        SWAHILI: (
            "Utambuzi wa sauti haujawekwa kwenye seva hii. Bado unaweza "
            "kuandika ulichotaka kusema."
        ),
    },
    "speech.session.unknown": {
        ENGLISH: "That speech session is not in your account.",
        SWAHILI: "Kipindi hicho cha sauti hakipo katika akaunti yako.",
    },
    # Deliberately one sentence for all three settled states. A client that
    # needs to tell `completed` from `cancelled` reads the session's own
    # `state`; a person only needs to know that this one is over.
    "speech.session.closed": {
        ENGLISH: "That speech session has already finished.",
        SWAHILI: "Kipindi hicho cha sauti kimeshamalizika.",
    },
    "speech.session.state.refused": {
        ENGLISH: "{state} is not something this session can be told to do.",
        SWAHILI: "{state} si jambo ambalo kipindi hiki kinaweza kuambiwa kufanya.",
    },
    "speech.session.limit": {
        ENGLISH: (
            "You have started {count} voice sessions today, which is the "
            "limit. You can still type what you wanted to say."
        ),
        SWAHILI: (
            "Umeanzisha vipindi {count} vya sauti leo, ambayo ni kikomo. "
            "Bado unaweza kuandika ulichotaka kusema."
        ),
    },
    # The server has keys for everything else and none for this, which is a
    # configuration fault rather than anything the person did -- so the
    # sentence does not ask them to try again.
    # A retryable one, and the only retryable refusal in this group. The
    # constraint on `(session, sequence)` refused a second frame that
    # claimed a position -- so the sentence says to send it again, which
    # works, because the next reconciliation reads the row the other frame
    # wrote.
    "speech.events.raced": {
        ENGLISH: "That did not save because another part of the same session arrived first. Send it again.",
        SWAHILI: "Hilo halikuhifadhiwa kwa sababu sehemu nyingine ya kipindi hicho hicho ilifika kwanza. Litume tena.",
    },
    "speech.transcript.unstorable": {
        ENGLISH: (
            "What was said could not be stored securely on this server, so "
            "it was not kept."
        ),
        SWAHILI: (
            "Yaliyosemwa hayakuweza kuhifadhiwa kwa usalama kwenye seva hii, "
            "kwa hivyo hayakuhifadhiwa."
        ),
    },
    "auth.account.inactive": {
        ENGLISH: "This account is no longer active.",
        SWAHILI: "Akaunti hii haitumiki tena.",
    },
    "auth.not_authorised": {
        ENGLISH: "This account is not authorised.",
        SWAHILI: "Akaunti hii hairuhusiwi.",
    },
    # -- what the framework refuses on our behalf -------------------------
    #
    # DRF words these itself, by a code it attaches to each one. The
    # English below is DRF's own wording, so nothing a client already
    # parses changes; the Kiswahili is what `api/errors.py` swaps in.
    "field.required": {
        ENGLISH: "This field is required.",
        SWAHILI: "Sehemu hii inahitajika.",
    },
    "field.null": {
        ENGLISH: "This field may not be null.",
        SWAHILI: "Sehemu hii haiwezi kuwa null.",
    },
    "field.blank": {
        ENGLISH: "This field may not be blank.",
        SWAHILI: "Sehemu hii haiwezi kuachwa tupu.",
    },
    "field.invalid": {
        ENGLISH: "Enter a valid value.",
        SWAHILI: "Weka thamani sahihi.",
    },
    "field.invalid_choice": {
        ENGLISH: '"{input}" is not a valid choice.',
        SWAHILI: '"{input}" si chaguo sahihi.',
    },
    "field.invalid_integer": {
        ENGLISH: "A valid integer is required.",
        SWAHILI: "Namba kamili sahihi inahitajika.",
    },
    "field.invalid_date": {
        ENGLISH: "A date looks like 2026-11-20.",
        SWAHILI: "Tarehe inaonekana kama 2026-11-20.",
    },
    "field.max_length": {
        ENGLISH: "Ensure this field has no more than {limit} characters.",
        SWAHILI: "Hakikisha sehemu hii haizidi herufi {limit}.",
    },
    "field.min_length": {
        ENGLISH: "Ensure this field has at least {limit} characters.",
        SWAHILI: "Hakikisha sehemu hii ina angalau herufi {limit}.",
    },
    "method.not_allowed": {
        ENGLISH: 'Method "{method}" not allowed.',
        SWAHILI: 'Njia "{method}" hairuhusiwi.',
    },
    "not_authenticated": {
        ENGLISH: "Authentication credentials were not provided.",
        SWAHILI: "Vitambulisho vya kuingia havikutumwa.",
    },
    "permission_denied": {
        ENGLISH: "You do not have permission to perform this action.",
        SWAHILI: "Hauna ruhusa ya kufanya hili.",
    },
    "throttled": {
        ENGLISH: "Request was throttled.",
        SWAHILI: "Ombi lilizuiliwa kwa muda.",
    },
    "throttled.wait": {
        ENGLISH: "Request was throttled. Expected available in {seconds} seconds.",
        SWAHILI: "Ombi lilizuiliwa kwa muda. Jaribu tena baada ya sekunde {seconds}.",
    },
    "unsupported_media_type": {
        ENGLISH: "Unsupported media type in request.",
        SWAHILI: "Aina ya maudhui ya ombi haitumiki.",
    },
    "parse_error": {
        ENGLISH: "Malformed request.",
        SWAHILI: "Ombi hili haliko katika muundo sahihi.",
    },
}


def written(code: str, language: str | None = ENGLISH, /, **params: object) -> str:
    """One refusal, in words.

    A thin wrapper over `wording.render` so that every caller — the
    error handler, the serializers, the exception itself — names the
    catalogue once, here, rather than passing it around.
    """
    return render(CATALOGUE, code, language, **params)


class Refused(ValueError):
    """Input the engine will not act on, and why.

    Carries three things: the `field` it is about, so a client can put
    the message beside the input that caused it; the `code`, so the
    words can be written in the reader's language at the edge; and the
    `params` those words need.

    `message` is the English, rendered eagerly, so that `str(exception)`
    and a log line always say something. Anything that *does* know the
    reader's language asks for `worded` instead: `api/errors.py` from
    `Accept-Language`, and `cli.py` from `--language`.

    `field_name` and `code` are positional-only for the same reason they
    are in `written`: `currency.unsupported` takes a part called `code`,
    and a refusal should not have to rename its own parts to avoid its
    constructor.
    """

    __slots__ = ("field", "code", "params", "message")

    def __init__(self, field_name: str, code: str, /, **params: object) -> None:
        self.field = field_name
        self.code = code
        self.params = params
        self.message = written(code, ENGLISH, **params)
        super().__init__(self.message)

    def worded(self, language: str | None) -> str:
        """The same refusal, for a reader of `language`."""
        return written(self.code, language, **self.params)
