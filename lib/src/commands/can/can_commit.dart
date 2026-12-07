// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'package:gg_one_core/gg_one_core.dart';

import 'ensure_dna_check.dart';
import 'ensure_version_file.dart';
import 'warn_outdated_flutter.dart';

import 'dart:io';

import 'package:gg_args/gg_args.dart';
import 'package:gg_log/gg_log.dart';
import 'package:matcher/expect.dart';
import 'package:mocktail/mocktail.dart';

/// Are the last changes ready for »git commit«?
class CanCommit extends CommandCluster {
  /// Constructor
  CanCommit({
    required super.ggLog,
    Checks? checks,
    EnsureDnaCheck? ensureDnaCheck,
    EnsureVersionFile? ensureVersionFile,
    WarnOutdatedFlutter? warnOutdatedFlutter,
    super.name = 'commit',
    super.description = 'Check if this repo can be committed',
    super.shortDescription = 'Can commit?',
    super.stateKey = 'canCommit',
  }) : super(
         checksSetting: GgRc.commitChecks,
         commands: _checks(
           checks,
           ensureDnaCheck,
           ensureVersionFile,
           warnOutdatedFlutter,
           ggLog,
         ),
       );

  // ...........................................................................
  static List<DirCommand<void>> _checks(
    Checks? checks,
    EnsureDnaCheck? ensureDnaCheck,
    EnsureVersionFile? ensureVersionFile,
    WarnOutdatedFlutter? warnOutdatedFlutter,
    GgLog ggLog,
  ) {
    checks ??= Checks(ggLog: ggLog);

    return [
      // First, so the hint to upgrade Flutter shows before the results of the
      // checks it may explain. Only warns, never fails.
      warnOutdatedFlutter ?? WarnOutdatedFlutter(ggLog: ggLog),
      // Before the tests: they run the DNA check it places.
      ensureDnaCheck ?? EnsureDnaCheck(ggLog: ggLog),
      // Before analyze and the tests: they check the version files.
      ensureVersionFile ?? EnsureVersionFile(ggLog: ggLog),
      checks.pubGetOffline,
      checks.analyze,
      checks.format,
      // Bridge repos are built before their tests run, because their Dart side
      // and their tests consume the compiled TypeScript output (dist/). A
      // no-op for every other project type.
      checks.build,
      checks.tests,
      checks.packageJsonScripts,
      // A CHANGELOG.md section above the manifest version would be shipped
      // under a version the release never produces, so it is refused before
      // it is committed.
      checks.noFutureVersions,
    ];
  }
}

// .............................................................................
/// A mocktail mock
class MockCanCommit extends MockDirCommand<void> implements CanCommit {
  /// Makes [exec] successful or not
  @override
  void mockExec({
    required void result,
    Directory? directory,
    GgLog? ggLog,
    bool? force,
    bool? saveState,
    bool doThrow = false,
    String? message,
  }) {
    when(
      () => exec(
        directory: any(
          named: 'directory',
          that: predicate<Directory>(
            (d) => directory == null || d.path == directory.path,
          ),
        ),
        ggLog: ggLog ?? any(named: 'ggLog'),
        force: force,
        saveState: saveState,
      ),
    ).thenAnswer((invocation) async {
      return defaultReaction(
        doThrow: doThrow,
        invocation: invocation,
        result: null,
        message: message,
      );
    });
  }

  // ...........................................................................
  /// Mocks the result of the get command
  @override
  void mockGet({
    required void result,
    Directory? directory,
    GgLog? ggLog,
    bool? force,
    bool? saveState,
    bool doThrow = false,
    String? message,
  }) {
    when(
      () => get(
        ggLog: ggLog ?? any(named: 'ggLog'),
        directory: any(
          named: 'directory',
          that: predicate<Directory>(
            (d) => directory == null || d.path == directory.path,
          ),
        ),
        saveState: saveState,
        force: force,
      ),
    ).thenAnswer((invocation) async {
      return defaultReaction(
        doThrow: doThrow,
        invocation: invocation,
        result: null,
        message: message,
      );
    });
  }
}
