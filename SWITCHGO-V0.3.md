# switchGO v0.3 — Account management update

Built from the successful v0.2 corrective build (9c77ae2).

## Features
- Account-first dashboard with profile, favourite and folder counts.
- Favourite / pin accounts, searchable nicknames, folder categories, recent launch requests, one-tap launch and editable profiles.
- Manual trainer level, team, login provider, notes and selectable icon.
- Four dashboard themes (Mint, Ocean, Violet, Ember).
- Optional manager-only device-owner authentication, fail-closed when device passcode unavailable. Original LiveContainer guest access remains independent.
- Read-only, on-demand local private-container storage estimation.
- JSON metadata backup and confirmed restore by existing container ID in the same guest installation. No password, token, Keychain, game data or session export.
- Profile display nicknames are separate from the original LiveContainer folder identity; no container renaming or migration.
- Existing IPA packaging, bundle ID, entitlements, URL scheme, signing settings and container creation/launch code are retained.

## Test on an existing installation
1. Sideload the standalone IPA through the same AltStore account without uninstalling the prior build.
2. Confirm original profiles appear and each still launches.
3. Favourite, edit, filter by folder, and restart. Confirm metadata persists.
4. Choose a theme; enable and test manager lock after backgrounding; disable with device authentication.
5. Export a JSON backup, change metadata, restore the backup, verify matching metadata.
6. Calculate storage; verify it does not change files. Add a new test profile and sign in normally.
7. Check Guest apps, signing and original app settings remain accessible.

## Limits
Launch recency records a launch request, not confirmation of successful game authentication. Categories are derived from profile assignments; empty folders are not separately stored. Backup restore requires existing profile IDs. Manager locking is UI access control, not encrypted metadata or a lock on the entire LiveContainer host. Bulk onboarding and automated authentication are deferred. Device and compilation testing required; the v0.2 branch remains available.

## Versioned releases
Normal builds produce workflow artifacts rather than publishing a release. After testing the IPA on a phone, run Xcode - Build on the go-switch-v0.3 branch and select the optional draft switchGO v0.3 release input. This prepares a versioned draft release with the standalone IPA and this changelog, without publishing it. Leave the input off during development builds. Review the draft before publication.
