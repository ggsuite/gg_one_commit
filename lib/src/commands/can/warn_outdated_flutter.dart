// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'dart:convert';
import 'dart:io';

import 'package:gg_args/gg_args.dart';
import 'package:gg_console_colors/gg_console_colors.dart';
import 'package:gg_lang/gg_lang.dart' show ProjectTypeX, detectProjectType;
import 'package:gg_log/gg_log.dart';
import 'package:gg_process/gg_process.dart';
import 'package:path/path.dart' as p;

/// Fetches the body of [url] as text.
typedef FetchText = Future<String> Function(Uri url);

/// The installed and the newest stable Flutter version.
typedef FlutterVersions = ({String installed, String latest});

// #############################################################################
/// Warns in a Dart or Flutter project when a newer stable Flutter version is
/// available, and asks to install it.
///
/// The installed version comes from `flutter --version --machine`, the newest
/// stable one from the Flutter release list. The release list is asked at
/// most once per [cacheDuration]; the answer is kept in [cacheFile].
///
/// The check never fails: without Flutter, on a channel other than stable,
/// without network or with an unexpected answer it stays silent. One process
/// looks the versions up once and warns once, so checking many repositories
/// in parallel prints the warning a single time.
class WarnOutdatedFlutter extends DirCommand<void> {
  /// Constructor.
  ///
  /// - [processWrapper] runs `flutter --version --machine`
  /// - [fetch] loads the release list, by default with an [HttpClient]
  /// - [releasesUrl] the release list, by default the one for this platform
  /// - [cacheFile] keeps the newest stable version, by default
  ///   `~/.gg/flutter_latest_stable.json`; `null` without home folder
  /// - [now] the current time, for tests
  WarnOutdatedFlutter({
    required super.ggLog,
    this._processWrapper = const GgProcessWrapper(),
    FetchText? fetch,
    Uri? releasesUrl,
    File? cacheFile,
    DateTime Function()? now,
  }) : _fetch = fetch ?? fetchText,
       _releasesUrl =
           releasesUrl ??
           releasesUrlFor(GgPlatformDelegate.current.operatingSystem),
       _cacheFile =
           cacheFile ??
           defaultCacheFile(GgPlatformDelegate.current.environment),
       _now = now ?? DateTime.now,
       super(
         name: 'warn-outdated-flutter',
         description: 'Warns when a newer stable Flutter version is available.',
       );

  /// Example instance for tests — logs to `print`.
  factory WarnOutdatedFlutter.example({
    GgProcessWrapper? processWrapper,
    FetchText? fetch,
    File? cacheFile,
  }) => WarnOutdatedFlutter(
    ggLog: print,
    processWrapper: processWrapper ?? const GgProcessWrapper(),
    fetch: fetch,
    cacheFile: cacheFile,
  );

  // ...........................................................................
  /// How long a looked up newest stable version stays valid.
  static const Duration cacheDuration = Duration(days: 1);

  /// The warning for an [installed] version older than [latest].
  static String outdatedWarning(String installed, String latest) =>
      'Flutter $installed is outdated: $latest is available. '
      'Please install it with "flutter upgrade".';

