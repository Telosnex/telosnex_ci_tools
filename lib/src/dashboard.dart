import 'dart:math' as math;

import 'job_names.dart';

/// One package in status/packages.yaml.
final class DashboardPackage {
  const DashboardPackage({
    required this.repo,
    this.tests = const ['unit.yml', 'integration.yml'],
    this.checks = const ['kiln_check.yml'],
    this.releases = const ['kiln_release.yml'],
    this.scheduleRecovery = const {},
  });

  /// owner/name.
  final String repo;
  String get name => repo.split('/').last;

  /// Workflow files whose jobs are the test cells, on the default branch.
  final List<String> tests;

  /// Other workflow files on the default branch: a status, no cells.
  final List<String> checks;

  /// Release workflow files: their newest run on any branch.
  final List<String> releases;

  /// One-time schedule repairs, keyed by workflow file.
  final Map<String, ScheduleRecovery> scheduleRecovery;

  /// This package without the check [file].
  DashboardPackage withoutCheck(String file) => DashboardPackage(
    repo: repo,
    tests: tests,
    checks: [
      for (final c in checks)
        if (c != file) c,
    ],
    releases: releases,
    scheduleRecovery: scheduleRecovery,
  );
}

/// A cron change already on the default branch and its first expected run.
final class ScheduleRecovery {
  const ScheduleRecovery(this.changedAt, this.nextRunAt);

  final DateTime changedAt;
  final DateTime nextRunAt;

  DateTime get deadline => nextRunAt.add(scheduleSlack);

  bool unverified(ScheduledWorkflow workflow, DateTime now) =>
      workflow.state == 'active' &&
      workflow.crons.isNotEmpty &&
      !now.isBefore(changedAt) &&
      !(workflow.lastRunAt?.isAfter(changedAt) ?? false);
}

/// A finished job of a run, as the dashboard keeps it.
final class DashboardJob {
  const DashboardJob({
    required this.name,
    required this.conclusion,
    required this.url,
  });

  final String name;

  /// success, failure, cancelled, skipped, timed_out, action_required,
  /// neutral, or null while the job runs.
  final String? conclusion;
  final String url;

  Map<String, Object?> toJson() => {
    'name': name,
    'conclusion': conclusion,
    'url': url,
    if (parseJobName(name) case final cell?) ...{
      'platform': cell.platform,
      'arch': cell.arch,
      'browser': ?cell.browser,
      'detail': ?cell.detail,
    },
  };
}

/// The newest finished run of a workflow, with its jobs.
final class DashboardRun {
  const DashboardRun({
    required this.workflowFile,
    required this.workflowName,
    required this.branch,
    required this.sha,
    required this.event,
    required this.conclusion,
    required this.url,
    required this.finishedAt,
    required this.jobs,
    this.setupJobs = const {},
    this.notes = const [],
  });

  final String workflowFile;
  final String workflowName;
  final String branch;
  final String sha;
  final String event;
  final String? conclusion;
  final String url;
  final DateTime finishedAt;
  final List<DashboardJob> jobs;

  /// Names of the jobs that other jobs of the workflow need (`needs:`):
  /// setup such as building web files or fetching models, not tests.
  final Set<String> setupJobs;

  /// What a failed run found, from its annotations: for the upstream watch,
  /// one line per update, such as `FFmpeg 9.0 → 9.0.2`.
  final List<String> notes;

  /// This run with [notes].
  DashboardRun withNotes(List<String> notes) => DashboardRun(
    workflowFile: workflowFile,
    workflowName: workflowName,
    branch: branch,
    sha: sha,
    event: event,
    conclusion: conclusion,
    url: url,
    finishedAt: finishedAt,
    jobs: jobs,
    setupJobs: setupJobs,
    notes: notes,
  );

  Map<String, Object?> toJson() => {
    'workflow': workflowFile,
    'name': workflowName,
    'branch': branch,
    'sha': sha,
    'event': event,
    'conclusion': conclusion,
    'url': url,
    'finishedAt': finishedAt.toUtc().toIso8601String(),
    'jobs': [
      for (final job in jobs)
        {...job.toJson(), if (setupJobs.contains(job.name)) 'setup': true},
    ],
    if (notes.isNotEmpty) 'notes': notes,
  };
}

