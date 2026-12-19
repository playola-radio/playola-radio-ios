# 004-song-intros-from-music — Implementation plan

The design files beside this plan are the truth; this plan only says how to build them.

One PR against `develop`. It deploys safely on its own: recording already runs on live endpoints, the badge uses the library response the server already sends, and the old Library page it deletes has no entry point. `MusicCategoryDetailPageModel` (one model for both All Songs and the category pages) gains the intro counts and the "Intros" tap. That logic is ported from `LibraryPageModel` (`recordIntroButtonTapped`, `presentRecorder(for:)`, `introCounts(from:)`), which is then deleted with its view and tests. Decisions made while planning: `SongIntrosSheetModel` takes the song as an `AudioBlock` instead of a `LibrarySong`, because once the Library page is gone the Music rows (which hold `AudioBlock`s) are its only caller, so no adapter is needed. The count badge reuses the Library page's `IntroCountBadge` look (a `playolaRed` capsule, min 16 pt, so it grows for two digits). Counts are fetched in the detail model's `viewAppeared()` and never block the song list. Every caught error other than a cancellation or a `NetworkErrorClassifier.isNetworkError` error is reported, following `SongIntrosSheetModel.loadIntros()`. The new tests go in a new file, `MusicCategoryDetailPageIntrosTests.swift`, because `MusicCategoryDetailPageTests.swift` is already 966 lines against SwiftLint's 1000-line `file_length` / `type_body_length` limit. So `project.pbxproj` gains that one test file (the `PlayolaRadioTests` target only) and loses the three `LibraryPage` files (from the `PlayolaRadio`, `PlayolaRadio Staging` and `PlayolaRadioTests` targets).

| PR | Title | Depends on | Hard |
|---|---|---|---|
| 1 | feature: record song intros from your station's music list | — | no |

## PR 1 — feature: record song intros from your station's music list

Every song row under Station → Music (All Songs and each category) gets an "Intros" button, with a red badge counting the song's intros. Tapping it on a song with no intros opens the recorder. On a song with intros it opens the Song Intros sheet, whose "Record New Intro" opens the recorder. An upload bumps the badge in place. The old, unreachable Library page is removed.

**Changes**

