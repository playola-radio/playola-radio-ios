# 005-tapes-in-library — Implementation plan

The design files beside this plan are the truth; this plan only says how to build them.

One PR against `develop`. It is small enough to review at once, and splitting it would leave a tape screen whose screenshot (with its share button) no PR could match. **Cross-repo prerequisite:** the playola server PR must be merged to the server's `develop` first. It fixes the renderer permission, adds `shareUrl` to the tape responses (ApiContract.md §1), and makes demo tape URLs point at the S3 stand-in. It must merge first because `Tape.shareUrl` is non-optional and the demo backend runs server `develop`. With the server change on `develop` but not yet in production, the app still deploys safely: production returns no `shareUrl`, the decode fails, and the row stays hidden, so nothing half-works. The App Store release still waits on the release gate in Design.md. Decisions made while planning: the row copy and the date/length formatting live in one `Tape.displayText(stations:)` helper that the list and the tape screen share. The MP4 download is a new `TapeVideoDownloader` dependency, so tests never touch the network. `ShareSheetModel` gains a `fileURLs` list rather than switching `items` to `[Any]`, so its `Hashable` conformance and every existing caller stay as they are. The Library's tapes are loaded with the presets in `viewAppeared()`, and the list and tape screens never fetch them again. The demo backend is a copy of production data, and production has no completed tape, so the PR adds `make demo-tape` as the stand-in for the tape renderer. It inserts one `completed` tape for the dev-login user and uploads a small committed fixture MP4 and poster into the server demo's local S3 stand-in (`127.0.0.1:10090`) at the keys the server derives. This relies on the server change in the cross-repo prerequisite: with `AWS_ENDPOINT_URL_S3` set (only in the demo), tape artifact URLs point at the stand-in, and `TAPES_BUCKET` is set in `docker/demo/compose.env`. The stand-in keeps nothing across restarts, so run `make demo-tape` again after the demo backend restarts.

| PR | Title | Depends on | Hard |
|---|---|---|---|
| 1 | feature: watch and share your on-air tapes from Your Library | — | no |

## PR 1 — feature: watch and share your on-air tapes from Your Library

A listener with a completed tape sees a "Your Tapes" row on Your Library. It opens a list of their tapes. Tapping one stops the radio and plays the video. "Share this tape" opens the iOS share sheet with the video file and its web link. Listeners without a completed tape see Your Library unchanged.

**Changes**

