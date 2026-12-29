# 006 — Share a tape's link, or save its video

Backend: playola monorepo `develop` @ 32883db13. No backend change.

Builds on `factory/done/005-tapes-in-library`.

## Who and why

Listeners whose question an artist answered on air, on the tape screen. Today "Share this tape" sends the MP4 file and the link together, which reaches most apps as two separate items and looks like a mistake. This design splits it into two actions: "Share link" sends only the tape's web page link, and "Save video" saves the MP4 to Photos so the listener can post it to Instagram or TikTok from there.

Out of scope for this slice:
- The share link's host (`admin-api.playola.fm`). That is a server domain question.
- A download button on the tape's web page.
- Custom share-sheet preview metadata. iOS builds the preview from the page's OG tags.
- Analytics for the Your Library row and the Your Tapes list. This slice tracks only the tape screen.

Realistic list size: not applicable. This changes one screen.

## Screens

All frames are in the "Proposal · Tape Share Link + Save Video (006)" zone of `design/playola-ios.pen` (zone `EBNrA`), below the 005 zone. The sample poster is the renderer's QA clip art. In the app, every poster is the tape's own video.

### Tape screen — playing

![Tape screen with Share link and Save video](screenshots/tape--playing.png)

- **Address:** pushed onto the Your Library stack (existing `TapePageView`).
- **Reached:** a row on Your Tapes (existing `YourTapesPageModel` push of `.tapePage`). **Left:** back to Your Tapes. "Share link" opens the share sheet, and "Save video" saves to Photos.
- Changes from 005:
  - The video shrinks to 232×412, keeping 9:16, so two buttons fit above the mini player. The 18 pt gap becomes 14 pt.
  - The primary button is filled coral `#EF6962` with a `link` glyph and the label "Share link", 52 pt high.
  - Under it is a secondary "Save video" button, 52 pt high. It has a 1.5 pt `#EF6962` inside border, no fill, white text and a download glyph.
- Opening the screen no longer downloads the MP4. It still stops the station, plays the video and marks the tape seen.

### Tape screen — saving video

![Saving video](screenshots/tape--saving-video.png)

- Shown after "Save video" is tapped, while the MP4 downloads and saves.
- The Save button dims to 60%, its glyph becomes a spinner, its label reads "Saving video…", and it ignores taps.
- "Share link" stays enabled.

### Tape screen — saved

![Saved to Photos toast](screenshots/tape--saved.png)

- When the video is in Photos, the app's existing toast shows "Saved to Photos" with an "OK" button.
- The Save button returns to "Save video". Tapping it again saves another copy.

### Tape screen — link share sheet

![Share sheet with the link only](screenshots/tape--link-share-sheet.png)

- The existing system share sheet (`PlayolaSheet.share` / `ShareSheet`), given only the tape's `shareUrl` as a URL, with no file and no text. It opens at once, with no download.
- iOS builds the header preview (poster, title, host) from the page's OG tags. Everything in the sheet is iOS system chrome, so the app list will vary by device. There is no "Save Video" row, because the sheet gets no file. Dismissing it returns to the tape screen.

### Tape screen — Photos access denied

![Photos access denied alert](screenshots/tape--photos-denied.png)

- The first "Save video" tap shows the system's add-to-Photos permission prompt. The string is already in the project: "Playola saves an on-air tape to your photos when you choose Save Video."
- If access is denied or restricted, nothing downloads. A `PlayolaAlert` appears with:
  - title "Allow access to Photos";
  - message "To save tapes, let Playola add to your photos in Settings.";
  - a "Cancel" button and an "Open Settings" button, which opens the app's Settings page. Both are regular weight, in that order, as the app's existing two-button alerts render.

### Tape screen — save failed (not drawn)

- If the download or the save to Photos fails, a `PlayolaAlert` appears, titled "Couldn't save this tape" with the message "Check your connection and try again." and an OK button. It uses the same layout as 005's alert.
- The button returns to "Save video", and the next tap retries.

## Decisions

- **Two buttons, not one Share button with a menu.** Both actions stay visible, and each takes one tap. Share link is primary, and Save video is secondary under it.
- **Save video saves to Photos.** It does not open a second share sheet with the file. A "Saved to Photos" result is clear to every listener, who then posts from Photos to Instagram or TikTok, as TikTok's own "Save video" works. It needs the one-time add-to-Photos permission (add-only access).
- **Share sends only the link.** It sends the `shareUrl` as a URL, not as a string, so iOS shows a rich preview. Mixing a file with a link or text is unreliable across apps: Messages splits or drops it, and WhatsApp can miss the video.
- **The MP4 downloads only when Save video is tapped.** Before, it downloaded when the screen opened (005). The player already streams the video, so pre-downloading fetched every tape twice for listeners who never save. A ~40 s tape is a few MB, so the save takes a second or two behind the drawn "Saving video…" state.
- **No new permission string.** `NSPhotoLibraryAddUsageDescription` is already set in every build configuration.
- **"Preparing video…" is removed.** Share no longer waits for anything.
- **Four analytics events, sent to Mixpanel and PostHog** through the existing `AnalyticsClient` (one `track` call reaches both). Each carries `tape_id` and `station_id`:
  - **"Tape Viewed":** each time the tape screen appears.
  - **"Tape Link Share Tapped":** when "Share link" is tapped.
  - **"Tape Link Shared":** when iOS reports that the link was sent. It adds `destination`, the iOS activity type (for example `com.apple.UIKit.activity.Message`).
  - **"Tape Video Saved":** when the save to Photos succeeds.
- **Abandoned shares come from the tap/sent pair.** The owner wants to know when people open the sheet and then don't send. "Tape Link Share Tapped" minus "Tape Link Shared" is that count, shown as a two-step funnel. No separate cancel event is added.

## Done when

- [ ] The tape screen shows "Share link" as the primary button and "Save video" under it, with no "Share this tape" button.
- [ ] Tapping "Share link" opens the share sheet at once, and the sheet carries only the tape's link (no video file, no "Save Video" row).
- [ ] Sending the link in Messages shows one preview bubble that opens the tape's web page.
- [ ] Tapping "Save video" shows "Saving video…", then a "Saved to Photos" toast, and the video is in the Photos app.
- [ ] The first "Save video" tap asks for permission to add to Photos. When access is denied, an alert offers "Open Settings", which opens Playola's Settings page.
- [ ] If the video download fails, an alert says "Couldn't save this tape", and the next tap tries again.
- [ ] Opening a tape screen without tapping "Save video" does not download the video file.
- [ ] In Mixpanel and PostHog, opening a tape sends "Tape Viewed", tapping "Share link" sends "Tape Link Share Tapped", sending the link sends "Tape Link Shared" with its destination, and a successful save sends "Tape Video Saved". Cancelling the share sheet sends no "Tape Link Shared".
