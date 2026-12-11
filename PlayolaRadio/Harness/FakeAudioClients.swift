//
//  FakeAudioClients.swift
//  PlayolaRadio
//

#if DEBUG
  import Dependencies
  import Foundation
  import PlayolaPlayer

  private let demoTick: Duration = .milliseconds(100)
  private let demoTickSeconds: TimeInterval = 0.1

  private actor SimulatedTimeline {
    private(set) var position: TimeInterval = 0
    private(set) var isRunning = false

    private var ticker: Task<Void, Never>?

    func start() { isRunning = true }

    func startTicking(clock: any Clock<Duration>) {
      isRunning = true
      ticker?.cancel()
      ticker = Task {
        while !Task.isCancelled {
          do {
            try await clock.sleep(for: demoTick)
          } catch {
            return
          }
          tick()
        }
      }
    }

    func pause() {
      ticker?.cancel()
      isRunning = false
    }

    func reset() {
      ticker?.cancel()
      position = 0
      isRunning = false
    }
    func seek(to time: TimeInterval) { position = time }
    func tick() {
      guard isRunning else { return }
      position += demoTickSeconds
    }
  }

  enum DemoSpeech {
    static func level(at time: TimeInterval) -> Float {
      let envelope = abs(sin(time * 5.3)) * abs(sin(time * 1.7 + 0.4))
      return Float(0.2 + 0.6 * envelope)
    }

    static var voicetrackURL: URL {
      guard let url = Bundle.main.url(forResource: "demo-voicetrack", withExtension: "wav") else {
        fatalError("demo-voicetrack.wav is missing from the app bundle")
      }
      return url
    }
  }

  extension AudioRecorderClient {
    static func demo(clock: any Clock<Duration>) -> AudioRecorderClient {
      let timeline = SimulatedTimeline()

      return AudioRecorderClient(
        requestPermission: { true },
        prepareForRecording: {},
        startRecording: { await timeline.startTicking(clock: clock) },
        stopRecording: {
          await timeline.reset()
          return DemoSpeech.voicetrackURL
        },
        currentTime: { await timeline.position },
        deleteRecording: { _ in },
        getAudioLevel: { DemoSpeech.level(at: await timeline.position) },
        startRecordingWithUpdates: { onStateChange in
          await timeline.reset()
          await timeline.start()
          let ticker = Task {
            var samples: [Float] = []
            while !Task.isCancelled {
              do {
                try await clock.sleep(for: demoTick)
              } catch {
                return
              }
              await timeline.tick()
              let time = await timeline.position
              samples.append(DemoSpeech.level(at: time))
              await onStateChange(
                RecordingState(currentTime: time, waveformSamples: samples, isRecording: true))
            }
          }
          return RecordingSession(
            stop: {
              ticker.cancel()
              let time = await timeline.position
              await timeline.reset()
              await onStateChange(
                RecordingState(currentTime: time, waveformSamples: [], isRecording: false))
              return DemoSpeech.voicetrackURL
            },
            cancel: {
              ticker.cancel()
              await timeline.reset()
              await onStateChange(.idle)
            },
            delete: { _ in }
          )
        },
        usesExternalMicrophone: { true }
      )
    }
  }

  extension AudioPlayerClient {
    static func demo(clock: any Clock<Duration>, duration: TimeInterval) -> AudioPlayerClient {
      let timeline = SimulatedTimeline()

      return AudioPlayerClient(
        loadFile: { _ in await timeline.reset() },
        play: { await timeline.startTicking(clock: clock) },
        pause: { await timeline.pause() },
        stop: { await timeline.reset() },
        seek: { time in await timeline.seek(to: time) },
        currentTime: { await timeline.position },
        duration: { duration },
        isPlaying: { await timeline.isRunning },
        startPlayback: { _, onStateChange in
          let sessionTimeline = SimulatedTimeline()
          await sessionTimeline.start()
          let ticker = Task {
            while !Task.isCancelled {
              do {
                try await clock.sleep(for: demoTick)
              } catch {
                return
              }
              await sessionTimeline.tick()
              let time = min(await sessionTimeline.position, duration)
              let playing = await sessionTimeline.isRunning
              if time >= duration {
                await onStateChange(
                  PlaybackState(
                    currentTime: duration, duration: duration, isPlaying: false, didFinish: true))
                return
              }
              await onStateChange(
                PlaybackState(currentTime: time, duration: duration, isPlaying: playing))
            }
          }
          return PlaybackSession(
            play: { await sessionTimeline.start() },
            pause: { await sessionTimeline.pause() },
            stop: {
              ticker.cancel()
              await sessionTimeline.reset()
            },
            seek: { time in await sessionTimeline.seek(to: time) },
            cancel: { ticker.cancel() }
          )
        }
      )
    }
  }

  extension VoicetrackUploadService {
    static func demo(clock: any Clock<Duration>, result: AudioBlock) -> VoicetrackUploadService {
      VoicetrackUploadService(
        processVoicetrack: { _, _, _, onStatusChange in
          let steps: [LocalVoicetrackStatus] = [
            .converting,
            .uploading(progress: 0.35),
            .uploading(progress: 0.75),
            .normalizing,
            .finalizing,
            .completed,
          ]
          for step in steps {
            await onStatusChange(step)
            try await clock.sleep(for: .milliseconds(250))
          }
          return result
        }
      )
    }
  }
#endif
