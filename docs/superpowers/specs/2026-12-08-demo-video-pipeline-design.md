# Demo Video Pipeline — Design

**Date:** 2026-12-08
**Status:** Draft, awaiting owner approval

## Intent

A ~60-second promotional demo video of the Playola iOS app from the **artist's
perspective** (broadcasting mode: their station, building shows, recording
voicetracks, listener questions, giveaways, listener activity). The app's UI
changes often, so the real deliverable is a **repeatable, documented pipeline**:
a future LLM session can be told "update the broadcasting section of the demo
video", re-record just that scene, and re-render the cut — without rebuilding
plumbing. Human-triggered, not self-creating.

## Goals

- Deterministic, art-directed footage: every name, artwork, count, and
  giveaway on screen is a fixture we control; pixel-identical re-fires except
  where the UI actually changed.
- Scene-level re-recording: one scene can be updated without touching others.
- Scripted assembly: captions, crossfades, title/outro cards, and one music
  bed, rendered by script from a declarative edit config — no video editor.
- A runbook (`demo-video/DEMO_VIDEO.md`) that is the entry point for any
  future LLM session.

## Non-goals

- A self-creating video (no cron, no auto-trigger).
- App Store App Preview output (different rules: raw device dimensions, 30fps,
  no bezels/marketing captions). The assembly keeps per-profile settings so one
  could be added later, but it is out of scope.
- Editor-grade polish (motion graphics, beat-synced cuts).

## Anti-goals

- Footage that depends on staging/production data or the network: it would
  drift between re-fires and require server choreography for giveaways and
  song requests.
- Recorded clips or rendered videos committed to git (history bloat on every
  re-fire).
- A second screenshot-harness codepath that drifts from the first.

## Constraints

- All footage is recorded against an **in-process faked harness** (decided —
  see Approaches): DEBUG-only code, no server, no sign-in.
- Stock Homebrew ffmpeg 9 on this machine has `xfade` but **no
  `drawtext`/`subtitles`** → captions must be pre-rendered images composited
  with `overlay`.
- `simctl io recordVideo` emits variable-frame-rate clips → a normalize pass
  must produce constant-frame-rate clips before `xfade`.
- Repo gates: warnings-as-errors in all configs, swift-format/SwiftLint,
  `qa/ux` evidence rule for changes under `PlayolaRadio/`.
- Existing tools available: Maestro (`~/.maestro/bin/maestro`), ffmpeg, Xcode
  27 simulators.

## Approaches considered

1. **All-faked harness (picked).** Extend the proven `ScreenshotHarness`
   pattern (DEBUG-only; real `MainContainer`; `@Shared` state seeded; API
   mocked) into interactive per-scene demo modes driven by Maestro and
   recorded with `simctl`. Giveaways/song requests/listener counts are fixture
   edits. Cost: every interaction a scene shows needs its dependencies mocked.
2. **Hybrid.** Browsing scenes against staging, hard-to-stage scenes faked.
   Rejected: two rigs to maintain, staging data drifts between re-fires.
3. **demo-env end-to-end.** Real local server with curated data. Rejected:
   most plumbing, and still can't fake "giveaway opens right now while the
   listener count ticks up".

A promo is theater; determinism and art direction beat authenticity here.

## Architecture

### App side (all `#if DEBUG`)

- **`PlayolaRadio/Harness/` folder.** Extract the fixture/seeding core shared
  by `ScreenshotHarness` and the new demo harness. One source of fixtures; the
  screenshot pages keep working.
- **Launch.** `DEMO_SCENE=<env>` environment variable (parallel to
  `SCREENSHOT_PAGE`). A typed `enum DemoScene: String, CaseIterable` maps `env`
  values to scene definitions.
- **Dependency injection fix (load-bearing).** `ScreenshotHarness` wraps only
  `MainContainerModel()` in `withDependencies`, so models created later from
  taps (pushed pages, sheets) silently fall back to **live** dependencies.
  For an interactive demo that is fatal. The demo harness instead calls
  **`prepareDependencies { … }` once at process start** (in
  `PlayolaRadioApp`) when `DEMO_SCENE` is set, so every lazily created model
  inherits the mocks.
- **Harness mode flag.** Widen the existing `isScreenshotMode` to
  `isHarnessMode` so Sentry, analytics, connectivity probing, and Google
  Sign-In restore stay off in demo mode too.
- **Broadcasting mode is seeded, not tapped into.** As `ScreenshotHarness`
  already does, each scene seeds `@Shared(.auth)` with a fake broadcaster and
  sets `coordinator.appMode = .broadcasting(stationId:)` directly, so flows
  start on the scene's first screen with no profile-tab setup steps. One
  shared broadcaster fixture serves all scenes (default: the existing
  Reckless Radio fixture the App Store screenshots already use — owner can
  swap the station).
