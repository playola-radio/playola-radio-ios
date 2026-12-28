# 006-tape-share-link-save-video — Implementation plan

The design files beside this plan are the truth; this plan only says how to build them.

One PR against `develop`, with no server change. It changes the tape screen and three small shared pieces. `ShareSheetModel` gains a `links: [URL]` list and an optional completion callback. A new `PhotoLibraryClient` dependency wraps Photos. `AnalyticsEvent` gains four tape events.

Decisions made while planning:
- **Share is synchronous.** `shareLinkButtonTapped()` presents the sheet directly, with no download and no async work.
- **Save runs on tap.** `saveVideoButtonTapped()` asks for add-only Photos access, downloads with the existing `TapeVideoDownloader`, saves through `PhotoLibraryClient`, then shows the existing toast.
- **No retained download task.** Nothing downloads on open, so the download task, its `deinit` cancel and the pop-based cancel in `viewDisappeared()` all go away.
- **Leaving mid-save is allowed.** If the listener leaves during a save, the save still finishes and the global toast still shows. Alerts show only while the screen is visible.
- **The completion callback is optional and excluded from equality.** `ShareSheetModel.onCompleted` is `nil` for every existing caller, so other shares behave exactly as before. It is left out of `==` and `hash(into:)`, because closures can't be compared.
- **The feature is unreleased, so the changelog line is edited, not added.** 005's `changelog.d/tapes-in-your-library.md` is not yet in `CHANGELOG.md`, so its one bullet is updated rather than adding a second entry for the same feature.

| PR | Title | Depends on | Hard |
|---|---|---|---|
| 1 | feature: share a tape's link or save its video to Photos | — | no |

## PR 1 — feature: share a tape's link or save its video to Photos

On the tape screen, "Share link" opens the share sheet at once with only the tape's web link, so Messages shows one preview bubble. "Save video" downloads the MP4 and saves it to Photos, then shows "Saved to Photos". The screen no longer downloads the video when it opens.

**Changes**

- Before writing Swift, invoke `pfw-observable-models`, `pfw-dependencies`, `pfw-testing`, `pfw-custom-dump`, `pfw-modern-swiftui` and `pfw-issue-reporting`, as the repo `CLAUDE.md` requires.
- `PlayolaRadio/Views/Reusable Components/PlayolaSheet.swift`:
  - `ShareSheetModel` gains `var links: [URL] = []`, included in `==` and `hash(into:)`.
  - It also gains `var onCompleted: (@MainActor (_ activityType: String?, _ completed: Bool) async -> Void)? = nil`, left out of `==` and `hash(into:)`.
  - Extend the existing initializer to `init(items: [String], fileURLs: [URL] = [], links: [URL] = [], onCompleted: … = nil)`, so every existing caller compiles unchanged.
- `PlayolaRadio/Views/Reusable Components/ShareSheet.swift`: add `var onCompleted: (@MainActor (String?, Bool) async -> Void)? = nil`. In `makeUIViewController`, set `controller.completionWithItemsHandler = { activityType, completed, _, _ in Task { @MainActor in await onCompleted?(activityType?.rawValue, completed) } }`, matching how `PlayolaAlert.alertButtons` runs its async actions.
- `PlayolaRadio/Views/Pages/MainContainer/MainContainer.swift`, in the `.share` case: pass `items: shareModel.fileURLs.map { $0 as Any } + shareModel.links.map { $0 as Any } + shareModel.items.map { $0 as Any }` and `onCompleted: shareModel.onCompleted` to `ShareSheet`. A `URL` item is what lets iOS draw the link preview.
- `PlayolaRadio/Core/Analytics/AnalyticsEvent.swift`:
  - Add a `// MARK: On-Air Tapes` group with `case tapeViewed(tapeId: String, stationId: String)`, `case tapeLinkShareTapped(tapeId: String, stationId: String)`, `case tapeLinkShared(tapeId: String, stationId: String, destination: String)` and `case tapeVideoSaved(tapeId: String, stationId: String)`.
  - Names: "Tape Viewed", "Tape Link Share Tapped", "Tape Link Shared" and "Tape Video Saved".
  - Properties: `["tape_id": tapeId, "station_id": stationId]`, plus `"destination": destination` for `tapeLinkShared`.
