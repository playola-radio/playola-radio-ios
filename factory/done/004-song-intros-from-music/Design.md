# 004 — Song Intros from Music

## Who and why

Station artists and curators record short spoken intros that play before their songs on air.
Recording works end to end (design 003, `factory/done/003-song-intro-uploads`), but the only
way in was the old broadcast Library page, and the Artist 3-tab redesign left that page with
no entry point. Right now nobody can record an intro. This slice puts an "Intros" button, with
a count badge, on every song row of Station → Music. Tapping it reaches the 003 recorder and the
Song Intros sheet. The old Library page is deleted.

Backend read at `/Users/brian/playola/playola` `origin/develop` @ `3830bd43d`.

**Out of scope:**

- Adding songs to or removing songs from the library, and the library request list. The old
  Library page did these; they get their own design later. Until then curators can't do them
  from the app (accepted: the owner retired that page with the 3-tab redesign).
- The Listeners inbox (`BroadcastersListenerQuestionPage`) and where it lives. Split off; today
  it is reached only from a Dashboard improvement item.
- Server work. The two 003 additions (`songIntroCounts` on the library response, and the per-song
  intros list `GET /v1/stations/:stationId/intros?songAudioBlockId=`) are not on the server yet.
  This design ships without them (Decision 4) and starts using them automatically once they ship.
- Changes to the Song Intros sheet or the recorder: both are reached exactly as 003 built them.
- Deleting or renaming an intro (deferred by the server, as in 003).

**Realistic sizes:** a station library is hundreds of songs; a category is tens to a couple of
hundred. Both lists already have search, title/artist sort and an A–Z index. Intros per song:
usually 0–5, and the badge must still read at two digits.

## Screens

### Music · All Songs (and category detail) · with intro counts

![Music rows with intro counts](screenshots/music-all-songs--with-intro-counts.png)

Address: Station tab → Music → "All Songs" or any category (the existing
`MusicCategoryDetailPage`, one page for both). Reached by tapping a row on the Music page;
left with the back button. Canvas frame `oLVFi`.

Changed: every song row ends with an "Intros" pill (a mic icon and the word "Intros") after the
duration. A song with intros shows a red count badge on the pill's top-right corner; a song with
none shows the pill alone. On the playing row the duration moves to the scrubber line, as today,
and the pill stays. Tapping the pill:

- **0 intros** → the Record Intro page opens directly (`factory/done/003-song-intro-uploads/screenshots/record-intro--idle.png`).
- **1 or more** → the Song Intros sheet opens (`…/song-intros-sheet--loaded.png`, `--loading`,
  `--error`, `--empty`), and its "Record New Intro" opens the recorder.

