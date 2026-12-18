# 004 — Song intros from music — Owner answers

## Blocker — "needs owner": an audio input device on the demo recording Mac

**Resolved by owner, 2026-12-17.**

PR 1's code work was complete; the only thing it couldn't do was record the demo
video, because the demo recording Mac (the factory-home Mac mini) had **no audio input
device at all** — a Mac mini has no built-in microphone, so CoreAudio listed only
"Mac mini Speakers" (output) and zero inputs. With nothing for the input to capture,
the iOS simulator's microphone recorded silence, so a demo of an intro saving and its
badge going up by one couldn't be produced.

**What was done:** installed **BlackHole 2ch** (0.7.1), the open-source virtual
loopback audio driver, via Homebrew:

```
brew install --cask blackhole-2ch
sudo killall coreaudiod   # reload CoreAudio so it picks up the new HAL plug-in
```

The HAL plug-in is now at `/Library/Audio/Plug-Ins/HAL/BlackHole2ch.driver`, and
CoreAudio reports **BlackHole 2ch** as the default input device with 2 input channels.
The simulator now has an audio input device available, so the demo recording can
proceed on the next retry. No kernel-extension approval or reboot was required (Apple
Silicon); the driver is cleanly removable with `brew uninstall --cask blackhole-2ch`.

**Retry can proceed.** Re-record the UX-evidence demo showing an intro being recorded,
saved, and its "Intros" badge incrementing by one.
