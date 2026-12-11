# 003 — Song Intro Uploads (multiple intros, on-device silence trim)

## Who and why

A curator (station owner) records spoken intros for songs in their station Library and they go
on the air by themselves. Today the Library's mic button uploads a raw take to playola-production
as a source tape, where it dead-ends waiting for a human editor, and the button disappears after
one take. This slice repoints the upload at the main API's new intros pipeline (monorepo design
`factory/ready/004-curator-uploaded-intros`, read at `/Users/brian/playola/playola`
`origin/develop` @ `5ef200c11`): the take is silence-trimmed on the device, loudness-normalized by
the existing server pipeline, and attached to its song — and the Library now encourages **multiple
intros per song**: a count badge on the mic, and a sheet to listen to the intros already recorded.

**Out of scope:**

- Deleting or renaming an intro (the server deferred deletion; 004 decision 9). A botched take
  keeps airing with no self-serve fix — accepted there, accepted here.
- The server work itself. Two additions beyond 004 are required (library intro counts and a
  per-song intros list — see `ApiContract.md`); they are built in the playola monorepo, not here.
- The Ask-Me-Anything show-opening intro flow (`RecordWithMultiStepPromptModel.askMeAnythingIntro`)
  — a different recorder with a different purpose; untouched.
- Surfacing 004's known limitation that an intro for a song in a category no intro segment
  precedes will not air until the song moves.
- Migrating or displaying the old playola-production source tapes.

**Realistic sizes:** a library is hundreds of songs (the page already handles that with search and
an A–Z index). Intros per song: typically 1–5, tens over time for a favorite song — the Song
Intros sheet is a scrolling list. An active curator uploads a few intros per week.

## Screens

### Library (Broadcast) — song rows with intro count

![Library rows](screenshots/library-broadcast--intro-badges.png)

Address: Station tab → Library (existing `LibraryPage`). Reached and left as today.
Changed: the mic button no longer disappears when a song has an intro. Every non-pending row shows
the mic; a song with ≥1 intro shows a small count badge on the mic button. Tap with zero intros →
Record Intro sheet directly (today's behavior). Tap with ≥1 → Song Intros sheet. All other row
states (pending removal, processing, trash button) are unchanged.

### Song Intros sheet — loaded

![Song Intros loaded](screenshots/song-intros-sheet--loaded.png)

Address: new sheet (`PlayolaSheet.songIntrosSheet`), presented from a Library row's mic button when
the song has intros. Left by swiping down, the top-left circular X button, or tapping "Record New
Intro" (which swaps to the Record Intro sheet). Shows the song header (art, title, artist), an
"N INTROS" count header ("1 INTRO" singular), one row per intro — "Recorded <MMM d, yyyy>" and
duration with play/pause via the existing `SongPreviewPlayer`, the playing row expanding an inline
scrubber — newest first, and a primary "Record New Intro" button.

### Song Intros sheet — loading

![Song Intros loading](screenshots/song-intros-sheet--loading.png)

Spinner in place of the list while the intros load.

### Song Intros sheet — load failed

![Song Intros error](screenshots/song-intros-sheet--error.png)

Inline error ("Couldn't load intros") with a Retry button, per the convention that failed loads are
inline, not alerts. "Record New Intro" still works.

### Song Intros sheet — empty

![Song Intros empty](screenshots/song-intros-sheet--empty.png)

Defensive only (the sheet opens only for songs with intros, but the list is fetched fresh): mic
glyph, "No intros yet" and "Record one and it goes on the air by itself." over the Record New
Intro button.

### Record Intro — idle (new copy)

![Record Intro idle](screenshots/record-intro--idle.png)

Address: existing `RecordIntroPage` full-screen cover. Layout unchanged; the instructions change
because no human edits the take anymore (Decision 5). The top-right Done button closes the page —
it shows in idle and on success, and hides while recording, reviewing, or uploading (Decision 11).

### Record Intro — flip prompt (existing behavior, drawn for completeness)

![Record Intro flip prompt](screenshots/record-intro--flip-prompt.png)

Tapping the record button shows the app's standard flip-to-record setup (the existing
`FlipToRecordOverlay` component, unchanged): flip the phone to start, flip back to stop. Left by
Cancel or tapping the scrim.

