# YouTube transcripts

YouTube's captions garble names and drop punctuation, even in tracks labelled manual.
A checked transcript compares them with two speech models that run on this machine, and you settle the differences.

## Which transcript to make

| The request | Make |
|---|---|
| a summary, the gist, or a question the captions answer | captions only |
| quoting, publishing, or work that depends on names or exact wording; or the user asks for an accurate transcript | checked transcript |

For a checked transcript, first run `command -v transcribe-audio && transcribe-audio models status`:

- **The command is missing:** deliver captions only and say that a checked transcript needs `transcribe-audio`, a package of the repository this skill comes from; installing it is the user's decision.
- **The models are missing:** run `fetch`, deliver captions only with `--keep-audio` on the `render` below, and in the same reply ask before running `transcribe-audio models fetch`, which downloads about 9 GB; give the time the rest takes as well.
  If the user agrees, fetch the models and go on from "Reconciling the versions" in the same `<dir>`; if not, delete `<dir>/audio.wav`.
  Until they answer, the reply says where that file is and that it can be deleted.
- **Both are there:** run `fetch`, which prints the video's length, then tell the user how long the rest will take before you start it.
  The rest takes about 6 seconds per minute of video on an M-series Mac with 64 GB, plus your own time on the differences.
  The transcription has been tried only in English and only on Apple silicon; say so first if the video or the machine is another.

The program sends only the link to YouTube and the model revision to Hugging Face, and no audio or text anywhere; the text you read reaches your own model provider, as any file you read does.
Using a hosted transcriber instead is the user's choice to state, never yours.

## Getting the captions

With `transcribe-audio`, `fetch` gets the captions and the audio.
`<dir>` holds every working file: name a new one under the repository's `logs/`, or a temporary directory outside a repository.

```bash
transcribe-audio fetch "<url>" <dir>
```

For captions only, `transcribe-audio render <dir> --output "<output>.md"` finishes here; it writes the header and chapters and deletes the audio.
Go on to "Reporting".

If YouTube refuses the audio, `fetch` says so and keeps the captions: `render` them as above.
Tell the user why there is no checked transcript, and that the same `fetch` can be tried again later or that they can give you the audio file, which `transcribe-audio fetch <file> <new dir>` takes.

Without the command, use the harness's page reader if it returns the captions for a YouTube link (omp's `read` does, without `:raw`), otherwise:

```bash
env -u NODE_OPTIONS -u BUN_OPTIONS yt-dlp --ignore-config --no-plugin-dirs --no-playlist --print "%(title)s" --print "%(channel)s" "<url>"
env -u NODE_OPTIONS -u BUN_OPTIONS yt-dlp --ignore-config --no-plugin-dirs --no-playlist --list-subs "<url>"
env -u NODE_OPTIONS -u BUN_OPTIONS yt-dlp --ignore-config --no-plugin-dirs --no-playlist --skip-download \
  --write-subs --write-auto-subs --sub-langs "<track>" --sub-format json3 -o "<dir>/captions" "<url>"
jq -r '[.events[]?.segs[]?.utf8] | join("") | gsub("\\s+"; " ")' <dir>/captions.*.json3
```

`<track>` is one track in the video's own language: a manual one if the list has it, otherwise the automatic one named `<language>-orig`, such as `en-orig`; a dubbed video lists an `-orig` track for every language.
Asking for several at once can get the later ones refused with HTTP 429.
Get the text into the file with a script or a shell redirect, never by retyping it.
`transcribe-audio render` is not used here, because it needs the video details only `fetch` saves.
Add paragraph breaks and leave the wording as it is, visible errors included; write it under this header:

```markdown
# <title>

- Source: <url>
- Channel: <channel>
- Transcript: captions only, not checked
```

If there are no captions, or nothing here can get them, say that no transcript could be made and stop.

## Reconciling the versions

1. **Word list.** Write one name per line to `<dir>/names`: people, products, projects and terms the speakers are likely to say.
   Take them from the title, description and chapters in `<dir>/source.json` and from `<dir>/captions.txt`, where a garbled name often shows as an odd word; look up the right spelling.
   List only names you expect to be spoken, because the model can write a listed name nobody said; leave out ordinary words and phrases, because the model copies the list's capitals. The output's header prints the list.
2. **Transcribe.** `transcribe-audio run <dir> --terms <dir>/names`, as a background job for a video over 10 minutes.
   Exit status 75 means memory or another run did not free up in time: tell the user rather than retrying in a loop, and offer the captions, labelled as such, meanwhile.
3. **Compare.** `transcribe-audio compare <dir>` prints the places where the versions differ, each with its number; numbers skip.
   Decide what the speaker most likely said, from the sentence and the subject, not from which wording has more versions behind it, because two versions often share a mistake.
   Keep the speaker's own slips and grammar: "we was testing it" stays if that was said.
   Places where only the captions differ are counted but not listed, because the two models agree there.
   If the user names passages they will quote, also compare those passages with `<dir>/captions.txt`, and tell them where it reads differently.
   Take particular care with places marked `<negation>`, where a missed "not" reverses the meaning, and `<word list>`, where the draft may hold a name nobody said.
4. **Correct.** Read `<dir>/draft.txt` through for errors `compare` does not list, such as a sentence broken in the wrong spot.
   Then write `<dir>/corrections.json`; a place you leave out keeps the draft's wording:

   ```json
   [
     {"place": 7, "use": "cohere"},
     {"place": 12, "replace": "[unclear]"},
     {"find": "stage it", "replace": "stagit"}
   ]
   ```

   `use` takes `cohere` or `captions`; use `[unclear]` where the versions do not settle it.
   `find` changes text of `<dir>/draft.txt` outside the numbered places; it must occur exactly once, or as often as a `"times"` beside it says.
   `render` refuses a word that occurs in no version and not on the word list. It does not check that the word was said at that place, so that stays your judgement.
   When a name is missing from the list, look it up, then add it to `<dir>/terms.txt`, the copy of your list that `run` wrote and `compare` and `render` read; the place numbers stay the same.
5. **Render.** `transcribe-audio render <dir> --corrections <dir>/corrections.json --output "<output>.md"`.
   The output file is the transcript; the rest of `<dir>` is working material.
   The audio is deleted; pass `--keep-audio` if the user wants it.
6. **Read the output through.** If something still reads wrong, add to `corrections.json`, render again, which works without the audio, and check the lines you changed.

## Reporting

Tell the user:

- which kind of transcript it is, repeating the header's `Transcript:` line; no person has checked it against the audio, so claim no accuracy figure;
- the passages left `[unclear]` and the corrections you were least sure of, or for captions only, the errors you can see;
- if the video has several speakers, that the text does not say who is speaking; do not guess;
- if they mean to quote it, to listen to each passage first, with a link to its second (`&t=<seconds>`; `<dir>/timing.json` lists each caption word with the second it starts); for captions only, say that it is not fit for quoting.

## Another transcriber

`transcribe-audio` takes a link or an audio file and a list of names, and returns the text of each version, their differences and the markdown.
Another program can replace it if it runs locally and gives a second, independent version to compare; the steps above stay the same.
