"""What a note, a folder and a tag may be, as numbers with reasons.

One module for the ceilings, for the same reason `wallet/limits.py` holds the
storage ones in one place: every one of these is a refusal somebody will
meet, the app has to show the same number, and a limit written twice is a
limit that disagrees with itself.

No Django here — decision D67's division. Each of these is an integer and an
argument, and both are testable as a table.

## Why there are ceilings at all

Not to be stingy. Three different failures:

- **A note used as file storage.** Paste a base64 image into a body and a
  text column becomes a blob store, which makes every backup and every list
  query worse. [MAX_BODY_CHARACTERS] is the floor under that.
- **A tree a client cannot draw.** [MAX_FOLDER_DEPTH] is what stops a
  sidebar needing a horizontal scrollbar, and what bounds the recursion in
  `folders.py`.
- **A query that costs more than it answers.** Every search term is another
  `LIKE` over two columns; [MAX_SEARCH_TERMS] is where "narrow my search"
  stops being a search.
"""

from __future__ import annotations

#: A note's title.
#:
#: The same 160 as a document's, so the two features agree about what a
#: name is. A note may have **no** title — see `notes.models.Note` — so this
#: is a ceiling and not a requirement.
MAX_TITLE = 160

#: How much somebody may write in one note.
#:
#: 50,000 characters is roughly 8,000 words: longer than any meeting's
#: minutes and longer than anything anybody types on a phone, and small
#: enough that a hundred notes is still a few megabytes. Past this the
#: honest answer is a second note.
MAX_BODY_CHARACTERS = 50_000

#: Tags on one note.
#:
#: Ten. A note with thirty tags is a note nobody can find by any of them,
#: which is the opposite of what tagging is for.
MAX_TAGS_PER_NOTE = 10

#: One tag's length. Short, because a tag is a word and not a sentence.
MAX_TAG_LENGTH = 40

#: How many tags one account may have at all.
#:
#: A soft stop on a client that creates a tag per note. Generous: somebody
#: with two hundred tags is using the feature, not abusing it.
MAX_TAGS_PER_ACCOUNT = 200

#: Wallet documents attached to one note.
#:
#: The same ten a document may hold files, because the two numbers answer
#: the same question — how much of one thing belongs to another thing.
MAX_DOCUMENTS_PER_NOTE = 10

#: A folder's name.
MAX_FOLDER_NAME = 80

#: How deep the tree may go, counting the root as level 1.
#:
#: Eight. Deeper than anybody files anything and shallow enough that a
#: sidebar can indent it, which is the real constraint. It is also what
#: bounds every walk in `folders.py` — a cycle that slipped past the check
#: would otherwise be an infinite loop rather than a refusal.
MAX_FOLDER_DEPTH = 8

#: How many folders one account may have.
MAX_FOLDERS_PER_ACCOUNT = 200

#: How many words a search may hold.
#:
#: Six. Every one is another `LIKE` over a title and a body, and a search
#: with thirty words is a client bug rather than a person narrowing down.
MAX_SEARCH_TERMS = 6

#: How far ahead a reminder may be set, in days.
#:
#: Two years, the same ceiling `wallet.expiry.MAX_REMIND_DAYS` uses — a
#: passport is the case that justifies a long one and nothing justifies
#: longer.
MAX_REMINDER_DAYS = 730


def fits_body(text: object) -> bool:
    """Whether [text] is short enough to store."""
    return len(str(text or "")) <= MAX_BODY_CHARACTERS