/// A package of our pub.dev publisher: its newest version.
final class PubPackage {
  const PubPackage({
    required this.name,
    required this.version,
    required this.published,
    required this.repo,
    this.archiveUrl,
    this.drift,
    this.driftError,
  });

  final String name;
  final String version;
  final DateTime published;

  /// `owner/name` of the GitHub repository in its pubspec (`repository`,
  /// else `homepage`), or null when it names none.
  final String? repo;

  /// The newest version's archive.
  final String? archiveUrl;

  /// How the default branch differs from the newest version; null when not
  /// compared, with [driftError] saying why when comparing failed.
  final PubDrift? drift;
  final String? driftError;

  PubPackage withDrift(PubDrift? drift, [String? error]) => PubPackage(
    name: name,
    version: version,
    published: published,
    repo: repo,
    archiveUrl: archiveUrl,
    drift: drift,
    driftError: error,
  );

  Map<String, Object?> toJson() => {
    'name': name,
    'version': version,
    'published': published.toUtc().toIso8601String(),
    'repo': ?repo,
    if (drift != null) 'drift': drift!.toJson(),
    'driftError': ?driftError,
  };
}

/// The files of a published version that differ from the package's
/// directory on the default branch, by git blob hash.
final class PubDrift {
  const PubDrift({
    required this.branch,
    required this.directory,
    this.changed = const [],
    this.added = const [],
    this.onlyPublished = const [],
  });

  final String branch;

  /// The package's directory in the repository, '' for its root.
  final String directory;

  /// In both, with different contents.
  final List<String> changed;

  /// New on the branch under lib/, bin/ or hook/: what users get. New files
  /// elsewhere are not counted, as .pubignore often keeps them off pub.dev.
  final List<String> added;

  /// Published, but not on the branch: deleted or moved since, or published
  /// without being committed.
  final List<String> onlyPublished;

  bool get same => changed.isEmpty && added.isEmpty && onlyPublished.isEmpty;

  Map<String, Object?> toJson() => {
    'branch': branch,
    'directory': directory,
    'changed': changed,
    'added': added,
    'onlyPublished': onlyPublished,
  };
}

/// A workflow of the default branch with `on: schedule`, and its newest
/// scheduled run.
final class ScheduledWorkflow {
  const ScheduledWorkflow({
    required this.file,
    required this.name,
    required this.crons,
    this.lastRunAt,
    this.lastRunUrl,
    this.since,
    this.state = 'active',
  });

  final String file;
  final String name;
  final List<String> crons;

  /// When its newest scheduled run was created; null when it has none.
  final DateTime? lastRunAt;
  final String? lastRunUrl;

  /// When GitHub first saw the workflow: the clock of a workflow with no
  /// scheduled run yet.
  final DateTime? since;

  /// GitHub's state of the workflow: active, disabled_inactivity (GitHub
  /// turned the schedule off after 60 days without activity),
  /// disabled_manually.
  final String state;

  Map<String, Object?> toJson() => {
    'workflow': file,
    'name': name,
    'crons': crons,
    'lastRunAt': ?lastRunAt?.toUtc().toIso8601String(),
    'state': state,
  };
}

/// A run that no runner has started yet.
final class QueuedRun {
  const QueuedRun({
    required this.name,
    required this.event,
    required this.createdAt,
    required this.url,
    this.file,
  });

  final String name;

  /// Its workflow file; names are not unique in a repository.
  final String? file;
  final String event;
  final DateTime createdAt;
  final String url;
}

/// Whether a package's CI still runs: its scheduled workflows, the newest
/// commit of the default branch and whether a push workflow ran for it, and
/// its queued runs.
final class CiActivity {
  const CiActivity({
    this.scheduled = const [],
    this.pushWorkflows = const [],
    this.headSha,
    this.headAt,
    this.headSkipsCi = false,
    this.headRan = true,
    this.queued = const [],
  });

  final List<ScheduledWorkflow> scheduled;

  /// The active workflow files that every push to the default branch runs
  /// (a `push` trigger for the branch, without `paths` filters).
  final List<String> pushWorkflows;

  /// The default branch's newest commit, and its committer date.
  final String? headSha;
  final DateTime? headAt;

  /// Its message asks GitHub to start no run (`[skip ci]`, ...).
  final bool headSkipsCi;