- New `PlayolaRadio/Core/Tapes/PhotoLibraryClient.swift`. Register it in `project.pbxproj` for both app targets, as the repo's explicit file references require.
  - It is an `@DependencyClient struct PhotoLibraryClient: Sendable` registered as `\.photoLibrary`.
  - It has `var requestAddAccess: @Sendable () async -> PhotoLibraryAccess = { .denied }` and `var saveVideo: @Sendable (_ fileURL: URL) async throws -> Void`.
  - `enum PhotoLibraryAccess: Equatable, Sendable { case granted, denied }`.
  - `liveValue.requestAddAccess` calls `await PHPhotoLibrary.requestAuthorization(for: .addOnly)`. It maps `.authorized` and `.limited` to `.granted`, and everything else to `.denied`.
  - `liveValue.saveVideo` calls `try await PHPhotoLibrary.shared().performChanges { … }`. Inside the block, record in a `LockIsolated(false)` whether `PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: fileURL)` returned non-`nil`. If it returned `nil`, throw `CocoaError(.fileReadCorruptFile)` after `performChanges` returns, so an unreadable file never shows "Saved to Photos".
  - `testValue` is unimplemented, which `@DependencyClient` gives by default; the endpoint defaults are for the unimplemented reporter only.
  - Use `import Photos`. `NSPhotoLibraryAddUsageDescription` is already set in every configuration, so add no Info.plist change.
- `PlayolaRadio/Views/Pages/TapePage/TapePageModel.swift`, dependencies:
  - Add `@ObservationIgnored @Dependency(\.photoLibrary) private var photoLibrary`, `@ObservationIgnored @Dependency(\.toast) private var toast` and `@ObservationIgnored @Dependency(\.analytics) private var analytics`.
  - In `viewAppeared()`, after `isVisible = true`, call `await analytics.track(.tapeViewed(tapeId: tape.id, stationId: tape.stationId))`. It fires on every appearance.
- `TapePageModel.swift`, removals:
  - Remove `downloadTask`, `deinit`, `startDownloadIfNeeded()`, its call in `viewAppeared()`, and the cancel branch in `viewDisappeared()`. `viewDisappeared()` keeps `player.pause()` and `isVisible = false`.
  - Remove `shareButtonTapped()`, `isPreparingShare`, `shareButtonTitle`, `shareIconOpacity`, `spinnerOpacity`, `shareButtonOpacity`, `isShareButtonDisabled` and `PlayolaAlert.tapeDownloadFailed`.
- `TapePageModel.swift`, `shareLinkButtonTapped() async`:
  - Call `await analytics.track(.tapeLinkShareTapped(tapeId:stationId:))`.
  - Then set `mainContainerNavigationCoordinator.presentedSheet = .share(ShareSheetModel(items: [], links: [tape.shareUrl], onCompleted: { [weak self] activityType, completed in await self?.shareSheetCompleted(activityType: activityType, completed: completed) }))`.
- `TapePageModel.swift`, `func shareSheetCompleted(activityType: String?, completed: Bool) async`: when `completed` is true, `await analytics.track(.tapeLinkShared(tapeId:stationId:destination: activityType ?? "unknown"))`. Do nothing when it is false.
- `TapePageModel.swift`, `saveVideoButtonTapped() async`:
  1. Guard `!isSavingVideo, let videoUrl = tape.videoUrl`.
  2. Set `isSavingVideo = true`, with `defer { isSavingVideo = false }`.
  3. Call `await photoLibrary.requestAddAccess()`. On `.denied`, set `presentedAlert = .photosAccessDenied` only if `isVisible`, then return without downloading.
  4. `let fileURL = try await tapeVideoDownloader.download(videoUrl, tape.id)`, then `try await photoLibrary.saveVideo(fileURL)`, then `await analytics.track(.tapeVideoSaved(tapeId:stationId:))`, then `await toast.show(PlayolaToast(message: "Saved to Photos", buttonTitle: "OK"))`.
  5. On error, do nothing for a cancellation (`NetworkErrorClassifier.isCancellation`). Otherwise set `presentedAlert = .tapeSaveFailed` if `isVisible`, and call `await errorReporting.reportUnlessExpected(error, tags: ["endpoint": "tapeVideoSave"])`.
- `TapePageModel.swift`, view helpers:
  - New property `private(set) var isSavingVideo = false`.
  - `shareLinkButtonTitle` is `"Share link"`.
  - `saveVideoButtonTitle` is `"Saving video…"` while saving, else `"Save video"`.
  - `saveIconOpacity` is 0 while saving, else 1. `saveSpinnerOpacity` is the reverse.
  - `saveButtonOpacity` is 0.6 while saving, else 1. `isSaveButtonDisabled` is `isSavingVideo`.
- `TapePageModel.swift`, new alerts in its `PlayolaAlert` extension:
  - `.tapeSaveFailed`: title "Couldn't save this tape", message "Check your connection and try again.", `dismissButton: .cancel(Text("OK"))`.
  - `.photosAccessDenied` uses the custom-button initializer, because `.playolaAlert` renders only `primaryButtonText`/`secondaryButtonText` and ignores `dismissButton`/`secondaryButton`:
    - `PlayolaAlert(title: "Allow access to Photos", message: "To save tapes, let Playola add to your photos in Settings.", primaryButtonText: "Cancel", primaryAction: {}, secondaryButtonText: "Open Settings", secondaryAction: { … })`.
    - The secondary action opens `URL(string: UIApplication.openSettingsURLString)` with `UIApplication.shared.open`.
    - This gives the mockup's order (Cancel, then Open Settings), both regular weight. Do not change `PlayolaAlert.alertButtons`.
