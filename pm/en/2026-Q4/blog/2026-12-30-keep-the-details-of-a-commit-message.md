<!--
@license
Copyright (c) ggsuite

Use of this source code is governed by terms that can be
found in the LICENSE file in the root of this package.
-->

# Keep the details of a commit message

## Motivation

- `gg do commit` takes the message from `nextCommitMessage`: a first line and
  optional details. The details got lost from CHANGELOG.md with the next
  commit or the release
- Whoever reads the changelog of a release needs them: they name the changes
  behind the summary

## Strategy

- Leave the writing to `Add` of `gg_changelog`, which now logs each line of a
  message as a list entry of its own
- Keep a commit with several lines as safe to repeat as one with a single line

## Implementation

- `DoCommit` looked for the complete message in CHANGELOG.md to find out
  whether it is logged already. A message with several lines is not found
  that way anymore, as its lines are separate entries
- So `DoCommit` also asks `Add`, which returns `false` when every line is
  listed already. Then there is nothing to write and nothing to commit
- Without this, repeating a commit on a pushed branch would fail, because git
  has nothing to commit
- Two tests cover it: the details stay with the next commit, and repeating the
  message on a pushed branch commits nothing

## Dependency updates

- `gg_changelog`: `Add` writes one list entry per line, skips the lines that
  are listed already and leaves the file untouched when none is left

## Open Points

- None