- **Per-scene controller.** Each scene gets a `@MainActor` controller owning
  mutable in-memory state behind the mocked endpoints (e.g. inserting a
  voicetrack mutates the backing schedule so later fetches include it) and
  deterministic timed events for mid-scene moments (listener count ticking up,
  a question arriving, a giveaway opening).
- **Mocked non-API clients** (the broadcasting flows touch more than
  `APIClient`; all are already injectable `@Dependency` clients, so no
  refactor is needed): fake `audioRecorder` (permission granted,
  `usesExternalMicrophone = true` to bypass the flip-to-record accelerometer
  gate, synthesized level envelope, advancing `currentTime`, dummy `.wav`),
  fake `audioPlayer` (matching duration/position for the review step), fake
  voicetrack upload service stepping `.converting → .uploading →
  .normalizing → .completed` over ~1.5s, and a compressed poll interval (or
  scaled clock) so the AMA page's 10s poll ticks visibly inside an 8s clip.
- **Strict demo API client.** `APIClient`'s defaults silently return empty
  values; in demo mode a new, unmocked endpoint would silently render an
  empty screen six months from now. The demo base client stubs only the known
  launch/background endpoints and logs a loud `[DEMO_UNMOCKED] <endpoint>`
  line for anything else; the record script greps simulator logs and fails
  the recording on it.
- **Bundled demo artwork.** The screenshot fixtures point at live S3/Spotify/
  Apple Music URLs (pop-in on video; link rot later). Bundle the handful of
  demo images in the DEBUG build and pre-seed `SDImageCache` at harness
  launch.
- **Accessibility identifiers.** The artist screens currently have none; add
  stable `accessibilityIdentifier`s to every control the flows tap so Maestro
  flows survive copy edits.
- **Touch indicator.** A small DEBUG-only touch-ripple overlay in demo mode so
  viewers can see what caused each transition.
- **CI guard.** `DemoHarnessTests` loops `DemoScene.allCases`, builds each
  scene's seeded state + mocked client + root model, and decodes any fixture
  JSON — so model drift fails the PR that caused it, not a re-fire six months
  later. Prefer Swift struct fixtures over raw JSON so renames fail at
  compile time.

### Repo side (`demo-video/`)

```
demo-video/
  DEMO_VIDEO.md              # the LLM runbook / entry point
  video.yaml                 # global edit: scene order, canvas 1080×1920@60,
                             # transition, title/outro cards, music bed + fades
  scenes/<NN-scene-id>/
    scene.yaml               # DEMO_SCENE value, readiness marker, captions
                             # (text + timing relative to the clip), notes on
                             # which screens/views the scene exercises
    flow.yaml                # Maestro flow for the recorded action only
  assets/                    # music bed (committed, ~1–2 MB), end-card art
  scripts/
    record-scene.sh          # record one scene (or all)
    assemble.py              # normalize → captions → final render
    render-captions.swift    # CoreText → transparent PNGs, app's own fonts
```

- **Ownership split:** editing one scene touches only its folder; `video.yaml`
  holds only sequence-level decisions. No global timestamps that break when a
  scene's internal pacing changes.
- **Recording (`record-scene.sh`):** dedicated `Playola Demo Video` simulator
  (never the dev's active sim); resolve newest installed Xcode/runtime
  dynamically (no hardcoded patch versions); status-bar override (9:41, full
  bars); fresh app install per scene (kills `@Shared` persistence bleed);
  launch with `SIMCTL_CHILD_DEMO_SCENE=<scene.yaml env>`; wait for the scene's readiness
  marker; start `simctl io recordVideo --codec=h264`, wait for "Recording
  started"; run the Maestro flow; settle ~0.8s; stop with SIGINT (never
  SIGKILL — corrupts the MP4); fail on `[DEMO_UNMOCKED]` in sim logs.
- **Clip cache:** `~/.cache/playola-demo-video/clips/<scene-id>/` with a
  `meta.json` sidecar (`recording_hash` over `flow.yaml` + `scene.yaml`'s `env`
  and `ready_marker` — excluding `captions` and `trim` so copy/trim edits are
  re-render only — plus `git_sha` and `duration`). Assembly fails on a
  `recording_hash` mismatch and warns if `git_sha` differs from `HEAD`
  (app-side drift is verified by eye on the contact sheet rather than
  Swift-input hashing). Machine-local and shared across Conductor worktrees;
  partial re-fires reuse unchanged clips. Nothing recorded/rendered is committed.