  /// The Flutter release list for the operating system [os], as named by
  /// [GgPlatformDelegate.operatingSystem].
  static Uri releasesUrlFor(String os) => Uri.parse(
    'https://storage.googleapis.com/flutter_infra_release/releases/'
    'releases_${switch (os) {
      'macos' => 'macos',
      'windows' => 'windows',
      _ => 'linux',
    }}.json',
  );

  /// The cache file below the home folder named by [environment], or `null`
  /// when it names none.
  static File? defaultCacheFile(Map<String, String> environment) {
    final home = environment['HOME'] ?? environment['USERPROFILE'];
    if (home == null) return null;
    return File(p.join(home, '.gg', 'flutter_latest_stable.json'));
  }

  /// Loads [url] with an [HttpClient] and returns the body as text.
  static Future<String> fetchText(Uri url) async {
    final client = HttpClient()..connectionTimeout = _timeout;
    try {
      final request = await client.getUrl(url).timeout(_timeout);
      final response = await request.close().timeout(_timeout);
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('Status ${response.statusCode}', uri: url);
      }
      return await response.transform(utf8.decoder).join().timeout(_timeout);
    } finally {
      client.close(force: true);
    }
  }

  /// Whether the dotted version [a] is newer than [b]. Versions that are no
  /// plain `major.minor.patch` are never newer.
  static bool isNewer(String a, String b) {
    final va = _parse(a);
    final vb = _parse(b);
    if (va == null || vb == null) return false;
    for (var i = 0; i < 3; i++) {
      if (va[i] != vb[i]) return va[i] > vb[i];
    }
    return false;
  }

  /// Forgets the versions looked up and the warning given by this process.
  static void reset() {
    _lookup = null;
    _warned = false;
  }

  // ...........................................................................
  @override
  Future<void> get({required Directory directory, required GgLog ggLog}) async {
    if (!detectProjectType(directory).isDartFamily) return;

    final versions = await (_lookup ??= _versions());
    if (versions == null || _warned) return;
    if (!isNewer(versions.latest, versions.installed)) return;

    _warned = true;
    ggLog(yellow(outdatedWarning(versions.installed, versions.latest)));
  }

  // ######################
  // Private
  // ######################

  static const Duration _timeout = Duration(seconds: 5);

  static Future<FlutterVersions?>? _lookup;
  static bool _warned = false;

  final GgProcessWrapper _processWrapper;
  final FetchText _fetch;
  final Uri _releasesUrl;
  final File? _cacheFile;
  final DateTime Function() _now;

  // ...........................................................................
  Future<FlutterVersions?> _versions() async {
    try {
      final installed = await _installedStable();
      if (installed == null) return null;
      final latest = await _latestStable();
      if (latest == null) return null;
      return (installed: installed, latest: latest);
    } on Object {
      return null;
    }
  }

  // ...........................................................................
  /// The installed Flutter version, or `null` when it is no stable one.
  Future<String?> _installedStable() async {
    final result = await _processWrapper.run('flutter', [
      '--version',
      '--machine',
    ], runInShell: true);
    if (result.exitCode != 0) return null;

    // Flutter may print notices before the JSON.
    final out = result.stdout.toString();
    final json = _object(out.substring(out.indexOf('{')));
    if (json['channel'] != 'stable') return null;
    return json['frameworkVersion'] as String?;
  }

  // ...........................................................................
  /// The newest stable Flutter version, from the cache or the release list.
  Future<String?> _latestStable() async {
    final cached = _readCache();
    if (cached != null) return cached;

    final releases = _object(await _fetch(_releasesUrl));
    final hash = _object(releases['current_release'])['stable'];
    final release = (releases['releases'] as List<dynamic>)
        .map(_object)
        .firstWhere((r) => r['hash'] == hash);
    final version = release['version'] as String;
    _writeCache(version);
    return version;
  }

  // ...........................................................................
  String? _readCache() {
    try {
      final json = _object(_cacheFile!.readAsStringSync());
      final checkedAt = DateTime.parse(json['checkedAt'] as String);
      if (_now().difference(checkedAt) > cacheDuration) return null;
      return json['version'] as String;
    } on Object {
      return null;
    }
  }

  // ...........................................................................
  void _writeCache(String version) {
    final file = _cacheFile;
    if (file == null) return;
    try {
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(
        jsonEncode({
          'checkedAt': _now().toUtc().toIso8601String(),
          'version': version,
        }),
      );
    } on Object {
      // A cache that cannot be written only costs another lookup.
    }
  }

  // ...........................................................................
  static Map<String, dynamic> _object(Object? value) =>
      (value is String ? jsonDecode(value) : value) as Map<String, dynamic>;

  // ...........................................................................
  static List<int>? _parse(String version) {
    final parts = version.split('.');
    if (parts.length != 3) return null;
    final numbers = parts.map(int.tryParse).toList();
    if (numbers.contains(null)) return null;
    return numbers.cast<int>();
  }
}

// .............................................................................
/// A mocktail mock.
class MockWarnOutdatedFlutter extends MockDirCommand<void>
    implements WarnOutdatedFlutter {}
