# 003-song-intro-uploads — Implementation plan

The design files beside this plan are the truth; this plan only says how to build them.

Two PRs against `develop`, built in order. PR 1 is client-only: the on-device silence trim and the adjustable review & trim screen, still uploading through today's playola-production source-tape endpoints and keeping today's copy, so `develop` stays deployable and never promises "what you record is what airs" while an editor is still in the loop. PR 2 repoints the upload at the main API's 004 intros pipeline, swaps in the new copy, and adds the Library count badge and the Song Intros sheet — it merges only after the monorepo work (004 plus the `songIntroCounts` and per-song intros-list additions) is live in production (Design decision 9). Decisions made while planning: the silence detector is a new `RecordingAnalyzer` dependency client that reads the WAV once through `AVAudioFile` (never raw byte offsets — CoreAudio writes non-44-byte headers) and returns both the auto cut points (20 ms RMS windows against a fixed −45 dBFS threshold, 150 ms padding, falling back to the full range) and a fixed count of 60 waveform bars; the existing `WaveformView` resampling of live meter ticks is wrong for trimming (it truncates 6–11 s takes), so the review waveform renders the PCM-derived bars. Review playback polls an injected `@Dependency(\.continuousClock)` every 30 ms so range-bounded playback is deterministic in tests. The upload service must NOT copy `VoicetrackUploadService`'s polling verbatim: the 120 s cap throws instead of falling through to the create call, a failed poll fails the upload immediately (Design decision 6), and the status endpoint is `/v1/audio-blocks/normalization-status/commentary/:s3Key` — not the voicetrack path. Upload failure is an alert, not a screen: the old inline "Upload Failed"/Retry UI is removed in PR 1 and failures present `.recordingFailedAlert` and restore review & trim (Design decision 12). Every new production Swift file is hand-registered in `project.pbxproj` in BOTH the `PlayolaRadio` and `PlayolaRadio Staging` targets (omitting Staging breaks `make ux-evidence`), and every new test file in `PlayolaRadioTests`.

| PR | Title | Depends on | Hard |
|---|---|---|---|
| 1 | feature: trim silence from song intro recordings and let curators adjust the cut points | — | yes |
| 2 | feature: upload song intros straight to Playola and browse every intro recorded for a song | 1 | yes |

## PR 1 — feature: trim silence from song intro recordings and let curators adjust the cut points

After recording a song intro, the curator reviews a waveform of the whole take with the silence automatically cut: two drag handles mark the cut points, playback previews exactly the selected range, and the handles can be moved if the trim cut too much. "Use Recording" uploads only the selected range. The upload still goes through today's source-tape flow and copy.

**Changes**

