// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'dart:io';

import 'package:gg_args/gg_args.dart';
import 'package:gg_console_colors/gg_console_colors.dart';
import 'package:gg_git/gg_git.dart' show GitStatus, IsFeatureBranch;
import 'package:gg_log/gg_log.dart';
import 'package:gg_one_core/gg_one_core.dart'
    show GgSystemCommit, ggOwnedPathPatterns;
import 'package:gg_version/gg_version.dart' show WriteVersionFile;
import 'package:path/path.dart' as p;

import '../../tools/ocean_folder_guard.dart';

// #############################################################################
/// Writes the generated version file and its mirror test before the checks
/// run, so a commit checks what a publish would write. On a feature branch
/// they are committed right away as [commitMessage].
class EnsureVersionFile extends DirCommand<void> {
  /// Constructor.
  EnsureVersionFile({
    required super.ggLog,
    WriteVersionFile? writeVersionFile,
    GgSystemCommit? systemCommit,
    IsFeatureBranch? isFeatureBranch,
    GitStatus? gitStatus,
  }) : _writeVersionFile = writeVersionFile ?? WriteVersionFile(ggLog: ggLog),
       _systemCommit = systemCommit ?? GgSystemCommit(ggLog: ggLog),
       _isFeatureBranch = isFeatureBranch ?? IsFeatureBranch(ggLog: ggLog),
       _gitStatus = gitStatus ?? GitStatus(ggLog: ggLog),
       super(
         name: 'ensure-version-file',
         description: 'Writes the generated version file and its test.',
       );

  /// Example instance for tests — logs to `print`.
  factory EnsureVersionFile.example() => EnsureVersionFile(ggLog: print);

  // ...........................................................................
  @override
  Future<void> get({required Directory directory, required GgLog ggLog}) async {
    if (isInOceanFolder(directory)) return;

    final written = await _write(directory, ggLog);
    for (final path in written) {
      ggLog(cDetail('✓ Wrote $path'));
    }
    if (written.contains('package.json')) ggLog(yellow(nodeTypesHint));

    try {
      if (!await _isFeatureBranch.get(directory: directory, ggLog: _quiet)) {
        return;
      }
      await _commit(directory, written, ggLog);
    } on Object catch (e) {
      ggLog(yellow('Could not commit the version file ($e) — commit it.'));
    }
  }

  // ...........................................................................
  /// Message of the commit that carries the version file and its test.
  static const String commitMessage = '#gg: Version file';

  /// Next step after the mirror test needed `@types/node`.
  static const String nodeTypesHint =
      'Added "@types/node" to package.json for the version test: '
      'run "pnpm install" and commit package.json.';

  // ######################
  // Private
  // ######################

  final WriteVersionFile _writeVersionFile;
  final GgSystemCommit _systemCommit;
  final IsFeatureBranch _isFeatureBranch;
  final GitStatus _gitStatus;

  // ...........................................................................
  static void _quiet(String _) {}

  // ...........................................................................
  /// The repo-relative paths written; a manifest without version writes none.
  Future<List<String>> _write(Directory directory, GgLog ggLog) async {
    final List<File> files;
    try {
      files = await _writeVersionFile.apply(
        directory: directory,
        ggLog: _quiet,
      );
    } on Exception catch (e) {
      if (!'$e'.contains('"version:" not found')) {
        ggLog(yellow('No version file written: $e'));
      }
      return [];
    }

    return files
        .map((f) => p.relative(f.path, from: directory.path))
        .map((path) => path.replaceAll(r'\', '/'))
        .toList();
  }

  // ...........................................................................
  /// Commits every changed version file, or nothing when one of [written]
  /// lies where gg does not own it.
  Future<void> _commit(
    Directory directory,
    List<String> written,
    GgLog ggLog,
  ) async {
    final files = written.where((path) => path != 'package.json').toList();
    if (!files.every(_isVersionFile)) {
      ggLog(cDetail('Commit ${files.join(', ')} with your next commit.'));
      return;
    }

    final entries = await _gitStatus.get(directory: directory, ggLog: _quiet);
    final paths = entries
        .expand((entry) => entry.paths)
        .where(_isVersionFile)
        .toList();
    if (paths.isEmpty) return;

    await _systemCommit.commit(
      directory: directory,
      ggLog: _quiet,
      message: commitMessage,
      paths: paths,
      keepForeignChanges: true,
    );
  }

  // ...........................................................................
  static bool _isVersionFile(String path) =>
      ggOwnedPathPatterns.any((pattern) => pattern.hasMatch(path));
}

// .............................................................................
/// A mocktail mock.
class MockEnsureVersionFile extends MockDirCommand<void>
    implements EnsureVersionFile {}
