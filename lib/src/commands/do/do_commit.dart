// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'package:gg_one_core/gg_one_core.dart';

import 'dart:io';

import 'package:gg_args/gg_args.dart';
import 'package:gg_changelog/gg_changelog.dart' as cl;
import 'package:gg_console_colors/gg_console_colors.dart';
import 'package:gg_git/gg_git.dart';
import 'package:gg_lang/gg_lang.dart';
import 'package:gg_log/gg_log.dart';
import 'package:gg_one_commit/src/commands/can/can_commit.dart';
import 'package:gg_one_commit/src/tools/ocean_folder_guard.dart';
import 'package:gg_one_commit/src/tools/repository_url.dart';
import 'package:gg_process/gg_process.dart';
import 'package:gg_status_printer/gg_status_printer.dart';
import 'package:path/path.dart' as path;

cl.LogType _stringToLogType(String e) {
  e = e.toLowerCase();

  if (e.startsWith('add')) {
    return cl.LogType.added;
  } else if (e.contains('change')) {
    return cl.LogType.changed;
  } else if (e.contains('deprecate')) {
    return cl.LogType.deprecated;
  } else if (e.contains('fix')) {
    return cl.LogType.fixed;
  } else if (e.contains('remove')) {
    return cl.LogType.removed;
  } else if (e.contains('secure')) {
    return cl.LogType.security;
  }

  return cl.LogType.changed;
}

// .............................................................................
/// Does a commit of the current directory.
class DoCommit extends DirCommand<void> {
  /// Constructor
  DoCommit({
    required super.ggLog,
    super.name = 'commit',
    super.description = 'Commit changes in this repo',
    IsCommitted? isCommitted,
    CanCommit? canCommit,
    Commit? commit,
    this._processWrapper = const GgProcessWrapper(),
    GgState? state,
    cl.Add? addToChangeLog,
    IsFeatureBranch? isFeatureBranch,
    LocalBranch? localBranch,
    ContributedCommits? contributedCommits,
    EditText? editText,
    HasTerminal? hasTerminal,
    EnsurePublishConfigIgnored? ensureIgnored,
  }) : _editText = editText ?? defaultEditText,
       _hasTerminal = hasTerminal ?? stdioHasTerminal,
       _ensureIgnored =
           ensureIgnored ?? EnsurePublishConfigIgnored(ggLog: ggLog),
       _contributedCommits = contributedCommits ?? ContributedCommits(),
       _isFeatureBranch = isFeatureBranch ?? IsFeatureBranch(ggLog: ggLog),
       _localBranch = localBranch ?? LocalBranch(ggLog: ggLog),
       _isGitCommitted = isCommitted ?? IsCommitted(ggLog: ggLog),
       _canCommit = canCommit ?? CanCommit(ggLog: ggLog),
       _commit = commit ?? Commit(ggLog: ggLog),
       state = state ?? GgState(ggLog: ggLog),
       _addToChangeLog = addToChangeLog ?? cl.Add(ggLog: ggLog) {
    _addParam();
  }

  // ...........................................................................
  @override
  Future<void> exec({
    required Directory directory,
    required GgLog ggLog,
    String? message,
    cl.LogType? logType,
    bool? updateChangeLog,
    bool? force,
    Map<String, dynamic> options = const {},
  }) => get(
    directory: directory,
    ggLog: ggLog,
    message: message,
    logType: logType,
    updateChangeLog: updateChangeLog,
    force: force,
  );

