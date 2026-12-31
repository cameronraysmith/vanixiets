---
name: preferences-prose-clarity
description: The one standard for prose, for a reader who knows only the text in front of them. Use when writing or editing any prose, such as documentation, code comments, commit messages, reports, PR descriptions or AGENTS.md files; when putting a question, a decision or an action to a person; when reviewing whether a text is clear or shows AI-writing patterns; when calibrating the certainty of claims; or when making the smallest safe repair to someone else's text.
---

# Prose clarity

One criterion decides: the intended reader understands the text at the first reading, without asking and without guessing.
Where rules conflict, the one that saves this reader more work wins, and any of them is broken sooner than writing something awkward.

## Before writing: what the reader knows

- **Name the reader and what they have seen.**
  Someone who comes back after hours, or reads twenty such texts in a row, does not remember the last one, and has not seen the writer's files, plans or other conversations.
  This reader lacks the writer's context, not the writer's wits: supply what they have not seen, and do not explain what they know.
- **Go through every thing, place, number and name in the text.**
  At its first mention each is either known to this reader for certain, or introduced by its full name and what it is.
  "The page", "the old one", "your private repository" and "the release path" are names only the writer can resolve: say which page and which repository, and what the path does.
- **List instead of counting, quote instead of dating.**
  "These five limits" sends the reader looking for them; "your answer of 22:17" asks for a memory nobody has. Give the limits, and the words that were said.
- **A code, a coined word or a label of the work** (a stage, a task number, an agent's name) is replaced by what it stands for, or follows it in brackets.
  An established technical term stays; never trade a precise term for a vaguer everyday word.
- **If a fact is missing, find it.**
  Better sentences do not repair a text that lacks its facts; they hide the gap.
  An editor who can verify a name or a definition adds it, which is not a new claim; one who cannot says what is missing.
- **Leave out what the reader said or already accepted**, and the story of how the text or the work came about.
  Write about the subject, not about the document, the page or the system that shows it.
- **Introduce a thing by what it is for**, before you say what it is or how it works.
  A reader who knows which problem a part serves can judge the rest.

## A text that asks for a decision or an action

It is read alone, so it stands alone.
It answers these, in the order that suits the case, and none is left to be inferred:

1. What is the situation now, in a sentence that would make sense to someone who has forgotten it?
2. What exactly is asked: which act, on which thing, where?
3. What changes with a yes, including an earlier answer it takes back?
4. What stays or follows with a no?
5. What does the reader have to do, with what, and for how long? "Nothing" is an answer too.
6. What is recommended, and the one reason that carries it?
7. What can go wrong, and how is it undone, where that matters?

One text asks one thing, and the recommendation answers the question as asked.
Say what the act changes for the reader, not what it unblocks for the writer.

Then cut everything on which neither the answer nor the act depends: history, inventories, how it works inside, risks nobody would weigh.
Aim for 80 to 180 words, and exceed them rather than leave one of the answers out; if it takes far more, the question is too big.
Further detail is offered behind a link, and the text can be answered without it.

Inside a running exchange, where the reader has the situation in front of them, a question may leave out what was just said; what a yes and a no change is still named.

## Sentences

- **Lead with the answer**, then the evidence. In a chat the closing line is what the reader acts on.
- **Old before new**: begin a sentence with what the reader already has, and put the new and important part at its end.
- **Actors as subjects, actions as verbs**: "X failed to act", not "the failure of X to act". The passive is right where the actor is unknown or does not matter.
- **Keep subject, verb and object close**, and split a sentence that holds more than one thought.
  Do not go the other way into clipped fragments: an article, a verb or a "because" left out is work for the reader.
- **One point to a paragraph, one term for one thing.**
- **Say how the parts relate and what is done with them**: "X measures what Y proposes, and Y changes after each measurement", not "one system for one purpose: X, and Y".
- **Concrete over abstract**: the mechanism, the act or the measure instead of an evaluation. Do the arithmetic for the reader.
- **A figure, a quotation or a source stands in the text only as it was found**, never invented or filled in from memory.
- **The text agrees with itself**: no recommendation goes past a limit it states.
- **Certainty matches the evidence.** Keep a hedge that carries information ("n = 3", "not checked"), cut one that carries none, and never pile them up.
- **A title, a button or a link has the word its reader already looks for**, such as Contents, Glossary or Details, and says nothing of the page or its writers, as "These pages" does.
- **Write American English** in prose, names, messages and pages: `license`, `color`, `behavior`, `canceled`, `organize`.
  A quotation, a name that others own and a dated record keep their spelling, and so does an existing interface until it is renamed on purpose.

## What to take out

Repair what is there: a list of words finds phrases, not unclear thoughts, so a text without a match can still be bad.
Where a repository has a prose gate, one match on a new or edited line stops the commit: reword the sentence, or record an exception with its reason where the word is the exact one.

- **Staging**: an announcement of the next sentence, a question the writer answers himself, a one-line verdict that repeats the paragraph, a closing summary or moral.
- **Not X but Y** where nobody claimed X, and objections nobody raised.
- **Groups of three** filled up for the sound, and paragraphs that all make the same move.
- **Inflation**: significance, sales words, borrowed authority ("experts say"), stock words such as `crucial`, `robust`, `landscape`, and `serves as` for `is`.
- **Metaphor in place of the thing**, and tools or data that "want", "decide" or "tell": say what happens and who does it.
- **Formatting as decoration**: bold on every noun, headings the first sentence repeats, bullets for what is not a list, dashes as the only connector.
- **Leftovers of a chat**: praise, offers, remarks about the model.

## Editing someone's text

Make the smallest repair of a defect you can name, and rather none than an uncertain one.
Protect facts, numbers, dates, names, quotations, code, limits, exceptions, the strength of each claim, requests and deadlines, and the writer's voice; add no claim.
Then compare with the original.

## The check

Before a text goes to its reader, read it as that reader: no file open, nothing remembered.
The reader may be a person who must act, somebody who opens the file next year, or yourself in a month without this session.

Better, give it to a test reader: an agent in the role of the reader the text is written for, which knows what that reader knows and nothing of your work.
A text that others work by, such as a README, a chapter, a specification or an AGENTS.md file, always gets one.
A commit message, an error message or the text of a pull request gets one too, unless it is routine; one test reader can take several of them.
Ask the test reader what it learned, what it had to guess, and which sentence told it nothing.
For a text that asks for a decision, ask also what is asked, what a yes and a no change, and what the reader must do.
A guess is a defect of the text, and so is a sentence that tells this reader nothing.
A term of the reader's field is neither: where the test reader did not know it, explain it, and never delete it.

A session that has worked on something for long often no longer sees what its reader lacks.
So a short text can instead be written by a fresh agent that gets this skill and the facts from their source, such as the diff or the output of a command, not in the session's words.
Compare its text with that source.

`preferences-documentation` has the order in which a README, a chapter or a specification is made.

## Two examples

A question.
Do not: "May the release path be switched on?"
Do: "The servers take their configuration from the branch `release` of `example/infra`, but nothing fills that branch yet. May we switch on the job that proposes each merged change for it? No server changes by this; you approve each release yourself afterwards."

An answer.
Do not: "I traced through the retry logic; timeouts might fall into a category that isn't fully covered, though it's hard to say."
Do: "No: `fetch_with_backoff` retries only on 5xx, a timeout raises at once, and the caller in `sync.rs:112` does not catch it, so a slow network drops the sync silently."

## Neighbors

`preferences-documentation` has the structure of documents and the order in which a project's texts lead from its problem to its parts and back; `preferences-style-and-conventions` has formatting, names and code comments.