  /// Whether a run of one of [pushWorkflows] exists for [headSha].
  final bool headRan;

  final List<QueuedRun> queued;
}

/// A scheduled workflow is silent when it has not started a run for one
/// period of its cron and a day: 48 h for a daily schedule.
const scheduleSlack = Duration(days: 1);

/// A push should start its runs within seconds; GitHub sometimes takes
/// minutes.
const pushGrace = Duration(minutes: 30);

/// A run that no runner has taken for this long is stuck: GitHub-hosted
/// runners take a queued run within minutes, a busy macOS pool within an
/// hour or two.
const queueStuck = Duration(hours: 3);

/// The event of runs that GitHub starts and manages itself: CodeQL default
/// setup, Dependabot, Pages. The run APIs can't cancel or delete them, so a
/// stuck one is not a warning anyone can act on.
const githubManagedEvent = 'dynamic';

/// The longest gap between two times [cron] fires, roughly: a day, unless it
/// fires on some days of the week (7 days), of the month (31) or months
/// (366).
Duration cronPeriod(String cron) {
  final fields = cron.trim().split(RegExp(r'\s+'));
  if (fields.length != 5) return const Duration(days: 1);
  bool every(String field) => field == '*' || field == '?';
  if (!every(fields[3])) return const Duration(days: 366);
  if (!every(fields[2])) return const Duration(days: 31);
  if (!every(fields[4])) return const Duration(days: 7);
  return const Duration(days: 1);
}

/// A sign that a package's CI has stopped running, often because Actions is
/// turned off in the repository (GitHub does that to forks, and on
/// suspicion of abuse).
final class CiWarning {
  const CiWarning(this.kind, this.message, [this.url]);

  /// schedule, push or queued.
  final String kind;
  final String message;
  final String? url;

  Map<String, Object?> toJson() => {
    'kind': kind,
    'message': message,
    'url': ?url,
  };

  @override
  String toString() => url == null ? message : '$message: $url';
}

/// What [status]'s [CiActivity] says is wrong at [now].
List<CiWarning> ciWarnings(PackageStatus status, DateTime now) {
  final activity = status.activity;
  if (activity == null) return const [];
  final warnings = <CiWarning>[];
  for (final workflow in activity.scheduled) {
    if (workflow.state == 'disabled_manually') continue;
    final repoUrl = 'https://github.com/${status.package.repo}';
    final workflowUrl = '$repoUrl/actions/workflows/${workflow.file}';
    if (workflow.state == 'disabled_inactivity') {
      warnings.add(
        CiWarning(
          'schedule',
          '${workflow.name}: GitHub turned its schedule off after 60 days '
              'without activity; enable the workflow',
          workflowUrl,
        ),
      );
      continue;
    }
    if (workflow.crons.isEmpty) continue;
    final recovery = status.package.scheduleRecovery[workflow.file];
    if (recovery != null && recovery.unverified(workflow, now)) {
      if (!now.isBefore(recovery.deadline)) {
        warnings.add(
          CiWarning(
            'schedule',
            '${workflow.name}: no scheduled run after the cron change '
                'by ${_deadlineAt(recovery.deadline)}',
            workflowUrl,
          ),
        );
      }
      continue;
    }
    final period = workflow.crons
        .map(cronPeriod)
        .reduce((a, b) => a < b ? a : b);
    final last = workflow.lastRunAt ?? workflow.since;
    if (last == null || now.difference(last) < period + scheduleSlack) {
      continue;
    }
    warnings.add(
      CiWarning(
        'schedule',
        workflow.lastRunAt == null
            ? '${workflow.name}: no scheduled run since it was added '
                  '${_age(last, now)} ago'
            : '${workflow.name}: no scheduled run in ${_age(last, now)}',
        workflowUrl,
      ),
    );
  }
  final (sha, at) = (activity.headSha, activity.headAt);
  if (sha != null &&
      at != null &&
      activity.pushWorkflows.isNotEmpty &&
      !activity.headRan &&
      !activity.headSkipsCi &&
      now.difference(at) >= pushGrace) {
    warnings.add(
      CiWarning(
        'push',
        '`${status.defaultBranch}` ${sha.substring(0, math.min(7, sha.length))}, '
            'committed ${_age(at, now)} ago, has no run of '
            '${activity.pushWorkflows.join(', ')}, which run on every push; '
            'is Actions off?',
        'https://github.com/${status.package.repo}/commit/$sha',
      ),
    );
  }
  for (final run in activity.queued) {
    if (run.event == githubManagedEvent) continue;
    if (now.difference(run.createdAt) < queueStuck) continue;
    // GitHub can lose a run: it stays queued with no jobs, and cancel and
    // delete both fail. A newer scheduled run replaces it, and warns itself
    // if it also gets stuck.
    if (run.event == 'schedule' &&
        activity.scheduled.any(
          (workflow) =>
              workflow.file == run.file &&
              (workflow.lastRunAt?.isAfter(run.createdAt) ?? false),
        )) {
      continue;
    }
    warnings.add(
      CiWarning(
        'queued',
        '${run.name} (${run.event}) queued for ${_age(run.createdAt, now)}',
        run.url,
      ),
    );
  }
  return warnings;
}