  // ...........................................................................
  @override
  Future<void> get({
    required Directory directory,
    required GgLog ggLog,
    String? message,
    cl.LogType? logType,
    bool? updateChangeLog,
    bool? force,
  }) async {
    // Read flags
    force ??= _forceFromArgs();

    // Does directory exist?
    await check(directory: directory);

    // Commits do not belong into the ocean. --force bypasses the
    // guard, so an ocean repo can still be fixed in place.
    if (force != true) {
      throwWhenInOceanFolder(directory);
    }

    // Commits must never be created on the default branch. --force bypasses
    // the guard, so a main branch can still be fixed in place.
    if (force != true) {
      await _checkIsFeatureBranch(directory: directory);
    }

    // Is everything committed?
    final isCommittedViaGit = await _isGitCommitted.get(
      directory: directory,
      ggLog: ggLog,
    );

    // Is didCommit already set?
    if (isCommittedViaGit) {
      final isDone = await state.readSuccess(
        directory: directory,
        key: stateKey,
        ggLog: ggLog,
      );

      if (isDone) {
        ggLog(cDetail('✓ Committed'));
        return;
      }
    }

    // Started on the command line without -m: the message is edited on a
    // sheet in the editor, or taken from the proposal and the ticket. A
    // caller passing its own message is never asked.
    _Sheet? sheet;
    if (message == null && !isCommittedViaGit && _lacksMessageOption) {
      sheet = await _askMessages(directory);
      final text = sheet.edited?.commitMessage?.text ?? '';
      message = text.isEmpty ? null : text;
    }

    // Check needed options
    try {
      message ??= _getMessageFromArgs();
      logType ??= _getLogTypeFromMessage(message);
    } catch (e) {
      // type and message are only needed when there are uncommitted changes.
      if (!isCommittedViaGit) {
        rethrow;
      } else {
        logType = cl.LogType.changed;
        message = '';
      }
    }

    // The publish config the answers are written into is hidden before the
    // commit, so `git add .` never sweeps it into the user's commit.
    final hidden =
        sheet?.edited != null &&
        await _hidePublishConfig(directory: directory, ggLog: ggLog);

    // CHANGELOG update currently depends on cider, which requires
    // pubspec.yaml. Skip it for TypeScript projects until we have a
    // TypeScript-native changelog writer.
    // Bridges are treated as TypeScript (no Dart CHANGELOG/cider step).
    final supportsChangeLog = checkProjectType(directory).isDartFamily;

    final repoUrl = supportsChangeLog ? await readRepositoryUrl(directory) : '';

    // Is everything fine? Skip checks when --force is used
    if (force != true) {
      try {
        await _canCommit.exec(directory: directory, ggLog: ggLog);
      } catch (_) {
        // Keep what the user edited, so the next run offers it again.
        await _record(
          directory: directory,
          sheet: sheet,
          committed: false,
          withMergeMessage: hidden,
          ggLog: ggLog,
        );
        rethrow;
      }
    }

    // Nothing to record: the tree is clean and everything this ticket
    // contributes is gg's own bookkeeping. A CHANGELOG entry written here
    // would be the first thing in the repo that looks like work — and the
    // commit carrying it would keep `PublishSkipCheck` from skipping a
    // release nobody needs. The state is still written: a clean tree gg
    // itself committed answers »is everything committed?« with yes.
    //
    // »--force« writes the entry anyway — it is the escape hatch for the
    // cases this rule cannot see: a release a dependency bump forces, or a
    // changelog someone repairs on the default branch, where there are no
    // contributed commits at all.
    if (force != true && isCommittedViaGit) {
      final manualReason = await _contributedCommits.manualCommitReason(
        directory: directory,
      );
      if (manualReason == null) {
        ggLog(cDetail('✓ Nothing to commit'));
        await state.writeSuccess(directory: directory, key: stateKey);
        return;
      }
    }

    // Update changelog when a message is given
    updateChangeLog ??= argResults?['log'] as bool? ?? true;
    if (updateChangeLog && supportsChangeLog) {
      await _writeMessageIntoChangeLog(
        directory: directory,
        message: message,
        logType: logType,
        repoUrl: repoUrl,
        commit: isCommittedViaGit,
      );
    }

    // Execute the commit
    if (!isCommittedViaGit) {
      await gitAddAndCommit(
        directory: directory,
        message: message,
        logType: logType,
      );
    }

    await _record(
      directory: directory,
      sheet: sheet,
      committed: !isCommittedViaGit,
      withMergeMessage: hidden,
      ggLog: ggLog,
    );

    // Save the state
    await state.writeSuccess(directory: directory, key: stateKey);
  }

  /// The state used to save the state of the command
  final GgState state;

  /// The key used to save the state of the command
  final String stateKey = GgState.doCommitKey;

  // ...........................................................................
  /// Adds and commits the current directory.
  Future<void> gitAddAndCommit({
    required Directory directory,
    required String message,
    required cl.LogType logType,
  }) async {
    await _gitAdd(directory, message);
    await _gitCommit(directory: directory, message: message, logType: logType);
  }

  // ######################
  // Private
  // ######################