After an upload finishes, the song's badge goes up by one without leaving the page. Search, sort,
the A–Z index, preview playback, and the empty states ("No songs in this category yet." / "No
songs match your search.") are unchanged.

### Music · All Songs (and category detail) · counts unavailable

![Music rows with counts unavailable](screenshots/music-all-songs--counts-unavailable.png)

Same address. Canvas frame `W6TLjP`. Shown while the intro counts are loading, or when they fail
to load: every row shows the pill with no badge, and there is no message. A tap opens the
recorder directly, since the song is treated as having 0 intros. The song list itself doesn't
depend on the counts.

### Reached, unchanged (003)

Song Intros sheet (loaded, loading, error, empty) and Record Intro (idle, flip prompt, countdown,
review & trim, processing, success): see `factory/done/003-song-intro-uploads/Design.md`. They
aren't re-exported here because this design doesn't change them.

## Decisions

1. **Entry point: Station → Music song rows (option A).** (Owner, 2026-12-17.) Curators already
   browse their library on Station → Music. The pill sits on the `MusicCategoryDetailPage` rows,
   so it works in All Songs and in every category. Rejected: a separate "Song Intros" row on the
   Station tab (B), and bringing back the old Library page (C).
2. **The old Library page (`LibraryPage`) is deleted in the same PR.** (Owner, 2026-12-17.) It
   has no entry point. Its add/remove/request features become a later design, and their API
   calls stay in `APIClient` for that design to reuse.
3. **Row control: a labelled "Intros" pill with a red count badge (layout C2).** (Owner,
   2026-12-17.) The owner rejected a bare mic circle because it wasn't clear it meant "record an
   intro". "Intros" is plural so it matches both the count and the list it opens, and the pill
   is the same width on every row. Dropped explorations, kept on the canvas and marked
   "Dropped": A mic circle (`hKalm`), B inline mic (`Hct4Y`), C "Intro" pill (`ZtEFS`),
   D circle plus a hint line (`SDfnN`), C+D (`hVxSf`).
4. **The entry point doesn't wait for the server additions, and there is no environment gate.**
   (Owner brief, 2026-12-17.) Until the server sends `songIntroCounts`, a song listed in
   `songIdsWithSongIntros` shows a badge of "1" (003's rule). Until the per-song intros list
   ships, opening the sheet for a song with intros shows 003's inline "Couldn't load intros" +
   Retry, and "Record New Intro" still works. This is accepted, and both start working by
   themselves once the server ships them.
5. **If the counts are still loading or fail, show the pill alone and no message.** (Owner,
   2026-12-17.) Recording still works, and a page-level error would be louder than the badge is
   worth. Errors other than cancellations and network drops are reported through
   `errorReporting`.
6. **Starting an intro stops the song preview.** A tap on the pill stops any preview playing on
   the page before the sheet or recorder opens, so the two never play over each other.
7. **The canvas conflicts are settled in favour of this design.** `VIcFX` ("Library (Broadcast) ·
   Intro Counts", 003's badge on the old Library rows) is superseded: that page is gone. The
   Music All Songs mockup `SeRvJ` and its category twin `z2PgEC` are superseded *for row trailing
   content only* by `oLVFi`/`W6TLjP`; their header, search, sort and index are still the spec.
   `design/DESIGN_STATUS.md` records both.
8. **Counts load on the Music detail page itself**, through the existing library endpoint, each
   time the page appears. They aren't added to the categories response or passed down from the
   Music page. One request of a few hundred small rows is cheap, and it keeps one source of truth
   (the server).

## Audit

Checked against the code on 2026-12-17:

1. **Consistency:** presentation reuses `mainContainerNavigationCoordinator.presentedSheet`
   with `.songIntrosSheet` / `.recordIntroPage`, plus `SongIntrosSheetModel.onRecordNewIntro`,
   which opens the recorder only after the sheet has dismissed (covered by `MainContainerTests`).
   The pill reuses the app's control surface and fonts; the badge reuses the brand red of 003's
   `IntroCountBadge`.
2. **Completeness:** every row can reach both recording and listening, and nothing dead-ends.
   Loading and failed counts are drawn ("counts unavailable"), and the sheet and recorder states
   are in 003. Creating an intro is the only write; there's no edit or delete (out of scope, as
   in 003).
3. **Fewer inputs:** the song is known from the row, so the recorder gets its title, artist,
   art and id prefilled.
4. **One source of truth:** library song ids **are** the audio-block ids the Music page lists
   (the server builds the library from the station's categories' audio blocks). So the counts
   key straight onto the rows with no mapping. Counts are display-only and refetched on appear.
   The only local write is the +1 after an upload, which the next fetch confirms.
5. **Fewest fields:** no stored model changes and no new client model. `LibraryResponse` already
   has the optional `songIntroCounts`.
6. **Copy and density:** the rows keep today's density at hundreds of songs (68 pt, 94 pt while
   playing). The badge is 16 pt and holds two digits. VoiceOver reads the pill as "Intros for
   <song>" plus ", <N> recorded" when the count is known.

## Done when

- [ ] Every song row on Station → Music → All Songs, and on every category, shows an "Intros"
  button.
- [ ] A song that has intros shows a red count badge on its Intros button; a song with none shows
  no badge.
- [ ] Tapping Intros on a song with no intros opens the Record Intro page for that song.
- [ ] Tapping Intros on a song with intros opens the Song Intros sheet for that song, and "Record
  New Intro" there opens the recorder.
- [ ] After an intro uploads, that song's badge goes up by one without leaving the page.
- [ ] Tapping Intros while a song preview is playing stops the preview.
- [ ] If the intro counts can't be loaded, the rows still show the Intros buttons (no badges, no
  error message), and tapping one opens the recorder.
- [ ] The old Library page is gone from the app.