/// What the dashboard found for one package.
final class PackageStatus {
  const PackageStatus(
    this.package,
    this.defaultBranch,
    this.runs, {
    this.error,
    this.usesKiln = false,
    this.usesCiTools = false,
    this.currentRepo,
    this.activity,
  });

  /// Whether its CI still runs; null when not read.
  final CiActivity? activity;

  /// The repository's `owner/name` on GitHub now, which differs from
  /// [DashboardPackage.repo] after a rename; null when not read.
  final String? currentRepo;

  /// Whether [pub]'s repository is this package's, by either name.
  bool publishes(PubPackage pub) {
    final repo = pub.repo?.toLowerCase();
    return repo != null &&
        (repo == package.repo.toLowerCase() ||
            repo == currentRepo?.toLowerCase());
  }

  /// Whether the default branch has kiln in its pubspec.
  final bool usesKiln;

  /// Whether a workflow of the default branch uses telosnex_ci_tools.
  final bool usesCiTools;

  bool get adopted => usesKiln || usesCiTools;

  final DashboardPackage package;
  final String defaultBranch;

  /// By workflow file. Missing: the workflow has no finished run.
  final Map<String, DashboardRun> runs;

  Iterable<ScheduledWorkflow> awaitingSchedules(DateTime now) sync* {
    for (final workflow in activity?.scheduled ?? const <ScheduledWorkflow>[]) {
      final recovery = package.scheduleRecovery[workflow.file];
      if (recovery != null &&
          recovery.unverified(workflow, now) &&
          now.isBefore(recovery.deadline)) {
        yield workflow;
      }
    }
  }

  /// Why the package could not be read, or null.
  final String? error;

  Iterable<DashboardRun> get _tests =>
      package.tests.map((file) => runs[file]).nonNulls;

  /// The jobs of the test workflows that name a cell.
  List<(JobCell, DashboardJob)> get cellJobs => [
    for (final run in _tests)
      for (final job in run.jobs)
        if (parseJobName(job.name) case final cell?) (cell, job),
  ];

  /// The unit workflow's run: the first of [DashboardPackage.tests].
  DashboardRun? get _unit =>
      package.tests.isEmpty ? null : runs[package.tests.first];

  /// The Unit column: the unit workflow's jobs that name no cell. `Unit` in
  /// the standard workflow; `Analyze`, `Rustfmt`, `Rust (ubuntu-latest,
  /// stable)` in others.
  List<DashboardJob> get unitJobs => [
    for (final job in _unit?.jobs ?? const <DashboardJob>[])
      if (parseJobName(job.name) == null) job,
  ];

  /// The other jobs of the test workflows that name no cell: names that
  /// break the form, and setup jobs (Web files, Models) that did not pass.
  /// A setup job that passed is not shown: the jobs that need it are.
  List<DashboardJob> get otherJobs => [
    for (final run in _tests)
      if (run != _unit)
        for (final job in run.jobs)
          if (parseJobName(job.name) == null &&
              !(run.setupJobs.contains(job.name) &&
                  (job.conclusion == 'success' || job.conclusion == 'skipped')))
            job,
  ];

  Map<String, Object?> toJson() => {
    'repo': package.repo,
    'defaultBranch': defaultBranch,
    'usesKiln': usesKiln,
    'usesCiTools': usesCiTools,
    'error': ?error,
    'runs': [for (final run in runs.values) run.toJson()],
    if (activity?.scheduled case final scheduled? when scheduled.isNotEmpty)
      'scheduled': [for (final s in scheduled) s.toJson()],
  };
}

