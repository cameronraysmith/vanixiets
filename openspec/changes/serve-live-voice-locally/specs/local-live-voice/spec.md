## ADDED Requirements

### Requirement: A voice call is answered on the person's own machine

A voice call a person opens to their coding agent on a machine that runs the local voice model SHALL be heard, answered and spoken by that model on that machine, and SHALL send no audio, transcript or instruction off the machine.

**Discharged by**: `local-live-voice-interface` requirements `The bridge listens and connects on loopback only`, `The voice server runs offline on a Unix socket` and `Each omp home points live voice at loopback`.
**Relies on**: A713, A714, A715.

#### Scenario: A person speaks a short question

- **WHEN** a person on stibnite opens a voice call and asks a short factual question
- **THEN** the answer is spoken back from the local voice model, and the machine opens no connection to another host for the call

### Requirement: Real work reaches the session's model in the person's own words

When the local voice model hands a request on, the coding agent session SHALL receive the words the person spoke, transcribed, and not the voice model's restatement of them; the session's own model SHALL do the work, and its answer SHALL be spoken back to the person.

**Discharged by**: `local-live-voice-interface` requirement `A hand-off carries the transcription of the person's turn`.
**Relies on**: A714, A716.

#### Scenario: The person asks for work on code

- **WHEN** the person says "please refactor the payment module and run its tests" during a voice call
- **THEN** the session receives that sentence as transcribed, the session's model works on it, and its final answer is spoken back in the call

#### Scenario: The voice model restates the request more narrowly

- **WHEN** the voice model's hand-off argument names a narrower task than the person asked for
- **THEN** the session still receives the person's transcribed words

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
