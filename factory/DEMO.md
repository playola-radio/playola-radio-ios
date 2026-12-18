# Demo Environment

## What this is

One safe, local instance of the iPhone app for recording a demo video: this checkout's
`PlayolaRadio-Local` build running on a dedicated simulator named **Playola Demo**, signed in,
talking only to the Playola server's own demo environment on this machine (a local copy of
production data). Nothing in it reaches a deployed server, so a demo can tap, save and delete
freely.

Why this build and no other:

- `PlayolaRadio` (Debug) talks to the production API, and `PlayolaRadio-Staging` talks to the
  staging API. Neither is used here.
- `PlayolaRadio-Local` sends every request to `localhost`. `make demo-env` builds it with
  `LOCAL_API_URL` set to the demo server, `http://localhost:10070` (the `SERVER_PORT` in the
  server repo's `docker/demo/compose.env`, read at run time). The app ignores any
  `LOCAL_API_URL` that isn't `localhost`, so a Local build can't reach a deployed server.
- The app signs in through the server's `POST /v1/auth/dev-login`, which only a development
  server has (production and staging answer 404). If that call fails, `make demo-env` stops
  before installing anything.
- The demo build uses a placeholder Mixpanel token, so demo taps stay out of the real analytics.

## Prerequisites

- Xcode 27 with an iOS simulator runtime (the newest installed one is used), `python3`, `curl`.
- The `Secrets*.xcconfig` files in `PlayolaRadio/Config/`. If `Secrets-Local.xcconfig` is
  missing, `make demo-env` runs `make setup-conductor`, which copies them from
  `~/playola/playola-radio-ios`.
- A checkout of the server repo (`playola-radio/playola`) that has `make demo-env`, at
  `~/playola/playola` or wherever `PLAYOLA_SERVER_DIR` points. Its own `factory/DEMO.md` lists
  what it needs: Docker (colima), and one secret the first time it downloads production data:
  - `RENDER_PRODUCTION_FOLLOWER_DB_URL`: the **external** connection string of the production
    **read replica** (Render dashboard → the production Postgres read replica → Connect →
    External). Put it in `~/factory/secrets.env` (never committed). `make demo-env` loads that
    file before it starts the server's demo, so it works the same from the factory or by hand:

    ```bash
    RENDER_PRODUCTION_FOLLOWER_DB_URL=postgres://...
    ```

This repo itself needs no secret beyond the `Secrets*.xcconfig` files above.

## Bring it up

```bash
make demo-env
```

It:

1. Uses the demo backend if it already answers at `http://localhost:10070/v1/health-check`;
   otherwise runs `make -C $PLAYOLA_SERVER_DIR demo-env` (downloads and restores production
   data the first time, starts the server) and waits for it.
2. Gets a token from the backend's dev-login (the development admin user), and checks that the
   routes the app's features need answer on the backend (not 503): for song intros, the station
   library (`GET /v1/stations/:id/library`) and the intro upload's presigned URL
   (`POST /v1/stations/:id/intros/presigned-url`, which only signs a URL and saves nothing). It
   stops if either doesn't answer 200.
3. Creates (once) and boots the **Playola Demo** simulator (iPhone 17 Pro) and opens Simulator.
4. Builds `PlayolaRadio-Local` into `/tmp/playola-ios-demo-derived-data`, installs it, writes the
   signed-in session into the app, grants it the microphone (so recording a song intro shows no
   system prompt), and launches it.

Re-running it is safe: the simulator, the build and the backend are reused, and the session is
rewritten. Set `PLAYOLA_SERVER_DIR` if your server checkout isn't at `~/playola/playola`.

**Record at:** the **Playola Demo** simulator, app `fm.playola.playolaradio`
(`PlayolaRadio-Local`), signed in, against `http://localhost:10070`. `make demo-env` prints the
simulator's id and a ready-made recording command:

```bash
xcrun simctl io <udid> recordVideo --codec h264 demo.mp4   # Ctrl-C to stop
```

Never open the profile tab or any screen with the account's name or email in a recording.

## Data

- **Source:** the server's demo database, `playola_demo`, restored from a `pg_dump` of the
  production **read replica**. The dump is read-only on production's side; the restore goes into
  a local Postgres. No seed data is involved, so stations, schedules and artwork look real.
- **Why it's safe:** the app's only server is the local one (checked by URL and by dev-login).
  The server's demo overlay blanks every outbound credential (email, push, AWS, OpenAI,
  reporting), so nothing done in the demo reaches a listener or a third party. Audio and artwork
  still stream from their public URLs, read-only.
- **Isolation:**
  - Simulator: its own device, **Playola Demo**, separate from any simulator you develop or run
    UX evidence on.
  - Build: its own derived data at `/tmp/playola-ios-demo-derived-data`.
  - Backend (owned by the server repo, whose `factory/DEMO.md` is the reference): Docker
    Compose project `playola-demo`, database `playola_demo`, API on `10070`, Postgres on
    `127.0.0.1:5442`, so it never collides with a dev server on `10020` or another repo's
    Postgres on `5432`/`5433`.
- **Stand-ins (owned by the server repo's demo overlay):** uploads go to the backend's local S3
  stand-in on `127.0.0.1:10090`, so recording a song intro uploads, reports "ready" and saves
  end to end without AWS. The app reaches it through the presigned URL the backend signs, and
  this repo adds no stand-in of its own: song intros call only the Playola API and that upload
  URL.
- **Known limits:**
  - Crash and error reports still go to Sentry, as they do from any local build. A demo that
    hits an error shows up there.
  - The simulator's microphone records the Mac's default input, and recording a real save
    needs two things on the Mac:
    1. An audio input device. A headless Mac mini has only speakers; a virtual loopback driver
       such as BlackHole 2ch works. Play speech into it with `say -a "BlackHole 2ch" "..."`
       while recording.
    2. macOS microphone permission for the simulator. It is asked for on behalf of
       **SimulatorTrampoline** (`com.apple.CoreSimulator.SimulatorTrampoline`), and someone has
       to allow it at the Mac (System Settings → Privacy & Security → Microphone → Simulator);
       an agent's shell can't grant it. On the demo Mac it is allowed. Without it every take is
       empty, "Use Recording" says "That's too short to use", and nothing uploads. To check,
       look at the microphone requests during a recording:
       `/usr/bin/log show --last 5m --info --predicate 'process == "tccd"' | grep -A4 kTCCServiceMicrophone | grep AUTHREQ_RESULT`
       should show `authValue=2`.
    With both in place, a take records the speech, uploads to the S3 stand-in, and the song's
    Intros badge goes up by one.
    The upload routes themselves answer (the bring-up checks them).
  - The Song Intros sheet shows "Couldn't load intros" + Retry: `GET /v1/stations/:id/intros`
    is not on the server yet (404). "Record New Intro" still opens the recorder.
  - Song previews (the play buttons on Music rows) fail with "The requested URL was not found
    on this server": the demo data's song audio files aren't in the S3 stand-in.

## Reset / tear down

```bash
make demo-env-down
```

Deletes the **Playola Demo** simulator (and with it the app and its session). The next
`make demo-env` rebuilds it, signed in, from scratch.

The backend keeps running, because a web demo may be using it at the same time. To stop it and
drop its database too, so the next `make demo-env` restores a fresh copy of the data:

```bash
make -C ~/playola/playola demo-env-down   # or your PLAYOLA_SERVER_DIR
```