/// The mark of a conclusion.
String mark(String? conclusion) => switch (conclusion) {
  'success' => '✅',
  'failure' || 'timed_out' || 'startup_failure' => '❌',
  'cancelled' => '🚫',
  'skipped' => '⏭️',
  null => '⏳',
  _ => '⚠️',
};

DashboardJob? _firstFailed(DashboardRun run) {
  for (final job in run.jobs) {
    if (job.conclusion == 'failure') return job;
  }
  return null;
}

/// The mark of a run. A run that failed only because GitHub cancelled
/// jobs (often when no runner took them) is 🚫, not ❌.
String runMark(DashboardRun run) {
  final m = mark(run.conclusion);
  if (m != '❌' || run.jobs.isEmpty) return m;
  final jobs = run.jobs.map((j) => mark(j.conclusion));
  if (jobs.contains('❌') || !jobs.contains('🚫')) return m;
  return '🚫';
}

String _age(DateTime at, DateTime now) {
  final d = now.difference(at);
  if (d.inMinutes < 60) return '${d.inMinutes}m';
  if (d.inHours < 48) return '${d.inHours}h';
  return '${d.inDays}d';
}

String _escape(String text) => text.replaceAll('|', r'\|').replaceAll('"', "'");

/// A linked mark with the job name as its tooltip.
String _link(DashboardJob job, [String? label]) =>
    '[${mark(job.conclusion)}${label == null ? '' : ' $label'}](${job.url} '
    '"${_escape(job.name)}")';

/// The label a check or release workflow's cell sorts by.
String _otherLabel(DashboardRun? run, String file) => run?.workflowName ?? file;

/// A check or release workflow's cell: its newest run, labelled with the
/// workflow's name, or [file] and `no run` when none has finished.
String _otherRunCell(
  DashboardRun? run,
  String file,
  DateTime now, {
  bool showBranch = false,
}) {
  if (run == null) return '$file: no run';
  final branch = showBranch ? ' `${run.branch}`' : '';
  return '[${runMark(run)} ${_escape(run.workflowName)}](${run.url} '
      '"${_escape(file)}") ${_age(run.finishedAt, now)}$branch';
}

/// [now] in Pacific time (PDT or PST, whichever is in force) and UTC, on a
/// 12-hour clock: `2026-10-29 3:11 AM PDT (10:11 AM UTC)`.
String updatedAt(DateTime now) => _formatDashboardTime(now);

String _deadlineAt(DateTime time) =>
    _formatDashboardTime(time, showUtcDate: true);

String _formatDashboardTime(DateTime time, {bool showUtcDate = false}) {
  final utc = time.toUtc();
  // US daylight time: from 2:00 PST on the second Sunday of March to 2:00
  // PDT (9:00 UTC) on the first Sunday of November.
  DateTime sunday(int month, int nth) {
    final first = DateTime.utc(utc.year, month);
    return first.add(Duration(days: (7 - first.weekday) % 7 + 7 * (nth - 1)));
  }

  final start = sunday(3, 2).add(const Duration(hours: 10));
  final end = sunday(11, 1).add(const Duration(hours: 9));
  final daylight = !utc.isBefore(start) && utc.isBefore(end);
  final local = utc.subtract(Duration(hours: daylight ? 7 : 8));
  String hm(DateTime t) =>
      '${(t.hour + 11) % 12 + 1}:${t.minute.toString().padLeft(2, '0')} '
      '${t.hour < 12 ? 'AM' : 'PM'}';
  String date(DateTime t) => t.toIso8601String().substring(0, 10);
  final pacific = '${date(local)} ${hm(local)} ${daylight ? 'PDT' : 'PST'}';
  return showUtcDate
      ? '${date(utc)} ${hm(utc)} UTC ($pacific)'
      : '$pacific (${hm(utc)} UTC)';
}