### Record Intro — countdown (existing behavior, drawn for completeness)

![Record Intro countdown](screenshots/record-intro--countdown.png)

The existing 3-second countdown after the flip; turning the phone back over cancels.

### Record Intro — review & trim

![Record Intro review](screenshots/record-intro--review-trim.png)

New review state, replacing today's plain playback review. The waveform shows the whole take with
the auto-detected cut points as two drag handles: audio outside the handles is dimmed and will not
upload. The curator listens back (play + scrubber play only the selected range) and drags a handle
if the automatic trim cut too much (Decision 10). The instructions block is replaced by the trim
hint ("Silence was trimmed automatically. Drag the handles if it cut too much."). Try Again
re-records; Discard abandons; "Use Recording" exports the selected range and uploads it.

### Record Intro — processing

![Record Intro processing](screenshots/record-intro--processing.png)

New upload status step: after the S3 upload the app waits for server loudness-normalization
("Processing…" with spinner), then saves ("Saving…"). Status order: Trimming… → Uploading… (with
progress bar) → Processing… → Saving… → success. The trimmed waveform stays on screen with its
handles frozen; Try Again, Discard, Use Recording and Done are all hidden until the upload
succeeds or fails (Decision 12).

### Record Intro — success

![Record Intro success](screenshots/record-intro--success.png)

Success copy says the intro "will start airing soon" (the schedule is materialized ~4 h ahead —
004 decision 6 says never promise "on next play"). The trimmed waveform stays visible and the
curator taps Done to close (no auto-dismiss — Decision 11). A failed upload shows the standard
recording-failed alert and returns to the review & trim state, where Try Again, Discard and Use
Recording are available again.

## Decisions

1. **Mic button always visible; count badge when the song has intros.** (Owner, 2026-12-10.) The
   count comes from a new `songIntroCounts` field on the library response (see `ApiContract.md`);
   until the server ships it, membership in `songIdsWithSongIntros` displays as 1.
2. **Tap targets:** zero intros → recorder directly (one tap for the common case); one or more →
   Song Intros sheet with listen + "Record New Intro". (Owner, 2026-12-10.)
3. **The curator hears the trimmed take in review.** (Owner, 2026-12-10.) When recording stops,
   the app detects first/last speech from the WAV's PCM (RMS windows above a threshold, ~150 ms
   padding kept on each side) and sets the review's cut points there. The review player plays the
   original WAV constrained to the selected range, so playback, scrubber and duration all show
   exactly what will air. "Use Recording" exports the selected range to M4A once and uploads it.
   A take with no window above the threshold is left untrimmed (handles at the ends). A selected
   range below the server's 500 ms minimum is rejected with the recording-failed alert before
   upload — the client checks against a 600 ms floor so AAC frame rounding (±25–50 ms at export)
   can never land the exported file under the server's minimum. A selection over the server's
   5-minute cap (`durationMS` > 300000) is likewise rejected with an alert before anything
   uploads.
4. **All three playola-production source-tapes calls are dropped** (`getIntroPresignedURL`,
   `createIntroSourceTape`, `getArtistRecordingAudioBlockIds`) — matches 004 decision 13. "Has
   intro" truth is the library endpoint alone (plus the session-local bump after an upload). Songs
   whose only takes went to the old dead-end flow lose their mark; harmless, since the mark no
   longer hides anything. (Owner, 2026-12-10.)
5. **Record page copy** no longer promises editing, and does **not** mention the automatic silence
   trim (owner, 2026-12-10). Instructions: "Please use a good external microphone for this." /
   "What you record is what airs — re-record until you're happy with it." Success: "Upload
   Complete!" + "Your intro will start airing soon."
