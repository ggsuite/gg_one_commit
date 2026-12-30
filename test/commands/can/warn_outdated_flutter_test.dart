// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'dart:convert';
import 'dart:io';

import 'package:gg_capture_print/gg_capture_print.dart';
import 'package:gg_one_commit/gg_one_commit.dart';
import 'package:gg_process/gg_process.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late Directory dartRepo;
  late File cacheFile;
  late MockGgProcessWrapper process;
  late DateTime now;
  final messages = <String>[];
  final fetched = <Uri>[];
  final url = Uri.parse('https://example.com/releases.json');

  String releases({String stable = '3.50.2'}) => jsonEncode({
    'current_release': {'stable': 'h2', 'beta': 'h3'},
    'releases': [
      {'hash': 'h3', 'channel': 'beta', 'version': '3.51.0-1.0.pre'},
      {'hash': 'h2', 'channel': 'stable', 'version': stable},
      {'hash': 'h1', 'channel': 'stable', 'version': '3.50.1'},
    ],
  });

  void mockFlutter({
    String version = '3.50.1',
    String channel = 'stable',
    String notice = '',
    int exitCode = 0,
  }) {
    final out = jsonEncode({'frameworkVersion': version, 'channel': channel});
    when(() => process.run(any(), any(), runInShell: any(named: 'runInShell')))
        .thenAnswer((_) async => ProcessResult(1, exitCode, '$notice$out', ''));
  }

  WarnOutdatedFlutter check({
    String Function()? body,
    File? cache,
    bool noCache = false,
  }) => WarnOutdatedFlutter(
    ggLog: messages.add,
    processWrapper: process,
    fetch: (u) async {
      fetched.add(u);
      return (body ?? releases)();
    },
    releasesUrl: url,
    cacheFile: noCache ? null : (cache ?? cacheFile),
    now: () => now,
  );

  Future<void> run(WarnOutdatedFlutter c, [Directory? dir]) =>
      c.get(directory: dir ?? dartRepo, ggLog: messages.add);

  setUpAll(() => registerFallbackValue(<String>[]));

  setUp(() {
    WarnOutdatedFlutter.reset();
    messages.clear();
    fetched.clear();
    tmp = Directory.systemTemp.createTempSync('warn_outdated_flutter');
    dartRepo = Directory(p.join(tmp.path, 'repo'))..createSync();
    File(p.join(dartRepo.path, 'pubspec.yaml')).writeAsStringSync('name: x\n');
    cacheFile = File(p.join(tmp.path, 'home', '.gg', 'flutter.json'));
    process = MockGgProcessWrapper();
    now = DateTime.utc(2026, 12, 7, 12);
    mockFlutter();
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  group('WarnOutdatedFlutter', () {
    group('get', () {
      test('warns when a newer stable version is available', () async {
        await run(check());
        expect(messages.single, contains('Flutter 3.50.1 is outdated'));
        expect(messages.single, contains('3.50.2 is available'));
        expect(messages.single, contains('flutter upgrade'));
        expect(fetched, [url]);
        final cached = jsonDecode(cacheFile.readAsStringSync()) as Map;
        expect(cached['version'], '3.50.2');
        expect(cached['checkedAt'], '2026-12-07T12:00:00.000Z');
      });

      test('stays silent when Flutter is up to date', () async {
        mockFlutter(version: '3.50.2');
        await run(check());
        expect(messages, isEmpty);
      });

      test('stays silent outside a Dart or Flutter project', () async {
        final other = Directory(p.join(tmp.path, 'other'))..createSync();
        await run(check(), other);
        expect(messages, isEmpty);
        verifyNever(
          () => process.run(any(), any(), runInShell: any(named: 'runInShell')),
        );
      });

      test('looks up and warns only once per process', () async {
        final c = check();
        await run(c);
        await run(c);
        await run(check());
        expect(messages, hasLength(1));
        expect(fetched, hasLength(1));
        verify(
          () => process.run(any(), any(), runInShell: any(named: 'runInShell')),
        ).called(1);
      });

      test('reads the newest version from a fresh cache', () async {
        await run(check());
        WarnOutdatedFlutter.reset();
        messages.clear();
        now = now.add(const Duration(hours: 23));
        await run(check(body: () => throw const SocketException('offline')));
        expect(messages.single, contains('3.50.2 is available'));
        expect(fetched, hasLength(1));
      });

      test('looks the newest version up again after a day', () async {
        await run(check());
        WarnOutdatedFlutter.reset();
        messages.clear();
        now = now.add(const Duration(hours: 25));
        await run(check(body: () => releases(stable: '3.50.3')));
        expect(messages.single, contains('3.50.3 is available'));
        expect(fetched, hasLength(2));
      });

      test('ignores a broken cache', () async {
        cacheFile.parent.createSync(recursive: true);
        cacheFile.writeAsStringSync('no json');
        await run(check());
        expect(messages.single, contains('3.50.2 is available'));
      });

      test('works without a cache file', () async {
        // Without a home folder there is no default cache file to fall back to
        GgPlatformDelegate.current = _Platform('linux', {});
        addTearDown(() => GgPlatformDelegate.current = null);

        await run(check(noCache: true));
        expect(messages.single, contains('3.50.2 is available'));
      });

      test('warns even when the cache cannot be written', () async {
        final blocker = File(p.join(tmp.path, 'blocker'))
          ..writeAsStringSync('');
        await run(check(cache: File(p.join(blocker.path, 'cache.json'))));
        expect(messages.single, contains('3.50.2 is available'));
      });

      test('skips notices Flutter prints before the JSON', () async {
        mockFlutter(notice: 'Welcome to Flutter!\n');
        await run(check());
        expect(messages.single, contains('3.50.2 is available'));
      });

      test('stays silent on a channel other than stable', () async {
        mockFlutter(version: '3.40.0', channel: 'beta');
        await run(check());
        expect(messages, isEmpty);
        expect(fetched, isEmpty);
      });

      test('stays silent when flutter fails', () async {
        mockFlutter(exitCode: 1);
        await run(check());
        expect(messages, isEmpty);
        expect(fetched, isEmpty);
      });

      test('stays silent when flutter is missing', () async {
        when(
          () => process.run(any(), any(), runInShell: any(named: 'runInShell')),
        ).thenThrow(const ProcessException('flutter', []));
        await run(check());
        expect(messages, isEmpty);
      });

      test('stays silent without network', () async {
        await run(check(body: () => throw const SocketException('offline')));
        expect(messages, isEmpty);
      });

      test('stays silent on an unexpected release list', () async {
        await run(check(body: () => '{"releases": []}'));
        expect(messages, isEmpty);
      });
    });

    group('isNewer', () {
      test('compares major, minor and patch numerically', () {
        expect(WarnOutdatedFlutter.isNewer('3.50.2', '3.50.1'), isTrue);
        expect(WarnOutdatedFlutter.isNewer('3.51.0', '3.50.9'), isTrue);
        expect(WarnOutdatedFlutter.isNewer('4.0.0', '3.99.99'), isTrue);
        expect(WarnOutdatedFlutter.isNewer('3.50.1', '3.50.1'), isFalse);
        expect(WarnOutdatedFlutter.isNewer('3.9.0', '3.10.0'), isFalse);
      });

      test('never calls an unusual version newer', () {
        expect(WarnOutdatedFlutter.isNewer('3.51.0-1.pre', '3.50.0'), isFalse);
        expect(WarnOutdatedFlutter.isNewer('3.51', '3.50.0'), isFalse);
        expect(WarnOutdatedFlutter.isNewer('3.51.0', '3.50.x'), isFalse);
      });
    });

    group('releasesUrlFor', () {
      test('names the release list of the operating system', () {
        String url(String os) =>
            WarnOutdatedFlutter.releasesUrlFor(os).pathSegments.last;
        expect(url('macos'), 'releases_macos.json');
        expect(url('windows'), 'releases_windows.json');
        expect(url('linux'), 'releases_linux.json');
        expect(url('fuchsia'), 'releases_linux.json');
      });
    });

    group('defaultCacheFile', () {
      test('lies below HOME or USERPROFILE', () {
        expect(
          WarnOutdatedFlutter.defaultCacheFile({'HOME': '/h'})!.path,
          p.join('/h', '.gg', 'flutter_latest_stable.json'),
        );
        expect(
          WarnOutdatedFlutter.defaultCacheFile({'USERPROFILE': '/u'})!.path,
          p.join('/u', '.gg', 'flutter_latest_stable.json'),
        );
        expect(WarnOutdatedFlutter.defaultCacheFile({}), isNull);
      });
    });

    group('fetchText', () {
      late HttpServer server;
      late Uri base;

      setUp(() async {
        server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        base = Uri.parse('http://127.0.0.1:${server.port}');
        server.listen((request) {
          final ok = request.uri.path == '/ok';
          request.response
            ..statusCode = ok ? HttpStatus.ok : HttpStatus.notFound
            ..write(ok ? 'hello' : 'missing');
          request.response.close();
        });
      });

      tearDown(() => server.close(force: true));

      test('returns the body', () async {
        expect(
          await WarnOutdatedFlutter.fetchText(base.resolve('/ok')),
          'hello',
        );
      });

      test('throws on another status than 200', () async {
        await expectLater(
          WarnOutdatedFlutter.fetchText(base.resolve('/nope')),
          throwsA(isA<HttpException>()),
        );
      });
    });

    group('defaults', () {
      test('take the platform from GgPlatformDelegate', () async {
        final home = p.join(tmp.path, 'delegate_home');
        GgPlatformDelegate.current = _Platform('windows', {'HOME': home});
        addTearDown(() => GgPlatformDelegate.current = null);

        await WarnOutdatedFlutter(
          ggLog: messages.add,
          processWrapper: process,
          fetch: (u) async {
            fetched.add(u);
            return releases();
          },
          now: () => now,
        ).get(directory: dartRepo, ggLog: messages.add);

        expect(fetched.single.path, endsWith('releases_windows.json'));
        expect(
          File(p.join(home, '.gg', 'flutter_latest_stable.json')).existsSync(),
          isTrue,
        );
      });
    });

    group('example', () {
      test('logs to print and uses the defaults', () async {
        final example = WarnOutdatedFlutter.example(
          processWrapper: process,
          fetch: (_) async => releases(),
          cacheFile: cacheFile,
        );
        final printed = <String>[];
        await capturePrint(
          ggLog: printed.add,
          code: () => example.exec(directory: dartRepo, ggLog: print),
        );
        expect(printed.join(), contains('3.50.2 is available'));
        expect(WarnOutdatedFlutter.example().name, 'warn-outdated-flutter');
      });
    });
  });
}

/// A platform with a fixed operating system and environment.
class _Platform extends GgPlatformDelegate {
  _Platform(this._os, this._environment);

  final String _os;
  final Map<String, String> _environment;

  @override
  String get operatingSystem => _os;

  @override
  Map<String, String> get environment => _environment;
}