- **Assembly (`assemble.py`, Python stdlib + ffprobe/ffmpeg):**
  1. *Normalize pass* (cached by clip hash + normalize-relevant `video.yaml`
     settings: canvas size, fps, background, and phone framing): VFR → CFR 60fps
     `yuv420p`, phone framed with rounded corners inside a dark branded
     1080×1920 canvas with caption margins (also insulates the edit from
     simulator resolution changes).
  2. *Caption pass:* `render-captions.swift` renders each caption/title card
     to a transparent PNG using the app's bundled Space Grotesk/Inter fonts.
  3. *Final render:* ffprobe-measured durations drive computed `xfade`
     offsets (never hand-maintained); caption PNGs composited with `overlay`
     + alpha fades; music bed mixed with `afade` in/out; H.264/AAC
     `+faststart` output.
  4. *Contact sheet:* a tiled frame-every-2s PNG so an LLM session can
     visually verify the cut in one file read.
- **Make targets:** `make demo-video-record SCENE=<id|all>` and
  `make demo-video-assemble`.
- **`DEMO_VIDEO.md`** is an operational runbook: exact commands, scene ↔
  Swift-view inventory, Maestro selector conventions (identifiers over text),
  fixture conventions (dates always relative to now, never calendar dates),
  how to add a scene, and the verification steps (contact sheet + watching the
  clip).

### Draft storyboard (content — owner's call, to be refined when recording the first cut)

Six scenes ≈ 8–9s each + end card:

1. **Hook / your station** — artist dashboard: your station live in the app
   real listeners use.
2. **Build your show** — show builder / schedule: drop songs from your
   library.
3. **Talk to your listeners** — record a voicetrack: levels moving, upload
   completing, voicetrack landing in the schedule.
4. **Go live** — AMA/listener questions arriving, listener count ticking up.
5. **Run a giveaway** — giveaway moment on the station.
6. **See it working** — listener/analytics view.
7. **End card** — Playola logo + CTA.

Caption copy, music bed, and the exact beats are decided with the owner
during the first cut; the pipeline doesn't depend on them.

## Known risks

- **SwiftUI drag-and-drop under Maestro** (BroadcastPage schedule placement)
  is flaky. Spike it first; if unreliable, frame the scene to avoid the drag
  or add a DEBUG-only tap-to-place affordance.
- **`ArtistStationPage` hardcodes placeholders today** ("Reckless Radio",
  "Auto DJ", "Last went live 4 days ago"); when it gets wired to the API, its
  scene needs those endpoints stubbed — the strict demo client will catch it.
- **Artist-side giveaway UI is thin today** (congrats sheet exists; creation
  UI may not); the giveaway scene targets whatever artist UI exists at
  recording time and stays pluggable.
- **UX-evidence gate friction:** harness/fixture-only changes under
  `PlayolaRadio/` would trigger the evidence rule; carve out harness files in
  `qa/ux/config.yaml` ignores, or use `UX evidence: none — DEBUG-only demo
  harness` in those PRs.

## Builder-check calls (settled by the designer, owner can override)

- **UX-evidence gate:** adding accessibility identifiers to shipping views has
  no visible effect; those PRs use `UX evidence: none — accessibility
  identifiers / DEBUG-only harness`. Any edited shared view's existing test
  suite runs in that PR (touched-area regression rule).
- **PR plan:** stacked PRs targeting `develop`, each deployable on its own
  because everything is `#if DEBUG` or inert tooling: (1) extract
  `Harness/`, add `DEMO_SCENE` + `prepareDependencies` + `isHarnessMode` +
  `DemoHarnessTests`; (2) fake clients, scene fixtures, bundled artwork,
  accessibility identifiers; (3) `demo-video/` scripts, configs, runbook,
  Make targets. The first rendered 60s cut happens after the pipeline lands,
  iterating with the owner on copy/music.
- **Determinism bar:** verified by eye via the contact sheet; no frame-hash
  diffing in CI.
- **Machine scope:** the pipeline targets this Mac (Maestro + ffmpeg already
  present); `record-scene.sh` starts with a preflight that names anything
  missing. `DemoHarnessTests` lives in the normal test target (<1s).

## What's left to the builder

- Exact fixture values, per-scene Maestro steps, readiness markers, and
  caption copy.
- The precise shape of `scene.yaml`/`video.yaml` keys.
- Which existing screenshot fixtures move into `Harness/` vs stay local.
- Canvas styling details (background, corner radius, phone scale).

## Outside-model review

This design was adversarially reviewed by the outside model (heavy tier,
2026-12-08). Its material findings — the `withDependencies` leak on lazily
created models, the seven non-API clients the broadcasting flows touch, the
missing `drawtext` in local ffmpeg (verified), VFR output from `simctl`, the
clip-cache location, per-scene caption ownership, strict demo API client, and
the drift guards — are incorporated above.