- Before writing Swift, invoke `pfw-observable-models`, `pfw-dependencies`, `pfw-sharing`, `pfw-testing`, `pfw-custom-dump`, `pfw-modern-swiftui` and `pfw-issue-reporting`, as the repo `CLAUDE.md` requires.
- New `PlayolaRadio/Models/Tape.swift`:
- - `enum TapeStatus: String, Decodable, Sendable, Equatable { case pending, processing, completed, failed, unknown }` with the `init(from:)` fallback to `.unknown` that `GiveawayStatus` uses.
- - `struct Tape: Decodable, Sendable, Equatable, Hashable, Identifiable` with exactly the fields in ApiContract.md "Client model": `id`, `stationId`, `status`, `recordedAt: Date`, `durationMS: Int?`, `videoUrl: URL?`, `posterUrl: URL?`, `shareUrl: URL`, `seenAt: Date?`.
- - `var isWatchable: Bool`: `status == .completed && videoUrl != nil && posterUrl != nil`.
- - `struct TapeDisplayText: Equatable { let title: String; let subtitle: String }` and `func displayText(stations: [PlayolaPlayer.Station], calendar/locale defaults) -> TapeDisplayText`. Find the station with `stations.first { $0.id == stationId }`. If found, title = `station.curatorName` and subtitle = `"<station.name> · <date> · <length>"`. If not, title = `"On-Air Tape"` and subtitle = `"<date> · <length>"`. Date = `recordedAt` as `"MMM d"` ("Dec 12") in the device time zone. Length = `durationMS` rounded to whole seconds as `m:ss` ("0:42"); leave out the length and its separator when `durationMS` is `nil`.
- - `static func mockWith(...)` with defaults, for tests and previews, following `AudioBlock.mockWith`.
- `PlayolaRadio/Core/API/APIClient.swift`: add `var getTapes: @Sendable (_ jwtToken: String) async throws -> [Tape]` and `var markTapeSeen: @Sendable (_ jwtToken: String, _ tapeId: String) async throws -> Void`, each with a doc comment, in the same default-closure style as the neighbouring endpoints.
- `PlayolaRadio/Core/API/APIClient+Live.swift`: `getTapes` → `authenticatedGet(path: "/v1/tapes", token:)`. `markTapeSeen` → `authenticatedPostVoid(path: "/v1/tapes/\(tapeId)/seen", token:)` with no body.
- New `PlayolaRadio/Core/Tapes/TapeVideoDownloader.swift`: an `@DependencyClient struct TapeVideoDownloader: Sendable { var download: @Sendable (_ videoUrl: URL, _ tapeId: String) async throws -> URL }`, registered as `\.tapeVideoDownloader`.
- - `liveValue`: `URLSession.shared.download(from: videoUrl)`. Fail with `URLError(.badServerResponse)` unless the response is HTTP 200–299. Move the file to `FileManager.default.temporaryDirectory.appendingPathComponent("\(tapeId).mp4")`, replacing any file already there with `FileManager.default.replaceItemAt` (or `moveItem` when none exists), and return that URL. The `.mp4` extension is required: share targets pick the file type from it.
- - `testValue`: unimplemented, which `@DependencyClient` gives by default.
- `PlayolaRadio/Views/Reusable Components/PlayolaSheet.swift`: add `import Foundation`. `ShareSheetModel` gains `var fileURLs: [URL] = []`, included in `==` and `hash(into:)`. Add an `init(items: [String], fileURLs: [URL] = [])` so existing `ShareSheetModel(items:)` callers compile unchanged.
- `PlayolaRadio/Views/Pages/MainContainer/MainContainer.swift`, in the `.share` case: `ShareSheet(items: shareModel.fileURLs.map { $0 as Any } + shareModel.items.map { $0 as Any })`.
- `PlayolaRadio/Core/Navigation/MainContainerNavigationCoordinator.swift`: add `case yourTapesPage(YourTapesPageModel)` and `case tapePage(TapePageModel)` to `Path`, with `destinationView` cases returning `YourTapesPageView(model:)` and `TapePageView(model:)`.
- `PlayolaRadio/Views/Pages/YourLibraryPage/YourLibraryPageModel.swift`:
- - Dependencies: add `@Dependency(\.api)` and `@Dependency(\.errorReporting)`. Shared state: add `@Shared(.auth)`, both `@ObservationIgnored`. This model does not read station lists.
- - Properties: `private(set) var tapes: [Tape] = []`, holding watchable tapes only, newest `recordedAt` first. Add `private(set) var tapesUserID: String?`, the `auth.currentUser?.id` that `tapes` was loaded for.
- - `viewAppeared()`: run `presetsModel.loadPresetsIfNeeded()` and `loadTapes()` concurrently (`async let`), so the row never waits on presets.
- - `private func loadTapes()`:
- - - If `auth.currentUser?.id != tapesUserID` (signed out, or another account signed in), set `tapes = []` and `tapesUserID = auth.currentUser?.id` first. Key it by user id, not the raw token, so a token refresh doesn't blink the row.
- - - Without `auth.jwt`, return.
- - - Otherwise fetch `api.getTapes(jwt)`. After the `await`, `guard auth.jwt == jwt` (drop a late response for an account that is gone), then set `tapes = response.filter(\.isWatchable).sorted { $0.recordedAt > $1.recordedAt }`.
- - - On error, leave `tapes` unchanged and show nothing. Return without reporting when `error is CancellationError || Task.isCancelled` (Alamofire throws `AFError.explicitlyCancelled` when a `.task` is cancelled). Also skip reporting when `NetworkErrorClassifier.isNetworkError(error)`. Report anything else with `errorReporting.reportError(error, NetworkErrorClassifier.errorTags(for: error).merging(["endpoint": "getTapes"]) { $1 })`. Use this same rule for every error report in this PR.
- - View helpers:
- - - `isTapesEntryVisible: Bool`: `!tapes.isEmpty && tapesUserID == auth.currentUser?.id`. The row can't show another account's tapes for even one frame before `viewAppeared` runs.
- - - `tapesEntryTitle`: `"Your Tapes"`.
- - - `tapesEntrySubtitle`: `"Artists answering you on air · 1 tape"`, or `"· N tapes"` when there are several.
- - - `tapesEntryPosterUrl: URL?`: `tapes.first?.posterUrl`.
- - User action `yourTapesTapped()`: push `.yourTapesPage(YourTapesPageModel(tapes: tapes))` unless `yourLibraryPath` already holds a `.yourTapesPage`. Match on the enum case (`contains { if case .yourTapesPage = $0 { return true }; return false }`), not on `==`: each tap builds a new model, and `ViewModel ==` compares object identity.
- `PlayolaRadio/Views/Pages/YourLibraryPage/YourLibraryPageView.swift`: below the Listening History button, add a new `TapesEntryRow` reusable component in `Views/Reusable Components/TapesEntryRow.swift`.
- - Same card as the shipped Listening History button directly above it (`YourLibraryPageView.swift`): `#242424`, corner radius 16, padding 20. (The canvas Listening History frame behind `screenshots/library--with-tapes.png` is out of date; match the shipped Listening History card.)
- - Content: a 36×62 poster (`WebImage`, corner radius 6, `#696969` fallback), the title in Inter semibold 18 white, the subtitle in Inter 14 `#C7C7C7`, and the chevron.
- - It takes `isVisible`, `title`, `subtitle`, `posterUrl` and `onTap`, and renders `EmptyView()` when `isVisible` is false. That conditional lives in the component; the page view gets no `if`, ternary or `switch`. Put the row's `.padding(.horizontal, 20)` *inside* the component's visible branch, as `LikedSongsSection.swift` does. A modifier on `TapesEntryRow(...)` in the page would wrap the `EmptyView` and add an extra 20 pt gap for listeners with no tapes.
- New page `PlayolaRadio/Views/Pages/YourTapesPage/` (`YourTapesPageModel.swift`, `YourTapesPageView.swift`, `YourTapesPageTests.swift`), following `.claude/PAGE_CREATION.md`:
- - Model `init(tapes: [Tape])`, with `@Shared(.stationLists)` and `@Shared(.mainContainerNavigationCoordinator)`. Look stations up across *all* list items, hidden ones included: `stationLists.flatMap { ($0.items ?? []).compactMap(\.station) }`. `playolaStations` drops hidden stations, and a tape from a secret station should still show its artist. `TapePageModel` uses the same lookup.
- - `navigationTitle`: `"Your Tapes"`.
- - `rows: [Row]`, where `Row` holds `tape`, `title`, `subtitle` (from `tape.displayText(stations:)` with the all-items lookup above) and `posterUrl`.
- - `tapeRowTapped(_ tape: Tape)` pushes `.tapePage(TapePageModel(tape: tape))`, unless the path already holds a `.tapePage` (enum-case match, as above), so a double tap can't stack two players.
- - `backButtonLabel` (`"Back to Your Library"`) and `backButtonTapped()`, which calls `mainContainerNavigationCoordinator.pop()`, as in `ListeningHistoryPageModel`.
- - View: a back-chevron header like `ListeningHistoryPageView`, with `.navigationBarHidden(true)`, then a `ScrollView`/`LazyVStack` of 96 pt rows to match `screenshots/tapes-list--loaded.png`. Each row: a 46×82 `WebImage` poster (corner radius 7) with a 24 pt translucent play badge, the title in Inter semibold 15 white, the subtitle in Inter 12 `#A5A5A5`, and a trailing `›` in `#B6B6B6`. The whole row is a plain-style `Button`.
- New page `PlayolaRadio/Views/Pages/TapePage/` (`TapePageModel.swift`, `TapePageView.swift`, `TapePageTests.swift`):
- - Model `init(tape: Tape)`. Dependencies: `\.stationPlayer`, `\.audioSessionCoordinator`, `\.api`, `\.errorReporting`, `\.tapeVideoDownloader`. Shared state: `.auth`, `.stationLists`, `.mainContainerNavigationCoordinator`.
- - `@ObservationIgnored let player: AVPlayer`. `init(tape: Tape, player: AVPlayer? = nil)` uses the passed player, so tests can inject an `AVPlayer` subclass that records `play()`. Otherwise it builds one from `tape.videoUrl`. Reach the page only with watchable tapes; force-unwrapping is not allowed, so use `AVPlayer()` when `videoUrl` is nil.
- - Properties: `private(set) var isPreparingShare = false`, `var presentedAlert: PlayolaAlert?`, `@ObservationIgnored private var downloadTask: Task<URL, Error>?`, `@ObservationIgnored private var isVisible = false`, `@ObservationIgnored private var hasMarkedSeen = false`.
- - View helpers:
- - - `navigationTitle`: the display title.
- - - `metaText`: the display subtitle.
- - - `shareButtonTitle`: `"Preparing video…"` while preparing, else `"Share this tape"`.
- - - `shareIconOpacity`: 0 while preparing, else 1. `spinnerOpacity`: 1 while preparing, else 0. The view stacks the `square.and.arrow.up` image and a white `ProgressView()` in a `ZStack` driven by these, as `SongIntrosSheetView.swift` does, so the preparing state shows a real spinner.
- - - `shareButtonOpacity`: 0.6 while preparing, else 1.
- - - `isShareButtonDisabled`: equals `isPreparingShare`.
- - `viewAppeared() async`:
- - - Set `isVisible = true`.
- - - Observe `stationPlayer.$state` (call `player.pause()` when `.starting`, `.loading`, or `.playing`) and `player.publisher(for: \.timeControlStatus)` (call `stationPlayer.stop()` when `.playing`), storing the cancellables for `viewDisappeared()`.
- - - `stationPlayer.stop()`, then `try? await audioSessionCoordinator.configureForPlayback()`, then `guard isVisible, !Task.isCancelled else { return }` (the listener may have left during the await), then `player.play()`. On a cold launch nothing else has configured the session yet, and without it the video is silent when the ring/silent switch is on silent.
- - - Start the download only if `downloadTask == nil`. Capture locals, not `self`: `let downloader = tapeVideoDownloader; let id = tape.id; downloadTask = Task { try await downloader.download(videoUrl, id) }`. Switching tabs re-runs `.task`, and that must not start a second download.
- - - If `tape.seenAt == nil && !hasMarkedSeen` and there is a jwt, set `hasMarkedSeen = true` and call `api.markTapeSeen`. Report failures by the same rule as `loadTapes`; ignore them otherwise.
- - `viewDisappeared()`: `player.pause()`, `isVisible = false`, and cancel the playback-coordination observations. Keep the download running, so coming back still finds the file. Add `deinit { downloadTask?.cancel() }` (as `MainContainerModel` does), so popping the screen stops its download and a reopened tape never races a stale one for the same temp file.
- - `backButtonLabel` (`"Back to Your Tapes"`) and `backButtonTapped()` → `mainContainerNavigationCoordinator.pop()`.
- - `shareButtonTapped() async`:
- - - Guard `!isPreparingShare`.
- - - If there is no `downloadTask`, start one.
- - - Set `isPreparingShare = true` and await `downloadTask.value`.
- - - After the `await`, if `!isVisible` (the listener left while it was preparing), clear preparing and present nothing: no sheet, no alert.
- - - On success, set `mainContainerNavigationCoordinator.presentedSheet = .share(ShareSheetModel(items: [tape.shareUrl.absoluteString], fileURLs: [fileURL]))`.
- - - On failure or cancellation, clear `downloadTask = nil` *before* the `!isVisible` check so the next tap retries. If `!isVisible`, clear `isPreparingShare` and return with no sheet or alert. Otherwise, for a non-cancellation error, set `presentedAlert = PlayolaAlert(title: "Couldn't prepare this tape", message: "Check your connection and try again.", dismissButton: .cancel(Text("OK")))`, using the existing `PlayolaAlert` initializer, and report the error by the same rule as `loadTapes`.
- - - Always set `isPreparingShare = false`.
- - View, to match `screenshots/tape--playing.png` and `screenshots/tape--preparing-share.png`:
- - - The back-chevron header with `navigationTitle`, and `.navigationBarHidden(true)`.
- - - `VideoPlayer(player: model.player)` (AVKit), `.aspectRatio(9.0 / 16.0, contentMode: .fit)` with `.frame(maxWidth: 276)`, so it is 276 pt wide on the 6.1" Pro size and shrinks on smaller phones while "Share this tape" stays above the tab bar. Corner radius 18, with a `#EF6962` glow (`shadow(color: Color(hex: "#EF6962").opacity(0.33), radius: 20)`).
- - - `metaText` in Inter 13 `#A5A5A5`.
- - - A full-width 56 pt `#EF6962` button (corner radius 12) with the icon/spinner `ZStack` and `shareButtonTitle` in Inter semibold 17 white, `.opacity(model.shareButtonOpacity)` and `.disabled(model.isShareButtonDisabled)`.
- - - `.task { await model.viewAppeared() }`, `.onDisappear { model.viewDisappeared() }` and `.playolaAlert($model.presentedAlert)`.
- - Pay extra attention to the audio hand-off: stop the station, configure the session, *then* play. On a device, cold-launch the app with the ring/silent switch on silent, open a tape without playing a station first, and confirm the video has sound.
- Register every new Swift file in `PlayolaRadio.xcodeproj/project.pbxproj` (explicit file references, not a synced folder). Add app files to both the `PlayolaRadio` and `PlayolaRadio Staging` targets and test files to `PlayolaRadioTests`. `scripts/add-file-to-xcodeproj.rb` does this. Keep unrelated Xcode churn (DEVELOPMENT_TEAM flips, reordering) out of the diff.
- Demo stand-in for the tape renderer: a new `scripts/demo-tape.sh`, run by a new `make demo-tape` target, plus a committed fixture in `factory/fixtures/tapes/`:
- - Fixture: `tape-sample.mp4`, a 10-second 1080×1920 H.264/AAC clip of `design/images/tapes/tape-poster-qa.png` with a quiet tone, made once with `ffmpeg` and kept under 1 MB. `tape-sample.jpg` is the poster as a JPEG.
- - Get a token from `POST $DEMO_API_URL/v1/auth/dev-login`, and the user id from `GET /v1/users/me`.
- - Run SQL inside the demo's Postgres container (`docker compose --env-file docker/demo/compose.env exec -T postgres psql …`, run from `$PLAYOLA_SERVER_DIR` and found the way `scripts/demo-env.sh` finds it), so host `psql` is not needed.
- - Pick the station from `GET $DEMO_API_URL/v1/station-lists`: the first item with a non-null `station` that has a curator name. This guarantees the app's station lists resolve its names. Generate a UUID (`uuidgen`) for `id` and insert one `tapes` row for `listenerId`: `id`, `listenerId`, `stationId`, `type 'qa'`, `status 'completed'`, `recordedAt = now()`, `durationMS 10000`, a random 8-character `shareSlug`, `seenAt NULL`. Delete that user's earlier demo tape first, so re-runs leave one.
- - `PUT` the fixture MP4 and JPEG to `http://127.0.0.1:10090/<TAPES_BUCKET>/tapes/<stationId>/<tapeId>.mp4` and `.jpg`. Read `TAPES_BUCKET` from `docker/demo/compose.env`.
- - Verify that `GET /v1/tapes` returns the tape with a `videoUrl` that answers 200. Otherwise fail with a message naming the missing server prerequisite.
- - Document it in `factory/DEMO.md` as the tape-renderer stand-in. Say that it only touches the disposable demo, and that it must be re-run after the demo backend restarts.
- `LONG_RUNNING.md`: add an Active row and a detail section, "On-Air Tapes in Your Library". Current step: iOS PR. **Release gate:** don't cut an App Store release with this until production has at least one `completed` tape, and production `GET /v1/tapes` returns `shareUrl`. Next check: 2027-01-15. Links: `factory/ready/005-tapes-in-library/`, the server fix PR.
- `design/DESIGN_STATUS.md`: change the "Tapes in Library" frame statuses from Proposed to Implementing, with the PR link. Do not edit `design/playola-ios.pen`; the zone is already blue.
- Add `changelog.d/tapes-in-your-library.md` with a `### Changes` bullet: "When an artist answers your question on air, watch the video in Your Library → Your Tapes and share it to Messages, Instagram or anywhere else." Run `make changelog-check`.
- UX evidence: one functional case, `make ux-evidence-new CASE=tapes-watch-share CLASSIFICATION=functional BEFORE=not-applicable REASON="The Your Tapes row, list and tape screens are new"`, following `qa/ux/add-show-to-series/`. The flow runs on the owner's staging account: Your Library → tap "Your Tapes" → tap the first tape → wait for playback → tap "Share this tape" → assert the share sheet appears. It needs a completed tape on that staging account. If there is none, create no case and leave no `qa/ux/tapes-*` folder. Put `UX evidence: none — no completed tape exists on staging; verified in make demo-env with make demo-tape` in the PR body instead, with a demo-env recording of the same flow.
- Run `make format`, `make lint`, and the full test suite (`xcodebuild test`) before pushing.

