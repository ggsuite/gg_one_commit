// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'dart:convert';
import 'dart:io';

import 'package:gg_git/gg_git_test_helpers.dart';
import 'package:gg_one_commit/gg_one_commit.dart';
import 'package:gg_one_core/gg_one_core.dart' show MockGgSystemCommit;
import 'package:gg_status_printer/gg_status_printer.dart' show rmControls;
import 'package:gg_version/gg_version.dart' show MockWriteVersionFile;
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory d;
  final messages = <String>[];

  // ...........................................................................
  String git(List<String> args) {
    final result = Process.runSync('git', args, workingDirectory: d.path);
    if (result.exitCode != 0) throw Exception('git $args: ${result.stderr}');
    return result.stdout.toString().trim();
  }

  void write(String path, String content) {
    final file = File(p.join(d.path, path));
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(content);
  }

  void commitAll(String message) {
    git(['add', '--all']);
    git(['commit', '-m', message]);
  }

  String lastSubject() => git(['log', '-1', '--format=%s']);
  List<String> lastFiles() =>
      git(['show', '--name-only', '--format=', 'HEAD']).split('\n');
  String status() => git(['status', '--porcelain']);

  Future<void> run([EnsureVersionFile? command]) =>
      (command ?? EnsureVersionFile(ggLog: messages.add)).get(
        directory: d,
        ggLog: (m) => messages.add(rmControls(m)),
      );

  void addDartPackage() =>
      write('pubspec.yaml', 'name: my_pkg\nversion: 1.2.3\n');

  void addTypeScriptPackage({String tsconfig = '{}'}) {
    write(
      'package.json',
      jsonEncode({
        'name': 'ts_pkg',
        'version': '1.0.0',
        'devDependencies': {'@types/node': '^22.0.0'},
      }),
    );
    write('tsconfig.json', tsconfig);
  }

  // ...........................................................................
  setUpAll(() => registerFallbackValue(Directory('.')));

  setUp(() async {
    d = await initTestDir();
    await initGit(d);
    messages.clear();
  });

  tearDown(() => d.parent.deleteSync(recursive: true));

  group('EnsureVersionFile', () {
    test('example() builds an instance', () {
      expect(EnsureVersionFile.example().name, 'ensure-version-file');
    });

    group('on a feature branch', () {
      test('writes and commits the version file and its test', () async {
        addDartPackage();
        commitAll('Initial');
        await createBranch(d, 'feat');

        await run();

        expect(messages, contains('✓ Wrote lib/src/my_pkg_version.dart'));
        expect(messages, contains('✓ Wrote test/my_pkg_version_test.dart'));
        expect(lastSubject(), EnsureVersionFile.commitMessage);
        expect(status(), isEmpty);
      });

      test('does nothing when the files are up to date', () async {
        addDartPackage();
        commitAll('Initial');
        await createBranch(d, 'feat');
        await run();
        final head = git(['rev-parse', 'HEAD']);
        messages.clear();

        await run();

        expect(messages, isEmpty);
        expect(git(['rev-parse', 'HEAD']), head);
      });

      test('keeps other changes out of its commit', () async {
        addDartPackage();
        write('README.md', '# A');
        write('lib/src/api_version.dart', 'const a = 1;');
        commitAll('Initial');
        await createBranch(d, 'feat');
        write('README.md', '# B');
        // Matches the pattern of a generated file, but is the user's own.
        write('lib/src/api_version.dart', 'const a = 2;');

        await run();

        expect(
          lastFiles(),
          unorderedEquals([
            'lib/src/my_pkg_version.dart',
            'test/my_pkg_version_test.dart',
          ]),
        );
        expect(
          status().split('\n').map((line) => line.trim()),
          unorderedEquals(['M README.md', 'M lib/src/api_version.dart']),
        );
      });

      test('commits version files written earlier on main', () async {
        addDartPackage();
        commitAll('Initial');
        await run();
        await createBranch(d, 'feat');
        messages.clear();

        await run();

        expect(messages, isEmpty);
        expect(lastSubject(), EnsureVersionFile.commitMessage);
        expect(status(), isEmpty);
      });

      test('repairs the test an older gg generated', () async {
        addTypeScriptPackage();
        commitAll('Initial');
        await createBranch(d, 'feat');
        await run();
        final test = File(p.join(d.path, 'test/ts_pkg_version.spec.ts'));
        final current = test.readAsStringSync();
        test.writeAsStringSync(
          current.replaceFirst("_version.js'", "_version'"),
        );
        commitAll('Old gg');

        await run();

        expect(lastSubject(), EnsureVersionFile.commitMessage);
        expect(lastFiles(), ['test/ts_pkg_version.spec.ts']);
        expect(test.readAsStringSync(), current);
      });

      test('leaves package.json for the commit of the user', () async {
        write(
          'package.json',
          jsonEncode({'name': 'ts_pkg', 'version': '1.0.0'}),
        );
        write('tsconfig.json', '{}');
        commitAll('Initial');
        await createBranch(d, 'feat');

        await run();

        expect(messages, contains(EnsureVersionFile.nodeTypesHint));
        expect(status(), 'M package.json');
        expect(
          lastFiles(),
          unorderedEquals([
            'src/ts_pkg_version.ts',
            'test/ts_pkg_version.spec.ts',
          ]),
        );
      });

      test('commits nothing when a file lies outside gg', () async {
        addTypeScriptPackage(tsconfig: '{"compilerOptions": {"rootDir": "x"}}');
        commitAll('Initial');
        await createBranch(d, 'feat');

        await run();

        expect(lastSubject(), 'Initial');
        expect(
          messages.last,
          'Commit test/ts_pkg_version.spec.ts, x/ts_pkg_version.ts '
          'with your next commit.',
        );
      });

      test('warns when it cannot commit', () async {
        addDartPackage();
        commitAll('Initial');
        await createBranch(d, 'feat');
        final systemCommit = MockGgSystemCommit();
        when(
          () => systemCommit.commit(
            directory: any(named: 'directory'),
            ggLog: any(named: 'ggLog'),
            message: any(named: 'message'),
            paths: any(named: 'paths'),
            keepForeignChanges: any(named: 'keepForeignChanges'),
          ),
        ).thenThrow(Exception('boom'));

        await run(
          EnsureVersionFile(ggLog: messages.add, systemCommit: systemCommit),
        );

        expect(messages.last, contains('Could not commit the version file'));
        expect(messages.last, contains('boom'));
      });
    });

    test('writes but does not commit outside a feature branch', () async {
      addDartPackage();
      commitAll('Initial');

      await run();

      expect(lastSubject(), 'Initial');
      expect(status(), contains('lib/'));
      expect(messages.any((m) => m.contains('Could not commit')), isFalse);
    });

    test('does nothing in the ocean', () async {
      final ocean = Directory(p.join(d.path, '.ocean', 'org', 'repo'))
        ..createSync(recursive: true);
      File(p.join(ocean.path, 'pubspec.yaml'))
          .writeAsStringSync('name: my_pkg\nversion: 1.2.3\n');

      await EnsureVersionFile(ggLog: messages.add)
          .get(directory: ocean, ggLog: messages.add);

      expect(Directory(p.join(ocean.path, 'lib')).existsSync(), isFalse);
    });

    test('does nothing without a manifest', () async {
      write('README.md', '# Helm chart');
      commitAll('Initial');

      await run();

      expect(messages, isEmpty);
      expect(status(), isEmpty);
    });

    test('skips a manifest without version quietly', () async {
      write('pubspec.yaml', 'name: my_pkg\n');
      commitAll('Initial');

      await run();

      expect(messages, isEmpty);
      expect(status(), isEmpty);
    });

    test('warns when the version file cannot be written', () async {
      final writeVersionFile = MockWriteVersionFile();
      when(
        () => writeVersionFile.sync(
          directory: any(named: 'directory'),
          ggLog: any(named: 'ggLog'),
        ),
      ).thenThrow(Exception('broken manifest'));

      await run(
        EnsureVersionFile(
          ggLog: messages.add,
          writeVersionFile: writeVersionFile,
        ),
      );

      expect(messages.single, contains('No version file written'));
      expect(messages.single, contains('broken manifest'));
    });
  });
}
