// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'dart:io';

import 'package:gg_args/gg_args.dart';
import 'package:gg_console_colors/gg_console_colors.dart';
import 'package:gg_git/gg_git.dart' show GitStatus, IsFeatureBranch;
import 'package:gg_lang/gg_lang.dart' show ManifestException;
import 'package:gg_log/gg_log.dart';
import 'package:gg_one_core/gg_one_core.dart'
    show GgSystemCommit, isGgOwnedPath;
import 'package:gg_version/gg_version.dart' show WriteVersionFile;
import 'package:path/path.dart' as p;

import '../../tools/ocean_folder_guard.dart';

/// The repo-relative paths written by and belonging to the version file layout.
typedef _VersionFiles = ({List<String> written, List<String> layout});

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

  // ...........................................................................
  @override
  Future<void> get({required Directory directory, required GgLog ggLog}) async {
    if (isInOceanFolder(directory)) return;

    final files = await _sync(directory, ggLog);
    for (final path in files.written) {
      ggLog(cDetail('✓ Wrote $path'));
    }
    if (files.written.contains('package.json')) ggLog(yellow(nodeTypesHint));

    try {
      if (!await _isFeatureBranch.get(directory: directory, ggLog: _quiet)) {
        return;
      }
      await _commit(directory, files, ggLog);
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

  /// Example instance for tests — logs to `print`.
  factory EnsureVersionFile.example() => EnsureVersionFile(ggLog: print);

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
  /// Writes the version files; a manifest without version has none.
  Future<_VersionFiles> _sync(Directory directory, GgLog ggLog) async {
    const _VersionFiles none = (written: [], layout: []);
    try {
      final result = await _writeVersionFile.sync(
        directory: directory,
        ggLog: _quiet,
      );
      return (
        written: _relative(result.written, directory),
        layout: _relative(result.layout, directory),
      );
    } on ManifestException {
      return none;
    } on Exception catch (e) {
      ggLog(yellow('No version file written: $e'));
      return none;
    }
  }

  // ...........................................................................
  static List<String> _relative(List<File> files, Directory directory) => files
      .map((f) => p.relative(f.path, from: directory.path))
      .map((path) => path.replaceAll(r'\', '/'))
      .toList();

  // ...........................................................................
  /// Commits the changed files of the version file layout, or nothing when
  /// one of them lies where gg does not own it.
  Future<void> _commit(
    Directory directory,
    _VersionFiles files,
    GgLog ggLog,
  ) async {
    final candidates = {
      ...files.written.where((path) => path != 'package.json'),
      ...files.layout,
    };
    final entries = await _gitStatus.get(directory: directory, ggLog: _quiet);
    final paths = entries
        .expand((entry) => entry.paths)
        .where(candidates.contains)
        .toList();
    if (paths.isEmpty) return;

    if (!paths.every(isGgOwnedPath)) {
      ggLog(cDetail('Commit ${paths.join(', ')} with your next commit.'));
      return;
    }

    await _systemCommit.commit(
      directory: directory,
      ggLog: _quiet,
      message: commitMessage,
      paths: paths,
      keepForeignChanges: true,
    );
  }
}

// .............................................................................
/// A mocktail mock.
class MockEnsureVersionFile extends MockDirCommand<void>
    implements EnsureVersionFile {}
