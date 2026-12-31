# transcribe-audio

Transcribes a video or audio file with two speech models that run on this machine, lists where their results and YouTube's captions differ, and writes a markdown transcript from the corrections its user chooses.
Captions garble names; one model alone makes errors that read as normal text.
Comparing versions finds both, and the program leaves the judgement to its user, usually an agent.

## Commands

| Command | Does |
|---|---|
| `transcribe-audio models fetch` | downloads the two models, about 9 GB, and checks them |
| `transcribe-audio models status` | prints the models' paths, or says they are missing |
| `transcribe-audio fetch <url or file> <dir>` | puts `audio.wav`, `source.json` and any captions in `<dir>` |
| `transcribe-audio run <dir> --terms <file>` | writes `qwen.txt` and `cohere.txt` |
| `transcribe-audio compare <dir>` | writes `draft.txt` and prints the numbered places where the versions differ |
| `transcribe-audio render <dir> [--corrections <file>] --output <file>` | writes the markdown and deletes `audio.wav`, unless `--keep-audio` is given |

`fetch` accepts links on `youtube.com`, `www.youtube.com`, `m.youtube.com`, `music.youtube.com` and `youtu.be`; for anything else, download the audio and pass the file.
When YouTube refuses the audio, it exits 1 but keeps the captions, which `render` can write; the same `fetch` can be tried again later, and then writes `captions.txt` again from YouTube.
It ignores the user's yt-dlp configuration and plugins, which could run commands or change where files go.

`--terms` names a file with one expected name per line; an empty file is allowed.
Only Qwen3-ASR takes the names. It can also write a listed name that nobody said, so `compare` marks those places `<word list>`, and places where the versions disagree about a "not" `<negation>`.

`--corrections` names a JSON list, and places not in it keep the draft's wording:

```json
[
  {"place": 7, "use": "cohere"},
  {"place": 12, "replace": "[unclear]"},
  {"find": "stage it", "replace": "stagit"}
]
```

`place` is a number `compare` printed, which stays the same when the word list changes, and `use` names the version to take there.
`find` is text of `draft.txt`, for an error no version shows.
`render` applies all corrections or none. It refuses a `find` that does not occur exactly once, or exactly `times` times when that is given, and new wording that is in no version, not on the word list and not `[unclear]`.
A directory with captions and no model output renders without corrections, and its header says "captions only, not checked".

Exit status is 0 on success, 75 when memory or another run did not free up within 10 minutes, 130 on Ctrl-C, 143 on SIGTERM, 129 on SIGHUP, 2 on a usage error, and 1 otherwise.

## What it stores and sends

Audio and text are written only under the directory named on the command line.
Outside it, the program writes the models to the Hugging Face cache, which the `hf` command and llama.cpp share, and a lock, a record of verified files and llama-server's socket to `$XDG_STATE_HOME/transcribe-audio`.
YouTube receives the link and Hugging Face the model revision; audio and text never leave the machine.

## The model server

`run` starts one `llama-server` per model and stops it when it ends, fails or is told to stop.
The server listens on a Unix socket in `$XDG_STATE_HOME/transcribe-audio`, a directory only this account can open, and on no network port.
Any process of the same account can use the server while a run lasts, as it can read the audio and the transcript on disk; that is the trust the tool assumes.
After a SIGKILL the server keeps running with its memory held: `pgrep -fl transcribe-audio/llama.sock` finds it, and `kill <pid>` stops it.

## Models

`models.json` pins each file's repository, revision, size and SHA-256.
Every file is GGUF, a data format; formats that can carry code, such as pickle, are not accepted.
A file with another hash is refused and left in place, because other tools share the cache.
Changing a revision is reviewed like a lock bump: read what changed in the model repository before it lands, and transcribe a known video again.
No build or check downloads or loads a model.

## Memory

The models run one after the other, and one run at a time per user.
Before loading a model the program waits for 8 GiB of available memory; on a host with no more than that in total it exits at once.
It is for workstations, not for the fleet's servers, whose free memory is the build service's headroom.

## Limitations

Transcription has been tried only in English and only on Apple silicon.
Qwen gets pieces of up to 2 minutes, because on longer ones it began to ignore the word list or stopped punctuating; Cohere gets up to 35 seconds, the most llama-server accepts for it.
