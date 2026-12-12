# 003 — Song Intro Uploads — API contract

All endpoints are owned by the playola monorepo server. Endpoints 1–3 are specified by the
monorepo's `factory/ready/004-curator-uploaded-intros` (`origin/develop` @ `5ef200c11`) and are
copied here verbatim from its contract; endpoints 4–5 are **additions this design needs the
monorepo to build** (they are not in 004 — hand-off items, not built in this repo).

The iOS flow: trim + convert on device → request presigned URL (1) → PUT the trimmed M4A to S3 →
poll normalization status (2) → create the intro (3). The Library reads counts via (4); the Song
Intros sheet lists via (5).

---

## 1. `POST /v1/stations/:stationId/intros/presigned-url` — **new (built by monorepo 004)**

Replaces playola-production `POST /v1/ios/stations/:id/source-tapes/presigned-url`.

Request:

```json
{ "originalFilename": "take.m4a" }
```

Response 200:

```json
{
  "presignedUrl": "https://playola-audio-images-intake.s3.amazonaws.com/intros/0a1b.../3f2c...m4a?X-Amz-...",
  "s3Key": "intros/{stationId}/{uuid}.m4a"
}
```

The presigned PUT targets the intake bucket (1-hour expiry); the returned `s3Key` is the
normalizer's **output** key in the audio-images bucket — poll (2) and create (3) with it, never
with the URL's own key. Same response shape as today's `IntroPresignedURLResponse`, which is kept.

Errors: 400 (bad extension), 401, 403 (not an editor of this station), 404 (station).

## 2. `GET /v1/audio-blocks/normalization-status/commentary/:s3Key` — **unchanged**

Already exists. iOS percent-encodes the whole `s3Key` as ONE path segment (the `/` must become
`%2F` — encode with `.alphanumerics` exactly as `getVoicetrackStatus` does; never
`appendingPathComponent`).

Response 200:

```json
{ "ready": true, "s3Key": "intros/{stationId}/{uuid}.m4a" }
```

Polled every 2 s for up to 120 s after the S3 upload (mirrors `VoicetrackUploadService`).

## 3. `POST /v1/stations/:stationId/intros` — **new (built by monorepo 004)**

Replaces playola-production `POST /v1/ios/stations/:id/source-tapes`.

Request:

```json
{
  "s3Key": "intros/{stationId}/{uuid}.m4a",
  "durationMS": 14250,
  "songAudioBlockId": "7c03e9b2-...",
  "title": "Intro: Lost Highway"
}
```

iOS sends `durationMS` of the trimmed M4A and omits `title` (the server defaults it to
`Intro: {song.title}`). Server bounds `durationMS` to 500–300000. The client enforces its own
stricter floor before uploading: selections under 600 ms are rejected (the extra 100 ms covers
AAC frame rounding so an export can never land under the server's 500 ms minimum — Design
decision 3), as are selections over 300 s.

Response 201: the canonical serialized `AudioBlock` (same shape `POST …/voicetracks` returns;
decodes into the existing PlayolaPlayer `AudioBlock` with the app's ISO decoder):

```json
{
  "id": "b4f1...",
  "type": "commentary",
  "title": "Intro: Lost Highway",
  "artist": "Bri Bagwell",
  "durationMS": 14250,
  "endOfMessageMS": 13250,
  "beginningOfOutroMS": 6625,
  "endOfIntroMS": 6625,
  "lengthOfOutroMS": 6625,
  "s3Key": "intros/{stationId}/{uuid}.m4a",
  "s3BucketName": "playola-audio-images",
  "downloadUrl": "https://playola-audio-images.s3.amazonaws.com/intros/...m4a",
  "precedesAudioBlocks": { "audioBlockIds": ["7c03e9b2-..."] },
  "limitToStations": ["{stationId}"],
  "transcription": null,
  "createdAt": "2026-12-10T18:00:00.000Z",
  "updatedAt": "2026-12-10T18:00:00.000Z"
}
```

Errors: 400, 401, 403, 404 (station/song/file not yet normalized), 409 (same `s3Key` already
registered — iOS never retries with the same key, so this surfaces only as a generic failure).

## 4. `GET /v1/stations/:stationId/library?includeSongIntroIds=true` — **changed (monorepo addition needed)**

Already consumed by iOS (`getStationLibrary`). Addition this design needs: per-song intro counts,
so the Library badge can say how many intros a song has (the id set alone cannot).

Response 200 (addition in `songIntroCounts`; `songIdsWithSongIntros` kept for compatibility):

```json
{
  "songs": [ { "...": "existing library song fields" } ],
  "songIdsWithSongIntros": ["7c03e9b2-..."],
  "songIntroCounts": { "7c03e9b2-...": 2 }
}
```

Counts cover exactly the songs with ≥1 intro (the same `precedesAudioBlocks` + `limitToStations`
query that already powers `songIdsWithSongIntros`, counted instead of deduped).

## 5. `GET /v1/stations/:stationId/intros?songAudioBlockId=:id` — **new (monorepo addition needed)**

Lists the intros attached to one song of this station, for the Song Intros sheet. Editor-only,
like (1) and (3). Expected behavior: 200 with an array of the same serialized `AudioBlock` shape
as (3), newest first; 401/403/404 as in (1).

```json
[ { "...": "serialized AudioBlock, as in endpoint 3" } ]
```

---

## Removed iOS calls (playola-production)

- `POST /v1/ios/stations/:id/source-tapes/presigned-url` (`getIntroPresignedURL`)
- `POST /v1/ios/stations/:id/source-tapes` (`createIntroSourceTape`)
- `GET /v1/ios/stations/:id/source-tapes/audio-block-ids` (`getArtistRecordingAudioBlockIds`)

No fallback path is kept (004 decision 13). Note for the monorepo: the main API's
`/v1/stations/:id/setup-progress` `sourceTapes` factor counts the old flow; whether it should
count uploaded intros instead is a server-side question flagged to the owner, not changed here.

## Client-side model changes (this repo)

- `LibraryResponse` gains `songIntroCounts: [String: Int]?` (optional — deployable before the
  server addition ships; `nil` falls back to treating each id in `songIdsWithSongIntros` as 1).
- `IntroPresignedURLResponse` is reused as-is for endpoint 1.
- `APIClient`: `getIntroPresignedURL` and the new `createIntro`, `getIntroStatus`, `getSongIntros`
  repoint/add against the main API (`Config.shared.baseUrl`); the three production calls above are
  deleted.
- No persisted (`@Shared`) state is added.
