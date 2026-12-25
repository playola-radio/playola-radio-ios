# 005 — Your Tapes in the Library

Backend: playola monorepo `develop` @ 631b46db6.

## Who and why

Listeners whose question an artist answered on air. They open Your Library, watch the video ("tape") of that answer, and share it.

Out of scope for this slice: the tape-ready push deep link, the "NEW" unseen badge, other interaction kinds (for example artist likes).

Realistic list size: 0–10 tapes per listener.

## Screens

All frames are in the "Proposal · Tapes in Library" zone of `design/playola-ios.pen`. The sample poster is the real renderer's QA clip art (`design/images/tapes/tape-poster-qa.png`); in the app every poster is the tape's own `posterUrl`.

### Your Library — with tapes

![Your Library with the Your Tapes row](screenshots/library--with-tapes.png)

- **Address:** Your Library tab (existing `YourLibraryPageView`).
- **Reached:** the Your Library tab. **Left:** the row pushes Your Tapes.
- The "Your Tapes" row sits below Listening History, copying the shipped Listening History card's styling (`YourLibraryPageView.swift`: `#242424`, corner radius 16, padding 20, Inter semibold 18 title, Inter 14 `#C7C7C7` subtitle, chevron), with the newest tape's poster as its thumbnail and the subtitle "Artists answering you on air · N tapes" ("1 tape" when one). (`screenshots/library--with-tapes.png` differs in padding/typography only because the canvas Listening History frame is out of date; the shipped Listening History card is the source of truth.)
- **No completed tapes, still loading initially, or initial load failed:** the row is not shown; the page looks exactly as it does today. If a later reload fails after tapes have already loaded, the existing row stays shown. A load failure is reported (not shown to the listener).

### Your Tapes — list

![Your Tapes list](screenshots/tapes-list--loaded.png)

- **Address:** pushed onto the Your Library stack.
- **Reached:** the "Your Tapes" row. **Left:** back to Your Library; a row tap pushes the tape screen.
- Completed tapes only, newest first (by `recordedAt`), flat list. Each row: poster with a play mark, title = curator name, subtitle "<station name> · <Mon d> · <m:ss>". The whole row is the tap target; there is no share button on the row.
- **Station not in the app's station list:** title "On-Air Tape", subtitle "<Mon d> · <m:ss>".
- No empty, loading or error state: the screen is reachable only from the row, which exists only when tapes are loaded.

### Tape screen — playing

![Tape screen playing](screenshots/tape--playing.png)

- **Address:** pushed onto the Your Library stack.
- **Reached:** a row on Your Tapes. **Left:** back to Your Tapes; "Share this tape" opens the share sheet.
- Header: the curator name. The tape's video (`videoUrl`) plays inline with system playback controls (AVKit `VideoPlayer`), starting automatically. Under it: "<station name> · <Mon d> · <m:ss>". Primary button "Share this tape".
- Opening the screen stops the station (the mini player disappears), marks the tape seen, and starts downloading the MP4 for sharing.
- **Video fails to play:** the system player's own failed state; the share button still works if the download succeeds.

### Tape screen — preparing share

![Tape screen preparing share](screenshots/tape--preparing-share.png)

- Shown only when "Share this tape" is tapped before the MP4 download finishes: the button dims, shows a spinner and "Preparing video…", and ignores further taps. When the download finishes, the share sheet opens by itself.
- **Download fails:** a `PlayolaAlert` titled "Couldn't prepare this tape" with the message "Check your connection and try again." and an OK button; the button returns to "Share this tape" and the next tap retries the download.

### Tape screen — share sheet

![Share sheet](screenshots/tape--share-sheet.png)

- The app's existing system share sheet (`PlayolaSheet.share` / `ShareSheet`), given the downloaded MP4 file and the tape's `shareUrl`. Everything inside the sheet is iOS system chrome. Dismissing it returns to the tape screen.

## Decisions

- **Placement:** a "Your Tapes" row on Your Library, below Listening History. This replaces the Profile-tab placement in the 2026 handoff (`../playola/docs/on-air-tapes/design/`).
- **Name:** "Your Tapes". "Your Interactions" and "From Artists" were rejected. "Interactions" is product-team language. "From Artists" leaves out the listener's part. Rename the row when a second kind of interaction ships.
- **Scope of this slice:** list, watch, share (MP4 file + `<server base>/t/<shareSlug>` link). Opening a tape marks it seen.
- **No completed tapes → no row.** The "Your Tapes" row shows only when the listener has at least one `completed` tape. Pending, processing and failed tapes are never shown. Your Library loads `GET /v1/tapes` when it appears; while the initial load is in flight or if it fails, the row stays hidden (a failed reload after tapes have already loaded keeps the existing row shown), and the error is reported. Because the row is the only way in, the list screen has no empty state and gets its tapes from Your Library (no second load).
- **List is flat, newest first.** No time-grouped sections at 0–10 tapes. A row tap opens the tape screen. Rows have no share button: sharing needs the MP4 on the phone, so sharing happens only from the tape screen, which downloads it as soon as it opens.
- **Row copy is built by the app:** title is the station's curator name ("Hayes Carll"); subtitle "<station name> · <date> · <length>" ("Trouble In Mind Radio · Dec 12 · 0:42"). Both come from the station in the app's station list. "Answered your question" was dropped as redundant: every tape in this slice is a Q&A answer. The server's lowercase `attribution` belongs to the video, not the list.
- **No AI titles; no question-text titles in this slice.** The question text is not in the tapes API (it would come from the question recording's transcript, a server change). AI titles were rejected: new stored field, LLM call, and the risk of misstating an artist on a public share. Revisit with the server if listeners can't tell tapes apart.
- **Titles are not editable.** An edit would need a stored field, an endpoint and an edit screen, and the title appears only in the listener's own list (shares use the video and the server's `/t/` page).
- **Playing a tape stops the station.** The radio and the video must not play over each other; the mini player disappears because the station stopped. The listener restarts the station themselves.
- **Share the video file, not just a link.** Instagram Stories, TikTok, AirDrop and Save Video need the file. The tape screen downloads the MP4 to a temporary file when it opens, so the share sheet usually opens at once; "Preparing video…" is only the fallback.
- **The share link comes from the server.** The server adds a derived (not stored) `shareUrl` to each tape and the app shares it as-is. Today it is `https://admin-api.playola.fm/t/<shareSlug>`, because `https://playola.fm/t/…` serves the marketing site's home page (checked 2026-12-24). When the website routes `/t/` to the server, the server switches `shareUrl` to `playola.fm` with no app release.
- **Release gate:** do not ship until at least one production tape reaches `status = 'completed'`. On 2026-12-24 all 18 production tapes had failed on a server IAM permission (server fix tracked separately).

## Done when

- [ ] A listener with no completed tapes sees Your Library exactly as before, with no "Your Tapes" row.
- [ ] A listener with completed tapes sees a "Your Tapes" row below Listening History, showing the newest tape's poster and the right tape count.
- [ ] Tapping the row opens Your Tapes, listing only completed tapes, newest first, each with its poster, curator name, station, date and length.
- [ ] Tapping a tape opens the tape screen, which stops the station and plays the video.
- [ ] Opening a tape marks it seen on the server.
- [ ] Tapping "Share this tape" opens the share sheet with the video, and posting to Instagram Stories or Messages sends the video itself.
- [ ] The shared link opens the tape's web page and plays it.
- [ ] Tapping "Share this tape" on a slow connection shows "Preparing video…", then opens the share sheet when the video is ready.
- [ ] If the video download fails, an alert says so and the next tap tries again.
