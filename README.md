# telosnex_ci_tools

The shared GitHub Actions workflows, composite actions and CI conventions of the Telosnex repositories.

## Contents

| Path | Kind | What it does |
|---|---|---|
| `actions/setup-flutter` | Composite action | Installs Flutter from a shallow clone of its tag. The default version is in `flutter_version.txt`. It applies the patches in `flutter_patches/` (fixes for upstream Flutter bugs that make CI flaky). |
| `actions/check-clean-tree` | Composite action | Fails if the checkout has untracked or changed files. |
| `actions/lint` | Composite action | Runs this commit's workflow lint on the caller (`status/STANDARD.md`). Every package's `unit.yml` runs it after `setup-flutter`. |
| `actions/kiln-build` | Composite action | Describes the toolchain and runs `<package>:build` for one target. |
| `actions/watch` | Composite action | Runs a bash command; stops it after N minutes without output, runs an `on-stall` command first, and exits 124. `watch.dart --limit` also stops it after a total time. |
| `actions/android-emulator` | Composite action | Boots an x86_64 Android emulator with KVM on ubuntu-24.04, and puts `adb` on `PATH`. Caches the Gradle distributions of the example apps (`gradle-wrappers`), and downloads them with retries on a cache miss. Its `android.dart` can also run a command under supervision, with one retry after an early adb disconnect ([README](actions/android-emulator/README.md)). |
| `actions/android-arm64-chroot` | Composite action | An arm64 Android userspace (AOSP system image and its APEXes) in a chroot on ubuntu-24.04-arm, for native code tests on an arm64 CPU: hosted runners have no arm64 Android emulator. Sets `ANDROID_HOME` and `ANDROID_NDK_HOME` to an `adb` (shell, push, pull, getprop) and an NDK (sysroot, `<triple><api>-clang` names that run the runner's clang), so device scripts run unchanged. Executables only: no framework or apps. |
| `actions/android-test-apks` | Composite action | On ubuntu-24.04: builds one debug APK per integration test file, with the test file as the entry point (`targets`, default `integration_test/*_test.dart`), and uploads them with `apks.tsv` as an artifact. Checks that the 64-bit native libraries work with 16 KB memory pages. Installs the app's NDK first, as `android-ndk` does. Builds again after a failed Gradle download. The example app needs no androidTest code. |
| `actions/android-ndk` | Composite action | On x64 Linux: installs the NDK of a Flutter app (`app`, default `example`: the `ndkVersion` of `android/app/build.gradle[.kts]`, `flutter.ndkVersion` is Flutter's default) or `version` in `$ANDROID_HOME/ndk/<version>`, where Gradle looks for it. Gradle's own download (sdkmanager) has no retry and failed on a truncated zip from Google; GitHub's image does not have Flutter's default NDK. The zip comes from the Actions cache, or from Google with retries, its size and SHA-1 checked. Use it after `setup-flutter`, before the first Gradle build. |
| `actions/android-arm64-container` | Composite action | On ubuntu-24.04-arm: boots arm64 Android 15, with its app framework, in a Redroid container on the runner's CPU, and runs the APKs of `android-test-apks` (`apks`): it reads flutter_test's result line from logcat, and fails a test file that fails, crashes or stalls. Uploads the logcat when it fails. Google builds no arm64 Linux Android build tools, so the APKs are built on x64. |
| `actions/download-artifact` | Composite action | `actions/download-artifact`, tried again once after a minute if it fails (a short GitHub storage outage outlasts its own quick retries). Same inputs: `name`, `pattern`, `path`, `merge-multiple`, `run-id`, `github-token`. |
| `actions/web-driver` | Composite action | Starts chromedriver, geckodriver or safaridriver (`ios-safari`: opens Safari once in the simulator first). Optionally runs `flutter drive` with a watchdog (`idle-minutes`, and `run-minutes` in place of the step's `timeout-minutes`, which would also cancel the log upload), and again when the driver could not start a session, or once when the connection to the driver broke before the page logged anything (a safaridriver that does not answer is started again first); passes with a warning when all tests passed and only closing the session failed. Uploads the driver, run and console logs; `require-result` checks the response data with jq. Use it with `packages/telosnex_web_test`. |
| `packages/telosnex_web_test` | Dart package (git dependency) | For Flutter web integration tests: keeps the browser console while the tests run, reports failed plain `test()`s and tests that never ran (flutter drive passes them), and always writes the response data. See its README. |
| `status/`, `bin/dashboard.dart`, `.github/workflows/dashboard.yml` | Status views, scheduled workflow | From the list in `status/packages.yaml`: `status/packages.md` (which packages use Kiln and CI tools, committed when it changes) and the [CI dashboard](https://github.com/Telosnex/telosnex_ci_tools/tree/dashboard) (the newest run of each workflow, and every test job in a column by the platform in its name, "Job names"), every 30 min. A box at the top of the dashboard (and a warning in the run) names CI that seems to have stopped, as when Actions is turned off in a repository: a scheduled workflow with no scheduled run for a day longer than its cron's period (48 h for a daily one; also a schedule GitHub turned off after 60 days without activity), a default-branch commit older than 30 min with no run of the workflows that every push runs (no `paths` filter; `[skip ci]` excepted), a run queued for over 3 h (except runs GitHub manages itself, event `dynamic`, such as CodeQL default setup, which can't be cancelled, and scheduled runs that a newer scheduled run of the workflow replaced). `dart run telosnex_ci_tools:dashboard` prints the dashboard locally. See `status/README.md`. |
| `bin/repos.dart` | CLI | `dart run telosnex_ci_tools:repos [--app-dir ../telosnex] [--forks-only] [--json] [--out file]`: every repository of the organization but the app (with `--forks-only`, its forks) by use. `status/repos.yaml` lists repositories to skip, each with a reason (reported as Skipped; a warning when one turns out to be used). The categories: Live (uses telosnex_ci_tools), Missing CI (a git dependency of the app's pubspec.yaml, pubspec_overrides.yaml or pubspec.lock files, no CI tools), Unused. Also lists the workflows that use a repository as an action. |
| `bin/branches.dart` | CLI | `dart run telosnex_ci_tools:branches [--repo <name>...] [--delete-merged] [--out file]`: the branches of every repository other than the default branch, as Merged (every commit on the default branch: safe to delete), In review (an open pull request) and Not merged. It leaves out workflow trigger branches (`kiln-release`, …), the `dashboard` branch, and in forks the copies of upstream branches. `--delete-merged` deletes the Merged ones only. |
| `actions/dart-test-browser` | Composite action | `dart test -p chrome/firefox/safari`: Firefox on Linux under xvfb-run; Safari with safaridriver enabled (package:test 1.33+), a safaridriver warm-up session before each attempt, and one more attempt when package:test could not start or reach Safari. |
| `actions/ios-simulator-boot` | Composite action | Creates and boots a fresh iPhone simulator (newest runtime, or the version of `runtime`) and outputs its UDID. For native and iOS Safari jobs; use macos-26 or newer. |
| `actions/ios-flutter-test` | Composite action | `flutter test` on a fresh iOS simulator: a connect watchdog (flutter test sometimes never sees the VM service), a stall watchdog, and up to 3 attempts while no test has started. Never starts Safari. `reporter: json` and `command-prefix` (a wrapper before `flutter test`) for an app with its own report; `echo-output: false` keeps the raw output out of the job log. |
| `.github/workflows/kiln_release.yml` | Reusable workflow | Builds, tests and publishes the prebuilt native and web files of a kiln package. |
| `.github/workflows/pub_publish.yml` | Reusable workflow | Publishes a package to pub.dev from a release tag, renamed to its published names. |
| `bin/release.dart` | Tool | Tags a release and pins every package to it, in one command (see Change this repository). |
| `actions/published-key`, `bin/published_key.dart` | Composite action, tool | Checks that the files pub uploads of a Kiln package compute its source key: pub leaves out a tracked file that a `.gitignore` or `.pubignore` ignores, and an app then rejects the package. It names the files. `kiln_check.yml` and `pub_publish.yml` compare with the manifest; `kiln_release.yml` compares with the checkout before it builds. A repository without `pub_publish.yml` passes: apps get its package from git, with every tracked file. |
| `actions/publish-rename` | Composite action | Renames a checkout to its published names (`tool/publish_names.yaml`). |
| `.github/workflows/kiln_check.yml` | Reusable workflow | Runs `<package>:check`, then `actions/published-key`. |
| `.github/workflows/upstream_watch.yml`, `actions/upstream-watch`, `bin/upstream_watch.dart` | Reusable workflow, composite action, tool | Daily check for updates to the code that a package pins from other projects (see Upstream watch). |
| `bin/lint.dart` | Dart CLI | Checks the workflow files of a repository against the conventions. |
| `bin/pin_self.dart` | Dart CLI | Pins the references from the workflows to the actions of this repository. |
| `default.json` | Renovate preset | Unused: no package has a `renovate.json` (see Renovate). |

## Conventions

`dart run telosnex_ci_tools:lint <repository...>` checks these rules:

| Rule | Requirement |
|---|---|
| `file-name` | The workflow file names are in snake_case and end with `.yml`. |
| `name` | The workflow `name:` is in sentence case. `Native release`, not `native release` or `Native Release`. Product names in `kProperNouns` (`Snap`, `Flatpak`) keep their capital: `Linux Snap`. |
| `name-matches-file` | The `name:` is the file name in sentence case. `native_release.yml` is `Native release`. Acronyms such as `CUDA` can be in capitals. |
| `permissions` | Each workflow sets the top-level `permissions`. |
| `timeout` | Each job sets `timeout-minutes`. |
| `pinned-uses` | Each `uses:` names a full commit SHA, then a version comment: `@<sha> # v7.0.1`. The comment is the tag the SHA is (`# v7.0.1`, `# v5 (Node 24)`), not a branch (`# main`). |
| `one-tools-version` | Every workflow of a package uses one commit of telosnex_ci_tools: its actions and shared workflows are tested together, at a tag. |
| `lint-step` | `unit.yml` runs `actions/lint`. |
| `setup-flutter` | Jobs install Flutter with `actions/setup-flutter`. |
| `shared-concurrency` | A caller of a shared workflow does not set `concurrency`. The same group in the caller and in the shared workflow deadlocks. |
| `no-matrix` | No `strategy.matrix` (except in this repository's reusable workflows). GitHub draws a matrix as one box in the run graph; write the jobs out and share their steps with a YAML anchor: `steps: &desktop_steps` in the first job, `steps: *desktop_steps` in the others, and what differs in job `env:` and step `if:`. |
| `no-merge-key` | No YAML merge key (`<<: *anchor`). GitHub rejects it at startup; alias whole values. |

### Repository settings

A repository can have `.github/telosnex_ci_tools.yaml`. An unknown key is a finding (`settings`).

```yaml
# The release command does not change this repository. It moves its pins itself.
release: manual

# Lint rules that do not apply here. `file` is one path, or '*'.
# An exception that matches no finding is a finding (`stale-exception`).
lint_exceptions:
  - rule: job-name
    file: '*'
    reason: The dashboard does not show private repositories.
```

## Call a shared workflow

The caller has the triggers and the `run-name`. The shared workflow has the jobs. A caller passes only what is different about its package. This is the kiln release of fonnx, `.github/workflows/kiln_release.yml`:

```yaml
name: Kiln release
run-name: Kiln release / ${{ (github.ref_name == 'kiln-release-dry' || inputs.dry_run) && 'build only' || 'publish' }}

on:
  workflow_dispatch:
    inputs:
      dry_run:
        description: Build only, upload nothing.
        type: boolean
        default: false
  push:
    branches: [kiln-release, kiln-release-dry]

permissions:
  contents: read

jobs:
  kiln-release:
    uses: Telosnex/telosnex_ci_tools/.github/workflows/kiln_release.yml@<sha> # v0.1.0
    permissions:
      contents: write
    with:
      dry-run: ${{ inputs.dry_run == true }}
      build-args: '{"*": ["--ios-version", "15", "--macos-version", "14"]}'
      web-test-cache-path: example/assets/models
```

### Kiln release

The shared workflow sets these values for every package:

| Value | |
|---|---|
| Flutter | `flutter_version.txt` |
| Android NDK | 30.0.16248370 (on the ubuntu-24.04 image), passed to the hook as the user defines `android_ndk_home` (the NDK directory) and `android` (`{"android_home", "ndk_version"}`, the form of native_toolchain_cmake) |
| Runners | `windows-2022`, `windows-11-arm`, `ubuntu-22.04` and `ubuntu-22.04-arm` (older glibc), `macos-15`. Web: `ubuntu-24.04`. |
| Targets | The 10 targets in the `targets` default. A package can pass its own list. |
| Publisher | `jpohhhh`, from a repository of the Telosnex organization. |

A package changes the steps with optional files in `tool/kiln/`. The workflow runs each file with `dart <file>`, in the package directory, after pub get. `dart run` would first run the package's build hook, which can need the tools that `prepare.dart` installs.

| File | Runs | Arguments |
|---|---|---|
| `prepare.dart` | Before each native build. Installs tools. | Environment: `TARGET`, `OUT`, `ANDROID_NDK_HOME`. It can write to `GITHUB_ENV` and `GITHUB_PATH`. `KILN_TOOLCHAIN` replaces the toolchain description; `KILN_TOOLCHAIN_EXTRA` goes at its end. |
| `test_build.dart` | After each native build. Tests the files in `$OUT/out/$TARGET`. | Environment: `TARGET`, `OUT`. |
| `build_web.dart` | In the web job. Without it, the package has no web files. | `--out <dir> --toolchain-file <file>`: writes the web files to `<dir>` and a description of its toolchain to `<file>`. |
| `test_web.dart` | After `<package>:web install-dev` of the built web files, on `web-test-runner`. | Environment: `KILN_WEB_FILES`, the directory of the built web files. |
| `release.dart` | Instead of `<package>:release`. | The same arguments. |

The inputs of `kiln_release.yml` are for the rest: `targets`, `build-args`, `input-artifact`, `debug-symbols-path`, `web-test-cache-path`, `runners`, `web-container`, `web-test-runner` and `working-directory`.

`working-directory` is the directory of the package in a repository with more than one package, for example `super_native_extensions`. Every step runs there, and `tool/kiln/` and `native_artifacts/` are in it. `kiln_check.yml` has the same input.

A target in `runners` builds on its runner, and in its container image if it has one. Before the checkout, the job installs git, curl, unzip and xz with apt-get, if the image has apt-get. The runner description in `target.json` is `local` there: pass `--runner` in `build-args`.

### Names

| Thing | Name |
|---|---|
| Workflow file and name | `kiln_release.yml`, `Kiln release` |
| Trigger branches | `kiln-release`, `kiln-release-dry` (a dry run) |
| Artifacts | `kiln-<target>`, `kiln-web`, `manifest`, `debug-symbols-<target>` |
| Manifest branch | `kiln-manifest/<tag>` |
| Release tag | `native-<16 characters of the source key>`. Kiln sets it. |

The `package` input is the Dart package of [kiln](https://github.com/Telosnex/kiln), `kiln` by default. A package that still uses `native_prebuilt` passes `package: native_prebuilt`.

### Publish to pub.dev

`pub_publish.yml` publishes a package from a release tag,
`pub-<package>-v1.2.3` (the published name), also in a repository with one
package: `pub-` keeps publish tags apart from Kiln's `native-…` and
hand-made `v1.2.3` tags. On pub.dev, the package's Admin page allows
automated publishing from the repository, with tag pattern
`pub-<package>-v{{version}}` and environment `pub.dev`. A fork keeps upstream's package names in git; when it has
`tool/publish_names.yaml`, the workflow first renames a throwaway checkout
to the published names (`dart run telosnex_ci_tools:publish_rename`, see
its doc comment). Then analyze and the `test` command on the renamed
package, the pana gate (`max-lost-points`), and `flutter pub publish`
through pub.dev's GitHub trust. The renamed tree of each release is a
commit on the fork's `published` branch, and the renamed packages'
`repository` points there: pub.dev checks that it has a pubspec with the
published name.

```yaml
on:
  push:
    tags: ['pub-<package>-v[0-9]+.[0-9]+.[0-9]+*']
jobs:
  publish:
    uses: Telosnex/telosnex_ci_tools/.github/workflows/pub_publish.yml@<sha> # vX.Y.Z
    permissions:
      contents: write
      id-token: write
```

The first version of a package is published by hand (pub.dev enables
automated publishing on a package that exists): on the package's Admin
page, enable publishing from the repository with the tag pattern and the
`pub.dev` environment. A dry run from a branch: `dry-run: true` and
`tag: <the tag>`.

Push each release tag with a separate `git push`. If one push has more
than three tags, GitHub does not start a workflow for any of them
([GitHub docs](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#push)).
To recover, delete each tag from the remote, then push it again alone.

When a package needs a new version of a package in the same repository,
publish the dependency first. Wait until pub.dev shows its new version.
Then push the tags of the packages that need it. The publish job resolves
dependencies from pub.dev, not from the repository.

### Upstream watch

A package that pins code from another project (a library, an SDK, a
vendored tree) lists it in `.github/upstream.yaml`. The file is in
`.github/` so that it is not in the Kiln source key.

```yaml
sources:
  - name: FFmpeg/FFmpeg                          # the repository (owner/name, or host/path off GitHub)
    tags: https://github.com/FFmpeg/FFmpeg.git    # any git URL
    version: 'n(\d+(?:\.\d+)*)'                  # the tag name; group 1 is the version
    pin: {file: tool/fetch_ffmpeg.sh, pattern: '^revision=([0-9a-f]{40})'}
    alert: patch                                  # major, minor (default) or patch
  - name: google/boringssl
    branch: https://github.com/google/boringssl   # GitHub; `ref` is the branch, default the default branch
    pin: {file: tool/REVISION, pattern: '([0-9a-f]{40})'}
    lag_days: 30                                  # alert when the oldest commit not taken is this old
  - name: 3 upstreams                            # a command that checks several: how many
    run: dart .github/vendor_watch.dart           # exit 0: up to date, 1: update, other: error
  - name: Android NDK
    android-sdk: ndk                              # a package of Google's Android SDK repository: stable versions
    pin: {file: example/android/app/build.gradle, pattern: 'ndkVersion "([0-9.]+)"'}
```

- `pin` is a value, or the first group of `pattern` in `file`. Point it at
  the file that the build reads, so that there is one pin.
- A `tags` pin is a version, or the commit of a version tag.
- An `android-sdk` source (`ndk`, `cmake`, `build-tools`, ...) reads
  Google's repository2-3.xml: an update is a newer version in the stable
  channel. `alert` and `seen` work as for `tags`.
- `seen` skips an update: a version (`tags`) or a commit (`branch`) to treat
  as taken. The alert comes back with the next newer one.
- `paths` (`branch` only) limits the alert to commits that change those
  directories or files: in a repository of many packages, the ones that
  you use. `paths: [packages/a, packages/b]`.
- A fork watches the repository that it is a fork of: a `branch` source
  named after it, pinned to the last upstream commit merged into the fork.
  Update the pin with each merge.

The caller workflow, `.github/workflows/upstream_watch.yml`:

```yaml
name: Upstream watch

on:
  schedule:
    - cron: '23 7 * * *'
  push:
    branches: [main]
    paths: [.github/upstream.yaml]
  workflow_dispatch:

permissions:
  contents: read

jobs:
  watch:
    uses: Telosnex/telosnex_ci_tools/.github/workflows/upstream_watch.yml@<sha> # vX.Y.Z
```

The run fails on an update or an error, and GitHub emails a failed
scheduled run to whoever last changed the caller's workflow file. The job
summary lists each source. The dashboard shows `upstream_watch.yml` for
every package that has it. Run it on your computer with
`dart run telosnex_ci_tools:upstream_watch <package directory>`.

## Change this repository

The reusable workflows use the composite actions of this repository. A `uses:` cannot contain an expression, so each of these references names a commit. `pin_self` sets the references, and `pin_self --check` in CI makes sure that they are current.

1. Commit the change to `actions/` or `flutter_version.txt`.
2. Run `dart run telosnex_ci_tools:pin_self`, commit the changed workflow files, and push.
3. Run `dart run telosnex_ci_tools:release vX.Y.Z`.

`release` checks the checkout (clean, at `origin/main`, self pins current, lint clean), tags HEAD and pushes the tag. Then it pins every repository of the organization that uses this one to the tag's commit, lints it, and pushes to its default branch. Where a push is refused (a protected branch), it opens a pull request. It skips a repository with `release: manual` (see Repository settings). `--dry-run` shows what would change; `--only a,b` limits it to some repositories.

To undo a release, run `release` with the previous tag: an existing tag is not moved, only pinned again.

The organization requires actions pinned to a full commit SHA, so callers cannot use a moving tag such as `v0` (the run fails at startup). Do not pin the commit of step 1: its workflows still reference the actions of the previous release.

## Renovate

The Renovate app is installed on the organization, but no package has a `renovate.json`, so it has never run. New releases of this repository reach the packages through `release`. Other pinned actions (`actions/checkout`, ...) are not updated automatically. `default.json` is the preset a package would use.

## Job names

`bin/lint.dart` checks them (rule `job-name`). A job that runs on one
platform is named `<Platform> <Arch> [detail]`; a browser job is
`Web <Platform> <Arch> <Browser> [detail]`:

- platforms: Linux, macOS, Windows, iOS, Android
- archs: x64, ARM64, ARM, x86, universal (a job for every arch, e.g. an Android build of all ABIs)
- browsers: Chrome, Firefox, Safari, Edge

Examples: `Windows ARM64`, `macOS ARM64 Metal`, `iOS ARM64 simulator`,
`Android x64 API 37`, `Web Linux x64 Chrome dart2wasm`,
`Web iOS ARM64 Safari`. Jobs without a platform (`Unit`, `Web files`) only
need sentence case.

The whole checklist for a package is [status/STANDARD.md](status/STANDARD.md).

Workflows of a Kiln package: `unit.yml` (Unit: analyze, format, host VM
tests; every pull request), `integration.yml` (Integration: every platform
and browser; main, nightly, manual), `kiln_check.yml`, `kiln_release.yml`.

Job IDs (the boxes of the run graph) are by platform family: `desktop-<platform>-<arch>`, `ios`, `android`, `web-<platform>-<browser>[-<compiler>]`; jobs without a platform can use any ID.
