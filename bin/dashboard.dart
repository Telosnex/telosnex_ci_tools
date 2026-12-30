import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:path/path.dart' as p;
import 'package:telosnex_ci_tools/src/dashboard.dart';
import 'package:telosnex_ci_tools/src/dashboard_fetch.dart';

/// dart run telosnex_ci_tools:dashboard [--config status/packages.yaml]
///     [--out dir] [--packages-md status/packages.md]
///
/// Reads the packages in status/packages.yaml from GitHub: whether their
/// default branch uses Kiln and CI tools, and their newest CI runs. Prints
/// the dashboard (Markdown) of the packages that use either; with --out,
/// writes README.md and dashboard.json to that directory instead. With
/// --packages-md, writes the packages table, unless a package could not be
/// read (then the file stays). A package that could not be read is a
/// warning on the dashboard, not a failure. So is CI that has stopped
/// running (ciWarnings: a silent schedule, a push without a run, a run
/// stuck in the queue): a box at the top of the dashboard, `warnings` in
/// dashboard.json, and a warning line each. The pub.dev section: the
/// packages of --publisher (telosnex.com) whose pubspec's repository is the
/// package's, and how the default branch differs from each newest version;
/// when pub.dev cannot be read, a warning. The token: GITHUB_TOKEN or
/// GH_TOKEN, else `gh auth token`.
Future<void> main(List<String> arguments) async {
  final parser = ArgParser()
    ..addOption('config', defaultsTo: 'status/packages.yaml')
    ..addOption('out')
    ..addOption('packages-md')
    ..addOption('publisher', defaultsTo: 'telosnex.com')
    ..addFlag('help', abbr: 'h', negatable: false);
  final args = parser.parse(arguments);
  if (args.flag('help')) {
    stdout
      ..writeln(
        'dart run telosnex_ci_tools:dashboard [--config status/packages.yaml] '
        '[--out dir] [--packages-md status/packages.md]',
      )
      ..writeln(parser.usage);
    return;
  }
  final packages = readDashboardConfig(
    File(args.option('config')!).readAsStringSync(),
  );
  final github = await GitHubReader.fromEnvironment();
  final prefix = Platform.environment['GITHUB_ACTIONS'] == 'true'
      ? '::warning::'
      : 'Warning: ';
  final publisher = args.option('publisher')!;
  final pubFuture = fetchPublisherPackages(publisher).then<List<PubPackage>?>(
    (packages) => packages,
    onError: (Object error) {
      stderr.writeln('${prefix}pub.dev publisher $publisher: $error');
      return null;
    },
  );
  final List<PackageStatus> statuses;
  List<PubPackage>? published;
  try {
    statuses = await Future.wait([
      for (final package in packages) fetchPackage(github, package),
    ]);
    final found = await pubFuture;
    if (found != null) {
      published = await Future.wait([
        for (final pub in found)
          if (statuses.where((s) => s.publishes(pub)).firstOrNull
              case final status?)
            fetchPubDrift(
              github,
              pub,
              status.currentRepo ?? status.package.repo,
              status.defaultBranch,
            )
          else
            Future.value(pub),
      ]);
    }
  } finally {
    github.close();
  }
  final now = DateTime.now();
  final shown = [
    for (final status in statuses)
      if (status.adopted || status.error != null) status,
  ];
  final markdown = renderDashboard(
    shown,
    now,
    published: published,
    pubRepositories: statuses,
  );
  final out = args.option('out');
  if (out == null) {
    stdout.write(markdown);
  } else {
    Directory(out).createSync(recursive: true);
    File(p.join(out, 'README.md')).writeAsStringSync(markdown);
    File(p.join(out, 'dashboard.json')).writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert({
        'version': 1,
        'updatedAt': now.toUtc().toIso8601String(),
        'packages': [for (final status in shown) _packageJson(status, now)],
        'published': [...?published?.map((p) => p.toJson())],
      })}\n',
    );
    stdout.writeln('Wrote ${p.join(out, 'README.md')} and dashboard.json.');
  }
  final unreadable = statuses.where((status) => status.error != null).toList();
  for (final status in unreadable) {
    stderr.writeln('$prefix${status.package.repo}: ${status.error}');
  }
  for (final status in shown) {
    for (final warning in ciWarnings(status, now)) {
      stderr.writeln('$prefix${status.package.repo}: $warning');
    }
  }
  final packagesMd = args.option('packages-md');
  if (packagesMd != null) {
    if (unreadable.isEmpty) {
      File(packagesMd).writeAsStringSync(renderPackages(statuses));
      stdout.writeln('Wrote $packagesMd.');
    } else {
      stderr.writeln('${prefix}Kept $packagesMd: a package could not be read.');
    }
  }
}

Map<String, Object?> _packageJson(PackageStatus status, DateTime now) {
  final awaiting = status.awaitingSchedules(now).toList();
  return {
    ...status.toJson(),
    'warnings': [
      for (final warning in ciWarnings(status, now)) warning.toJson(),
    ],
    if (awaiting.isNotEmpty)
      'awaitingSchedules': [
        for (final workflow in awaiting)
          {
            'workflow': workflow.file,
            'deadline': status.package.scheduleRecovery[workflow.file]!.deadline
                .toIso8601String(),
          },
      ],
  };
}