  // ...........................................................................
  final GgProcessWrapper _processWrapper;
  final EditText _editText;
  final HasTerminal _hasTerminal;
  final EnsurePublishConfigIgnored _ensureIgnored;
  final ContributedCommits _contributedCommits;
  final IsFeatureBranch _isFeatureBranch;
  final LocalBranch _localBranch;
  final IsCommitted _isGitCommitted;
  final CanCommit _canCommit;
  final Commit _commit;
  final cl.Add _addToChangeLog;

  // ...........................................................................
  void _addParam() {
    argParser.addFlag(
      'log',
      abbr: 'l',
      help: 'Do not add message to CHANGELOG.md.',
      negatable: true,
      defaultsTo: true,
    );

    argParser.addOption(
      'message',
      abbr: 'm',
      help: 'The commit message and log entry.',
    );

    argParser.addFlag(
      'force',
      abbr: 'f',
      help: 'Commit without running checks (analyze/format/tests).',
      defaultsTo: false,
      negatable: true,
    );

    argParser.addFlag(
      'no-interactive',
      help:
          'Ask nothing: take the proposed commit message, else the ticket '
          'description.',
      defaultsTo: false,
      negatable: false,
    );
  }

  /// Whether the command runs from the command line without `-m`.
  bool get _lacksMessageOption =>
      argResults != null &&
      ((argResults!['message'] as String?) ?? '').trim().isEmpty;

  /// The commit message and the merge message of [directory] as they are
  /// shown, and as the user saved them — the defaults when nobody is asked:
  /// the proposal of `publish_config.json`, else the ticket description.
  /// Nothing is saved when there is no editor; the missing message is then
  /// reported as before.
  Future<_Sheet> _askMessages(Directory directory) async {
    final shown = commitSheetEntry(
      repo: path.basename(directory.path),
      config: RepoPublishConfig.tryLoad(directory),
      description: readTicketDescriptionForRepo(directory) ?? '',
    );

    final interactive = !(argResults!['no-interactive'] as bool);
    if (!interactive || !_hasTerminal()) {
      return (shown: shown, edited: shown);
    }

    final edited = await MessageSheet(entries: [shown]).edit(
      title: 'gg do commit',
      fileName: '${shown.repo}_commit.jsonc',
      editText: _editText,
    );
    return (shown: shown, edited: edited?.single);
  }

  /// Lists the publish config in the `.gitignore` of [directory], so it never
  /// shows up as a change. Returns false, with a warning, when that failed:
  /// the commit is still made and recorded, only the merge message is not.
  Future<bool> _hidePublishConfig({
    required Directory directory,
    required GgLog ggLog,
  }) async {
    try {
      await _ensureIgnored.ensure(directory: directory);
      return true;
    } catch (e) {
      ggLog(
        cWarn(
          '⚠️ Could not hide publish_config.json from git, the merge message '
          'is not recorded: ${rmControls('$e')}',
        ),
      );
      return false;
    }
  }

  /// Writes the answers of the [sheet] into the `publish_config.json` of
  /// [directory] — see [CommitSheetAnswers.withCommitAnswers]: the commit
  /// when it was [committed], what the user changed in any case. Never fails
  /// the command: the commit may be made already.
  Future<void> _record({
    required Directory directory,
    required _Sheet? sheet,
    required bool committed,
    required bool withMergeMessage,
    required GgLog ggLog,
  }) async {
    final edited = sheet?.edited;
    if (edited == null) {
      return;
    }
    try {
      final config =
          RepoPublishConfig.tryLoad(directory) ?? RepoPublishConfig();
      final updated = config.withCommitAnswers(
        committed: committed ? edited.commitMessage : null,
        shown: sheet!.shown,
        edited: edited,
        withMergeMessage: withMergeMessage,
      );
      if (!identical(updated, config)) {
        await updated.save(file: repoPublishConfigFile(directory));
      }
    } catch (e) {
      ggLog(cWarn('⚠️ Could not record the messages: ${rmControls('$e')}'));
    }
  }

  // ...........................................................................
  /// Throws when the current branch is the default branch (»main«, »master«
  /// or whatever the repository declares) instead of a feature branch.
  ///
  /// Callers skip the guard when »--force« is given — the message names that
  /// escape hatch.
  Future<void> _checkIsFeatureBranch({required Directory directory}) async {
    final isFeatureBranch = await _isFeatureBranch.get(
      directory: directory,
      ggLog: (_) {}, // coverage:ignore-line
    );

    if (isFeatureBranch) {
      return;
    }

    final branch = await _localBranch.get(directory: directory, ggLog: (_) {});

    final where = branch.isEmpty ? 'a detached HEAD' : 'branch »$branch«';

    throw Exception(
      cError(
        'Cannot commit on $where.\n'
        'Switch to a feature branch, e.g. '
        '${cCmd('gg do checkout <ticket>')}'
        '\nOr commit anyway using '
        '${cCmd('gg do commit --force')}',
      ),
    );
  }

