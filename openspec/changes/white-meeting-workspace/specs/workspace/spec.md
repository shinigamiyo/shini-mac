## ADDED Requirements
### Requirement: Independent Mac application
Shini Light SHALL use its own identifier, local store, settings and credentials and preserve the original installation.
#### Scenario: First launch
- **WHEN** Shini Light opens without an existing profile
- **THEN** it opens an empty local workspace without example meetings, accounts, preset people or avatars. Compatible installed model weights may be used read-only. The app does not import any personal data from the original profile.

#### Scenario: Existing local audio
- **WHEN** a person chooses a supported file and an installed local recognizer
- **THEN** the standard import, transcription, persistence and review path remains available without signing in

### Requirement: Explicit capture
The day view SHALL show selected calendar events and allow a manual start.
#### Scenario: Joining a meeting
- **WHEN** the person opens preparation
- **THEN** the title is populated and capture requires explicit selection and consent, including after switching sources
#### Scenario: Active session
- **WHEN** the user marks a question, task or decision
- **THEN** an annotation can be saved with the current time and recording can be paused or ended

### Requirement: Review and sharing
Shini SHALL distinguish private notes, editable tasks, review, copying, postponement and reported delivery.
#### Scenario: Verify a deadline
- **WHEN** someone chooses a task timestamp
- **THEN** Shini can reveal its supporting utterance even if audio is unavailable
#### Scenario: Copy
- **WHEN** a user copies the reviewed text
- **THEN** private notes are excluded and only a separate human action can mark the result as sent
#### Scenario: Resume
- **WHEN** the user returns after deferring the handoff
- **THEN** the review queue still shows the pending meeting and a reminder can surface
#### Scenario: Updated content
- **WHEN** confirmed content changes
- **THEN** a previously copied version no longer counts as the latest reviewed text

### Requirement: Accessible layout
The interface SHALL retain search, chat, source verification and settings on a narrow window and in both themes.
#### Scenario: Long title
- **WHEN** the title wraps at compact width
- **THEN** navigation remains available and the primary action is reachable
