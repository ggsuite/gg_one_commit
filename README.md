# gg_one_commit

Daily repo flows of the gg_one tool family - committing, pushing, upgrading dependencies and creating ticket branches.

## Outdated Flutter

In a Dart or Flutter project `can commit` warns first when a newer stable
Flutter version is available and asks to install it with `flutter upgrade`.
The newest version is looked up at most once a day and kept in
`~/.gg/flutter_latest_stable.json`. The warning never fails the check:
without Flutter, on another channel than stable or offline it stays silent.

## Repository settings

The repository's `.gg/gg_rc` (gg_one_core's `GgRc`, created with its
defaults by `do upgrade deps` when missing):

```json
{
  "do": { "upgrade": { "deps": { "majorVersions": true } } },
  "can": { "commit": { "checks": false } }
}
```

- `do.upgrade.deps.majorVersions` — off by default: `do upgrade deps` runs
  without `--major-versions` / `--latest`. `true` lets the upgrade of this
  repository cross major versions. An explicit `--[no-]major-versions` still
  wins. A `.gg/gg_rc` written by an older version spells out `true`
- `can.commit.checks: false` — `can commit` skips its checks, so everything
  is committed
- Both belong to one repository: `~/.gg_rc` cannot set them
