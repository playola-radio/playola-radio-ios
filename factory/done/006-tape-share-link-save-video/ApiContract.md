# 006 — Share a tape's link, or save its video — API contract

No endpoint is added or changed. The tape screen's calls, for completeness:

## 1. `POST /v1/tapes/:id/seen` — unchanged

Called once when a never-seen tape's screen opens (owned by the playola server; see 005's
`ApiContract.md`). Behavior is unchanged.

## 2. `GET <videoUrl>` — unchanged (public S3)

1080×1920 H.264/AAC MP4, roughly 5–15 MB.
- **Playback:** `AVPlayer` streams it, as before.
- **Download:** changed client behavior. The app downloads it (`TapeVideoDownloader`, a `URLSession` download to a temporary `<tape id>.mp4`) **only when Save video is tapped**. Before, it downloaded when the screen opened. The file then goes to Photos.

## 3. `GET <shareUrl>` — unchanged (public HTML, `/t/:slug`)

Not called by the app. It is the only item handed to the share sheet now, as a `URL`. iOS fetches its OG tags (`og:title`, `og:image`, `og:video`) to draw the share-sheet header, and Messages fetches them for the link bubble. A completed tape returns 200; anything else returns the 404 "not available" page.

## Client model changes

- `ShareSheetModel` (`PlayolaRadio/Views/Reusable Components/PlayolaSheet.swift`) gains `links: [URL] = []`, handed to `UIActivityViewController` as `URL` objects. Existing callers are unchanged.
- `Tape` is unchanged.
