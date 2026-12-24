## ADDED Requirements
### Requirement: Independent landing preview
The landing SHALL support light and dark preferences and keyboard operation on mobile and desktop.
#### Scenario: Visitor switches theme
- **WHEN** a visitor changes the system default using the theme button
- **THEN** the scene and controls follow that selection across reloads
#### Scenario: Visitor explores the meeting
- **WHEN** a visitor follows a summary or chat source
- **THEN** the transcript selects the corresponding line without using audio or microphone
#### Scenario: Visitor downloads
- **WHEN** either download link is selected
- **THEN** it targets the published arm64 image and install limitations are visible
