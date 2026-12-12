## ADDED Requirements

### Requirement: A voice call is answered on the person's own machine

A voice call a person opens to their coding agent on a machine that runs the local voice model SHALL be heard and spoken by that model on that machine, and the call SHALL send no audio off the machine. A handed-on turn's transcription goes to the session's own model, wherever that model runs, as typed prompts do.

**Discharged by**: `local-live-voice-interface` requirements `The bridge listens and connects on loopback only`, `The voice server runs offline on a Unix socket` and `Each omp home points live voice at loopback`.
**Relies on**: A713, A714, A715.

#### Scenario: A person greets the voice

- **WHEN** a person on stibnite opens a voice call and says "hello, can you hear me?"
- **THEN** the answer is spoken back from the local voice model, and the machine opens no connection to another host for the call

#### Scenario: A person asks a short factual question

- **WHEN** a person asks "what is the capital of France?" during a voice call
- **THEN** the question is handed to the session's model like any other, and its answer is spoken back; the voice model does not answer it

### Requirement: Real work reaches the session's model in the person's own words

When the person asks anything beyond a greeting, thanks, goodbye or check of the call, the coding agent session SHALL receive the words the person spoke, transcribed, as one thought however many short pauses it holds, and the local voice model SHALL not answer it from its own knowledge; the session's own model SHALL answer or do the work, and its answer SHALL be read back to the person as written.

**Discharged by**: `local-live-voice-interface` requirements `A hand-off carries the transcription of the person's whole thought` and `The delegation's final answer is read aloud as written`.
**Relies on**: A714. The fixed rule exists because of A716.

#### Scenario: The person asks for work on code

- **WHEN** the person says "please refactor the payment module and run its tests" during a voice call
- **THEN** the session receives that sentence as transcribed, the session's model works on it, and its final answer is spoken back in the call

#### Scenario: The person asks about their own work

- **WHEN** the person asks "what's X42?" during a voice call, X42 being a code from their own notes
- **THEN** the session receives that question and its model answers it; the voice model does not

### Requirement: Nothing runs between calls

The local voice model SHALL not be loaded, and no program of this feature SHALL run, from login until a person's first voice call, nor once no call has been open for five minutes.

**Discharged by**: `local-live-voice-interface` requirement `The bridge starts on a connection and exits when idle`.
**Relies on**: A717.

#### Scenario: A person logs in and does not call

- **WHEN** a person logs in on stibnite and opens no voice call
- **THEN** neither the bridge nor the voice model is running

### Requirement: No machine sends voice calls to a third party by default

A machine of this fleet whose person has not chosen a remote voice service SHALL not send a voice call to any party other than itself, whether or not an account for a remote voice service is signed in.

**Discharged by**: `local-live-voice-interface` requirements `Each omp home points live voice at loopback` and `The routing judgement holds live voice to loopback`.
**Relies on**: A713.

#### Scenario: A home without the local voice model is signed in to OpenAI

- **WHEN** a person on a machine without the local voice model signs in to OpenAI in their coding agent and opens a voice call
- **THEN** the call fails to connect and nothing is sent to OpenAI
