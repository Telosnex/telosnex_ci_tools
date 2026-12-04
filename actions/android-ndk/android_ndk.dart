// Installs a side-by-side Android NDK where the Android Gradle plugin looks
// for it ($ANDROID_HOME/ndk/<version>), for actions/android-ndk and
// actions/android-test-apks.
//
//   dart android_ndk.dart version (--app <dir> | --version <version>)
//     Prints version=<version>, ndk-home=<directory> and
//     installed=<true|false> for GITHUB_OUTPUT. --app reads ndkVersion from <dir>/android/app/
//     build.gradle[.kts]; `flutter.ndkVersion` is the default NDK of the
//     Flutter SDK on PATH. Prints version= when the app sets none.
//   dart android_ndk.dart install <version> <download dir>
//     Installs the NDK from <download dir>/ndk-<version>.zip if that file has
//     the SHA-1 of Google's repository, otherwise downloads it there first,
//     with retries.
//
// Gradle installs a missing NDK with sdkmanager, which does not retry: a
// truncated zip from Google's mirror ("Error on ZipFile unknown archive")
// failed fllama_cpp's Android build on 2026-12-04. GitHub's ubuntu-24.04
// image has NDK 27.3, 29.0 and 30.0, not Flutter's default 28.2.
//
// Only dart: libraries: the action runs this file without pub get.
import 'dart:io';

/// Google's SDK repository. ANDROID_NDK_REPOSITORY overrides it (tests).
String get _repository =>
    Platform.environment['ANDROID_NDK_REPOSITORY'] ??
    'https://dl.google.com/android/repository/';

/// The attempts of a download, and the wait after a failed one.
const kDownloadAttempts = 4;
Duration get _retryWait => Duration(
  seconds: int.parse(Platform.environment['ANDROID_NDK_RETRY_SECONDS'] ?? '30'),
);

/// The NDK version that a Gradle build file sets, `flutter.ndkVersion` for
/// Flutter's default, or null if it sets none.
String? ndkVersionFromGradle(String gradle) {
  for (final line in gradle.split('\n')) {
    final code = line.split('//').first;
    final m = RegExp(
      r'''\bndkVersion\s*=?\s*(?:"([^"]+)"|'([^']+)'|(flutter\.ndkVersion)\b)''',
    ).firstMatch(code);
    if (m != null) return m[1] ?? m[2] ?? m[3];
  }
  return null;
}

/// Flutter's default NDK version, from its Gradle plugin source
/// (FlutterExtension.kt).
String flutterDefaultNdk(String flutterExtension) {
  final m = RegExp(
    r'val ndkVersion: String = "([^"]+)"',
  ).firstMatch(flutterExtension);
  if (m == null) throw StateError('No ndkVersion in FlutterExtension.kt.');
  return m[1]!;
}

/// The archive of a package in Google's repository2-3.xml.
class NdkArchive {
  NdkArchive(this.url, this.sha1, this.size);
  final String url;
  final String sha1;
  final int size;
}

/// The Linux archive of `ndk;<version>` in [xml].
NdkArchive ndkArchive(String xml, String version) {
  final start = xml.indexOf('<remotePackage path="ndk;$version">');
  if (start < 0) throw StateError('ndk;$version is not in the repository.');
  final end = xml.indexOf('</remotePackage>', start);
  final package = xml.substring(start, end);
  for (final m in RegExp(
    r'<archive>(.*?)</archive>',
    dotAll: true,
  ).allMatches(package)) {
    final archive = m[1]!;
    if (!archive.contains('<host-os>linux</host-os>')) continue;
    String field(String pattern) =>
        RegExp(pattern).firstMatch(archive)?[1] ??
        (throw StateError('No $pattern for ndk;$version.'));
    return NdkArchive(
      field(r'<url>([^<]+)</url>'),
      field(r'<checksum type="sha1">([0-9a-f]+)</checksum>'),
      int.parse(field(r'<size>(\d+)</size>')),
    );
  }
  throw StateError('ndk;$version has no Linux archive.');
}

/// Pkg.Revision of an NDK's source.properties.
String? ndkRevision(String sourceProperties) => RegExp(
  r'^Pkg\.Revision\s*=\s*(\S+)',
  multiLine: true,
).firstMatch(sourceProperties)?[1];

String _ndkRoot() {
  final home =
      Platform.environment['ANDROID_HOME'] ??
      Platform.environment['ANDROID_SDK_ROOT'];
  if (home == null || home.isEmpty) throw StateError('No ANDROID_HOME.');
  return '$home/ndk';
}

/// Whether the NDK [version] is in [ndkRoot] (AGP checks the revision).
bool isInstalled(String ndkRoot, String version) {
  final props = File('$ndkRoot/$version/source.properties');
  return props.existsSync() && ndkRevision(props.readAsStringSync()) == version;
}

