# Demo Video Pipeline Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A DEBUG-only `DEMO_SCENE` app harness plus `demo-video/` recording-and-assembly tooling that produces a ~60s artist-perspective promo video, re-recordable one scene at a time.

**Architecture:** Extend the proven ScreenshotHarness pattern into interactive per-scene demo modes: dependencies installed process-wide with `prepareDependencies`, per-scene mutable fixture state behind a mocked `APIClient`, fake audio clients, Maestro-driven flows recorded with `simctl io recordVideo`, and a Python/ffmpeg assembly step driven by declarative YAML.

**Tech Stack:** Swift (swift-dependencies, swift-sharing, swift-testing), Maestro, bash, Python 3 (+PyYAML), ffmpeg 9 (no `drawtext` — captions are CoreText-rendered PNGs composited with `overlay`).

**Spec:** `docs/superpowers/specs/2026-12-08-demo-video-pipeline-design.md`

## Global Constraints

- Everything app-side is `#if DEBUG`; release builds compile it out.
- All nine Xcode configs treat warnings as errors; run `make lint` before every push; swift-format runs via pre-commit hook.
- New `.swift` files must be hand-registered in `project.pbxproj` (explicit file refs — this project does not use synced folders).
- Test suites use swift-testing with `@Suite(.freshSharedState)` and `@MainActor`; never `Task.sleep`; use `withDependencies`, not `.dependencies` traits.
- Fixture dates are always computed relative to now — never calendar dates.
- No recorded clip or rendered video is ever committed. Clip cache: `~/.cache/playola-demo-video/clips/<scene-id>/`.
- The pipeline targets this Mac only (Maestro at `~/.maestro/bin/maestro`, ffmpeg on PATH); scripts preflight their tools.
- Recording device: `Playola Demo Video` simulator, iPhone 17 Pro, newest installed iOS runtime (resolved dynamically, never hardcoded patch versions). Canvas: 1080×1920@60fps CFR.
- PR grouping (each targets `develop`; every PR leaves it deployable because the code is DEBUG-only or inert tooling):
  - **PR A** (Tasks 1–7): demo harness foundation. Chore; `UX evidence: none — DEBUG-only demo harness`; no changelog.d file (say so in PR body).
  - **PR B** (Tasks 8–11): `demo-video/` tooling. Chore; same evidence/changelog treatment.
  - **PR C** (Tasks 12–15): scenes + rough cut. Chore; accessibility-identifier edits to shipping views use `UX evidence: none — accessibility identifiers only, no visible change`; run any edited shared view's existing test suite.
- Test command for a task cycle (full suite takes ~9 min; run it once per PR, foreground, timeout 600000):

  ```bash
  xcodebuild test -project PlayolaRadio.xcodeproj -scheme PlayolaRadio \
    -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
    -derivedDataPath /tmp/dd-demo-video -skipPackagePluginValidation -skipMacroValidation \
    -only-testing:PlayolaRadioTests/<SuiteName>
  ```

## Review Focus

Failure modes the spec implies that bite a future re-fire; each gets a test in the owning task:

1. **Stale clip reuse** — a scene's flow/recording config changed (or `HEAD` moved past `git_sha`) but assembly reuses the cached clip; expected: cache hit only when `recording_hash` matches, and a warning when `git_sha` differs from `HEAD` (Task 10 test).
2. **Silent empty screens from unmocked endpoints** — a view added six months from now calls an endpoint no scene stubs; expected: the recording fails loudly, not a blank panel in the video (Task 2 stderr issue reporter + Task 3 test + Task 8 grep — runtime warnings alone never reach the captured console).
3. **Caption timing past end of clip** — a re-recorded scene got shorter; expected: `assemble.py` fails naming the scene and caption, never silently clips (Task 10 test).
4. **Fixture drift on model change** — a renamed model field; expected: the PR that renames it fails to compile or fails `DemoHarnessTests`, not a crash at recording time (Tasks 1–2 tests).
5. **Recording junk frames** — launch screens, permission prompts, or artwork pop-in inside clips; expected: capture starts only after the readiness marker and artwork loads from the preseeded cache (Task 5 test + Task 8 readiness gate).