**Tests**

- `TapeTests` (Models): `TapeStatus` decodes an unrecognised value as `.unknown`.
- `TapeTests`: a `GET /v1/tapes` response item from ApiContract.md decodes into the expected `Tape` (`expectNoDifference`).
- `TapeTests`: `isWatchable` is true only for `completed` with both `videoUrl` and `posterUrl`; false for pending, processing, failed, unknown, and completed with a nil URL.
- `TapeTests`: `displayText` with a known station gives `"Reckless Kelly"` / `"Reckless Radio · Dec 12 · 0:42"` for 42 000 ms (fixed time zone).
- `TapeTests`: `displayText` with an unknown station gives `"On-Air Tape"` / `"Dec 12 · 0:42"`.
- `TapeTests`: `displayText` with `durationMS == nil` leaves out the length (`"Reckless Radio · Dec 12"`).
- `YourLibraryPageTests`: `viewAppeared` with tapes of every status keeps only watchable ones, newest first.
- `YourLibraryPageTests`: with no completed tapes, `isTapesEntryVisible` is false.
- `YourLibraryPageTests`: with one tape the subtitle reads "· 1 tape"; with three, "· 3 tapes".
- `YourLibraryPageTests`: when `getTapes` fails with a non-network error, the row stays hidden and the error is reported once.
- `YourLibraryPageTests`: when a reload fails after tapes have already loaded, `tapes` and `isTapesEntryVisible` remain unchanged.
- `YourLibraryPageTests`: a network error is not reported.
- `YourLibraryPageTests`: when signed out, `getTapes` is not called and the row is hidden.
- `YourLibraryPageTests`: after account A's tapes load, switching `auth` to account B makes `isTapesEntryVisible` false at once (before `viewAppeared`), and a late response for A is dropped.
- `YourLibraryPageTests`: a cancelled load (`CancellationError`) is not reported.
- `YourLibraryPageTests`: `yourTapesTapped` pushes `.yourTapesPage` once, even when tapped twice.
- `YourTapesPageTests`: `rows` carry the display title and subtitle and keep the order they were given.
- `YourTapesPageTests`: `tapeRowTapped` pushes `.tapePage` for that tape, and a second tap does not push another.
- `YourTapesPageTests`: a tape from a hidden station still gets that station's curator name.
- `TapePageTests`: `viewAppeared` calls, in order, station stop, `configureForPlayback`, then `play()` on an injected recording `AVPlayer` subclass. Build tapes in these tests with a local `file://` `videoUrl`, so `AVPlayer` makes no network request.
- `TapePageTests`: while visible, `stationPlayer.$state` moving to playing pauses `player`, and `player` resuming stops `stationPlayer`.
- `TapePageTests`: calling `viewAppeared` twice starts one download and marks the tape seen once.
- `TapePageTests`: a non-network `markTapeSeen` failure is reported; a network failure is not.
- `TapePageTests`: a non-network share download failure is reported once; a network failure is not; a `CancellationError` shows no alert and is not reported.
- `TapePageTests`: if `viewDisappeared` runs while preparing, the later download success presents no sheet and no alert.
- `TapePageTests` / `YourTapesPageTests`: `backButtonTapped` pops the path.
- `TapePageTests`: `viewAppeared` marks an unseen tape seen with its id.
- `TapePageTests`: `viewAppeared` does not call `markTapeSeen` for an already-seen tape.
- `TapePageTests`: `shareButtonTapped` after the download succeeds presents `.share` with `items == [shareUrl]` and `fileURLs == [downloaded file]`.
- `TapePageTests`: while the download is pending, `isPreparingShare` is true and the title is "Preparing video…". Drive this with a controlled continuation, not `Task.sleep`.
- `TapePageTests`: a download failure sets the "Couldn't prepare this tape" alert, clears preparing, and the next tap calls the downloader again.
- `TapePageTests`: a second tap while preparing does nothing (the downloader is called once).
- `MainContainerTests` or `PlayolaSheet` tests: `ShareSheetModel` instances with different `fileURLs` are not equal.

