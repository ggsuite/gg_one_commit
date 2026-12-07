# Changelog

## Unreleased

### Changed

- Read the platform of the Flutter check from the delegate

WarnOutdatedFlutter takes operating system and environment from GgPlatformDelegate, so it can be constructed without dart:io's Platform

## 2.14.0 - 2026-12-07

### Changed

- Warn about an outdated Flutter in can commit

## 2.13.0 - 2026-12-02

## 2.12.1 - 2026-12-02

### Changed

- Upgrade the SDK and the DNA and run migrate_doc_structure.dart
- Write and commit the generated version file and its test in gg can commit, so the checks cover them before a publish
- Run the DNA check tests on Windows too

## 2.12.0 - 2026-11-24

### Changed

- Place the DNA check before every commit

### Removed

- Commit the placed DNA check and name what it lacks

## 2.11.0 - 2026-11-23

### Changed

- Upgrade the SDK, the dependencies and the DNA
- Let typescript move like every other dependency

## 2.10.1 - 2026-11-15

### Added

- Add the blog post about the majorVersions default

### Changed

- Document that upgrades cross majors only on request

## 2.10.0 - 2026-11-12

### Added

- Add blog post and README section for gg_rc.jsonc

### Changed

- Respect .gg/gg_rc.jsonc in upgrade and can commit
- Read the settings from .gg/gg_rc.jsonc
- Drop resolved open point from the blog post
- Use RepoGgRc from gg_one_core
- Read the repository settings from .gg/gg_rc with GgRc
- Name gg_multi_commit as a user in index.jsonc

## 2.9.1 - 2026-11-06

### Changed

- Tighten dependencies

## 2.9.0 - 2026-10-29

### Changed

- Edit commit messages, merge messages and version increments of all repos in one JSON file in VS Code

## 2.8.7 - 2026-10-28

### Changed

- Run flutter through the shell in gg one do upgrade deps, so Windows finds flutter.bat

## 2.8.6 - 2026-10-19

## 2.8.5 - 2026-10-16

## 2.8.4 - 2026-10-14

### Fixed

- Fix invalid YAML in the do commit test fixtures

## 2.8.3 - 2026-10-14

## 2.8.2 - 2026-10-06

### Changed

- Merge main
- Upgrade_dependencies

## 2.8.1 - 2026-10-06

### Changed

- Upgrade dependencies

## 2.8.0 - 2026-10-04

### Changed

- `gg do commit` does nothing when the working tree is clean and every commit
the ticket contributes is a gg system commit: no CHANGELOG entry is invented
and no commit under the user's message is written, which used to keep
`PublishSkipCheck` from skipping a release nobody needed. `--force` writes the
entry anyway — the escape hatch for a release a dependency bump forces, or a
changelog repaired on the default branch

## 2.7.2 - 2026-09-30

## 2.7.1 - 2026-09-28

## 2.7.0 - 2026-09-25

### Changed

- Retry a push the remote dropped: do push runs its pushes through gg_git's GitRetry (transient transport errors such as a closed connection or GitHub's SSH throttling)

## 2.6.4 - 2026-09-24

### Changed

- Retry dart pub upgrade on a git race in the pub cache

## 2.6.3 - 2026-09-23

## 2.6.2 - 2026-09-22

### Changed

- "Quiet
- "Tighten

## 2.6.1 - 2026-09-14

## 2.6.0 - 2026-09-11

### Fixed

- `gg one do create ticket` moves unpushed commits relative to the repository's default branch instead of `origin/main`

## 2.5.0 - 2026-09-11

### Added

- `can commit` fails when `CHANGELOG.md` lists a version above the manifest version

### Fixed

- The Node upgrade and the repository url lookup skip a `package.json` without a valid `name`

## 2.4.1 - 2026-09-09

### Changed

- Create CHANGELOG.md when it is missing instead of failing with PathNotFound

## 2.4.0 - 2026-09-02

### Changed

- Use ggwsm in pipelines
- Install the dna_ggsuite DNA

## 2.3.0 - 2026-08-14

### Changed

- Rework copyright headers

### Fixed

- Cleanup copy right headers. Update to dart 3.13. Auto fixes.
- Cleanup copy right headers. Update to dart 3.13. Auto fixes. Setup quick-check pipeline.

## 2.2.3 - 2026-08-11

### Changed

- Provide gg via npm
- Fix shell changes

## 2.2.2 - 2026-08-10

### Fixed

- Various fixes

## 2.2.1 - 2026-08-10

### Removed

- Merge .ticket with ticket.json. Remove usage of .ticket

## 2.2.0 - 2026-08-09

### Changed

- Improve commit behavior
- Move gg commit conventions from gg_git to gg_one_core
- Record the doCommit state in system commits again

## 2.1.0 - 2026-08-09

### Changed

- `gg do upgrade deps` upgrades **every ecosystem a repository has**. A
`package.json` is now upgraded with the project's package manager
(`pnpm update [--latest]`, `yarn upgrade [--latest]`, `npm update`), and a
*hybrid* runs that in addition to `dart pub upgrade`. Before, the command
returned early without a `pubspec.yaml`, so a TypeScript repository was never
upgraded at all and a hybrid only ever saw its Dart side move. `--latest` is
gated on the existing `--major-versions` flag.
- The node upgrade holds the packages of `pinnedNpmVersions` at their fixed
version afterwards — today `typescript@6`. `pnpm update --latest` crosses every
major boundary, and TypeScript 7 is a breaking rewrite the toolchain is not
ready for, so the generic update is followed by
`pnpm update --save-exact typescript@6`, which also brings a repository that
already drifted past the pin back down (verified: a declared `~7.0.2` ends up
at `6.0.3`). No `--latest` on that second call — pnpm refuses it together with
an explicit spec (`ERR_PNPM_LATEST_WITH_SPEC`). The pin runs regardless of
`--major-versions` (it states which version the repository must be on, it is
not an upgrade policy) and only for packages the repository really declares —
installing one it never declared would add it.
- The Flutter executable is picked with `detectProjectType` instead of
`checkProjectType`. The latter reports *any* hybrid as TypeScript, so a hybrid
Flutter repository silently got `dart pub upgrade` and could not resolve its
`sdk: flutter` dependencies.
- A dependency spec the node upgrade turned into a **local** reference
(`link:`/`file:`/`workspace:`) is restored to the published constraint it had.
pnpm resolves a dependency through the `overrides` of `pnpm-workspace.yaml` and
writes the *resolved* spec back into `package.json`, so in a ticket workspace an
upgrade silently replaced e.g. `^1.0.1` with
`link:../../ggsuite/base_dna` — a path nobody outside the workspace can
resolve. `gg can merge` then refused to merge the repository, and publishing it
would have shipped a broken manifest. Specs that were already local before the
upgrade are left alone.
- A `pnpm-workspace.yaml` the node upgrade rewrote is restored, with a warning.
In a ticket workspace its `overrides` section redirects siblings to `link:../…`,
and pnpm is known to rewrite such specs to `file:` — which copies instead of
symlinking, so edits in a sibling would silently stop propagating mid-ticket.
- Allow to publish hybrid packages

## 2.0.0 - 2026-08-08

### Changed

- Allow to pass custom options to exec of dir commands.

## 1.0.1 - 2026-08-05

### Added

- Daily repo flows of the gg_one tool family, extracted from gg_one: the commit, push, dependency upgrade and ticket flows with their `can_*`/`did_*` counterparts, plus the ocean folder guard and the repository url helper.
- Add the missing example to each new package

### Changed

- Split gg_one into gg_one_core, gg_one_commit, gg_one_merge and gg_one_do_publish