6. **Upload pipeline = the 004 contract**, mirroring `VoicetrackUploadService`: presigned URL →
   S3 PUT → poll `normalization-status` (2 s interval, 120 s cap) → create intro. Status labels:
   Trimming… / Uploading… / Processing… / Saving…. A failed poll fails the upload immediately
   (fail fast, same as voicetracks — owner, 2026-12-11), and hitting the 120 s cap is an error
   shown to the curator, never a silent fall-through to the create call.
7. **Retry re-runs the whole upload with a fresh presigned key** (same as voicetracks; never hits
   the 409 replay guard). If a create succeeds but the response is lost, a retry can produce a
   duplicate intro; accepted — rare, and multiple intros are legitimate.
8. **No ModelChanges.md:** no stored model changes anywhere — the two server additions are derived
   from existing data, and iOS stores nothing new.
9. **Merge gating:** the repoint PR merges only after the monorepo work (004 + the two additions)
   is live in production; until then the current source-tape flow keeps working on `develop`.
   `songIntroCounts` is decoded as optional so the app is deployable either way. No environment
   gate of any kind.
10. **The cut points are adjustable in review.** (Owner, 2026-12-10.) The auto-trim is a default,
    not a verdict: the review waveform shows both cut points as drag handles over the full take,
    and the curator can move either one in any direction (out to recover speech the trim cut, or
    in to tighten further), bounded only by each other. Playback always previews the current
    selection. Nothing is destructive until "Use Recording" exports the selection; Try Again and
    Discard behave as today. The recorder reuses the app's standard flip-to-record setup
    (`FlipToRecordOverlay`) unchanged.
11. **Done is the only exit, shown in idle and on success.** (Owner, 2026-12-11.) The page is a
    full-screen cover, so idle keeps the top-right Done button (without it a curator who changes
    their mind is trapped). Success also ends on an explicit Done tap — the current 1-second
    auto-dismiss goes away, giving time to read the airing-soon message. Done hides while
    recording, reviewing, or uploading.
12. **Uploading locks the review in place.** (Owner, 2026-12-11.) During
    Trimming/Uploading/Processing/Saving the trimmed waveform stays on screen with handles
    frozen, and Try Again / Discard / Use Recording are hidden — nothing can mutate or delete the
    recording while the upload is in flight (today's code lets Try Again delete the file
    mid-upload; that bug does not carry over). On failure the page returns to review & trim with
    the buttons restored.

## Audit

Checked against the code on 2026-12-10: navigation and presentation reuse
`mainContainerNavigationCoordinator.presentedSheet` + `PlayolaSheet` (one sheet at a time — the
intros sheet swaps to the recorder, and upload completion dismisses to the Library, whose count was
bumped via callback); the intros list reuses `SongPreviewPlayer` and decodes the same `AudioBlock`
the voicetrack create returns; the upload service mirrors `VoicetrackUploadService` step for step;
the s3Key is percent-encoded as one path segment the way `getVoicetrackStatus` already does; all
copy lives in models per the Model/View rules; every list state (loading, loaded, error, empty) is
drawn; nothing user-changeable is stored twice (counts are display-only and refreshed from the
server on each library load).

## Done when

- [ ] Recording an intro from the Library trims the silence: the review playback starts on the
  first spoken word and ends on the last, and that is exactly what airs.
- [ ] The review screen shows the cut points as drag handles on the waveform; moving a handle
  changes what plays back and what uploads.
- [ ] After an upload completes, the success message says the intro will start airing soon, and
  the song's mic button shows a count badge without re-opening the page.
- [ ] Tapping the mic on a song with intros opens a sheet listing each intro with recorded date
  and duration; each plays and pauses in place.
- [ ] "Record New Intro" from the sheet opens the recorder, and the new intro raises the song's
  count after upload.
- [ ] Tapping the mic on a song with no intros opens the recorder directly.
- [ ] A take whose trimmed selection is shorter than 0.6 seconds is rejected with an error before upload.
- [ ] The upload goes to the main Playola API (an intro recorded after this ships appears in the
  station's intro rotation with no editor involved), and the old production source-tape calls are
  gone from the app.