**Screenshots it must match**

- `screenshots/library--with-tapes.png`
- `screenshots/tapes-list--loaded.png`
- `screenshots/tape--playing.png`
- `screenshots/tape--preparing-share.png`
- `screenshots/tape--share-sheet.png`

**"Done when" items it delivers**

- 1. A listener with no completed tapes sees Your Library exactly as before, with no "Your Tapes" row.
- 2. A listener with completed tapes sees a "Your Tapes" row below Listening History, showing the newest tape's poster and the right tape count.
- 3. Tapping the row opens Your Tapes, listing only completed tapes, newest first, each with its poster, curator name, station, date and length.
- 4. Tapping a tape opens the tape screen, which stops the station and plays the video.
- 5. Opening a tape marks it seen on the server.
- 6. Tapping "Share this tape" opens the share sheet with the video, and posting to Instagram Stories or Messages sends the video itself.
- 7. The shared link opens the tape's web page and plays it.
- 8. Tapping "Share this tape" on a slow connection shows "Preparing video…", then opens the share sheet when the video is ready.
- 9. If the video download fails, an alert says so and the next tap tries again.

<!-- factory: finished plan for design 2afb2676a04617f59dfc06c087a0c7e69ce356aba39d301557c195073af0f953, plan 5a068ed88f620beddb45fc5bc41f421729e5b60d9818eeca9e3c8e08d22401d2. Any edit to this file or the design undoes it; run "factory finalize" again. -->
