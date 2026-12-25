# 005 — Your Tapes in the Library — API contract

All endpoints are owned by the playola monorepo server, read at `develop` @ `631b46db6`
(`server/src/api/tape/ENDPOINTS.md`, `tape.api.docs.yaml`). The iOS app calls none of them today.

| # | Call | Status |
|---|---|---|
| 1 | `GET /v1/tapes` | **changed** — adds derived `shareUrl` (server PR) |
| 2 | `POST /v1/tapes/:id/seen` | unchanged |
| 3 | `GET <videoUrl>` (S3, public) | unchanged |
| 4 | `GET <shareUrl>` (`/t/:slug`, public HTML) | unchanged, opened by recipients |

`GET /v1/tapes/:id` exists but is not called: the list response already carries every field the
screens use.

---

## 1. `GET /v1/tapes` — **changed**

JWT. The caller's tapes, newest `createdAt` first, **every status** (`pending`, `processing`,
`completed`, `failed`). A stale `processing` tape is read-repaired to `failed` before it is
returned. No pagination (0–10 per listener).

Response 200 (one item shown; artifact URLs are `null` until `completed`):

```json
[
  {
    "id": "5f0c2a8e-3b1d-4e7a-9c55-1a2b3c4d5e6f",
    "listenerId": "9a8b7c6d-5e4f-4a3b-2c1d-0e9f8a7b6c5d",
    "stationId": "1b2c3d4e-5f6a-4b7c-8d9e-0f1a2b3c4d5e",
    "type": "qa",
    "status": "completed",
    "attribution": "reckless kelly answered brian on air",
    "transcript": "aw man brian — we wrote that one driving home from a gig in idaho…",
    "recordedAt": "2026-12-12T18:00:00.000Z",
    "durationMS": 42000,
    "ogImageWidth": 1200,
    "ogImageHeight": 630,
    "renderVersion": "tape-tmpl-2026-07",
    "tracks": [],
    "shareSlug": "a1B2c3D4",
    "seenAt": null,
    "readyNotifiedAt": "2026-12-12T18:02:10.000Z",
    "videoUrl": "https://playola-tapes-…/tapes/1b2c…/5f0c….mp4",
    "posterUrl": "https://playola-tapes-…/tapes/1b2c…/5f0c….jpg",
    "ogImageUrl": "https://playola-tapes-…/tapes/1b2c…/5f0c….og.jpg",
    "audioUrl": "https://playola-tapes-…/tapes/1b2c…/5f0c….m4a",
    "width": 1080,
    "height": 1920,
    "shareUrl": "https://admin-api.playola.fm/t/a1B2c3D4"
  }
]
```

**Change (server):** add `shareUrl`, a derived virtual field (not stored, no migration) equal to
`${config.SERVER_BASE_URL}/t/${shareSlug}` — the same URL the `/t/:slug` page already puts in its
OG tags (`tapeLanding.ts`). Present on every status (the slug always exists). Also returned by
`GET /v1/tapes/:id` and `POST /v1/tapes/:id/seen`, and documented in `tape.api.docs.yaml`.

### Client model (new) — `Tape` in `PlayolaRadio/Models/Tape.swift`

Decodes only what the app uses:

| Field | Swift type | Notes |
|---|---|---|
| `id` | `String` | |
| `stationId` | `String` | looked up in `@Shared(.stationLists)` for curator and station names |
| `status` | `TapeStatus` | `pending` / `processing` / `completed` / `failed` / `unknown` (fallback for any new value) |
| `recordedAt` | `Date` | sort key and the date in the subtitle |
| `durationMS` | `Int?` | length in the subtitle; omitted when `nil` |
| `videoUrl` | `URL?` | non-nil when completed |
| `posterUrl` | `URL?` | non-nil when completed |
| `shareUrl` | `URL` | added by the server change (PR 2) |
| `seenAt` | `Date?` | |

The app shows a tape only when `status == .completed` **and** `videoUrl` and `posterUrl` are
non-nil.

Errors: 401 when the JWT is invalid (handled by the existing auth path). Any failure: the Library
row stays hidden and the error is reported.

## 2. `POST /v1/tapes/:id/seen` — unchanged

JWT, no body. Sets `seenAt = now()` if it is `null` (idempotent). Response 200: the full tape
(same shape as one item above). 404 unknown id, 403 not the caller's tape.

Called once when the tape screen opens, only when the tape's `seenAt` is `null`. The response body
is ignored. A failure is reported and otherwise ignored (nothing on screen depends on it in this
slice).

## 3. `GET <videoUrl>` — unchanged (public S3)

1080×1920 H.264/AAC MP4, roughly 5–15 MB. Used twice: streamed by `AVPlayer` for playback, and
downloaded once (`URLSession` download task) to a temporary file named `<tape id>.mp4` for the
share sheet.

## 4. `GET <shareUrl>` — unchanged (public HTML, `/t/:slug`)

Not called by the app; it is the link recipients open. A completed tape returns 200 with the
muted-autoplay `<video>` and OG/Twitter tags; anything else returns the 404 "not available" page.