- Before writing Swift, invoke `pfw-observable-models`, `pfw-dependencies`, `pfw-sharing`, `pfw-testing`, `pfw-custom-dump` and `pfw-modern-swiftui`, as the repo `CLAUDE.md` requires.
- `PlayolaRadio/Views/Pages/MusicCategoryDetailPage/MusicCategoryDetailPageModel.swift`, dependencies and shared state: add `@ObservationIgnored @Dependency(\.api) var api` and `@ObservationIgnored @Dependency(\.errorReporting) var errorReporting`. Add a `// MARK: - Shared State` section with `@ObservationIgnored @Shared(.auth) var auth` and `@ObservationIgnored @Shared(.mainContainerNavigationCoordinator) var mainContainerNavigationCoordinator`.
- Same model, properties: add `var songIntroCounts: [String: Int] = [:]`, keyed by `AudioBlock.id`. Empty means unknown, which covers both loading and failed.
- Same model, `viewAppeared()`: after the existing analytics track, `await loadIntroCounts()`.
- Same model, `private func loadIntroCounts()`:
- - Without `auth.jwt`, return.
- - Call `api.getStationLibrary(jwt, stationId)` and set `songIntroCounts` from the ported `introCounts(from:)`. Use `songIntroCounts` when present; otherwise each id in `songIdsWithSongIntros` with no positive count becomes 1.
- - On error: if it's a cancellation (the `Task.isCancelled || CancellationError || URLError.cancelled` check `SongIntrosSheetModel` uses), return. Otherwise reset `songIntroCounts = [:]` (so a failed refresh enters the unavailable state: no badge, tap opens recorder directly), show no alert, and report it with `errorReporting.reportError` (tags from `NetworkErrorClassifier.errorTags(for:)` plus `operation: "getStationLibrary"`), unless `NetworkErrorClassifier.isNetworkError(error)`.
- Same model, view helpers:
- - `introCount(for block: AudioBlock) -> Int` returns `songIntroCounts[block.id] ?? 0`.
- - `introsButtonLabel: String` returns `"Intros"`.
- - `introCountBadgeText(for:) -> String` returns the count as a string.
- - `introCountBadgeOpacity(for:) -> Double` is 1 when the count is above 0, else 0.
- - `introsButtonAccessibilityLabel(for:)` returns `"Intros for <title>"`, plus `", <N> recorded"` when the count is above 0.
- Same model, user action `introsButtonTapped(_ block: AudioBlock) async`:
- - First `await preview.stop()`, the same call `viewDisappeared()` already makes.
- - If `introCount(for: block) > 0`: build `SongIntrosSheetModel(stationId: stationId, song: block)`, set its `onRecordNewIntro` to `{ [weak self] in self?.presentRecorder(for: block) }`, and set `mainContainerNavigationCoordinator.presentedSheet = .songIntrosSheet(model)`.
- - Otherwise call `presentRecorder(for: block)`.
- Same model, `private func presentRecorder(for block: AudioBlock)`: build `RecordIntroPageModel(songTitle: block.title, songArtist: block.artist, songImageUrl: block.imageUrl, stationId: stationId, audioBlockId: block.id)`, set `onUploadCompleted = { [weak self] in self?.songIntroCounts[block.id, default: 0] += 1 }`, and present `.recordIntroPage(model)`.
- `PlayolaRadio/Views/Pages/MusicCategoryDetailPage/MusicCategoryDetailPageView.swift`, in `songRow`: after the trailing duration, add the Intros pill to match `screenshots/music-all-songs--with-intro-counts.png`.
- - Pill: 78×32 capsule on the control surface colour, a 13 pt `mic` SF Symbol, and `model.introsButtonLabel` in Inter semibold 12, white.
- - Badge: the `IntroCountBadge` view moved here from `LibraryPageView.swift` as a `private struct`. Put it inside the `Button`'s `label`, as `.overlay(alignment: .topTrailing)` on the pill, with `model.introCountBadgeText(for:)`, `.opacity(model.introCountBadgeOpacity(for:))` and `.accessibilityHidden(true)`, so VoiceOver never reads a hidden "0" or the count twice.
- - The button calls `Task { await model.introsButtonTapped(block) }`, with `.accessibilityLabel(model.introsButtonAccessibilityLabel(for:))`.
- - Trailing clearance: add `.padding(.trailing, 28)` to `songList`, inside the outer `.padding(.horizontal, 16)` (as `LibraryPageView.swift` did). `sortControls` stays at 16 pt. This way rows, dividers, the scrubber, the pill and a two-digit badge all clear the `SectionIndexView` overlay and its drag gesture, matching the screenshots.
- - The row stays at 68 pt (94 pt while playing), keeps the duration-before-pill order, and keeps the pill on the playing row. The view gets no `if`, ternary or `switch`.
- New test file `PlayolaRadio/Views/Pages/MusicCategoryDetailPage/MusicCategoryDetailPageIntrosTests.swift`, a `@Suite(.freshSharedState) @MainActor struct MusicCategoryDetailPageIntrosTests`, registered in `project.pbxproj` for the `PlayolaRadioTests` target only. All the new tests below go here; `MusicCategoryDetailPageTests.swift` is unchanged.
- `PlayolaRadio/Views/Pages/SongIntrosSheet/SongIntrosSheetModel.swift`: change `init(stationId:song:)` and `let song` from `LibrarySong` to `AudioBlock`. `songTitle`, `songArtist`, `songImageUrl` and `getSongIntros(jwt, stationId, song.id)` keep their meaning. Update the `#Preview` in `SongIntrosSheetView.swift` to use `AudioBlock.mockWith(...)`.
- Delete `PlayolaRadio/Views/Pages/LibraryPage/` (`LibraryPageModel.swift`, `LibraryPageView.swift`, `LibraryPageTests.swift`) and all of its `PBXBuildFile`, `PBXFileReference`, group and Sources-phase entries in `PlayolaRadio.xcodeproj/project.pbxproj`. Keep any unrelated Xcode churn out of the diff.
- `extension PlayolaAlert { static func libraryError(_:) }` goes with `LibraryPageModel.swift`. Nothing else calls it: `CuratorSongPickerPageModel`'s `libraryError` is a local variable. Don't touch `CuratorSongPickerPageModel.swift`.
- Keep `LibrarySong`, `LibraryResponse`, `getStationLibrary` and the library-request API calls. The counts use `getStationLibrary`; the request calls are for the later add/remove design.
- `LONG_RUNNING.md`:
- - "Artist 3-tab IA", step 3: mark sub-step b (song intros) ✅ "(design 004)", and update the Active table row to match. Don't depend on a PR number that doesn't exist yet. Sub-steps c (library add/remove) and d (Listeners inbox) stay open.
- - "Artist 3-tab IA", Merge gate bullet: drop "song intros (3b)" from the list of features unreachable today. Soak bullet: change "3b–3d" to "3c–3d".
- - "Song intro uploads", detail section: mark step 3 ✅; change Status to "waiting only on the two server additions"; change Reachability to "restored: Station → Music rows (004)".
- - "Song intro uploads", Active table row: replace the "**Not reachable yet:** … puts an "Intros" button on Station → Music song rows." sentences with "Reachable from the "Intros" button on Station → Music song rows (004)."; keep the server-additions sentence.
- - Bump "Last updated".
- `design/DESIGN_STATUS.md`: change `oLVFi` and `W6TLjP` from Proposed to Implementing, and drop "but unreachable until 004" from the 003 section note.
- Add `changelog.d/record-song-intros-from-music.md` with a `### Changes` bullet such as "Record intros for your songs again: tap Intros on any song in your station's Music list; a red badge shows how many it has." Run `make changelog-check`.
- UX evidence:
- - Create the case with `make ux-evidence-new CASE=song-intros-from-music CLASSIFICATION=visual BEFORE=required`.
- - Its setup opens the owner's staging station as a curator; its flow goes Station tab → Music → All Songs.
- - Record it with `make ux-evidence CASE=song-intros-from-music` and publish after the PR opens with `make ux-evidence-publish PR=<number>`.
- Run `make format`, `make lint`, and the full test suite (`xcodebuild test`) before pushing.

