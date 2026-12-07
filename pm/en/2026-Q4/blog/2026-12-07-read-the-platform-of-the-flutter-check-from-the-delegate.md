<!--
@license
Copyright (c) ggsuite

Use of this source code is governed by terms that can be
found in the LICENSE file in the root of this package.
-->

# Read the platform of the Flutter check from the delegate

## Motivation

- gg runs embedded as well, compiled to WebAssembly, where `Platform` of
  `dart:io` does not exist.
- `WarnOutdatedFlutter` read operating system and environment from there
  when it was created, and stopped the embedded gg at its start.

## Strategy

- Read both from `GgPlatformDelegate`, which the host fills.
- Keep the check unchanged on the native platforms.

## WarnOutdatedFlutter

- The default operating system and environment come from
  `GgPlatformDelegate.current`.
- A test checks that a delegate of its own is used.

## Open Points

- `fetchText` still opens its connection with `dart:io`.
