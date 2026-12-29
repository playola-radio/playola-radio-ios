# Long-Running Work

Tracks efforts that span **more than one PR** or that carry a **production soak** —
the things a single PR description can't hold. If a piece of work is one PR and
merges without a staged rollout, it does **not** belong here; a normal PR covers it.

**When to update:** the moment a task advances a step, changes soak state, or a
soak gate passes/fails — in the *same PR* that caused the change. Keeping this
current is the point; a stale tracker is worse than none. (See the "Long-Running
Work Tracking" rule in `CLAUDE.md`.)

**Status legend:** 🟢 planning · 🔵 in progress · 🟡 soaking (merged; watching staging → phased prod) · ✅ done · ⏸️ paused

**Soak is a first-class state here on purpose.** "Merged" ≠ "shipped safely."
Risky changes (especially audio) merge to `develop`, then **soak** on staging /
phased production while we watch metrics before they reach everyone. A task is
not ✅ done until its soak clears.

> Entries marked `⟨owner: …⟩` are placeholders the task owner should fill in —
> I scaffolded them from open PRs/branches but don't know the internal plan.

_Last updated: 2026-12-28 (7.11.0 release; Tapes ships hidden)_

---

## Active

**"Next check"** is the ISO date by which someone should look at the task again
(advance it, verify a soak gate, or ping the owner) — not a delivery deadline.
An item is **due** when today ≥ that date. Update it whenever you touch the
task. `—` = opportunistic, no scheduled check. Ask "What long-running tasks do
we need to tackle?" (or run the `whats-due` skill) to see what's due.

| Task | Status | Current step | Soak | Next check | Links |
|------|--------|--------------|------|------------|-------|
| Host-owned audio → Sonos | 🟡 soaking | Phase 1 done (7.4.2 at 100% since ~2026-08-09, canary clean); Phase 2+3 shipping to prod in 7.5.1 | Phase 2+3: prod phased rollout via 7.5.1 (submission held on device matrix) | 2026-09-03 | PR #345 · #384 · #402 · plan |
| AirPlay-2 sample-buffer renderer (Phase 5) | 🟡 soaking | App on SDK **0.21.0 (stable)**; served to 100% via the server flag since 2026-10-23 (clean: no listening drop, ~½ the legacy playback-error rate). **Next app version makes it the client default** (enabled flag defaults `true`), closing the launch race that left ~24% of 7.6.0 sessions on legacy when a play beat the client-config fetch | prod at **100%**. Kill lever (rollback): flip `SAMPLE_BUFFER_RENDERER_ALLOWED=false` — persisted on device, it reverts each user to the legacy renderer from the launch after the app has seen it (backend locks per process). Clearing the enabled env alone is no longer a reliable kill once the default ships: it only affects plays after the config response lands. Watch Mixpanel `render_backend` on Listening Session Started + Sentry `render_backend` tag; hold ✅ until metrics clean across a full release cycle | 2026-11-23 | PR #404 · #408 |
| Clip share | 🔵 in progress | ⟨owner: current step⟩ | none (standard release) | 2026-09-10 | PR #219 |
| Rewards → Your Library | 🔵 in progress | Rewards→Profile, Library tab, Presets move | none | 2026-09-10 | PR #372 · `fix-library-requests-ui` |
| Recorded shows (curator scheduling) | 🔵 in progress | B1 (playola #1141) and B2 (#1142) merged on playola `develop`; S1–S5 merged into `feature/recorded-shows`; S6 Series list and the S7 Series page (with Edit Series) in 002 PR 1; S7 Add a show in 002 PR 2; `feature/recorded-shows` merged into `develop`; B1 + B2 live in production (server v4.42.0, 2026-11-17); **shipping in 7.9.0** | none; **release gate cleared** (B1 + B2 on server `main` since v4.42.0) | — | `design/features/recorded-shows/` · see section below |
| Song intro uploads (trim + upload to Playola) | 🔵 in progress | PR 1 (#545) and PR 2 (#546) merged to `develop`. Reachable from the "Intros" button on Station → Music song rows (004). Server `songIntroCounts` + per-song intros list are still not shipped (badges read "1", the intros sheet shows its load error) | none (standard release) | 2026-12-31 | `factory/done/003-song-intro-uploads/` · `factory/done/004-song-intros-from-music/` · see section below |
| Apple Ads install attribution | 🔵 in progress | iOS sends the AdServices token after Apple/Google sign-in and on launch (once per user, retried each launch until the server accepts it); merged to `develop` (#548); privacy manifest lists Advertising Data (#549) | none (standard release); **release gate (don't cut an App Store release with this until all clear):** `POST /v1/users/me/apple-ads-attribution` is live in **production** (server `main`, 2026-12-23) ✅; the app accepts its empty 202 reply once #557 merges (before that, it reads as a failure, retried and error-reported every launch); App Store Connect privacy answers updated to add Usage Data → Advertising Data (linked, not tracking, Analytics) | 2026-12-31 | `PlayolaRadio/Core/AppleAdsAttribution/` |
| On-Air Tapes in Your Library | 🔵 in progress | **Shipping in 7.11.0, hidden** (005 #563, 006 #566). The row shows only for a user with a `completed` tape; production has none yet (all 18 failed on the server's missing `lambda:InvokeFunction` permission), so nobody sees it until server rendering is fixed | none (standard release); release gate overridden for 7.11.0 (Brian, 2026-12-28) because the row stays hidden. Still open: production has at least one `completed` tape. Cleared: production `GET /v1/tapes` returns `shareUrl` (playola `f8e7ebe2` on `main`) | 2027-01-15 | `factory/done/005-tapes-in-library/` · `factory/done/006-tape-share-link-save-video/` · playola `f8e7ebe2` · see section below |
| Listener song history | ✅ done | Shipping in 7.8.0; design PR #472 and iOS implementation PR #473 merged to develop | none (standard release) | — | PR #472 · PR #473 · `design/features/listen-history/` |
| Siri "Play on Playola" (App Intents media schema) | 🟢 planning | Approach B decided (2026-06-14); not started | n/a | 2026-10-01 | — |
| View/Model pattern cleanup | 🔵 in progress (opportunistic) | ongoing, fix-on-touch | none | — | `TODO_VIEW_MODEL_VIOLATIONS.md` |
| Prettify iPad screens | 🔵 in progress | Profile (screen 4 of N) | none (standard release) | 2026-09-10 | specs in `docs/superpowers/specs/2026-08-0*-ipad-*-design.md` |
| Artist 3-tab IA (broadcast redesign) | 🔵 in progress | Step 1 on `develop`; Step 2 in progress (Dashboard wired; Station tab data wiring + weekly-report trend remaining). Step 3 (re-homing): schedule ✅ (Station tab broadcast card + Dashboard); song intros ✅ (design 004, Station → Music rows); library add/remove → future design; Listeners inbox → split off (reached today only from a Dashboard health item) | none (standard release) | 2026-12-31 | designs `design/exports/in-progress/3-tab-ia` · `design/exports/breakers-library` · `design/DESIGN_STATUS.md` |
| Artist Dashboard API Repair | 🟡 soaking | iOS repoint merged to `develop`; **shipping to prod in 7.7.0** | **prod gate cleared**: server `main` (merged 2026-10-16, playola PR #1065) serves `programming-health`, station-scoped `listener-counts`, and `stationId`-filtered `listening-sessions/active`. Watch Sentry for dashboard request errors after 7.7.0 goes live | 2026-11-05 | see "Artist Dashboard API Repair" section below |

---

## Prettify iPad screens

**Goal:** the app is iPhone-first; on iPad several screens render as a single narrow
column with large dead space and misplaced controls. Make them "not embarrassing" on
iPad, **one screen at a time**, without taxing the maintained iPhone path.

**Guiding constraint (load-bearing):** iPad is **not** a maintained priority. Each
screen's iPad layout must be **quarantined** — the iPhone/compact path stays byte-for-byte
unchanged and no shared abstraction may couple iPhone changes to iPad. iPad code lives in
its own `*PadView` file, branched once on `horizontalSizeClass == .regular`, reusing only
already-shared leaf components + the page model. Design drift (iPad styling lagging
iPhone) is acceptable. Any iPad file may be deleted wholesale without touching iPhone.

### Screens

- [ ] **Radio Stations** — 2-col grid, top search, right-aligned suggest button.
      Spec: `docs/superpowers/specs/2026-08-05-ipad-radio-stations-design.md`. 🔵 in progress.
- [ ] **Home** — logo+welcome header, 2-col compact reward/listening tiles, 2-col station
      card grid (reuses the shared `StationCardView`). `HomePagePadView.swift`.
      Spec: `docs/superpowers/specs/2026-08-06-ipad-home-design.md`. 🔵 in progress.
- [ ] **Sign In** — centered, width-constrained auth card on the gradient (logo, wordmark,
      welcome text, Google + Apple buttons, terms footer). `SignInPadView.swift`.
      Spec: `docs/superpowers/specs/2026-08-06-ipad-sign-in-design.md`. 🔵 in progress.
- [ ] **Profile** ("Your Profile" tab = `ContactPageView`) — centered profile card + 2-col
      action-button grid, outlined Log out below. `ContactPagePadView.swift`.
      Spec: `docs/superpowers/specs/2026-08-06-ipad-profile-design.md`. 🔵 in progress.
- [ ] (further screens added as they're tackled)

### Current step

Profile: `ContactPagePadView` implemented (branched on `horizontalSizeClass` in
`ContactPageView`); no model change (all text/flags already existed). iPhone path untouched.
Verified via `ImageRenderer` throwaway render.

---

## Host-owned audio → Sonos

**Goal:** make the app the single owner of the AVAudioSession / interruptions /
Now Playing, then swap the Playola render path so stations can cast to Sonos
(AirPlay 2 long-form). Fixes existing bugs (won't-resume-after-interruption,
CarPlay teardown, speaker-stuck-after-recording) along the way.

**Plan doc:** `~/playola/shared/PLAYOLA_AUDIO_OWNERSHIP_PLAN.md` (authoritative).

### Phases

- [x] **Phase 0 — SDK host-only** (shipped as PlayolaPlayer 0.20.0 → 0.20.2)
- [x] **Phase 1 — app owns session + interruptions** (PR #345) — ✅ done. Shipped in 7.4.2 (build 103); went to **100% immediately** (no phased rollout, despite the plan). Field adoption from ~2026-08-09. Canary verified clean 2026-08-19: listening minutes/session *up* post-rollout, zero new audio clusters in Sentry, and the one real CoreAudio issue (APPLE-IOS-1P "player did not see an IO cycle") has zero events on 7.4.2.
- [x] **Phase 2 — single Now Playing writer** (low risk, PR #384) — 🟡 shipping to prod in **7.5.1** (PR #402); staging-soaked since 2026-08-08 (removes URLStreamPlayer's MPNowPlayingInfoCenter writes; NowPlayingUpdater sole writer)
- [ ] **Verify URL stations → Sonos** (quick AirPlay-2 check; possible early win)
- [x] **Phase 3 — single state-derivation source** (PR #384) — 🟡 shipping to prod in **7.5.1** (PR #402); staging-soaked since 2026-08-08 (StationPlayer is the sole `@Shared(.nowPlaying)` writer + single derivation authority; NowPlayingUpdater is now a pure renderer of `stationPlayer.$state`; structural + behavioral tests guard it)
- [ ] **Owned URLStreamBackend** (retire the vendored FRadioPlayer fork; optional)
- [ ] **Phase 5 — Sonos renderer** (AVSampleBuffer render path; big; own plan + server-flag rollout)

### Current step

**Shipping Phase 2+3 to production via 7.5.1 (PR #402, this PR).** What happened between
the last update and now, discovered 2026-08-19:

- 7.4.2 (Phase 1) shipped to **100% immediately** — it was never a phased rollout. It's been
  in the field at scale since ~2026-08-09 with clean metrics (see Phase 1 checklist entry).
- **7.5.0 was tagged (`v7.5.0-b103`) and its build uploaded to TestFlight (build 104) but
  never submitted to the App Store** — no 7.5.0 version record exists in ASC. The release
  process ends at TestFlight; the ASC submission step is manual and silently didn't happen.
  Its payload (Phase 2+3 + iPad layouts) therefore ships in 7.5.1 instead.
- Phase 2+3's gates were re-verified 2026-08-19: staging soak 11 days (> the ~1-week bar),
  Mixpanel canary flat-to-up, Sentry clean. **Remaining gate: the device matrix below —
  the 7.5.1 ASC submission is held until it passes.**

**Phase 2 + Phase 3 (merged to develop 2026-08-08, PR #384).**
Phase 2 (single MPNowPlayingInfoCenter writer): URLStreamPlayer no longer writes the lock
screen, NowPlayingUpdater is the sole writer. Phase 3 (single state-derivation source):
StationPlayer is the sole writer of `@Shared(.nowPlaying)` and the single derivation
authority — its backend processors publish `nowPlaying` as a projection of `state` (so the
two can't drift); NowPlayingUpdater is a pure renderer of `stationPlayer.$state`. Both
guarded by structural + behavioral tests.

**Next:** device matrix on the 7.5.1 build → create ASC version 7.5.1, attach the build,
**phased release ON** (7.4.2 skipped it; for an audio change we want the pause lever), submit.
Watch the canary across the 7-day rollout. Koozie/develop content waits for the next release
(7.6.x) so this rollout's audio attribution stays clean.

Behavior change to note: URL stations now surface their ICY track artwork in the in-app
now-playing UI (SmallPlayer / PlayerPage), consistent with Playola stations. Phase 3 makes
`nowPlaying` a projection of `state`, and `processAlbumArtworkURLChanged` (the URL artwork
signal) now routes through the shared writer, so `state` and `nowPlaying` no longer drift
(previously the artwork lived only in `state` and surfaced only after an interruption). The
write is guarded to the URL backend so the stale `artworkDidChange(nil)` that every Playola
play triggers via `reset()` can't blank the active Playola spin's artwork. Lock-screen
artwork (station image) is unchanged.

### Soak — Phase 1 (✅ cleared 2026-08-19)

- Shipped in 7.4.2 (build 103), live at **100% from ~2026-08-09** (released all-at-once,
  not phased). ~11 days of field exposure at 87% adoption of the active listening base.
- **Canary results (verified 2026-08-19):** weekly `listeningSessionStarted` flat through
  the rollout (the 7.4.2-crossover week was the highest of the four-week window); per-user
  session counts on 7.4.2 ≥ same-window 7.3.1; server-side listening minutes hit the
  window's high the week 7.4.2 owned the base, with avg session length up 28.5 → 32.7 min.
  Sentry: zero new audio clusters; APPLE-IOS-1P (CoreAudio IO-cycle) has no 7.4.2 events.
- **Rollback lever (unchanged, now historical):** repin PlayolaPlayer 0.19.0 and ship.

### Soak — Phase 2+3

- **Environment:** staging TestFlight (from develop) → production phased rollout via 7.5.1.
- **Staging soak:** 2026-08-08 → 2026-08-19 (11 days, clean) — the ~1-week bar is met.
- **Device matrix (must pass before the production cut) — focused on the now-playing
  surface these phases change:** lock screen shows the correct track/title/artist ·
  **CarPlay Now Playing is NOT dismissed when a Playola station starts** (the `.urlNotSet`
  ownership guard) · interruption pause keeps artwork + metadata and the play button
  resumes · station switch updates the lock screen · **URL station shows ICY track artwork
  in-app** (new in Phase 3 — confirm it reads as an improvement). Re-run the Phase 1
  interruption/route/Bluetooth/CarPlay matrix too, since these phases sit on that path.
- **Watch (go/no-go metrics):** same canary — Mixpanel `listeningSessionStarted` count +
  session length; Sentry for `AVAudioSession` / `engine.start` clusters and any new
  MediaPlayer/now-playing errors.
- **Advance when:** device matrix passes (**the only gate still open** — staging soak,
  Mixpanel, Sentry, and Phase 1 all verified clean 2026-08-19). Then submit 7.5.1 in ASC
  with phased release ON.
- **Rollback lever:** before ASC submission — just don't submit. During the phased rollout —
  pause it in ASC; if a fix is needed, revert PR #384 on a hotfix branch from main and ship.

### Notes

- FRadioPlayer is now a maintained local package (`LocalPackages/FRadioPlayer`),
  isolated from the app's strict build settings.
- Phase 5 (the actual Sonos-enabling renderer) is the highest-risk item and gets
  its own Codex-architected plan + server-flag (not env-gate) staged rollout.

---

## Clip share

**Goal:** let listeners download and share audio clips of their Q&A airings
(spin-based clip identity for natural de-duplication). Includes MyAiringsPage,
push-notification handling, and homepage integration.

- **Status:** 🔵 in progress — PR #219 (open since 2026-03-19).
- **Steps:** `⟨owner: break into steps / what's left⟩`
- **Soak:** none expected (feature behind normal release; no process-global risk).
- **Links:** PR #219.

---

## Rewards → Your Library

**Goal:** replace the Rewards tab with a **Your Library** tab (heart icon); Rewards
moves to a button on Profile; the Presets carousel moves from Radio Stations to
the top of Your Library.

- **Status:** 🔵 in progress — PR #372.
- **Steps:** `⟨owner: is this one PR or a Library-area cluster? (a fix-library-requests-ui branch exists)⟩`
- **Soak:** none (UI reorg).
- **Links:** PR #372, branch `fix-library-requests-ui`.

---

## Recorded shows (curator scheduling)

**Goal:** let curators record, schedule, edit, move and unschedule shows from the Station tab, and group them into Series with weekly open slots. The server enforces a six-hour edit lock and refuses overlapping times. Also fix the LIVE badge to follow real playback. (The "<Show> is on now." follower push already shipped separately in playola #1120.)

- **Status:** 🔵 in progress. Design approved 2026-11-06. B1 and B2 merged on playola `develop`; S1–S5 merged into `feature/recorded-shows`; S6 Series list and the S7 Series page (with Edit Series) in 002 PR 1; S7 Add a show in 002 PR 2; `feature/recorded-shows` merged into `develop`; B1 + B2 live in production (server v4.42.0, 2026-11-17); shipping in 7.9.0.
- **Steps (see `design/features/recorded-shows/implementation-plan.md`):**
  1. ✅ **B1 (playola → `develop`, #1141):** scheduling contract: lock length and time zone on the station, lock and overlap refusals, bounded schedule repair, batched segment insert, Series changes.
  2. ✅ **B2 (playola → `develop`, #1142):** LIVE badge follows real playback only (the "on now" push is covered by #1120).
  3. **iOS, all into the integration branch `feature/recorded-shows`:** I1 data layer (done), then one PR per screen: S1 Station tab + Upcoming (done; its Series row does nothing until S6), S2 Individual Shows (done; its rows and "Record a New Show" do nothing until S3), S3 Show builder (done; its Series row does nothing until S5), S4 Schedule sheet and Unschedule confirmation (done), S5 Series sheets (done), S6 Series list (002 PR 1), S7 Series page (002 PR 1) + Add a show (002 PR 2, done).
  4. ✅ **Final (iOS):** merge `feature/recorded-shows` → `develop` once S7 is in and B1 is on `develop`.
- **Release gate (load-bearing):** B1 and B2 must be deployed to **production** before any App Store release that contains the `feature/recorded-shows` merge. No environment gating in the client: the server release date gates the App Store release. ✅ Cleared: both are on server `main` (v4.42.0, 2026-11-17).
- **Advance when:** each PR merges; update the step here in the same PR.
- **Links:** `design/features/recorded-shows/` (spec, screens, endpoints, models, plan).

---

## Song intro uploads (trim + upload to Playola)

**Goal:** curators record a song intro, the app trims the silence at either end on the device, they adjust the cut points on a review & trim screen, and the intro uploads straight to Playola and starts airing with no editor in the loop. Library songs show how many intros they have, and a sheet lists them.

- **Status:** 🔵 in progress (both 003 PRs merged and reachable; waiting only on the two server additions).
- **Steps (see `factory/done/003-song-intro-uploads/ImplementationPlan.md`):**
  1. ✅ **PR 1 (iOS → `develop`, merged in PR #545):** `RecordingAnalyzer` silence trim, review & trim screen with draggable handles and range-bounded playback, trimmed-range export, upload failures become an alert that keeps the take. Still uploads through today's playola-production source-tape endpoints with today's copy, so `develop` stays deployable.
  2. ✅ **PR 2 (iOS → `develop`, merged in PR #546, 2026-12-12):** repoint uploads at the main API's 004 intros pipeline, new copy and statuses, Library mic count badge, Song Intros sheet. It merged before the server additions below shipped. The client tolerates their absence: a missing `songIntroCounts` counts each id in `songIdsWithSongIntros` as 1, and a missing per-song list shows the sheet's inline "Couldn't load intros" + Retry.
  3. ✅ **Reachability — design 004 (`factory/done/004-song-intros-from-music/`):** one iOS PR → `develop` adds an "Intros" pill with a count badge to every Station → Music song row (All Songs and each category), opening the 003 recorder or Song Intros sheet, and deletes the unreachable `LibraryPage`. Doesn't depend on the server additions. This PR carries the effort's UX evidence.
- **Reachability:** restored: Station → Music rows (004). Every song row's "Intros" pill opens the recorder (0 intros) or the Song Intros sheet; the old `LibraryPage` is deleted.
- **Server additions (not a merge gate any more):** `songIntroCounts` on the library response and `GET /v1/stations/:stationId/intros?songAudioBlockId=`. **Not on the server's `main` or `develop` as of 2026-12-17 (`develop` @ `3830bd43d`).** The upload, status and create endpoints are live. When both additions reach production, real counts and the intros list start working with no client change. No environment gating in the client.
- **Soak:** none (standard release).
- **Advance when:** design 004's PR merges (mark step 3 ✅); when both server additions reach production, note it here and mark the effort ✅.
- **Links:** `factory/done/003-song-intro-uploads/` (Design, ApiContract, plan, mockups) · `factory/done/004-song-intros-from-music/`.

---

## On-Air Tapes in Your Library

**Goal:** a listener whose question an artist answered on air can watch the video of that answer
and share it, from Your Library → Your Tapes.

**Current step:** iOS screens merged (005, #563). Share split into link + Save video, with tape
analytics (006). The row stays hidden for anyone without a completed tape, so merging is safe before
the server side is live.

**Release gate:** overridden for 7.11.0 (Brian, 2026-12-28). The app ships with the row hidden:

- Open: production has at least one `completed` tape. All 18 production tapes failed (last on
  2026-11-05) because the server's IAM user lacks `lambda:InvokeFunction` on the tape renderer.
  Until a tape completes, no listener can see the feature.
- Cleared: production `GET /v1/tapes` returns `shareUrl` (playola `f8e7ebe2` is on `main`).

**Next check:** 2027-01-15.

**Links:** `factory/done/005-tapes-in-library/` · `factory/done/006-tape-share-link-save-video/` · server change: playola commit `f8e7ebe2`

---

## Listener song history

**Goal:** let listeners open the server's paged song history from Your Library, see the station and time for each play, and like songs from the list. Refresh page one when they enter Your Library.

- **Status:** ✅ done — design PR #472 and iOS implementation PR #473 merged to `develop`; shipping in 7.8.0.
- **Steps:** design PR → one iOS implementation PR (Library entry, reload, paged detail, hearts). The previously discussed backend work and recorder were removed at the user's direction.
- **Soak:** none (standard release).
- **Next check:** —
- **Links:** PR #472 · PR #473 · `design/features/listen-history/`.

---

## Siri "Play on Playola" (App Intents media schema)

**Goal:** make "Play {station} on Playola" route to Playola instead of Apple Music,
by adopting the App Intents media Assistant Schema (approach B, decided 2026-06-14).

- **Status:** 🟢 planning — decided, not started.
- **Steps:** `⟨owner: scope into a plan when prioritized⟩`
- **Soak:** n/a until built.
- **Notes:** SSU voice model is processed server-side by Apple; voice lags the
  install, the action works immediately.

---

## Artist 3-tab IA (broadcast redesign)

**Goal:** replace the broadcast-mode experience with the 3-tab IA from
`design/exports/in-progress/3-tab-ia` (Dashboard · Station · Profile). No existing
screens are eliminated — they move a level below the new tab roots (e.g. the
broadcast schedule screen will hang off the new Station tab).

- **Status:** 🔵 in progress.
- **Steps:**
  1. New tabs + placeholder pages — broadcast-mode tabs are now
     Dashboard (`ArtistDashboardPage`) / Station (`ArtistStationPage`) / Profile
     (old ContactPage), with hardcoded model values to lock the visuals. Old
     Broadcast/Library/Listeners tabs removed from the tab bar (pages kept).
     Revised per design v2 (2026-08-28): Home renamed to Station, Dashboard
     moved first and absorbed the improve-your-station checklist.
  2. Wire real data into Station + Dashboard models — **in progress.** Dashboard's
     Station Health ring + improve-your-station list are live against
     `GET /v1/stations/:id/programming-health`; the Listeners cards (NOW / THIS WEEK /
     THIS MONTH) are live against `GET /v1/listening-sessions/active` (global path,
     `stationId` query param) and the "Last 8 Weeks" chart against
     `GET /v1/stations/:id/listener-counts` (station-scoped path, `granularity=week`
     + explicit `startDate`/`endDate` query params) —
     (`ListenerAnalytics` DTOs + `api.getActiveListeningSessions` /
     `api.getListenerCounts`; see the "Artist Dashboard API Repair" entry below for
     why these paths changed from the original station-scoped ones). Remaining: the
     weekly-report header trend ("↑ 12%", awaiting the percent-change deltas
     fast-follow) and the Station tab.
  3. Re-home the old Broadcast / Library / Listeners screens a level below the new
     tabs. Sub-steps:
     - a. ✅ **Schedule (Broadcast):** `BroadcastPage` is pushed from the Station tab's
       broadcast card (`ArtistStationPageModel.broadcastCardTapped`) and from the
       Dashboard's "appearances" health item.
     - b. ✅ **Library → song intros (design 004):** design 004
       (`factory/done/004-song-intros-from-music/`, one PR → `develop`). Adds an "Intros"
       button with a count badge to Station → Music song rows and deletes the
       unreachable `LibraryPage`. Browsing the library is already re-homed: the Station
       tab's Music row (`MusicLibraryPage` → `MusicCategoryDetailPage`).
     - c. ⬜ **Library → add/remove songs and library requests:** no home and no
       design yet. It needs its own numbered design. Until then curators can't add or
       remove library songs from the app (the `APIClient` calls are kept).
     - d. ⬜ **Listeners inbox (`BroadcastersListenerQuestionPage`):** split off from
       design 004. Today it's reached only when a Dashboard improve-your-station item
       other than "appearances" is tapped, so there's no permanent entry. It needs its own
       design.
- **Merge gate:** none any more. Steps 1–2 are already on `develop`, which removed
  the Broadcast/Library/Listeners tabs before their screens were re-homed. That is
  why library add/remove (3c) is unreachable today, and the
  Listeners inbox (3d) has no permanent entry (reachable only via a Dashboard health
  item). Each remaining sub-step ships as its own PR to `develop`.
- **Soak:** none (standard release). Before an App Store release, list the features
  3c–3d still strand in the release notes or the release PR, so nobody is surprised.
- **Notes:** design status per frame lives in `design/DESIGN_STATUS.md`
  (3-Tab IA rows `tscZI` / `NLnb0` / `LeACy` → Implementing). Home v2 2-tab
  alternative (`ccNgg`) pending an explicit Dropped decision.

---

## Artist Dashboard API Repair

**Goal:** the Artist Dashboard (Step 2 of the 3-tab IA above) called three
station-scoped server endpoints that a server tree-reset deleted before the
dashboard ever shipped. Repoint the client to the endpoints that actually
exist post-reset, matching a contract the two repos agreed on.

**Why this is cross-repo (2 PRs):** the client-facing contract required real
server changes (a new `programming-health` response shape, a `stationId`
filter + authz on the previously-global `listener-counts`/`active` endpoints),
so this can't land as a single-repo PR.

- **PR 1 (server, playola repo, base `develop`):** provide the station-scoped
  analytics the client consumes — a `stationId`-filtered active-listeners count
  on `GET /v1/listening-sessions/active` (query param) and a station-scoped
  `GET /v1/stations/:id/listener-counts`, both with participant authz (admin or
  owner/contributor/viewer of that station). **Owned by a separate human
  implementer as of 2026-09-12 — not built or tracked in detail from this
  repo.**
- **PR 2 (iOS, this repo):** repoint `APIClient+Live.swift` to the
  agreed-on contract — `getActiveListeningSessions` now hits the global
  `/v1/listening-sessions/active` path with a `stationId` query param;
  `getListenerCounts` hits the station-scoped
  `/v1/stations/:id/listener-counts` path with explicit `startDate`/`endDate`
  (America/Chicago week range, computed client-side) and `granularity=week`;
  `getStationHealthScore` is renamed to
  `getProgrammingHealth` and returns the new `ProgrammingHealth` model
  (`freshPct`-driven health ring, server-owned `status`, per-check progress).
  Old `StationHealth` model deleted. Status: implemented, tests green, ready
  for an authenticated staging smoke pass against the server's `develop`
  branch once PR 1 lands.

**Production gate (load-bearing):** the server must ship `programming-health`
+ the station-filtered `listener-counts`/`active` work to **production**
before any App Store release that contains the Artist Dashboard. Verified
2026-09-12: the dashboard has never shipped (not in `origin/main`, not in any
release tag through v7.6.0-b105) — no production user has a broken dashboard
today, so there's no compat shim to maintain; the gate only sequences the
*future* release. No environment gating in the client (hard project rule):
the dashboard points at the same endpoints in every environment, and the
server release date is what gates the App Store release, not a runtime check.

**Advance when:** PR 1 merges to the server's `develop` and deploys to
staging → run the authenticated iOS smoke pass against staging → once clean,
this task's remaining gate is the server's production deploy, tracked here
until it ships and an App Store release containing the dashboard is cut.

**Links:** iOS PR 2 branch `briankeane/artist-dashboard-api-repair` (this
repo). Server PR 1 tracked in the playola repo by its own implementer.

---

## View/Model pattern cleanup

Standing, **opportunistic** cleanup (fix-on-touch, not a scheduled task) —
tracked in `TODO_VIEW_MODEL_VIOLATIONS.md`. Listed here only for visibility; it
has no phases or soak. Don't spin up dedicated PRs for it; fix violations when
you're already in a file.

---

## Done

### Ask Me Anything live show — ✅ done 2026-09-28

**Goal:** give station hosts a live "Ask Me Anything" page: build and persist
an opening playlist (intro + songs + optional voicetracks), start the show,
watch/edit the live schedule (listener count, grouped Q&A rows, filler hidden
except a promoted low-buffer song), and end through a recorded outro.

**Why this was multi-PR:** the feature landed as a sequence of iterative
follow-ups on one long-lived branch (`briankeane/ama-api-client`), each adding
owner-requested behavior on top of the previous approved slice — durable setup
drafts across restarts, independent local scheduling positions for pending
voicetracks, airtime-spinner scoping on moves, and forwarding the Shows page
directly to an already-active show. Full history and verification counts per
step are in `design/features/ama-live-show/implementation-plan.md`.

**Completed:** PR #434 merged to `develop` on 2026-09-21 and PR #437 merged to
`develop` on 2026-09-28. All planned live-show slices are implemented and
tested (210+ regression tests across the touched suites as of the last logged
step); no soak or remaining server gate applied.

**Server dependency:** the live-show endpoints (`POST
/v1/stations/:id/liveShow`, `.../end`) and auto-tagging of ordinary
insert/move spins with the active show ID already existed on the server's
`develop` (confirmed at `365e2cc1` in the `playola` repo). No further server
work was required.

**Follow-on:** the picker polish on `briankeane/ama-questions-list-colors`
matches the answer-screen colors, shows real answer lengths, inserts live
questions at the bottom, and pauses polling in the background.

**Follow-on (branch `briankeane/ask-me-anything-flow`, PR #437):** client-only
host refinements on top of #434 — (1) tapping an already-answered question now opens
a **read-only review screen** (view/play the existing answer, set/change/remove
the trailing song, "Add to Show") instead of re-recording and airing directly;
(2) the **pre-show "Add to Show" now works** by staging the answered Q&A into the
opening playlist and appending its block ids (question → answer → [trailing]) to
the flat `audioBlockIds` sent to Start Show; (3) restoring question decline and
guarding live Q&A insertion against duplicate submissions and stale schedules.

**Deferred — server-side Q&A grouping (Option A):** the pre-show path is
intentionally **flat** (D2): a staged Q&A airs as separate, independently-editable
rows once live (labeled "Question from …" / "Answer to …"), with the trailing song
as an ordinary row — there is **no `spinGroupId` grouping pre-show**. The live path
still groups via `insertListenerQuestionSpin`. Making pre-show Q&As air as one
grouped unit needs a server change (accept grouped blocks at Start Show) and is a
future item; not scheduled.

**Links:** PR #434 · PR #437 (this repo) · plan
`design/features/ama-live-show/implementation-plan.md`.