String _appVersion(String app) {
  for (final name in ['build.gradle.kts', 'build.gradle']) {
    final file = File('$app/android/app/$name');
    if (!file.existsSync()) continue;
    final version = ndkVersionFromGradle(file.readAsStringSync());
    if (version != 'flutter.ndkVersion') return version ?? '';
    final flutter = Process.runSync('which', ['flutter']).stdout.toString();
    if (flutter.trim().isEmpty) throw StateError('No flutter on PATH.');
    final sdk = File(flutter.trim()).resolveSymbolicLinksSync();
    final kt = File(
      '${File(sdk).parent.parent.path}/packages/flutter_tools/gradle/src/'
      'main/kotlin/FlutterExtension.kt',
    );
    return flutterDefaultNdk(kt.readAsStringSync());
  }
  throw StateError('No $app/android/app/build.gradle[.kts].');
}

Future<String> _sha1(String path) async {
  // sha1sum on Linux; shasum on macOS (the tests).
  final r = Process.runSync('which', ['sha1sum']).exitCode == 0
      ? await Process.run('sha1sum', [path])
      : await Process.run('shasum', ['-a', '1', path]);
  if (r.exitCode != 0) throw StateError('sha1sum $path: ${r.stderr}');
  return r.stdout.toString().split(' ').first;
}

/// Downloads [url] to [path] with curl, [kDownloadAttempts] times until
/// [check] accepts the file.
Future<void> _download(
  String url,
  String path,
  Future<bool> Function() check,
) async {
  for (var attempt = 1; attempt <= kDownloadAttempts; attempt++) {
    final r = await Process.run('curl', [
      '-fsSL',
      '--retry',
      '3',
      '--retry-all-errors',
      '-o',
      path,
      url,
    ]);
    if (r.exitCode == 0 && await check()) return;
    stdout.writeln(
      '::warning::$url did not download (attempt $attempt of '
      '$kDownloadAttempts): ${r.exitCode == 0 ? 'wrong checksum or size' : 'curl ${r.exitCode} ${r.stderr.toString().trim()}'}.',
    );
    if (attempt < kDownloadAttempts) await Future.delayed(_retryWait);
  }
  throw StateError('$url did not download.');
}

Future<void> install(String version, String downloads) async {
  final root = _ndkRoot();
  if (isInstalled(root, version)) {
    stdout.writeln('NDK $version is in $root.');
    return;
  }
  Directory(downloads).createSync(recursive: true);
  final zip = '$downloads/ndk-$version.zip';
  final sum = File('$downloads/ndk-$version.sha1');
  // A cached zip with its checksum from the repository needs no download.
  if (!(File(zip).existsSync() &&
      sum.existsSync() &&
      await _sha1(zip) == sum.readAsStringSync().trim())) {
    final xml = '$downloads/repository2-3.xml';
    await _download('${_repository}repository2-3.xml', xml, () async {
      return File(xml).readAsStringSync().contains('</sdk:sdk-repository>');
    });
    final archive = ndkArchive(File(xml).readAsStringSync(), version);
    stdout.writeln(
      'Downloading ${archive.url} (${archive.size ~/ (1 << 20)} MiB).',
    );
    await _download(
      '$_repository${archive.url}',
      zip,
      () async =>
          File(zip).lengthSync() == archive.size &&
          await _sha1(zip) == archive.sha1,
    );
    sum.writeAsStringSync('${archive.sha1}\n');
  }
  final temp = Directory('$root/.android-ndk-$version');
  if (temp.existsSync()) temp.deleteSync(recursive: true);
  temp.createSync(recursive: true);
  final r = await Process.run('unzip', ['-q', zip, '-d', temp.path]);
  if (r.exitCode != 0) throw StateError('unzip $zip: ${r.stderr}');
  final top = temp.listSync().whereType<Directory>().toList();
  if (top.length != 1) throw StateError('$zip has no single top directory.');
  final props = File('${top.single.path}/source.properties');
  final revision = props.existsSync()
      ? ndkRevision(props.readAsStringSync())
      : null;
  if (revision != version) {
    throw StateError('$zip is NDK $revision, not $version.');
  }
  final target = Directory('$root/$version');
  if (target.existsSync()) target.deleteSync(recursive: true);
  top.single.renameSync(target.path);
  temp.deleteSync(recursive: true);
  stdout.writeln('Installed NDK $version in ${target.path}.');
}

/// The outputs of `version`: version, ndk-home and installed.
void _printVersion(String version) {
  if (version.isEmpty) {
    stdout.writeln('version=\nndk-home=\ninstalled=false');
    return;
  }
  final root = _ndkRoot();
  stdout
    ..writeln('version=$version')
    ..writeln('ndk-home=$root/$version')
    ..writeln('installed=${isInstalled(root, version)}');
}

Future<void> main(List<String> args) async {
  try {
    switch (args) {
      case ['version', '--app', final app]:
        _printVersion(_appVersion(app));
      case ['version', '--version', final version]:
        _printVersion(version);
      case ['install', final version, final downloads]:
        await install(version, downloads);
      default:
        stderr.writeln(
          'Usage: android_ndk.dart version (--app <dir> | --version <v>)\n'
          '       android_ndk.dart install <version> <download dir>',
        );
        exitCode = 64;
    }
  } on StateError catch (e) {
    stdout.writeln('::error::${e.message}');
    exitCode = 1;
  }
}