**Tests**

- `MusicCategoryDetailPageIntrosTests`: `viewAppeared` with `getStationLibrary` returning `songIntroCounts: ["a": 3]` sets `songIntroCounts` to `["a": 3]` (`expectNoDifference`).
- `MusicCategoryDetailPageIntrosTests`: `viewAppeared` with `songIntroCounts: nil` and `songIdsWithSongIntros: ["a"]` gives `introCount(for: a) == 1`.
- `MusicCategoryDetailPageIntrosTests`: a mixed response, `songIntroCounts: ["a": 3, "c": 0]` and `songIdsWithSongIntros: ["a", "b", "c"]`, gives counts a = 3, b = 1, c = 1.
- `MusicCategoryDetailPageIntrosTests`: when `getStationLibrary` throws a non-network error, `songIntroCounts` stays empty, `presentedAlert` stays nil, and `errorReporting.reportError` is called once with `tags["operation"] == "getStationLibrary"`.
- `MusicCategoryDetailPageIntrosTests`: after a successful `viewAppeared` load, a failed refresh resets `songIntroCounts` to `[:]` (no badge, `introsButtonTapped` opens `.recordIntroPage`), and a subsequent successful refresh restores the counts.
- `MusicCategoryDetailPageIntrosTests`: a cancelled `getStationLibrary` leaves `songIntroCounts` unchanged and reports nothing. Mirror `SongIntrosSheetTests.testCancelledLoadNeitherShowsTheErrorNorReports`: the stub runs `withUnsafeCurrentTask { $0?.cancel() }` and throws a plain non-cancellation error, `viewAppeared()` runs inside `Task { … }.value`, and `reportError` records an `Issue` if called, so the `Task.isCancelled` branch is what's exercised.
- `MusicCategoryDetailPageIntrosTests`: when `getStationLibrary` throws a `URLError(.notConnectedToInternet)`, nothing is reported.
- `MusicCategoryDetailPageIntrosTests`: `introCountBadgeOpacity` is 0 for a song with no count and 1 for a song with count 2, and `introCountBadgeText` is `"2"`.
- `MusicCategoryDetailPageIntrosTests`: `introsButtonAccessibilityLabel` is `"Intros for Whiskey Sunset"` with no count and `"Intros for Whiskey Sunset, 3 recorded"` with 3.
- `MusicCategoryDetailPageIntrosTests`: `introsButtonTapped` on a song with count 0 presents `.recordIntroPage`, with `audioBlockId`, `songTitle` and `songArtist` from the block.
- `MusicCategoryDetailPageIntrosTests`: `introsButtonTapped` on a song with count 2 presents `.songIntrosSheet` for that block's id.
- `MusicCategoryDetailPageIntrosTests`: calling the presented recorder's `onUploadCompleted` raises that song's `introCount` by 1.
- `MusicCategoryDetailPageIntrosTests`: on a song with count 2, `introsButtonTapped` then the sheet's `onRecordNewIntro()` presents a recorder whose `onUploadCompleted` raises the count to 3.
- `MusicCategoryDetailPageIntrosTests`: `introsButtonTapped` while that song's preview is active leaves `isActive(block) == false`.
- `MainContainerTests.songIntrosSheetOpensTheRecorderOnlyAfterItHasDismissed`: rewrite it to drive `MusicCategoryDetailPageModel` (`songIntroCounts = ["song-1": 2]`, `introsButtonTapped(AudioBlock.mockWith(id: "song-1"))`) instead of the deleted `LibraryPageModel`. The assertions are unchanged.
- `SongIntrosSheetTests`: build the sheet from `AudioBlock.mockWith(...)` instead of `LibrarySong.mockWith(...)`. Every existing assertion still passes.

**Screenshots it must match**

- `screenshots/music-all-songs--with-intro-counts.png`
- `screenshots/music-all-songs--counts-unavailable.png`

**"Done when" items it delivers**

- 1. Every song row on Station → Music → All Songs, and on every category, shows an "Intros"
- 2. A song that has intros shows a red count badge on its Intros button; a song with none shows
- 3. Tapping Intros on a song with no intros opens the Record Intro page for that song.
- 4. Tapping Intros on a song with intros opens the Song Intros sheet for that song, and "Record
- 5. After an intro uploads, that song's badge goes up by one without leaving the page.
- 6. Tapping Intros while a song preview is playing stops the preview.
- 7. If the intro counts can't be loaded, the rows still show the Intros buttons (no badges, no
- 8. The old Library page is gone from the app.

<!-- factory: finished plan for design a47f938cc75189db8de22f123db5376a488445797a8c8366e2907d682d85f0d2, plan 12fc85d2cc1a0fcff5a23e7ecc9e7c8a9a2bc31f228dffefc0ed64c88a80544e. Any edit to this file or the design undoes it; run "factory finalize" again. -->