/// The dashboard: every test cell, failing and cancelled runs, then the
/// packages of [published] each repository publishes (every repository has
/// a row; with [published] null, pub.dev could not be read). The pub.dev
/// section lists [pubRepositories], default the packages of the table: also
/// those that use neither Kiln nor CI tools.
String renderDashboard(
  List<PackageStatus> unsorted,
  DateTime now, {
  List<PubPackage>? published = const [],
  List<PackageStatus>? pubRepositories,
}) {
  // Alphabetical, ignoring case, in every section.
  final packages = [...unsorted]
    ..sort(
      (a, b) =>
          a.package.name.toLowerCase().compareTo(b.package.name.toLowerCase()),
    );
  final out = StringBuffer()
    ..writeln('# Telosnex CI dashboard')
    ..writeln()
    ..writeln('Updated ${updatedAt(now)}.')
    ..writeln();
  _stoppedSection(out, packages, now);
  out
    ..writeln(
      '✅ passed · ❌ failed · 🚫 cancelled · ⏭️ skipped · ⏳ running · '
      '⚠️ other · — none (no such job or workflow) · no run: a workflow '
      'with no finished run yet',
    )
    ..writeln();

  final ordered = {
    for (final status in packages)
      for (final (cell, _) in status.cellJobs)
        if (cell.isNormal) cell.column,
  }.toList()..sort(JobCell.compareColumns);
  // An extra target (`Linux x64 fake camera`) goes in the column its name
  // starts with, after the usual job, when some package has that column.
  final known = ordered.toSet();
  bool inColumn(JobCell cell) => cell.isNormal || known.contains(cell.column);
  // Every other job (an extra target with no such column, or a name with no
  // platform outside the unit workflow) has a cell of its own, labelled with
  // its name. As many blank-headed columns as the package with most, so no
  // package's job names add columns for every other package.
  // So do the check and release workflows, one cell each, labelled with
  // the workflow's name and its age; a release also with its branch. All of
  // them in alphabetical order of their label, ignoring case.
  List<String> extras(PackageStatus status) {
    final cells = <(String, String)>[
      for (final (cell, job) in status.cellJobs)
        if (!inColumn(cell)) (job.name, _link(job, job.name)),
      for (final job in status.otherJobs) (job.name, _link(job, job.name)),
      for (final file in status.package.checks)
        (
          _otherLabel(status.runs[file], file),
          _otherRunCell(status.runs[file], file, now),
        ),
      for (final file in status.package.releases)
        (
          _otherLabel(status.runs[file], file),
          _otherRunCell(status.runs[file], file, now, showBranch: true),
        ),
    ]..sort((a, b) => a.$1.toLowerCase().compareTo(b.$1.toLowerCase()));
    return [for (final (_, cell) in cells) cell];
  }

  final extraColumns = packages.fold(
    0,
    (most, status) => math.max(most, extras(status).length),
  );
  out
    ..writeln(
      '| Package | Unit | '
      '${[...ordered, ...List.filled(extraColumns, ' ')].join(' | ')} |',
    )
    ..writeln('|---|---|${'---|' * (ordered.length + extraColumns)}');
  for (final status in packages) {
    final byColumn = <String, List<(JobCell, DashboardJob)>>{};
    for (final entry in status.cellJobs) {
      if (inColumn(entry.$1)) (byColumn[entry.$1.column] ??= []).add(entry);
    }
    final extra = extras(status);
    final name = status.error == null
        ? status.package.name
        : '${status.package.name} ⚠️ ${_escape(status.error!)}';
    final unit = status.unitJobs;
    final cells = [
      unit.isEmpty ? '—' : unit.map(_link).join(' '),
      for (final column in ordered)
        byColumn[column] == null
            ? '—'
            // The usual jobs first, then extra targets; each by name.
            : (byColumn[column]!..sort(
                    (a, b) => a.$1.isNormal != b.$1.isNormal
                        ? (a.$1.isNormal ? -1 : 1)
                        : a.$2.name.compareTo(b.$2.name),
                  ))
                  .map((e) => _link(e.$2))
                  .join(' '),
      for (var i = 0; i < extraColumns; i++) i < extra.length ? extra[i] : '',
    ];
    out.writeln(
      '| [$name](https://github.com/${status.package.repo}) | '
      '${cells.join(' | ')} |',
    );
  }

  _pubSection(
    out,
    pubRepositories == null
        ? packages
        : ([...pubRepositories]..sort(
            (a, b) => a.package.name.toLowerCase().compareTo(
              b.package.name.toLowerCase(),
            ),
          )),
    published,
    now,
  );
  _statusSections(out, packages, now);
  out
    ..writeln()
    ..writeln(
      'GitHub runs the refresh a few times a day, not every 30 min as '
      'scheduled. To refresh now, run the '
      '[Dashboard workflow](https://github.com/Telosnex/telosnex_ci_tools/actions/workflows/dashboard.yml).',
    );
  return out.toString();
}

