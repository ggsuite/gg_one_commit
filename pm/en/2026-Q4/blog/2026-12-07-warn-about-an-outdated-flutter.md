<!--
@license
Copyright (c) ggsuite

Use of this source code is governed by terms that can be
found in the LICENSE file in the root of this package.
-->

# Warn about an outdated Flutter

## Motivation

- CI usually builds with the newest stable Flutter. A developer on an older
  one sees `can commit` pass locally while CI fails on new lints or
  deprecations
- Nobody noticed a new Flutter release until something broke. `can commit`
  runs before every commit and is the natural place to point it out

## Strategy

- Add a check `WarnOutdatedFlutter` and run it first in `can commit`
- Run it only in Dart and Flutter projects
- Only warn and never fail the check: an outdated Flutter is a hint, not a
  reason to block a commit
- Keep it cheap: ask the network at most once a day, and once per process
- Stay silent whenever the answer is unclear

## Implementation

- The project type comes from gg_lang's `detectProjectType(...).isDartFamily`;
  TypeScript projects and folders without manifest are skipped
- The installed version comes from `flutter --version --machine`; only the
  stable channel is compared
- The newest stable version comes from the Flutter release list
  `releases_<os>.json` (`current_release.stable` resolved to its version)
- The answer is kept in `~/.gg/flutter_latest_stable.json` for a day
- Versions are compared as `major.minor.patch`; anything else counts as not
  newer
- Without Flutter, offline, or with an unexpected answer the check logs
  nothing. A static memo lets a check over many repositories look up and
  warn a single time

## Result

- In a Dart or Flutter project with an older Flutter, `can commit` prints:
  `Flutter 3.50.1 is outdated: 3.50.2 is available. Please install it with
  "flutter upgrade".`
- With a cached answer the check takes about 0.3 s, mostly
  `flutter --version`
- 100 % coverage; the HTTP download is tested against a local server

## Open Points

- No setting to switch the warning off yet
- The Dart SDK of a Dart-only setup without Flutter is not checked
