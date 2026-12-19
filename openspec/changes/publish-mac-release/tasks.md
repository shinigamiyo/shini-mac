## 1. Release checklist
- [x] 1.1 Audit source, assets, licenses and public history
- [x] 1.2 Assemble and verify isolated Notebook and disk image
- [x] 1.3 Run offline tests and document the installation boundary
- [x] 1.4 Validate versioned download targets, navigation and demo

## Verification

- [Release checks and limitations](../../../docs/release.md). Build 24 tested on Apple silicon using the built-in fictional meeting in an empty profile.
- The landing test checks both links against the version from Info.plist. Desktop and 320 px layouts, the installation link and the chat jump to a transcript line were checked in a browser.
- Publication requires an additional anonymous download of the live image and comparison with the published SHA-256. A successful download does not establish a Gatekeeper pass.