- `PlayolaRadio/Views/Pages/TapePage/TapePageView.swift`, matching `screenshots/tape--playing.png`:
  - Video frame `.frame(maxWidth: 232)`, keeping 9:16. The content `VStack` spacing becomes 14.
  - Replace `shareButton` with two buttons, both full width, 52 pt high, corner radius 12 and Inter semibold 17 white text.
  - `shareLinkButton`: `#EF6962` fill, `link` SF Symbol, `model.shareLinkButtonTitle`, calls `Task { await model.shareLinkButtonTapped() }`.
  - `saveVideoButton`: no fill, with a 1.5 pt `#EF6962` `strokeBorder`, `arrow.down.to.line` SF Symbol, and a `ProgressView` in a `ZStack` driven by the opacity helpers. Its label is `model.saveVideoButtonTitle`. Keep `.contentShape(Rectangle())` on the label so the unfilled interior is tappable. Its whole opacity is `model.saveButtonOpacity`, `.disabled(model.isSaveButtonDisabled)`, and it calls `Task { await model.saveVideoButtonTapped() }`.
  - The view has no `if` or ternary.
- `changelog.d/tapes-in-your-library.md` (unreleased, from 005): change its bullet to "When an artist answers your question on air, watch the video in Your Library → Your Tapes, share its link, or save it to Photos to post anywhere." Run `make changelog-check`.
- `LONG_RUNNING.md`, "On-Air Tapes in Your Library" row and section:
  - Set the current step to "iOS screens merged (005, #563). Share split into link + Save video, with tape analytics (006)."
  - Update the links from `factory/ready/005-tapes-in-library/` to `factory/done/005-tapes-in-library/`, and add `factory/ready/006-tape-share-link-save-video/`.
  - Leave the release gate as is.
- `design/DESIGN_STATUS.md`: set the five "Tape Share Link + Save Video" frames (`tFnen`, `jbPre`, `x1sbCM`, `QH2lX`, `wfdND`) from `Proposed` to `Implementing`.
- UX evidence: one functional case, created with `make ux-evidence-new CASE=tape-share-link CLASSIFICATION=functional BEFORE=not-applicable REASON="The two buttons replace the unreleased Share this tape button"`, following `qa/ux/add-show-to-series/`.
  - The flow runs on the owner's staging account, which now has a completed tape: Your Library → tap "Your Tapes" → tap the first tape → assert "Share link" and "Save video" are visible → tap "Share link" → assert the share sheet appears.
  - Do not tap "Save video" in the flow, because it triggers the system Photos prompt.
  - If the staging account has no completed tape when the PR is built, create no case. Put `UX evidence: none — no completed tape on the staging account; verified in make demo-env with make demo-tape` in the PR body instead.
- Demo: `make demo-env` plus the existing `make demo-tape` (from 005) gives a completed tape to exercise both buttons. No new demo stand-in is needed: Photos is on-device.

**Tests**