/// The packages whose CI seems to have stopped, at the top of the dashboard.
void _stoppedSection(
  StringBuffer out,
  List<PackageStatus> packages,
  DateTime now,
) {
  final rows = [
    for (final status in packages)
      for (final warning in ciWarnings(status, now))
        '> - **${status.package.name}** · '
            '${warning.url == null ? warning.message : '[${warning.message}](${warning.url})'}',
  ];
  if (rows.isEmpty) return;
  out
    ..writeln('> [!WARNING]')
    ..writeln(
      '> **CI stopped?** A schedule that no longer runs, a push that started '
      'no run, or a run that no runner takes. Check Actions settings and '
      'workflow state. A manual run does not verify a schedule.',
    )
    ..writeln('>');
  rows.forEach(out.writeln);
  out.writeln();
}

void _awaitingSchedulesSection(
  StringBuffer out,
  List<PackageStatus> packages,
  DateTime now,
) {
  final rows = [
    for (final status in packages)
      for (final workflow in status.awaitingSchedules(now))
        '- **${status.package.name}** · [${workflow.name}]('
            'https://github.com/${status.package.repo}/actions/workflows/'
            '${workflow.file}) · deadline '
            '${_deadlineAt(status.package.scheduleRecovery[workflow.file]!.deadline)}',
  ];
  if (rows.isEmpty) return;
  out
    ..writeln()
    ..writeln('## Awaiting scheduled run')
    ..writeln();
  rows.forEach(out.writeln);
}

/// Failing runs, schedule recovery, and cancelled runs, in that order.
void _statusSections(
  StringBuffer out,
  List<PackageStatus> packages,
  DateTime now,
) {
  // Failing: runs where a job failed. Cancelled: failed runs where no job
  // failed but GitHub cancelled some, often because no runner took them.
  // Apart, so that real failures do not hide among many cancellations.
  final failing = <(String, DashboardRun, String)>[];
  final cancelledRuns = <(String, DashboardRun, String)>[];
  for (final status in packages) {
    for (final run in status.runs.values) {
      String links(String conclusion) => [
        for (final job in run.jobs)
          if (job.conclusion == conclusion) '[${job.name}](${job.url})',
      ].join(', ');
      final failed = links('failure');
      final cancelled = run.jobs.where((j) => j.conclusion == 'cancelled');
      final runFailed = mark(run.conclusion) == '❌';
      if (runMark(run) == '🚫') {
        cancelledRuns.add((status.package.name, run, links('cancelled')));
      } else if (failed.isNotEmpty || runFailed) {
        failing.add((
          status.package.name,
          run,
          [
            if (run.notes.isNotEmpty)
              '[${run.notes.join(', ')}](${_firstFailed(run)?.url ?? run.url})'
            else if (failed.isNotEmpty)
              failed
            else
              '[run](${run.url})',
            if (cancelled.isNotEmpty) '${cancelled.length} cancelled',
          ].join(' · '),
        ));
      }
    }
  }
  void section(
    String title,
    String? note,
    List<(String, DashboardRun, String)> rows,
  ) {
    if (rows.isEmpty) return;
    out
      ..writeln()
      ..writeln('## $title')
      ..writeln();
    if (note != null) {
      out
        ..writeln(note)
        ..writeln();
    }
    for (final (name, run, what) in rows) {
      out.writeln(
        '- **$name** · ${run.workflowName} · $what · '
        '${_age(run.finishedAt, now)} ago, `${run.branch}` '
        '`${run.sha.isEmpty ? '' : run.sha.substring(0, 7)}`',
      );
    }
  }

  section('Failing', null, failing);
  _awaitingSchedulesSection(out, packages, now);
  section(
    'Cancelled',
    'No job failed, but GitHub cancelled these, often because no runner '
        'took them. Re-run them.',
    cancelledRuns,
  );
}