---

## PR A — demo harness foundation

### Task 1: Extract shared fixtures into `PlayolaRadio/Harness/`

**Files:**
- Create: `PlayolaRadio/Harness/HarnessFixtures.swift` (register in pbxproj)
- Modify: `PlayolaRadio/ScreenshotHarness.swift`
- Test: `PlayolaRadioTests/HarnessFixturesTests.swift` (register in pbxproj)

**Interfaces:**
- Produces: `@MainActor struct HarnessFixtures` (all `#if DEBUG`) exposing what `ScreenshotFixtures` holds today, page-independent: `stationLists: IdentifiedArrayOf<StationList>`, `station(withId:)`, `station(curatedBy:)`, `static let recklessStationId: String`, `SongFixture` + `likedSongs`, `audioBlock(for:transcription:)`, `liveStationsFixture`, giveaway fixtures, `presetsFixture`, and the embedded `stationListsJSON`. Page-specific routing/seeding (activeTab, nowPlaying choice, player sheet) stays in `ScreenshotHarness.swift`.

- [ ] **Step 1: Write the failing test**

```swift
@Suite(.freshSharedState) @MainActor struct HarnessFixturesTests {
  @Test func stationListsDecodeAndContainReckless() {
    let fixtures = HarnessFixtures()
    #expect(!fixtures.stationLists.isEmpty)
    #expect(fixtures.station(withId: HarnessFixtures.recklessStationId) != nil)
  }
}
```

- [ ] **Step 2: Run `-only-testing:PlayolaRadioTests/HarnessFixturesTests`** — expect FAIL (type not found).
- [ ] **Step 3: Move the fixture core out of `ScreenshotFixtures` into `HarnessFixtures`;** `ScreenshotFixtures` keeps only page routing/seeding and delegates to it. Register new files in pbxproj.
- [ ] **Step 4: Run the test** — expect PASS. Also build the app target (screenshot harness still compiles).
- [ ] **Step 5: Commit** `chore: extract shared harness fixtures from ScreenshotHarness`

### Task 2: `DemoScene` + `DemoHarness` + app wiring

**Files:**
- Create: `PlayolaRadio/Harness/DemoScene.swift`, `PlayolaRadio/Harness/DemoHarness.swift`, `PlayolaRadio/Harness/DemoSceneController.swift` (minimal shell; fleshed out in Task 3) (register in pbxproj)
- Modify: `PlayolaRadio/PlayolaRadioApp.swift:31-38` (mode flag), `:273` (init), `:311-319` (body branch)
- Test: `PlayolaRadioTests/DemoHarnessTests.swift` (register in pbxproj)

**Interfaces:**
- Produces:
  - `enum DemoScene: String, CaseIterable` — first case `case dashboard`; `static var requested: DemoScene?` reads `ProcessInfo.processInfo.environment["DEMO_SCENE"]`.
  - `@MainActor class DemoSceneController` (minimal shell with `seedSharedState()` and `apiClient() -> APIClient`; Task 3 fleshes out fixture seeding, allowlist stubs, and `scheduleEvent`) and `DemoScene.makeController() -> DemoSceneController`.
  - `struct DemoHarness: View` rendering `MainContainer` for the scene (model cached like `ScreenshotHarness.cachedModel`).
  - `@MainActor var isHarnessMode: Bool` in `PlayolaRadioApp.swift` — true when `ScreenshotHarness.requestedPage != nil || DemoScene.requested != nil`; replaces every `isScreenshotMode` use (Sentry start, analytics init, connectivity probe).
- Key decision (load-bearing, from spec): when `DemoScene.requested` is set, `PlayolaRadioApp.init` calls `prepareDependencies { … }` **before any `@Dependency` is touched** (it must precede the `nowPlayingUpdater` resolution at `:284`), installing: the scene controller's `apiClient()`, `analytics = .noop`, `appRating.shouldShowRatingPrompt = { _ in false }`, `pushNotifications.registerForRemoteNotifications = {}`, and (after Task 4) the fake audio clients. Seed `@Shared` scene state in the same init path.