- Add `PlayolaRadio/Core/AudioRecording/RecordingAnalyzer.swift`: a `@DependencyClient` struct `RecordingAnalyzer` with `var analyze: @Sendable (URL) async throws -> RecordingAnalysis`, where `RecordingAnalysis` holds `duration: TimeInterval`, `trimStart: TimeInterval`, `trimEnd: TimeInterval`, and `bars: [Float]` (exactly 60 normalized 0…1 values). The live value reads the recorded 44.1 kHz mono WAV in one pass via `AVAudioFile`/`AVAudioPCMBuffer`, computes RMS over 20 ms windows, takes the first and last window above −45 dBFS, pads each side by 150 ms (clamped to the file), and falls back to `[0, duration]` when no window passes. Explicit `testValue` with unimplemented closures. Register in `project.pbxproj` under both `PlayolaRadio` and `PlayolaRadio Staging` targets.
- In `PlayolaRadio/Core/AudioRecording/AudioConverterClient.swift`, add `var exportTrimmedM4A: @Sendable (URL, TimeInterval, TimeInterval) async throws -> URL` that sets `exportSession.timeRange` before exporting; leave `convertToM4A` untouched for voicetracks.
- In `PlayolaRadio/Core/AudioRecording/IntroUploadService.swift`, extend `uploadIntro` to accept the trim range (`trimStart`/`trimEnd`), export via `exportTrimmedM4A`, move temp-M4A deletion into a `defer`, and delete the source WAV only on success — on failure the WAV stays on disk so review & trim still plays and "Use Recording" can retry (Design decisions 7 and 12). Endpoints unchanged in this PR.
- In `PlayolaRadio/Views/Pages/RecordIntroPage/RecordIntroPageModel.swift`: on recording stop run `@Dependency(\.recordingAnalyzer)` and enter review with `trimStart`/`trimEnd`/`bars`, setting `recordingDuration = analysis.duration` (not `audioPlayer.duration()`) and `playbackPosition = analysis.trimStart`; in `onStopTapped()`'s `catch`, delete any partial recording file and reset `recordingPhase = .idle` (plus recording/trim state) so Done and Tap to Record stay usable if `analyze` or `loadFile` throws; add `leadingHandleDragged(toFraction:)` / `trailingHandleDragged(toFraction:)` bounded only by each other, which ALWAYS pause playback first (synchronously cancel `playbackTask`, set `isPlaying = false`, then pause the player — never seek while playing, since the 30 ms poll would read the stale pre-seek `currentTime` and yank the playhead back out of the selection) and clamp the playhead into the new selection; `onPlayPauseTapped()` always seeks before playing — to `trimStart` when `playbackPosition < trimStart || playbackPosition >= trimEnd` (half-open, so Play after the playhead was clamped to exactly `trimEnd` restarts from `trimStart` instead of instantly re-pausing), else to the playhead — and no-ops when `trimEnd <= trimStart`; the 30 ms `continuousClock` tick pauses and resets to `trimStart` at `trimEnd`, and its `!isPlaying` branch resets the playhead to `trimStart` (covers `AVAudioPlayer` natural end-of-file resetting `currentTime` to 0); scrubber `seekTo` converts selection-relative time into absolute file time `trimStart + relative`, clamped to `[trimStart, trimEnd]`; elapsed shows `0:00`…`trimEnd − trimStart`; `onReRecordTapped()` also resets `trimStart`, `trimEnd` and `bars`; `onDiscardTapped()` guards `uploadStatus == nil`, sets `isPlaying = false` and pauses the player alongside `stopPlaybackUpdates()` so cancelling the discard confirmation mid-preview doesn't leave audio playing into the trimmed-off tail.
- In `RecordIntroPageModel.swift`, `onAcceptRecordingTapped()` (the real name — not `useRecordingTapped`): before setting any upload status and before the first `await`, guard re-entrancy (`uploadStatus == nil`), unwrap `recordingURL` and `auth.jwt`, and reject selections under 600 ms or over 300 s with `.recordingFailedAlert` (Design decision 3) — the `url`/`jwt` guards move out of `startUpload()` (today they sit after `await audioPlayer.stop()`, and a `nil` jwt there would strand the page with `uploadStatus` set and every button hidden); pass `url`, `jwt` and the trim range into `startUpload` → `IntroUploadService.uploadIntro`, setting `uploadStatus` synchronously before the first `await` so a double-tap cannot start two uploads.
- Upload failure per Design decision 12: when `startUpload()` catches an error, clear `uploadStatus = nil` and present `.recordingFailedAlert(error.localizedDescription)`, restoring review & trim; remove the old inline failed UI — `shouldShowRetryButton`, `onRetryTapped()`, and the inline retry/discard branch in `uploadSection` all go away.
- Lock the page outside active review: gate Try Again, Discard, Use Recording, drag-handle interaction, play/pause, and `seekTo` on `uploadStatus == nil` (not `isUploading`, which is false for `.completed`), so uploading AND success both stay locked; hide `instructionsSection` whenever `recordingPhase == .review`; show the playback row and trim hint only in review with `uploadStatus == nil`; render upload progress/spinner and the completion view in the central area (replacing `mainButtonSection` and `buttonLabelSection`), not at the bottom edge.
- In `PlayolaRadio/Views/Pages/RecordIntroPage/RecordIntroPageView.swift`: new `TrimWaveformView` (same folder, registered in both app targets) rendering the 60 bars inside a `#1A1A1A` rounded card per the mockups, dimming bars outside the selection, and the two white drag handles; handle dragging is ONE `DragGesture` on the whole waveform that picks the nearer handle at drag start (ties when `trimStart == trimEnd` broken by drag direction) — never two stacked per-handle hit targets, which weld shut when both handles meet at an edge and the top one clamps both ways; playback row per the mockup (circular play button, elapsed, slider, total — no rewind) directly below the waveform, trim hint below it; Discard and Use Recording become text-only pills (the current `trash`/`checkmark` icons go away, per the mockup); the centered upload progress/status section keeps `.padding(.horizontal, 20)` (it loses `bottomSection`'s padding when it moves). Views contain no control flow — all conditional content comes from model properties.
- Update the existing `RecordIntroPageTests` the above breaks — `testOnStopTappedStopsRecordingAndChangesPhase`, `testSecondStopDoesNotStopTheRecorderAgain`, `testOnAcceptRecordingTappedStartsUpload`, `testUploadSuccessCallsOnUploadCompleted` now inject `recordingAnalyzer` and valid trim bounds, and the obsolete `.failed`/`onRetryTapped` tests are replaced per the Tests list.
- Cancel `recordingTask`/`playbackTask` and stop the player in `viewDisappeared()`. Report caught non-cancellation, non-connectivity errors via the app's error reporting.
- Add the 2-PR effort to `LONG_RUNNING.md` (PR 2 gated on server 004 + the two additions live in production); add `changelog.d/trim-song-intro-silence.md`; record UX evidence for the review & trim screen and publish it after the PR opens.

**Tests**

- `RecordingAnalyzerTests`: a fixture WAV with 1 s silence – 2 s tone – 1 s silence yields trim points at the tone bounds ±150 ms padding.
- `RecordingAnalyzerTests`: an all-silence fixture yields `trimStart == 0`, `trimEnd == duration`.
- `RecordingAnalyzerTests`: `bars.count == 60` regardless of take length.
- `AudioConverterClientTests`: `exportTrimmedM4A` of a 1 s range from a 3 s fixture produces a file within AAC frame tolerance of 1 s.
- `RecordIntroPageTests`: stopping a recording runs the analyzer and enters review with its cut points.
- `RecordIntroPageTests`: an analyzer failure on stop deletes the partial file, resets to idle, and keeps the Done button available.
- `RecordIntroPageTests`: dragging the leading handle past the trailing handle clamps to it, and the playhead is clamped into the new selection.
- `RecordIntroPageTests`: with the test clock, playback started inside the selection pauses and resets at `trimEnd`, and play with the playhead at exactly `trimEnd` (after a clamp) or beyond it seeks back to `trimStart`.
- `RecordIntroPageTests`: `onAcceptRecordingTapped()` with a nil jwt uploads nothing and leaves the review controls usable (`uploadStatus` stays nil).
- `RecordIntroPageTests`: a handle drag during playback pauses playback before the clamp.
- `RecordIntroPageTests`: dismissing the discard confirmation mid-preview leaves playback paused.
- `RecordIntroPageTests`: `seekTo` maps selection-relative time to absolute file time clamped to the selection.
- `RecordIntroPageTests`: adjusted `trimStart`/`trimEnd` are the values passed to `introUploadService.uploadIntro`.
- `RecordIntroPageTests`: `onAcceptRecordingTapped()` with a 400 ms selection presents `.recordingFailedAlert` and uploads nothing.
- `RecordIntroPageTests`: `onAcceptRecordingTapped()` with a selection over 300 s presents `.recordingFailedAlert` and uploads nothing.
- `RecordIntroPageTests`: a double-tap of `onAcceptRecordingTapped()` starts exactly one upload.
- `RecordIntroPageTests`: while uploading and on `.completed`, the Try Again / Discard / Use Recording / handle / playback flags are all false and `onReRecordTapped()` leaves `recordingURL` intact.
- `RecordIntroPageTests`: an upload failure clears `uploadStatus`, restores the review & trim controls, presents `.recordingFailedAlert`, and tapping Use Recording again starts a fresh upload.
- `RecordIntroPageTests`: `viewDisappeared()` cancels playback.
- `IntroUploadServiceTests`: the uploaded file is the trimmed export; on success the temp M4A and source WAV are both removed; on failure only the temp M4A is removed and the source WAV is preserved.

**Screenshots it must match**

- `screenshots/record-intro--review-trim.png`
- `screenshots/record-intro--flip-prompt.png`
- `screenshots/record-intro--countdown.png`

**"Done when" items it delivers**

- 1. Recording an intro from the Library trims the silence: the review playback starts on the
- 2. The review screen shows the cut points as drag handles on the waveform; moving a handle
- 7. A take whose trimmed selection is shorter than 0.6 seconds is rejected with an error before upload.

## PR 2 — feature: upload song intros straight to Playola and browse every intro recorded for a song

Once merged (only after the server's 004 pipeline and the two additions are live in production), an uploaded intro goes straight into the station's rotation with no editor: the record page gets the new copy and upload statuses, every Library song keeps its mic button with a count badge, and tapping a badged song opens a sheet listing its intros with in-place playback and "Record New Intro".

**Changes**

- In `PlayolaRadio/Core/API/APIClient.swift` + `APIClient+Live.swift`: repoint `getIntroPresignedURL` to `Config.shared.baseUrl` `POST /v1/stations/:stationId/intros/presigned-url` with body `{"originalFilename": "take.m4a"}` (constant filename — song titles with special characters must never reach the body); add `getIntroStatus` hitting `GET /v1/audio-blocks/normalization-status/commentary/:s3Key`, building its URL through a small internal helper that percent-encodes the whole `s3Key` as one segment via `.alphanumerics` (the voicetrack path and its per-station route are NOT reused), exposed for direct testing; add `createIntro` (`POST /v1/stations/:stationId/intros`) using an `Encodable` parameter struct like `CreateVoicetrackParameters` (a `[String: String]` body cannot carry the `Int` `durationMS`), omitting `title`, decoding `AudioBlock` with `sharedIsoDecoder`, and surfacing server errors via `parsePlayolaErrorMessage`; add `getSongIntros` (`GET /v1/stations/:stationId/intros?songAudioBlockId=:id` → `[AudioBlock]`); delete `createIntroSourceTape` and `getArtistRecordingAudioBlockIds` and every remaining playola-production intro call (Design decision 4).
- Add optional `songIntroCounts: [String: Int]?` to the library response model next to `songIdsWithSongIntros`.
- In `PlayolaRadio/Core/AudioRecording/IntroUploadService.swift`: statuses `.trimming` → `.uploading(progress:)` → `.processing` → `.saving` → `.completed(AudioBlock)`; `.failed(String)` is dropped from the enum — failures throw, and `RecordIntroPageModel` catches them into `.recordingFailedAlert` per PR 1; pipeline = presigned URL → S3 PUT → poll `getIntroStatus` every 2 s to a 120 s cap using `@Dependency(\.continuousClock)`, throwing a timeout error at the cap and failing immediately on any poll error (Design decision 6); then `createIntro`. A retry re-runs the whole pipeline with a fresh presigned key (Design decision 7). Rewrite the existing `IntroUploadServiceTests` cases built on `createIntroSourceTape` and the `"\(songTitle).m4a"` filename (lines 20–133) around the new pipeline, including one asserting the presigned-URL request always carries the constant `"take.m4a"`.
- In `RecordIntroPageModel.swift` / `RecordIntroPageView.swift`: instruction, status and success copy per Design decision 5 (status labels Trimming… / Uploading… / Processing… / Saving…, with the Unicode ellipsis); success adds the subtitle "Your intro will start airing soon." as its own model property and uses the outline `checkmark.circle` icon per `record-intro--success.png` (today's `.fill` goes); success no longer auto-dismisses — Done (shown in idle and success only, Design decision 11) closes the page; make `audioBlockId` a non-optional `String` (its only caller always has one, and `#Preview("Idle")` updates from `audioBlockId: nil` to a sample id); update the existing tests the renames break — `testUploadStatusTransitionsReflectedInProperties` and the `.converting` reference at `RecordIntroPageTests.swift:84` to the new statuses, `testShouldShowDoneButtonTrueOnlyInIdlePhase` / `testShouldShowDoneButtonFalseWhenUploading` to idle+success visibility.
- In `PlayolaRadio/Views/Pages/LibraryPage/LibraryPageModel.swift` + `LibraryPageView.swift`: drop the `getArtistRecordingAudioBlockIds` fetch and `uploadedIntroSongIds`; keep a single `songIntroCounts: [String: Int]` sourced from the library response (a song only in `songIdsWithSongIntros` displays as 1), bumped by the existing upload-completed callback and overwritten on every reload; every non-pending row shows the mic button, with the red count badge — a capsule whose min-width equals its height, so two-digit counts don't clip — when the count ≥ 1; tap with 0 presents `.recordIntroPage`, tap with ≥ 1 presents the new `.songIntrosSheet` (Design decisions 1–2). Update the existing `LibraryPageTests` these deletions break (line 45 and the 747–795 / 818–826 blocks referencing `getArtistRecordingAudioBlockIds`, `songIdsWithSongIntros` and `uploadedIntroSongIds`).
- New `PlayolaRadio/Views/Pages/SongIntrosSheet/` (`SongIntrosSheetModel.swift`, `SongIntrosSheetView.swift` registered in both app targets, `SongIntrosSheetTests.swift` in `PlayolaRadioTests`): song header, "N INTROS" count header ("1 INTRO" singular), newest-first rows with duration stacked below "Recorded <MMM d, yyyy>" on the leading side and still visible on the active row (per the mockup — not `MusicCategoryDetailPageView`'s trailing layout), play/pause per row with the active row expanding an inline scrubber via `SongPreviewPlayer` (mirroring `MusicCategoryDetailPageModel`), loading / inline error + Retry / defensive empty states per the mockups, top-left X close button, and "Record New Intro". `viewAppeared()` guards `auth.jwt == nil` without leaving `isLoading` stuck; `viewDisappeared()` stops the preview (covers X and swipe-down); `preview.onPlaybackError` feeds `presentedAlert` with `.playolaAlert($model.presentedAlert)` on the view; caught non-network, non-cancellation errors are reported via the error-reporting dependency.
- Add the `songIntrosSheet` case to `PlayolaSheet` and wire it in `MainContainer.swift` / `MainContainerModel.swift`. "Record New Intro" stops `SongPreviewPlayer`, dismisses the sheet, and presents `.recordIntroPage` from the sheet's `onDismiss` via `MainContainerModel.standardSheetDismissed()` — never by swapping `presentedSheet` directly across the `.sheet` / `.fullScreenCover` modifiers in one write. The upload-completed count bump threads through to `LibraryPageModel` unchanged.
- Update `LONG_RUNNING.md` (gate cleared, effort done); add `changelog.d/upload-song-intros-to-playola.md`; record UX evidence for the Library badges, the Song Intros sheet, and the upload flow.

**Tests**

- `APIClientTests`: the extracted `getIntroStatus` URL helper percent-encodes `intros/stationId/uuid.m4a` as one path segment (`%2F`, no double-encoding).
- `APIClientTests`: `createIntro`'s request body carries `s3Key`, integer `durationMS` and `songAudioBlockId`, and omits `title`.
- `IntroUploadServiceTests`: with the test clock, statuses advance trimming → uploading → processing → saving → completed.
- `IntroUploadServiceTests`: still-processing at the 120 s cap throws a timeout — `createIntro` is never called.
- `IntroUploadServiceTests`: a poll error fails the upload immediately.
- `RecordIntroPageTests`: a failed upload then a second Use Recording tap requests a fresh presigned URL end to end through the model.
- `LibraryPageTests`: counts come from `songIntroCounts`, a song only in `songIdsWithSongIntros` shows 1, and a reload overwrites the local bump.
- `LibraryPageTests`: the upload-completed callback bumps the song's count without a reload.
- `LibraryPageTests`: tapping the mic with 0 intros presents `.recordIntroPage`; with ≥ 1, `.songIntrosSheet`.
- `MainContainerTests`: `standardSheetDismissed()` dispatches the pending `.recordIntroPage` after `.songIntrosSheet` closes (same pattern as the `seriesPicker` tests).
- `SongIntrosSheetTests`: a successful load lists intros newest first, the header reads "N INTROS" / "1 INTRO", and rows format "Recorded <MMM d, yyyy>".
- `SongIntrosSheetTests`: a failed load shows the inline error, and Retry refetches.
- `SongIntrosSheetTests`: an empty result shows the empty state.
- `SongIntrosSheetTests`: `viewDisappeared()` stops preview playback.
- `SongIntrosSheetTests`: "Record New Intro" stops preview playback and requests the recorder via the sheet-dismissed handoff.
- `SongIntrosSheetTests`: a `preview.onPlaybackError` sets `presentedAlert`.
- `LibraryPageTests`: an upload completed from a recorder opened through the Song Intros sheet handoff bumps that song's count (Done-when item 5).
- `RecordIntroPageTests`: the instruction copy, status labels and success subtitle match Design decision 5's strings.
- `RecordIntroPageTests`: success exposes the Done button and does not auto-dismiss.
- `RecordIntroPageTests` (regression, touched-area): the full `RecordIntroPage` suite passes after the status and copy updates.

**Screenshots it must match**

- `screenshots/library-broadcast--intro-badges.png`
- `screenshots/song-intros-sheet--loaded.png`
- `screenshots/song-intros-sheet--loading.png`
- `screenshots/song-intros-sheet--error.png`
- `screenshots/song-intros-sheet--empty.png`
- `screenshots/record-intro--idle.png`
- `screenshots/record-intro--processing.png`
- `screenshots/record-intro--success.png`

**"Done when" items it delivers**

- 3. After an upload completes, the success message says the intro will start airing soon, and
- 4. Tapping the mic on a song with intros opens a sheet listing each intro with recorded date
- 5. "Record New Intro" from the sheet opens the recorder, and the new intro raises the song's
- 6. Tapping the mic on a song with no intros opens the recorder directly.
- 8. The upload goes to the main Playola API (an intro recorded after this ships appears in the

<!-- factory: finished plan for design 1f3f465f80ada77a4cfa0df6937d005e47ca8a0b53153d665abcc767e18d7c3e, plan c62435dd087ea7605ae096bb19b4b1742c9bd2b4e8f5a368cda8f6e59214cec6. Any edit to this file or the design undoes it; run "factory finalize" again. -->
