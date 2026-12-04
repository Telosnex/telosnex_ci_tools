import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:test/test.dart';

import '../actions/android-ndk/android_ndk.dart';

const _kVersion = '28.2.13676358';

/// A repository2-3.xml with the NDK [version] at [url] (Linux), and a
/// macOS archive before it.
String _xml(String version, String url, String sha1, int size) =>
    '''
<sdk:sdk-repository>
  <remotePackage path="ndk;27.3.13750724">
    <archives><archive><complete><size>1</size>
      <checksum type="sha1">0000</checksum><url>other.zip</url>
    </complete><host-os>linux</host-os></archive></archives>
  </remotePackage>
  <remotePackage path="ndk;$version">
    <archives>
      <archive><complete><size>9</size>
        <checksum type="sha1">ffff</checksum><url>mac.zip</url>
      </complete><host-os>macosx</host-os></archive>
      <archive><complete><size>$size</size>
        <checksum type="sha1">$sha1</checksum><url>$url</url>
      </complete><host-os>linux</host-os></archive>
    </archives>
  </remotePackage>
</sdk:sdk-repository>
''';

/// A zip of an NDK with the revision [revision] in android-ndk-r28c/.
List<int> _ndkZip(Directory dir, String revision) {
  final src = Directory('${dir.path}/zip-src/android-ndk-r28c')
    ..createSync(recursive: true);
  File(
    '${src.path}/source.properties',
  ).writeAsStringSync('Pkg.Desc = Android NDK\nPkg.Revision = $revision\n');
  File('${src.path}/ndk-build').writeAsStringSync('#!/bin/sh\n');
  final zip = '${dir.path}/ndk.zip';
  final r = Process.runSync('zip', [
    '-qr',
    zip,
    'android-ndk-r28c',
  ], workingDirectory: src.parent.path);
  expect(r.exitCode, 0, reason: '${r.stderr}');
  return File(zip).readAsBytesSync();
}

/// Serves [xml] and [zip]; the first [truncated] requests for the zip get
/// half of it.
class _Repository {
  _Repository(this.server, this.xml, this.zip, this.truncated);

  static Future<_Repository> start(
    String Function(int size, String sha1) xml,
    List<int> zip, {
    int truncated = 0,
  }) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final repo = _Repository(
      server,
      xml(zip.length, sha1.convert(zip).toString()),
      zip,
      truncated,
    );
    server.listen(repo._serve);
    return repo;
  }

  final HttpServer server;
  final String xml;
  final List<int> zip;
  int truncated;
  final requests = <String>[];

  String get url => 'http://127.0.0.1:${server.port}/';

  void _serve(HttpRequest request) {
    requests.add(request.uri.path);
    final response = request.response;
    if (request.uri.path == '/repository2-3.xml') {
      response.write(xml);
    } else if (request.uri.path == '/android-ndk-r28c-linux.zip') {
      response.add(truncated-- > 0 ? zip.sublist(0, zip.length ~/ 2) : zip);
    } else {
      response.statusCode = 404;
    }
    response.close();
  }
}

Future<ProcessResult> _run(
  List<String> args,
  Directory home, {
  String? repository,
}) => Process.run(
  Platform.resolvedExecutable,
  ['actions/android-ndk/android_ndk.dart', ...args],
  environment: {
    'ANDROID_HOME': home.path,
    'ANDROID_NDK_REPOSITORY': ?repository,
    'ANDROID_NDK_RETRY_SECONDS': '0',
  },
);