- [ ] **Step 1: Write the failing tests**

```swift
@Suite(.freshSharedState) @MainActor struct DemoHarnessTests {
  @Test(arguments: DemoScene.allCases)
  func sceneSeedsAndBuildsRootModel(scene: DemoScene) {
    let controller = scene.makeController()
    controller.seedSharedState()

    @Shared(.mainContainerNavigationCoordinator) var coordinator
    expectNoDifference(
      coordinator.appMode,
      .broadcasting(stationId: HarnessFixtures.recklessStationId)
    )

    _ = withDependencies { $0.api = controller.apiClient() } operation: {
      MainContainerModel()
    }
  }
}
```

- [ ] **Step 2: Run it** — expect FAIL (types not found).
- [ ] **Step 3: Implement `DemoScene`, `DemoHarness`, and the app wiring** (flag rename, `prepareDependencies` in init, body branch rendering `DemoHarness` when requested, screenshot branch unchanged). In the demo path, also install a demo-only `IssueReporter` that writes each reported issue as a `[DEMO_UNMOCKED] <message>` line to stderr — the default `.runtimeWarning` reporter goes to the unified log and never reaches the `simctl launch` console (verified in the 2026-12-11 recording spike), so without this the loud-failure grep is blind.
- [ ] **Step 4: Run the test; build the app; `make lint`** — expect PASS/clean.
- [ ] **Step 5: Commit** `chore: add DEMO_SCENE harness entry with process-wide dependency preparation`

### Task 3: `DemoSceneController` with strict API surface

**Files:**
- Modify: `PlayolaRadio/Harness/DemoSceneController.swift` (flesh out the Task 2 shell)
- Test: `PlayolaRadioTests/DemoSceneControllerTests.swift` (register in pbxproj)

