import 'package:telosnex_ci_tools/src/dashboard.dart';
import 'package:telosnex_ci_tools/src/dashboard_fetch.dart';
import 'package:test/test.dart';

DateTime _t(String iso) => DateTime.parse(iso);

ScheduledWorkflow _scheduled(
  String file,
  String? lastRunAt, {
  String cron = '23 6 * * *',
  String state = 'active',
  String? since,
}) => ScheduledWorkflow(
  file: file,
  name: file == 'upstream_watch.yml' ? 'Upstream watch' : 'Integration',
  crons: [cron],
  lastRunAt: lastRunAt == null ? null : _t(lastRunAt),
  since: since == null ? null : _t(since),
  state: state,
);

QueuedRun _queued(String name, String createdAt, [String event = 'push']) =>
    QueuedRun(
      name: name,
      event: event,
      createdAt: _t(createdAt),
      url: 'https://x/$name/$createdAt',
    );

PackageStatus _status(String name, CiActivity activity) => PackageStatus(
  DashboardPackage(
    repo: 'Telosnex/$name',
    checks: const [],
    releases: const [],
  ),
  name == 'packages' ? 'main' : 'master',
  const {},
  usesCiTools: true,
  activity: activity,
);

/// The kinds of [status]'s warnings at [now].
List<String> _kinds(PackageStatus status, DateTime now) => [
  for (final w in ciWarnings(status, now)) w.kind,
];

const _push = ['integration.yml', 'unit.yml'];