  // ...........................................................................
  Future<void> _gitAdd(Directory directory, String message) async {
    final result = await _processWrapper.run('git', [
      'add',
      '.',
    ], workingDirectory: directory.path);

    if (result.exitCode != 0) {
      throw Exception(cError('git add failed: ${result.stderr}'));
    }
  }

  // ...........................................................................
  /// Executes the git commit command.
  Future<void> _gitCommit({
    required Directory directory,
    required String message,
    required cl.LogType logType,
  }) async {
    final result = await _processWrapper.run('git', [
      'commit',
      '-m',
      message,
    ], workingDirectory: directory.path);

    if (result.exitCode != 0) {
      throw Exception(cError('git commit failed: ${result.stderr}'));
    }
  }

  // ...........................................................................
  /// The help text printed when message is missing.
  String get helpOnMissingMessage {
    final part0 = cAction('Run again with message.\n');
    final part1 = cCmd('gg do commit ${green('-m<your message>')}');
    return '$part0$part1';
  }

  // ...........................................................................
  cl.LogType _getLogTypeFromMessage(String message) {
    try {
      return _stringToLogType(message);
    } catch (e) {
      return cl.LogType.changed;
    }
  }

  // ...........................................................................
  String _getMessageFromArgs() {
    final String message = (argResults?['message'] ?? '') as String;
    if (message.isEmpty) {
      throw Exception(cError(helpOnMissingMessage));
    }

    return message;
  }

  // ...........................................................................
  Future<bool> _writeMessageIntoChangeLog({
    required Directory directory,
    required String message,
    required cl.LogType logType,
    required String repoUrl,
    required bool commit,
  }) async {
    // Check if message is already in CHANGELOG.md. A missing CHANGELOG.md
    // contains no message — it is created by the changelog writer below.
    final changeLogFile = File('${directory.path}/CHANGELOG.md');
    final changeLog = await changeLogFile.exists()
        ? await changeLogFile.readAsString()
        : '';

    if (changeLog.contains(message)) {
      return false;
    }

    // Remember hash before
    final hashBefore = await state.currentHash(
      directory: directory,
      ggLog: ggLog,
    );

    // Use cider to write into CHANGELOG.md. Each line of the message becomes
    // an entry of its own, so the check above does not find a message with
    // several lines. When all of them are listed already, nothing is written.
    final isAdded = await _addToChangeLog.exec(
      directory: directory,
      ggLog: (_) {}, // coverage:ignore-line
      message: message,
      logType: logType,
    );

    if (!isAdded) {
      return false;
    }

    // Replace previous hash by new hash in .gg.json
    // Thus »gg can commit|push|publish« will not start from beginning
    await state.updateHash(hash: hashBefore, directory: directory);

    // If everything was committed before, commit the new changes also.
    // Scoped to the files this method itself wrote — the changelog entry and
    // the state hash — so a file that turned dirty in the meantime (an
    // editor autosave, a background pub get) is never swept into it. The
    // state file is only named when it exists; a pathspec unknown to git
    // fails the commit.
    if (commit) {
      const stateFile = '.gg/${GgState.configFileName}';
      await _commit.commit(
        ggLog: (_) {}, // coverage:ignore-line
        directory: directory,
        doStage: true,
        message: message,
        ammendWhenNotPushed: true,
        paths: [
          'CHANGELOG.md',
          if (File('${directory.path}/$stateFile').existsSync()) stateFile,
        ],
      );
    }

    return true;
  }

  // ...........................................................................
  bool _forceFromArgs() {
    return argResults?['force'] as bool? ?? false;
  }
}

// .............................................................................
/// A repository's entry on the commit sheet as it was shown, and as the user
/// saved it — null when nobody could edit it.
typedef _Sheet = ({MessageSheetEntry shown, MessageSheetEntry? edited});

// .............................................................................
/// Mock for [DoCommit].
class MockDoCommit extends MockDirCommand<void> implements DoCommit {}