void main() {
  group('ndkVersionFromGradle', () {
    test('Groovy and Kotlin', () {
      expect(ndkVersionFromGradle('    ndkVersion "28.2.13676358"'), _kVersion);
      expect(ndkVersionFromGradle("    ndkVersion '28.2.13676358'"), _kVersion);
      expect(
        ndkVersionFromGradle('    ndkVersion = "28.2.13676358"'),
        _kVersion,
      );
      expect(
        ndkVersionFromGradle('    ndkVersion = flutter.ndkVersion'),
        'flutter.ndkVersion',
      );
    });
    test('skips comments; null without ndkVersion', () {
      expect(
        ndkVersionFromGradle(
          '// ndkVersion "1.2.3"\n    ndkVersion "28.2.13676358" // was 27\n',
        ),
        _kVersion,
      );
      expect(ndkVersionFromGradle('android {\n}\n'), isNull);
    });
  });

  test('flutterDefaultNdk', () {
    expect(
      flutterDefaultNdk(
        '    /** ... */\n    val ndkVersion: String = "28.2.13676358"\n',
      ),
      _kVersion,
    );
    expect(() => flutterDefaultNdk('nothing'), throwsStateError);
  });

  test('ndkArchive picks the Linux archive of the version', () {
    final a = ndkArchive(
      _xml(_kVersion, 'android-ndk-r28c-linux.zip', 'abcd', 42),
      _kVersion,
    );
    expect(a.url, 'android-ndk-r28c-linux.zip');
    expect(a.sha1, 'abcd');
    expect(a.size, 42);
    expect(
      () => ndkArchive(_xml('1.0.0', 'x', 'y', 1), _kVersion),
      throwsStateError,
    );
  });

  test('ndkRevision', () {
    expect(
      ndkRevision('Pkg.Desc = x\nPkg.Revision = 28.2.13676358\n'),
      _kVersion,
    );
    expect(ndkRevision('Pkg.Desc = x\n'), isNull);
  });

  group('android_ndk.dart', () {
    late Directory dir;
    late Directory home;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('android_ndk_test');
      home = Directory('${dir.path}/sdk')..createSync();
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('version --app reads the app, installed when present', () async {
      final app = Directory('${dir.path}/example/android/app')
        ..createSync(recursive: true);
      File(
        '${app.path}/build.gradle.kts',
      ).writeAsStringSync('android {\n    ndkVersion = "$_kVersion"\n}\n');
      var r = await _run(['version', '--app', '${dir.path}/example'], home);
      expect(
        r.stdout,
        'version=$_kVersion\n'
        'ndk-home=${home.path}/ndk/$_kVersion\ninstalled=false\n',
      );
      File('${home.path}/ndk/$_kVersion/source.properties')
        ..createSync(recursive: true)
        ..writeAsStringSync('Pkg.Revision = $_kVersion\n');
      r = await _run(['version', '--app', '${dir.path}/example'], home);
      expect(r.stdout, endsWith('installed=true\n'));
    });

    test('version --app without ndkVersion', () async {
      File('${dir.path}/example/android/app/build.gradle')
        ..createSync(recursive: true)
        ..writeAsStringSync('android {\n}\n');
      final r = await _run(['version', '--app', '${dir.path}/example'], home);
      expect(r.stdout, 'version=\nndk-home=\ninstalled=false\n');
    });

    test('installs, retries a truncated zip, then uses the download', () async {
      final zip = _ndkZip(dir, _kVersion);
      final repo = await _Repository.start(
        (size, sha1) =>
            _xml(_kVersion, 'android-ndk-r28c-linux.zip', sha1, size),
        zip,
        truncated: 2,
      );
      addTearDown(() => repo.server.close(force: true));
      final downloads = '${dir.path}/downloads';

      var r = await _run(
        ['install', _kVersion, downloads],
        home,
        repository: repo.url,
      );
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(
        '${r.stdout}',
        contains('did not download (attempt 2 of $kDownloadAttempts)'),
      );
      expect(isInstalled('${home.path}/ndk', _kVersion), isTrue);
      expect(
        File('${home.path}/ndk/$_kVersion/ndk-build').existsSync(),
        isTrue,
      );
      expect(
        home.listSync().whereType<Directory>().single.listSync().map(
          (e) => e.path.split('/').last,
        ),
        [_kVersion],
      );

      // A cached download: no request.
      Directory('${home.path}/ndk').deleteSync(recursive: true);
      repo.requests.clear();
      r = await _run(
        ['install', _kVersion, downloads],
        home,
        repository: repo.url,
      );
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(repo.requests, isEmpty);
      expect(isInstalled('${home.path}/ndk', _kVersion), isTrue);

      // A corrupt cached zip: downloaded again.
      Directory('${home.path}/ndk').deleteSync(recursive: true);
      File('$downloads/ndk-$_kVersion.zip').writeAsStringSync('corrupt');
      r = await _run(
        ['install', _kVersion, downloads],
        home,
        repository: repo.url,
      );
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(repo.requests, contains('/android-ndk-r28c-linux.zip'));
      expect(isInstalled('${home.path}/ndk', _kVersion), isTrue);
    });

    test('fails after the last attempt, and on a wrong revision', () async {
      final zip = _ndkZip(dir, _kVersion);
      final repo = await _Repository.start(
        (size, sha1) =>
            _xml(_kVersion, 'android-ndk-r28c-linux.zip', sha1, size),
        zip,
        truncated: kDownloadAttempts,
      );
      addTearDown(() => repo.server.close(force: true));
      var r = await _run(
        ['install', _kVersion, '${dir.path}/d1'],
        home,
        repository: repo.url,
      );
      expect(r.exitCode, 1);
      expect('${r.stdout}', contains('::error::'));
      expect(isInstalled('${home.path}/ndk', _kVersion), isFalse);

      final other = await _Repository.start(
        (size, sha1) =>
            _xml('29.0.1', 'android-ndk-r28c-linux.zip', sha1, size),
        zip,
      );
      addTearDown(() => other.server.close(force: true));
      r = await _run(
        ['install', '29.0.1', '${dir.path}/d2'],
        home,
        repository: other.url,
      );
      expect(r.exitCode, 1);
      expect('${r.stdout}', contains('is NDK $_kVersion, not 29.0.1'));
      expect(Directory('${home.path}/ndk/29.0.1').existsSync(), isFalse);
    });
  });
}
