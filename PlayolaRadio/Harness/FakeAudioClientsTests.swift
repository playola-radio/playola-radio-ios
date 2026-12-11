//
//  FakeAudioClientsTests.swift
//  PlayolaRadio
//

#if DEBUG
  import ConcurrencyExtras
  import CustomDump
  import Dependencies
  import Foundation
  import PlayolaPlayer
  import Testing

  @testable import PlayolaRadio

  @Suite(.freshSharedState)
  @MainActor
  struct FakeAudioClientsTests {
    @Test
    func uploadServiceEmitsStatusSequence() async throws {
      let clock = TestClock()
      let service = VoicetrackUploadService.demo(clock: clock, result: AudioBlock.mockWith())
      let statuses = LockIsolated<[LocalVoicetrackStatus]>([])
      let voicetrack = LocalVoicetrack(
        originalURL: URL(fileURLWithPath: "/tmp/in.wav"), title: "Demo")

      let task = Task { @MainActor in
        try await service.processVoicetrack(voicetrack, "station", "jwt") { status in
          statuses.withValue { $0.append(status) }
        }
      }
      await clock.advance(by: .seconds(5))
      _ = try await task.value

      expectNoDifference(
        statuses.value,
        [
          .converting, .uploading(progress: 0.35), .uploading(progress: 0.75), .normalizing,
          .finalizing, .completed,
        ])
    }

    @Test
    func recorderGrantsPermissionAndReturnsWav() async throws {
      let recorder = AudioRecorderClient.demo(clock: TestClock())

      let granted = await recorder.requestPermission()
      let url = try await recorder.stopRecording()

      #expect(granted)
      #expect(url.pathExtension == "wav")
      #expect(FileManager.default.fileExists(atPath: url.path))
    }

    @Test
    func playerReportsProgressThenFinishes() async throws {
      let clock = TestClock()
      let player = AudioPlayerClient.demo(clock: clock, duration: 1)
      let states = LockIsolated<[PlaybackState]>([])

      let session = try await player.startPlayback(URL(fileURLWithPath: "/tmp/x.wav")) { state in
        states.withValue { $0.append(state) }
      }
      await clock.advance(by: .seconds(2))
      await session.stop()

      #expect(states.value.last?.didFinish == true)
    }
  }
#endif