void _pubSection(
  StringBuffer out,
  List<PackageStatus> packages,
  List<PubPackage>? published,
  DateTime now,
) {
  out
    ..writeln()
    ..writeln('## pub.dev')
    ..writeln();
  if (published == null) {
    out.writeln('⚠️ pub.dev could not be read.');
    return;
  }
  out
    ..writeln(
      'The packages each repository publishes, and how its default branch '
      'differs from the newest version: files changed, new under lib/, bin/ '
      'or hook/, and only on pub.dev.',
    )
    ..writeln()
    ..writeln('| Repository | pub.dev | Published | Default branch |')
    ..writeln('|---|---|---|---|');
  for (final status in packages) {
    final repo =
        '[${status.package.name}](https://github.com/'
        '${status.package.repo})';
    final mine = [...published.where(status.publishes)]
      ..sort((a, b) => a.name.compareTo(b.name));
    if (mine.isEmpty) {
      out.writeln('| $repo | — | | |');
      continue;
    }
    for (final pub in mine) {
      out.writeln(
        '| $repo | ${_pubBadges(pub.name)} | '
        '${_age(pub.published, now)} | '
        '${_driftCell(pub, status.currentRepo ?? status.package.repo)} |',
      );
    }
  }
}

/// Link to the score first, then the package's published version.
String _pubBadges(String name) =>
    '[![pub points](https://img.shields.io/pub/points/$name)]'
    '(https://pub.dev/packages/$name/score) '
    '[![$name](https://img.shields.io/pub/v/$name?label=$name)]'
    '(https://pub.dev/packages/$name)';

String _driftCell(PubPackage pub, String repo) {
  final drift = pub.drift;
  if (drift == null) {
    return pub.driftError == null ? '—' : '⚠️ ${_escape(pub.driftError!)}';
  }
  if (drift.same) return '✅ same';
  final parts = [
    if (drift.changed.isNotEmpty) '${drift.changed.length} changed',
    if (drift.added.isNotEmpty) '${drift.added.length} new',
    if (drift.onlyPublished.isNotEmpty)
      '${drift.onlyPublished.length} only on pub.dev',
  ];
  String list(String label, List<String> files) => files.isEmpty
      ? ''
      : '$label: ${files.take(8).join(', ')}'
            '${files.length > 8 ? ', …' : ''}. ';
  final tip = _escape(
    (list('Changed', drift.changed) +
            list('New', drift.added) +
            list('Only on pub.dev', drift.onlyPublished))
        .trim(),
  );
  // The branch's commits since the version was published.
  final since = pub.published.toUtc().toIso8601String();
  final path = drift.directory.isEmpty ? '' : '&path=${drift.directory}';
  return '[⚠️ ${parts.join(' · ')}](https://github.com/$repo/commits/'
      '${drift.branch}?since=$since$path "$tip")';
}

/// The live dashboard.
const dashboardUrl =
    'https://github.com/Telosnex/telosnex_ci_tools/tree/dashboard';

/// status/packages.md: the packages that use Kiln or CI tools on their
/// default branch. No time in it: it changes only when a package does.
String renderPackages(List<PackageStatus> packages) {
  final sorted = [...packages]
    ..sort((a, b) => a.package.name.compareTo(b.package.name));
  String yes(bool value) => value ? '✅' : '—';
  final out = StringBuffer()
    ..writeln('# Packages')
    ..writeln()
    ..writeln(
      'The Telosnex repositories that use Kiln or telosnex_ci_tools on their '
      'default branch. Generated from `status/packages.yaml` by the Dashboard '
      'workflow; do not edit. Their CI: the [dashboard]($dashboardUrl).',
    )
    ..writeln()
    ..writeln('| Name | Uses Kiln | Uses CI tools |')
    ..writeln('|---|---|---|');
  for (final status in sorted.where((s) => s.adopted)) {
    final repo = status.package.repo;
    out.writeln(
      '| [${status.package.name}](https://github.com/$repo) | '
      '${yes(status.usesKiln)} | ${yes(status.usesCiTools)} |',
    );
  }
  final pending = sorted.where((s) => !s.adopted).toList();
  if (pending.isNotEmpty) {
    out
      ..writeln()
      ..writeln(
        'Not on the default branch yet: '
        '${pending.map((s) => '[${s.package.name}](https://github.com/${s.package.repo})').join(', ')}.',
      );
  }
  return out.toString();
}