void main() {
  // The five forks whose Actions was off, as GitHub showed them on
  // 2026-12-06 (and packages on 2026-12-07, after the v0.5.28 pin push).
  group('the forks with Actions off, 2026-12-06', () {
    final now = _t('2026-12-06T18:00:00Z');

    test('flutter_tts: silent schedules, the 12-04 push; CodeQL skipped', () {
      final status = _status(
        'flutter_tts',
        CiActivity(
          scheduled: [
            _scheduled('integration.yml', '2026-11-22T12:53:46Z'),
            _scheduled('upstream_watch.yml', '2026-11-22T15:28:47Z'),
          ],
          pushWorkflows: _push,
          headSha: '869bf2a0000000000000000000000000000000000',
          headAt: _t('2026-12-04T19:20:55Z'),
          headRan: false,
          queued: [
            _queued('CodeQL', '2026-12-04T19:20:58Z', 'dynamic'),
            _queued('CodeQL', '2026-11-30T17:34:51Z', 'dynamic'),
          ],
        ),
      );
      // GitHub's own CodeQL runs (event dynamic) can't be cancelled or
      // deleted, so they don't warn.
      expect(_kinds(status, now), ['schedule', 'schedule', 'push']);
      final messages = ciWarnings(status, now).map((w) => w.message).toList();
      expect(messages[0], 'Integration: no scheduled run in 14d');
      expect(
        messages[2],
        '`master` 869bf2a, committed 46h ago, has no run of integration.yml, '
        'unit.yml, which run on every push; is Actions off?',
      );
    });

    test('flutter_local_notifications: silent since 11-27', () {
      final status = _status(
        'flutter_local_notifications',
        CiActivity(
          scheduled: [
            _scheduled('integration.yml', '2026-11-27T13:56:09Z'),
            _scheduled('upstream_watch.yml', '2026-11-27T17:33:17Z'),
          ],
          pushWorkflows: _push,
          headSha: 'bd01431',
          headAt: _t('2026-12-04T19:20:55Z'),
          headRan: false,
        ),
      );
      expect(_kinds(status, now), ['schedule', 'schedule', 'push']);
    });

    test('pdfrx: silent since 11-24', () {
      final status = _status(
        'pdfrx',
        CiActivity(
          scheduled: [
            _scheduled('integration.yml', '2026-11-24T17:55:35Z'),
            _scheduled('upstream_watch.yml', '2026-11-24T18:57:27Z'),
          ],
          pushWorkflows: _push,
          headSha: '4d407b8',
          headAt: _t('2026-12-04T19:21:03Z'),
          headRan: false,
        ),
      );
      expect(_kinds(status, now), ['schedule', 'schedule', 'push']);
    });

    test('a stuck GitHub-managed run does not warn', () {
      final status = _status(
        'flutter_tts',
        CiActivity(
          scheduled: [_scheduled('integration.yml', '2026-12-06T06:30:00Z')],
          pushWorkflows: _push,
          headSha: '869bf2a0000000000000000000000000000000000',
          headAt: _t('2026-12-04T19:20:55Z'),
          headRan: true,
          queued: [
            _queued('CodeQL', '2026-11-24T23:32:40Z', 'dynamic'),
            _queued('Unit', '2026-12-06T10:00:00Z'),
          ],
        ),
      );
      expect(ciWarnings(status, now).map((w) => w.message), [
        'Unit (push) queued for 8h',
      ]);
    });

    test('riverpod: Integration queued since 11-25', () {
      final status = _status(
        'riverpod',
        CiActivity(
          scheduled: [
            // The queued run is the newest scheduled one.
            _scheduled('integration.yml', '2026-11-25T17:33:07Z'),
            _scheduled('upstream_watch.yml', '2026-11-25T18:00:24Z'),
          ],
          pushWorkflows: _push,
          headSha: '31df7b1',
          headAt: _t('2026-12-04T19:21:07Z'),
          headRan: false,
          queued: [_queued('Integration', '2026-11-25T17:33:07Z', 'schedule')],
        ),
      );
      expect(_kinds(status, now), ['schedule', 'schedule', 'push', 'queued']);
      expect(
        ciWarnings(status, now).last.message,
        'Integration (schedule) queued for 11d',
      );
    });

    test(
      'packages: scheduled runs on 12-06, but the 12-07 push ran nothing',
      () {
        CiActivity at({
          required String head,
          required String headAt,
          required bool headRan,
        }) => CiActivity(
          scheduled: [
            _scheduled('integration.yml', '2026-12-06T14:40:40Z'),
            _scheduled('upstream_watch.yml', '2026-12-06T16:27:27Z'),
          ],
          pushWorkflows: _push,
          headSha: head,
          headAt: _t(headAt),
          headRan: headRan,
        );
        // 12-06: the 12-04 push had its runs; nothing to see yet.
        expect(
          _kinds(
            _status(
              'packages',
              at(
                head: '40730fb',
                headAt: '2026-12-04T19:21:08Z',
                headRan: true,
              ),
            ),
            now,
          ),
          isEmpty,
        );
        final pushed = _status(
          'packages',
          at(head: 'b1d24f8', headAt: '2026-12-07T03:34:06Z', headRan: false),
        );
        // Within 30 min of the push GitHub may still start its runs.
        expect(_kinds(pushed, _t('2026-12-07T03:50:00Z')), isEmpty);
        expect(_kinds(pushed, _t('2026-12-07T04:10:00Z')), ['push']);
      },
    );

    test('the dashboard shows them in a box at the top', () {
      final markdown = renderDashboard([
        _status(
          'pdfrx',
          CiActivity(
            scheduled: [
              _scheduled('upstream_watch.yml', '2026-11-24T18:57:27Z'),
            ],
          ),
        ),
        _status('fonnx', const CiActivity()),
      ], now);
      final box = markdown.substring(0, markdown.indexOf('| Package |'));
      expect(box, contains('> [!WARNING]\n> **CI stopped?**'));
      expect(
        box,
        contains(
          '> - **pdfrx** · [Upstream watch: no scheduled run in 11d](https://github.com/Telosnex/pdfrx/actions/workflows/'
          'upstream_watch.yml)\n',
        ),
      );
      expect(box, isNot(contains('fonnx')));
    });
  });

  group('ciWarnings: no warning for a healthy repository', () {
    final now = _t('2026-12-06T18:00:00Z');

    test('a quiet repository: an old push with its runs, a daily schedule', () {
      final status = _status(
        'quiet',
        CiActivity(
          scheduled: [_scheduled('upstream_watch.yml', '2026-12-06T06:23:00Z')],
          pushWorkflows: _push,
          headSha: 'aaaaaaa',
          headAt: _t('2026-11-01T00:00:00Z'),
        ),
      );
      expect(ciWarnings(status, now), isEmpty);
    });

    test('a daily schedule warns after 48 h', () {
      CiActivity last(String at) =>
          CiActivity(scheduled: [_scheduled('upstream_watch.yml', at)]);
      expect(_kinds(_status('a', last('2026-12-04T18:30:00Z')), now), isEmpty);
      expect(_kinds(_status('a', last('2026-12-04T17:59:00Z')), now), [
        'schedule',
      ]);
    });

    test('a weekly schedule warns after 8 days', () {
      CiActivity last(String at) => CiActivity(
        scheduled: [_scheduled('weekly.yml', at, cron: '0 3 * * 1')],
      );
      expect(_kinds(_status('a', last('2026-11-30T03:00:00Z')), now), isEmpty);
      expect(_kinds(_status('a', last('2026-11-28T03:00:00Z')), now), [
        'schedule',
      ]);
    });

    test('a new schedule: the clock starts when GitHub saw the workflow', () {
      CiActivity since(String at) => CiActivity(
        scheduled: [_scheduled('upstream_watch.yml', null, since: at)],
      );
      expect(_kinds(_status('a', since('2026-12-06T10:00:00Z')), now), isEmpty);
      expect(_kinds(_status('a', since('2026-12-01T10:00:00Z')), now), [
        'schedule',
      ]);
    });

    test('GitHub turned the schedule off: a warning; turned off by hand: '
        'none', () {
      expect(
        _kinds(
          _status(
            'a',
            CiActivity(
              scheduled: [
                _scheduled(
                  'upstream_watch.yml',
                  null,
                  state: 'disabled_inactivity',
                ),
              ],
            ),
          ),
          now,
        ),
        ['schedule'],
      );
      expect(
        _kinds(
          _status(
            'a',
            CiActivity(
              scheduled: [
                _scheduled(
                  'upstream_watch.yml',
                  '2026-10-01T00:00:00Z',
                  state: 'disabled_manually',
                ),
              ],
            ),
          ),
          now,
        ),
        isEmpty,
      );
    });

    test('a push without a run: none with [skip ci] or no push workflow', () {
      CiActivity head({bool skip = false, List<String> push = _push}) =>
          CiActivity(
            pushWorkflows: push,
            headSha: 'bbbbbbb',
            headAt: _t('2026-12-06T12:00:00Z'),
            headRan: false,
            headSkipsCi: skip,
          );
      expect(_kinds(_status('a', head()), now), ['push']);
      expect(_kinds(_status('a', head(skip: true)), now), isEmpty);
      expect(_kinds(_status('a', head(push: const [])), now), isEmpty);
    });

    test('a run queued for less than 3 h', () {
      final status = _status(
        'a',
        CiActivity(queued: [_queued('Integration', '2026-12-06T15:30:00Z')]),
      );
      expect(ciWarnings(status, now), isEmpty);
      expect(_kinds(status, _t('2026-12-06T18:30:00Z')), ['queued']);
    });

    test('a queued scheduled run: none once a newer scheduled run exists', () {
      // fllama_cpp, 2026-12-07: GitHub lost the run; it can't be cancelled.
      PackageStatus status(
        String lastRunAt, {
        String file = 'codeql.yml',
        String event = 'schedule',
      }) => _status(
        'fllama_cpp',
        CiActivity(
          scheduled: [_scheduled('codeql.yml', lastRunAt, cron: '0 3 * * 1')],
          queued: [
            QueuedRun(
              name: 'CodeQL',
              file: file,
              event: event,
              createdAt: _t('2026-12-07T19:12:41Z'),
              url: 'https://x/codeql',
            ),
          ],
        ),
      );
      final later = _t('2026-12-25T17:00:00Z');
      const newer = '2026-12-21T15:10:36Z';
      expect(_kinds(status(newer), later), isEmpty);
      // Still the newest scheduled run, another workflow, or a push.
      expect(
        _kinds(status('2026-12-07T19:12:41Z'), _t('2026-12-08T00:00:00Z')),
        ['queued'],
      );
      expect(_kinds(status(newer, file: 'unit.yml'), later), ['queued']);
      expect(_kinds(status(newer, event: 'push'), later), ['queued']);
    });

    test('no activity read: no warning, no box', () {
      final status = PackageStatus(
        const DashboardPackage(repo: 'Telosnex/a'),
        'main',
        const {},
      );
      expect(ciWarnings(status, now), isEmpty);
      expect(renderDashboard([status], now), isNot(contains('[!WARNING]')));
    });
  });

  group('schedule recovery', () {
    const config = '''
packages:
  - repo: Telosnex/pdfrx
    schedule_recovery:
      integration.yml:
        changed_at: '2026-12-06T18:00:00Z'
        next_run_at: '2026-12-07T06:23:00Z'
''';
    final package = readDashboardConfig(
      config,
    ).single.withoutCheck(upstreamWatchWorkflow);
    final deadline = _t('2026-12-08T06:23:00Z');
    PackageStatus status({
      String? last = '2026-12-01T06:23:00Z',
      String state = 'active',
      Map<String, DashboardRun> runs = const {},
    }) => PackageStatus(
      package,
      'master',
      runs,
      activity: CiActivity(
        scheduled: [
          _scheduled('integration.yml', last, state: state),
          _scheduled('upstream_watch.yml', '2026-12-02T06:23:00Z'),
        ],
        headSha: 'bbbbbbb',
        headAt: _t('2026-12-06T16:00:00Z'),
        headRan: false,
        pushWorkflows: _push,
        queued: [_queued('Unit', '2026-12-06T10:00:00Z')],
      ),
    );

    test('shows only the repaired workflow outside the warning box', () {
      final now = deadline.subtract(const Duration(seconds: 1));
      expect(_kinds(status(), now), ['schedule', 'push', 'queued']);
      final markdown = renderDashboard([status()], now);
      final section = markdown.indexOf('## Awaiting scheduled run');
      expect(section, greaterThan(0));
      expect(
        markdown.substring(0, section),
        contains('Upstream watch: no scheduled run'),
      );
      expect(markdown.substring(0, section), isNot(contains('Integration')));
      expect(markdown.substring(section), contains('[Integration]'));
      expect(
        markdown.substring(section),
        contains('deadline 2026-12-08 6:23 AM UTC (2026-12-07 10:23 PM PST)'),
      );
    });

    test('recovery is between Failing and Cancelled', () {
      final now = deadline.subtract(const Duration(minutes: 1));
      DashboardRun run(String file, String name, String conclusion) =>
          DashboardRun(
            workflowFile: file,
            workflowName: name,
            branch: 'master',
            sha: 'abcdef0123456789',
            event: 'push',
            conclusion: conclusion,
            url: 'https://x/$file',
            finishedAt: now,
            jobs: [],
          );
      final markdown = renderDashboard([
        status(
          runs: {
            'unit.yml': run('unit.yml', 'Unit', 'failure'),
            'integration.yml': run(
              'integration.yml',
              'Integration',
              'cancelled',
            ),
          },
        ),
      ], now);
      expect(
        RegExp(
          r'^## (.+)$',
          multiLine: true,
        ).allMatches(markdown).map((heading) => heading.group(1)),
        ['pub.dev', 'Failing', 'Awaiting scheduled run', 'Cancelled'],
      );
    });

    test('formats deadlines in Pacific daylight time in summer', () {
      final summer = readDashboardConfig(
        config.replaceAll('-12-', '-07-'),
      ).single;
      final markdown = renderDashboard([
        PackageStatus(
          summer,
          'master',
          const {},
          activity: CiActivity(
            scheduled: [_scheduled('integration.yml', null)],
          ),
        ),
      ], _t('2026-07-07T06:30:00Z'));
      expect(
        markdown,
        contains('2026-07-08 6:23 AM UTC (2026-07-07 11:23 PM PDT)'),
      );
    });

    test('warns at the deadline, even without any prior run', () {
      final missing = status(last: null);
      expect(missing.awaitingSchedules(deadline), isEmpty);
      expect(
        ciWarnings(missing, deadline).first.message,
        'Integration: no scheduled run after the cron change '
        'by 2026-12-08 6:23 AM UTC (2026-12-07 10:23 PM PST)',
      );
    });

    test('a scheduled run ends the wait, then normal staleness applies', () {
      final ran = status(last: '2026-12-07T13:00:00Z');
      expect(ran.awaitingSchedules(deadline), isEmpty);
      expect(_kinds(ran, deadline), ['schedule', 'push', 'queued']);
      expect(_kinds(ran, deadline.add(const Duration(days: 2))), [
        'schedule',
        'schedule',
        'push',
        'queued',
      ]);
    });

    test('does not hide a disabled schedule or start before the change', () {
      final now = _t('2026-12-07T00:00:00Z');
      final disabled = status(state: 'disabled_inactivity');
      expect(disabled.awaitingSchedules(now), isEmpty);
      expect(
        ciWarnings(disabled, now).first.message,
        contains('enable the workflow'),
      );
      final before = _t('2026-12-06T17:59:59Z');
      expect(status().awaitingSchedules(before), isEmpty);
      expect(
        ciWarnings(status(), before).first.message,
        startsWith('Integration:'),
      );
    });

    test('rejects an expected run before the change', () {
      expect(
        () => readDashboardConfig(
          config.replaceFirst('2026-12-07T06:23:00Z', '2026-12-06T06:23:00Z'),
        ),
        throwsFormatException,
      );
    });
  });

  group('workflow triggers', () {
    // The forks' integration.yml.
    const integration = '''
name: Integration
on:
  push:
    branches: [master, 'ci/**']
  schedule:
    - cron: '53 4 * * *'
  workflow_dispatch:
jobs: {}
''';

    test('workflowCrons', () {
      expect(workflowCrons(integration), ['53 4 * * *']);
      expect(workflowCrons('on: push\njobs: {}\n'), isEmpty);
      expect(
        workflowCrons(
          "on:\n  schedule:\n    - cron: '0 1 * * *'\n    - cron: '0 2 * * 1'\n",
        ),
        ['0 1 * * *', '0 2 * * 1'],
      );
    });

    test('runsOnEveryPush', () {
      expect(runsOnEveryPush(integration, 'master'), isTrue);
      expect(runsOnEveryPush(integration, 'main'), isFalse);
      expect(runsOnEveryPush(integration, 'ci/x/y'), isTrue);
      expect(runsOnEveryPush('on: push\n', 'main'), isTrue);
      expect(runsOnEveryPush('on: [push, pull_request]\n', 'main'), isTrue);
      expect(runsOnEveryPush('on: [pull_request]\n', 'main'), isFalse);
      expect(runsOnEveryPush('on:\n  push:\n', 'main'), isTrue);
      // Upstream watch: only when upstream.yaml changes.
      expect(
        runsOnEveryPush(
          'on:\n  push:\n    branches: [main]\n'
              '    paths: [.github/upstream.yaml]\n',
          'main',
        ),
        isFalse,
      );
      expect(
        runsOnEveryPush("on:\n  push:\n    tags: ['pub-*']\n", 'main'),
        isFalse,
      );
      expect(
        runsOnEveryPush('on:\n  push:\n    branches-ignore: [main]\n', 'main'),
        isFalse,
      );
      expect(
        runsOnEveryPush(
          "on:\n  push:\n    branches: ['**', '!main']\n",
          'main',
        ),
        isFalse,
      );
      expect(
        runsOnEveryPush(
          "on:\n  push:\n    branches: ['release/*']\n",
          'release/a/b',
        ),
        isFalse,
      );
    });

    test('cronPeriod', () {
      expect(cronPeriod('23 7 * * *'), const Duration(days: 1));
      expect(cronPeriod('17,47 * * * *'), const Duration(days: 1));
      expect(cronPeriod('0 3 * * 1'), const Duration(days: 7));
      expect(cronPeriod('0 3 1 * *'), const Duration(days: 31));
      expect(cronPeriod('0 3 1 1 *'), const Duration(days: 366));
    });

    test('skipsCi', () {
      expect(skipsCi('ci: pin v0.5.28'), isFalse);
      expect(skipsCi('docs [skip ci]'), isTrue);
      expect(skipsCi('x [CI SKIP]'), isTrue);
      expect(skipsCi('x\n\nskip-checks: true'), isTrue);
    });
  });

  group('newestFinishedRun: from the repository\'s newest runs', () {
    Map<String, Object?> run(
      String file, {
      String status = 'completed',
      String? conclusion = 'success',
      String branch = 'main',
      int id = 0,
    }) => {
      'id': id,
      'path': '.github/workflows/$file',
      'status': status,
      'conclusion': conclusion,
      'head_branch': branch,
    };

    test('the newest finished, not cancelled run on the branch', () {
      final runs = [
        run('unit.yml', status: 'in_progress', conclusion: null, id: 1),
        run('unit.yml', branch: 'ci/x', id: 2),
        run('integration.yml', id: 3),
        run('unit.yml', conclusion: 'cancelled', id: 4),
        run('unit.yml', conclusion: 'failure', id: 5),
      ];
      final found = newestFinishedRun(
        runs,
        'unit.yml',
        'main',
        complete: false,
      );
      expect(found.run?['id'], 5);
      expect(found.settled, isTrue);
      expect(
        newestFinishedRun(runs, 'unit.yml', null, complete: false).run?['id'],
        2,
      );
    });

    test('only cancelled or none in an incomplete page: not settled', () {
      final runs = [run('unit.yml', conclusion: 'cancelled', id: 1)];
      final partial = newestFinishedRun(
        runs,
        'unit.yml',
        'main',
        complete: false,
      );
      expect(partial.settled, isFalse);
      final all = newestFinishedRun(runs, 'unit.yml', 'main', complete: true);
      expect((all.run?['id'], all.settled), (1, true));
      expect(
        newestFinishedRun(
          runs,
          'kiln_check.yml',
          'main',
          complete: false,
        ).settled,
        isFalse,
      );
      expect(
        newestFinishedRun(runs, 'kiln_check.yml', 'main', complete: true),
        (run: null, settled: true),
      );
    });

    test('20 runs of the workflow, all cancelled: settled, the newest', () {
      final runs = [
        for (var i = 0; i < 25; i++)
          run('unit.yml', conclusion: 'cancelled', id: i),
      ];
      final found = newestFinishedRun(
        runs,
        'unit.yml',
        'main',
        complete: false,
      );
      expect((found.run?['id'], found.settled), (0, true));
    });
  });
}