- All tests are in `PlayolaRadio/Views/Pages/TapePage/TapePageTests.swift`, under the suite's existing `.freshSharedState` trait. Use `expectNoDifference` for value comparisons.
- `testShareLinkButtonTappedPresentsOnlyTheLink`: the presented `ShareSheetModel` has `links == [tape.shareUrl]`, empty `items` and `fileURLs`, and a non-`nil` `onCompleted`. The downloader is never called, and the captured analytics events are exactly `[.tapeLinkShareTapped(tapeId:stationId:)]`.
- `testCompletedShareTracksTapeLinkSharedWithItsDestination`: `await` the presented sheet's `onCompleted("com.apple.UIKit.activity.Message", true)`, which tracks `.tapeLinkShared(…, destination: "com.apple.UIKit.activity.Message")`.
- `testCancelledShareTracksNoTapeLinkShared`: `await onCompleted(nil, false)` tracks nothing more.
- `testViewAppearedTracksTapeViewed`: the captured events include `.tapeViewed(tapeId:stationId:)`.
- `testViewAppearedDoesNotDownloadTheVideo`: with a downloader that records issues if called, `viewAppeared()` stops the station, plays and marks seen, without downloading. This replaces `testViewAppearedTwiceDownloadsAndMarksSeenOnce` with a marks-seen-once variant.
- `testSaveVideoDownloadsSavesAndShowsTheSavedToast`: access `.granted`. The downloader returns a file URL, `saveVideo` receives that exact URL, the toast dependency receives "Saved to Photos" / "OK", and `.tapeVideoSaved` is tracked.
- `testSaveVideoShowsSavingStateAndIgnoresTapsWhileSaving`: while the download is suspended, `saveVideoButtonTitle == "Saving video…"` and `isSaveButtonDisabled`. A second tap does not call the downloader again. After completion, the title is back to "Save video".
- `testSaveVideoWithPhotosAccessDeniedShowsTheSettingsAlertAndDoesNotDownload`: `presentedAlert == .photosAccessDenied`, and the downloader is never called. `PlayolaAlert.==` compares only title and message, so also assert `primaryButtonText == "Cancel"`, `secondaryButtonText == "Open Settings"`, `dismissButton == nil` and `secondaryAction != nil`.
- `testSaveVideoDownloadFailureShowsTheAlertAndTheNextTapRetries`: a server error gives `.tapeSaveFailed` and is reported. The second tap calls the downloader again.
- `testSaveVideoSaveFailureShowsTheAlertAndIsReported`: `saveVideo` throws, which gives `.tapeSaveFailed` and one report tagged `tapeVideoSave`.
- `testSaveVideoNetworkFailureShowsTheAlertWithoutReporting`: a classified connectivity error shows the alert and is not reported.
- `testSaveVideoCancelledShowsNoAlertAndIsNotReported`.
- `testLeavingWhileSavingShowsNoAlert`: `viewDisappeared()` during a failing download leaves `presentedAlert == nil`.
- `testLeavingWhileSavingStillSavesAndShowsTheToast`: `viewDisappeared()` while the download is suspended, then let it finish. `saveVideo` still runs and the "Saved to Photos" toast still shows.
- In `PlayolaRadio/Core/Analytics/AnalyticsClientTests.swift`, next to the existing event mapping tests, add `testTapeEventNamesAndProperties`. It checks the `name` and `properties` of `.tapeViewed`, `.tapeLinkShareTapped`, `.tapeLinkShared` (including `destination`) and `.tapeVideoSaved` against Design.md.
- `testShareSheetModelsWithDifferentLinksAreNotEqual`, in `PlayolaRadio/Views/Pages/MainContainer/MainContainerTests.swift`, next to `testShareSheetModelsWithDifferentFilesAreNotEqual`.
- Delete the 005 share and preparing tests that cover removed behavior: `testShareButtonTappedPresentsTheVideoFileAndLink`, `testShareButtonShowsPreparingAndIgnoresTapsWhileDownloading`, `testDownloadFailureShowsAnAlertAndTheNextTapRetries`, `testNetworkDownloadFailureShowsTheAlertWithoutReporting`, `testCancelledDownloadShowsNoAlertAndIsNotReported`, both `testLeavingWhilePreparing…`, and the `waitUntilPreparing` helper.
- Keep the other existing TapePage tests green. Run the full `TapePageTests`, `YourTapesPageTests` and `MainContainerTests` suites, because `ShareSheetModel` and `MainContainer` change, plus `HomePageTests`, which builds `ShareSheetModel(items:)`.

**Screenshots it must match**

- `screenshots/tape--playing.png`
- `screenshots/tape--saving-video.png`
- `screenshots/tape--saved.png`
- `screenshots/tape--link-share-sheet.png`
- `screenshots/tape--photos-denied.png`

**"Done when" items it delivers**

- 1. The tape screen shows "Share link" as the primary button and "Save video" under it, with no "Share this tape" button.
- 2. Tapping "Share link" opens the share sheet at once, and the sheet carries only the tape's link (no video file, no "Save Video" row).
- 3. Sending the link in Messages shows one preview bubble that opens the tape's web page.
- 4. Tapping "Save video" shows "Saving video…", then a "Saved to Photos" toast, and the video is in the Photos app.
- 5. The first "Save video" tap asks for permission to add to Photos. When access is denied, an alert offers "Open Settings", which opens Playola's Settings page.
- 6. If the video download fails, an alert says "Couldn't save this tape", and the next tap tries again.
- 7. Opening a tape screen without tapping "Save video" does not download the video file.
- 8. In Mixpanel and PostHog, opening a tape sends "Tape Viewed", tapping "Share link" sends "Tape Link Share Tapped", sending the link sends "Tape Link Shared" with its destination, and a successful save sends "Tape Video Saved". Cancelling the share sheet sends no "Tape Link Shared".

<!-- factory: finished plan for design 2549fc9e723839f52ca96017381d05bc08c36b0c9ed1013e914da10197867c63, plan 1fb1af28982876a685a16c8c06bc720e4b554e9eeb136056c3f13d92581431bd. Any edit to this file or the design undoes it; run "factory finalize" again. -->