**Interfaces:**
- Produces:
  - `@MainActor class DemoSceneController` — owns mutable per-scene state; subclass (or closure-configured instance) per scene.
  - `func seedSharedState()` — seeds `@Shared(.auth)` (broadcaster "Brian" on the Reckless Radio fixture), `coordinator.appMode = .broadcasting(stationId: HarnessFixtures.recklessStationId)`, `activeTab`, station lists, and clears giveaway/congrats/banner state exactly as `ScreenshotHarness.seedSharedState` does.
  - `func apiClient() -> APIClient` — starts from a `#if DEBUG` `APIClient.demoStrict()` base (which overrides every `APIClient` endpoint that declares a silent default closure—such as `fetchUserStations`—with a `reportIssue("Unstubbed APIClient.<name>")` stub so no unstubbed call can return a silent fallback; the demo-only `IssueReporter` from Task 2 prints every reported issue as a `[DEMO_UNMOCKED]` stderr line that Task 8's console grep turns into a recording failure, since raw runtime warnings never reach the captured console), then stubs the launch/background allowlist from fixtures: `getStations`, `fetchUserStations`, `fetchLiveStations`, `giveawayEventsFeed`, `getRewardsProfile`, `getPresets`, `getLikedSongs`, plus whatever the pilot scene's screens call (discovered by running — the loud failure is the discovery mechanism). Scene-specific stubs are added on top by each scene.
  - `func scheduleEvent(after seconds: Double, _ event: @MainActor @escaping () -> Void)` — deterministic mid-scene moments (listener tick, question arrival), fired via `Task` + injected `continuousClock`.
- Consumes: `HarnessFixtures` (Task 1).

- [ ] **Step 1: Write the failing tests** — `seedsBroadcastingMode` (after `seedSharedState()`, `@Shared(.mainContainerNavigationCoordinator)` has `.broadcasting(stationId: HarnessFixtures.recklessStationId)` appMode), `scheduledEventFires` (with `ImmediateClock`/test clock, a scheduled event mutates controller state; assert with `expectNoDifference`), and `unstubbedEndpointReportsDemoIssue` (install the Task 2 stderr `IssueReporter` in `withDependencies`, call an unstubbed endpoint on `controller.apiClient()` including one with a silent `APIClient()` default, and assert `[DEMO_UNMOCKED]` is emitted).
- [ ] **Step 2: Run** — expect FAIL.
- [ ] **Step 3: Implement; point `DemoScene.makeController()` at it.**
- [ ] **Step 4: Run `DemoSceneControllerTests` + `DemoHarnessTests`** — expect PASS.
- [ ] **Step 5: Commit** `chore: add demo scene controller with seeded broadcast state and timed events`

### Task 4: Fake audio clients

**Files:**
- Create: `PlayolaRadio/Harness/FakeAudioClients.swift`, plus a bundled ~1s silent `demo-voicetrack.wav` resource (register both in pbxproj)
- Test: `PlayolaRadioTests/FakeAudioClientsTests.swift` (register in pbxproj)

**Interfaces:**
- Produces (all `static func demo(...)` factories):
  - `AudioRecorderClient.demo(clock: any Clock<Duration>)` — `requestPermission { true }`, `usesExternalMicrophone { true }` (bypasses the flip-to-record accelerometer gate), `getAudioLevel` returns a speech-like envelope (deterministic function of elapsed time), `currentTime` advances with the clock, `stopRecording` returns the bundled wav's URL.
  - `AudioPlayerClient.demo(duration: TimeInterval)` — load/play/pause/seek against a simulated position so the record-review UI shows progress.
  - `VoicetrackUploadService.demo(result: AudioBlock)` — `processVoicetrack` emits `onStatusChange` steps `.converting → .uploading(progress: 0.35) → .uploading(progress: 0.75) → .normalizing → .finalizing → .completed` paced by the injected clock (~1.5s real time in the app; immediate under a test clock), then returns `result`.
- Consumed by: Task 2's `prepareDependencies` block (wire them in there in this task).

- [ ] **Step 1: Write the failing test** — `uploadServiceEmitsStatusSequence`: with a test clock, collect statuses, `expectNoDifference(statuses, [.converting, .uploading(progress: 0.35), .uploading(progress: 0.75), .normalizing, .finalizing, .completed])`; `recorderGrantsPermissionAndReturnsWav`.
- [ ] **Step 2: Run** — FAIL. **Step 3: Implement + wire into `prepareDependencies`.** **Step 4: Run** — PASS. **Step 5: Commit** `chore: add fake audio clients for demo harness`

### Task 5: Bundled demo artwork, preseeded image cache

**Files:**
- Create: `PlayolaRadio/Harness/DemoArtwork.xcassets` holding every image URL `HarnessFixtures` references (station art + album art — fetch each URL once, name assets by a stable slug); `PlayolaRadio/Harness/DemoArtworkCache.swift` (register in pbxproj)
- Test: `PlayolaRadioTests/DemoArtworkCacheTests.swift`

**Interfaces:**
- Produces: `enum DemoArtworkCache { @MainActor static func preseed() }` — for each fixture URL, stores the bundled `UIImage` into `SDImageCache.shared` under SDWebImage's key for that URL; `static var mappedURLs: [URL]` for the test. Called from the demo path in `PlayolaRadioApp.init` (and harmlessly available to `ScreenshotHarness`).

- [ ] **Step 1: Failing test** — `everyFixtureImageURLHasABundledImage`: every image URL found in `HarnessFixtures` (stations + songs) appears in `DemoArtworkCache.mappedURLs` with a loadable asset.
- [ ] **Step 2: Run** — FAIL. **Step 3: Implement** (fetch/commit images, mapping, preseed). **Step 4: Run** — PASS. **Step 5: Commit** `chore: bundle demo artwork and preseed image cache`

### Task 6: Touch indicator overlay

**Files:**
- Create: `PlayolaRadio/Harness/TouchIndicatorOverlay.swift` (register in pbxproj)

**Interfaces:**
- Produces: a view modifier (or `UIWindow.sendEvent` hook installed by `DemoHarness`) that draws a brief translucent ring at each touch point. Demo mode only. No unit test (visual-only); verified in Task 11's pilot recording.

- [ ] **Step 1: Implement.** **Step 2: Build + `make lint`.** **Step 3: Commit** `chore: show touch indicator in demo harness recordings`

### Task 7: Pilot scene `dashboard` + PR A close-out

**Files:**
- Modify: `PlayolaRadio/Harness/DemoSceneController.swift` (or a `Scenes/` file per scene), artist dashboard views (identifiers only)
- Test: covered by `DemoHarnessTests` `allCases` loop

- [ ] **Step 1: Implement the `dashboard` scene controller:** seed broadcasting mode onto the artist dashboard with believable fixture data for whatever `ArtistDashboardPageModel.viewAppeared()` loads; stub those endpoints from fixtures (run the harness; every loud unimplemented report names the next endpoint to stub).
- [ ] **Step 2: Add `accessibilityIdentifier`s** (`demo.<screen>.<control>` convention) to the controls the pilot flow will tap.
- [ ] **Step 3: Launch manually and verify:** build Debug, `SIMCTL_CHILD_DEMO_SCENE=dashboard xcrun simctl launch …`, confirm dashboard renders with fixture data, no empty panels, no `[DEMO_UNMOCKED]` lines in the captured console.
- [ ] **Step 4: Run the FULL test suite + `make lint`** — PASS.
- [ ] **Step 5: Commit; open PR A** per Global Constraints (delegate PR creation per the outside-model rule; title `chore: add a demo mode that shows the app with realistic example data`).

## PR B — recording & assembly tooling

### Task 8: `record-scene.sh`

**Files:**
- Create: `demo-video/scripts/record-scene.sh`, `demo-video/scenes/01-dashboard/scene.yaml`, `demo-video/scenes/01-dashboard/flow.yaml`
- Test: `scripts/tests/` if `make test-scripts` conventions fit pure helpers; otherwise verification is the end-to-end pilot recording (Step 3)

**Interfaces:**
- Produces: `record-scene.sh <scene-id|all>`:
  1. Preflight: maestro, ffmpeg, Xcode + iOS runtime (newest installed, no hardcoded patch versions), PyYAML; name what's missing and exit 2.
  2. Ensure/boot dedicated `Playola Demo Video` sim (iPhone 17 Pro); status-bar override 9:41/full bars.
  3. Build Debug app once per invocation into `/tmp/dd-demo-video` (never under the repo).
  4. Per scene: uninstall app (fresh container), install, launch with `SIMCTL_CHILD_DEMO_SCENE=<env from scene.yaml>` capturing console to a log file; wait for readiness by polling Maestro `extendedWaitUntil` on `scene.yaml`'s `ready_marker` identifier; start `xcrun simctl io recordVideo --codec=h264 --force`, wait for "Recording started" on stderr; run `maestro test flow.yaml`; sleep 0.8; `kill -INT` + `wait` (never SIGKILL).
  5. Fail the scene if the console log contains `[DEMO_UNMOCKED]` (the demo-only `IssueReporter` from Task 2 guarantees every unimplemented-endpoint report emits this marker; do not grep for "unimplemented" — raw runtime warnings never reach this log).
  6. Write clip + `meta.json` (`recording_hash` = SHA-256 over `flow.yaml` plus `scene.yaml`'s recording-relevant keys `env` and `ready_marker` — excluding `captions` and `trim`, which are re-render only — plus `git_sha`, `duration`, `recorded_at`) to `~/.cache/playola-demo-video/clips/<scene-id>/`.
- `scene.yaml` keys: `id`, `env` (DEMO_SCENE value), `ready_marker`, `captions: [{text, start, end}]` (seconds relative to clip start), optional `trim: {in, out}`, `notes`.

- [ ] **Step 1: Write `scene.yaml` + a minimal `flow.yaml`** for `01-dashboard` (wait on ready marker, 2–3 deliberate taps with 0.6–1.2s visual beats, identifiers from Task 7).
- [ ] **Step 2: Implement the script.**
- [ ] **Step 3: Verify end-to-end:** `./demo-video/scripts/record-scene.sh 01-dashboard` produces a playable H.264 clip in the cache with sane duration; a deliberately broken flow exits non-zero.
- [ ] **Step 4: Verify the loud-failure path (Review Focus #2):** temporarily point the scene at an unstubbed endpoint, confirm the script fails via `[DEMO_UNMOCKED]`, revert.
- [ ] **Step 5: Commit** `chore: add demo scene recording script`

### Task 9: `render-captions.swift`

**Files:**
- Create: `demo-video/scripts/render-captions.swift`
- Test: invocation check in Step 2 (script tooling; no XCTest)

**Interfaces:**
- Produces: `swift render-captions.swift --text <string> --style <caption|title> --size 1080x1920 --out <png>` → transparent PNG, CoreText, fonts loaded from `PlayolaRadio/Config/Fonts/` (Space Grotesk for titles, Inter for captions), word-wrapped in the canvas's caption margin, subtle scrim behind caption text.

- [ ] **Step 1: Implement.**
- [ ] **Step 2: Verify:** render one caption and one title card; check PNG dimensions and nonzero alpha content (`sips -g pixelWidth`; visual read of the PNG).
- [ ] **Step 3: Commit** `chore: add caption renderer for demo video assembly`

### Task 10: `assemble.py`

**Files:**
- Create: `demo-video/scripts/assemble.py`, `demo-video/video.yaml`
- Test: `demo-video/scripts/test_assemble.py` (pure functions only: offset math, cache keying, caption validation) run via `python3 -m unittest`

**Interfaces:**
- Produces: `assemble.py [--video demo-video/video.yaml]`:
  1. For each scene in `video.yaml:scenes`, load clip + `meta.json` from the cache; **fail if missing or if `recording_hash` ≠ current recording hash** (`flow.yaml` + `scene.yaml`'s `env` and `ready_marker`; `captions`/`trim` edits do not invalidate) (Review Focus #1) with "re-record <id>". Warn if the clip's recorded `git_sha` differs from current `HEAD` (app-side fixture/view drift is caught by this warning and the contact-sheet eye check rather than Swift-input hashing).
  2. Normalize pass, cached by clip hash + optional `trim: {in, out}` (default `0`..raw duration; fail if `in >= out` or `out > raw duration`) + normalize-relevant `video.yaml` settings (`canvas` width/height/fps/background and phone framing): apply `trim`, convert VFR→CFR 60fps `yuv420p`, and scale/rounded-rect-mask the phone onto the dark branded 1080×1920 canvas without requiring re-recording.
  3. Captions: validate every caption's `end` ≤ trimmed clip duration (caption `start`/`end` are relative to trimmed clip start; **fail naming scene + caption otherwise** — Review Focus #3); render PNGs via Task 9; composite with `overlay` + alpha fades.
  4. Final: ffprobe trimmed durations (fail if any trimmed clip ≤ transition duration) → computed `xfade` offsets; title/outro cards from `video.yaml`; music bed (optional path; silence if absent) with `afade` in/out; H.264/AAC `+faststart` → `demo-video/output/demo.mp4` (gitignored).
  5. Contact sheet `demo-video/output/contact-sheet.png` (1 frame/2s, tiled).
- `video.yaml` keys: `canvas {width, height, fps, background}`, `transition {type: fade, duration: 0.4}`, `title_card {text, duration}`, `outro_card {text, duration}`, `music {path, gain_db, fade_in, fade_out}` (path optional), `scenes: [<scene-id>, …]`.

- [ ] **Step 1: Write failing unit tests** — `xfade_offsets_sum_durations_minus_transitions`, `stale_recording_hash_rejected`, `caption_edit_keeps_recording_hash`, `caption_past_clip_end_rejected`, `trim_adjusts_duration_for_captions_and_xfade`.
- [ ] **Step 2: Run `python3 -m unittest`** — FAIL. **Step 3: Implement.** **Step 4: Tests PASS.**
- [ ] **Step 5: Verify end-to-end:** assemble a one-scene video from the Task 8 pilot clip with a title card and one caption; watch it; inspect the contact sheet.
- [ ] **Step 6: Commit** `chore: add demo video assembly script`

### Task 11: Make targets, gitignore, runbook + PR B close-out

**Files:**
- Create: `demo-video/DEMO_VIDEO.md`
- Modify: `Makefile`, `.gitignore` (`demo-video/output/`), `qa/ux/config.yaml` (add `PlayolaRadio/Harness/**` to its ignore list if the config supports one; otherwise note the `UX evidence: none` convention in the runbook)

**Interfaces:**
- Produces: `make demo-video-record SCENE=<id|all>`, `make demo-video-assemble`.
- `DEMO_VIDEO.md` is the future-LLM runbook: exact commands; scene ↔ screen ↔ `DemoScene` case inventory table; conventions (identifiers over text in Maestro flows, relative dates, captions live in `scene.yaml`, sequence in `video.yaml`); how to add a scene (enum case → controller → identifiers → scene folder → record → verify); verification steps (watch clip, read contact sheet); troubleshooting (unimplemented-endpoint failure means stub the named endpoint).

- [ ] **Step 1: Implement all three files.**
- [ ] **Step 2: Verify:** `make demo-video-record SCENE=01-dashboard && make demo-video-assemble` works from a clean shell.
- [ ] **Step 3: Run `make lint` + full test suite; commit; open PR B** (title `chore: add the tooling that records and assembles the demo video`).

## PR C — scenes and the rough cut

### Task 12: Maestro drag spike (throwaway)

- [ ] **Step 1: Spike:** on the recorded harness, attempt the BroadcastPage schedule drag with Maestro (`longPressOn` + `swipe` variants), 5 runs each.
- [ ] **Step 2: Decide and record the outcome in `DEMO_VIDEO.md`:** reliable → scenes may use drags; flaky → scenes avoid drags, and if the show-builder scene needs placement, add a DEBUG-only tap-to-place affordance (spec allows it). Delete spike artifacts.

### Task 13: Remaining scenes

One sub-cycle per scene, same shape as Task 7 + Task 8's scene files: enum case → controller fixtures/stubs/timed events → identifiers → `scenes/<NN-id>/{scene,flow}.yaml` → record → watch the clip. Scenes (storyboard from the spec; exact beats refined with the owner):

- `02-build-show` — show builder/schedule with the music library (respect Task 12's drag decision).
- `03-voicetrack` — record page: levels moving (fake recorder), review, upload status steps, voicetrack appears in schedule (controller mutates backing schedule; post `.scheduleUpdated` if the UI listens for it).
- `04-go-live` — AMA/listener questions: questions arrive and listener count ticks via `scheduleEvent`; compress the page's 10s poll in demo mode (inject a demo poll interval or scaled clock — smallest seam that works).
- `05-giveaway` — the giveaway moment using whatever artist-side UI exists at build time (congrats sheet via `@Shared(.pendingCongratsActions)` seeding is the current path).
- `06-listeners` — listener-activity/analytics view with believable fixture numbers.

- [ ] Per scene: controller + identifiers + flows implemented, `DemoHarnessTests` green, clip recorded and visually verified. Commit per scene: `chore: add <scene> demo scene`.

### Task 14: Full storyboard assembly

- [ ] **Step 1: Fill `video.yaml`:** scene order 01→06, title card ("Your station. Your voice." — placeholder copy, owner refines), outro card (Playola logo + CTA), caption per scene in each `scene.yaml`, music path left empty (bed supplied by owner later; assembly must render with silence).
- [ ] **Step 2: `make demo-video-record SCENE=all && make demo-video-assemble`;** watch the full cut; iterate pacing (flow beats, caption timing) until it reads well at ~60s.
- [ ] **Step 3: Update `DEMO_VIDEO.md`'s inventory; run full suite + lint; commit; open PR C** (title `chore: record the artist demo video scenes and assemble the first cut`).

### Task 15: Owner review of the rough cut

- [ ] Deliver `demo-video/output/demo.mp4` + contact sheet to the owner; collect copy/music/beat notes; apply as `scene.yaml`/`video.yaml` edits (re-render only — no re-recording unless a flow changes).
