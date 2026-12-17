# 004 — Song Intros from Music — API contract

All endpoints are owned by the playola monorepo server, read at `origin/develop` @ `3830bd43d`.
**This design adds or changes no endpoint.** It calls one more existing endpoint from a new
page (1) and reaches 003's intro calls (3–6) from a new place. The full shapes of 3–6 are in
`factory/done/003-song-intro-uploads/ApiContract.md` and are not repeated here.

---

## 1. `GET /v1/stations/:stationId/library?includeSongIntroIds=true` — **unchanged (new caller)**

Already in `APIClient` as `getStationLibrary` (`APIClient+Live.swift`, query
`includeSongIntroIds=true`). Until now only the old Library page called it; this design calls it
from `MusicCategoryDetailPageModel.viewAppeared()` for the intro counts only (the songs come from
the categories, see 2). Editor-only.

Response 200 today (server `LibraryWithIntros` schema):

```json
{
  "songs": [
    {
      "id": "7c03e9b2-4d1a-4c55-9a43-2f0e1b6c8d11",
      "title": "Cheat On Your Man",
      "artist": "Bri Bagwell",
      "album": "In My Defense",
      "imageUrl": "https://is1-ssl.mzstatic.com/image/thumb/.../600x600bb.jpg",
      "durationMS": 198000,
      "appleId": "1440833412"
    }
  ],
  "songIdsWithSongIntros": ["7c03e9b2-4d1a-4c55-9a43-2f0e1b6c8d11"]
}
```

`songs[].id` is the song's audio-block id: the server builds the library from the audio blocks
in the station's categories. So it equals `AudioBlock.id` on the Music page's rows, and counts key
onto rows directly.

Not on the server yet (003 addition 4): `"songIntroCounts": { "<songId>": 3 }`. The client
already decodes it as optional. `introCounts(from:)` normalizes the response for badges: any id
in `songIdsWithSongIntros` whose response count is missing or 0 gets a normalized badge count of
1; once `songIntroCounts` ships with positive counts, those appear with no client change. A song
not in `songIdsWithSongIntros` with a response count of 0 or a missing key gets no badge.

Errors: 401, 403 (not an editor of this station), 404 (station). Any failure leaves the rows
without badges (Design decision 5).

## 2. `GET /v1/stations/:stationId/categories` — **unchanged**

Already called by `MusicLibraryPageModel` (`getStationCategories`); its audio blocks are the rows
the detail page shows. No change.

## 3. `POST /v1/stations/:stationId/intros/presigned-url` — **unchanged (live)**
## 4. `GET /v1/audio-blocks/normalization-status/commentary/:s3Key` — **unchanged (live)**
## 5. `POST /v1/stations/:stationId/intros` — **unchanged (live)**

The 003 recorder's upload, which this design reaches. `songAudioBlockId` is the tapped row's
`AudioBlock.id`. Shapes: 003 contract, endpoints 1–3.

## 6. `GET /v1/stations/:stationId/intros?songAudioBlockId=:id` — **not on the server yet**

Called by the 003 Song Intros sheet (`getSongIntros`). Until it ships, the sheet shows its inline
"Couldn't load intros" + Retry, and "Record New Intro" still works (Design decision 4). Shape:
003 contract, endpoint 5.

---

## Client-side model changes (this repo)

None. `LibraryResponse.songIntroCounts: [String: Int]?` already exists. `SongIntrosSheetModel`
takes the song as an `AudioBlock` instead of a `LibrarySong` (see the plan); that's a
constructor change, not a data model change. No persisted (`@Shared`) state is added.
