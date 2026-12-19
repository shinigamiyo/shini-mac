## ADDED Requirements

### Requirement: Source and distribution boundary
The public project SHALL publish a fresh source tree with third-party notices, build instructions and synthetic fixtures only.

#### Scenario: Anonymous source access
- **WHEN** a reader opens the repository and release tag
- **THEN** they can retrieve the same reviewed tree, with no inherited development history, secrets, private paths, recordings or model packs

### Requirement: Independent Mac package
The release tool SHALL assemble the complete Notebook for arm64 macOS 15+ from checked dependencies without installing it.

#### Scenario: Validate a candidate
- **WHEN** a new image is built
- **THEN** verify code integrity and dependency targets and provide a SHA-256 digest for the exact disk image

#### Scenario: No Developer ID
- **WHEN** the developer lacks a distribution certificate
- **THEN** state that the app is signed ad hoc and not notarized, report the system assessment and never weaken security or replace an existing installation

### Requirement: Direct download and attribution
The product site SHALL preserve its interactive example and link to source, download, installation, developer and case study.

#### Scenario: Download without an account
- **WHEN** a visitor follows the primary action without JavaScript or authentication
- **THEN** it points directly to a public versioned disk image with identical bytes to the one built from the release source
