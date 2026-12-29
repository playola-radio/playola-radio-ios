import CustomDump
import Foundation
import PlayolaPlayer
import Testing

@testable import PlayolaRadio

@Suite(.freshSharedState)
@MainActor
struct TapeTests {
  private let recordedAt = Date(timeIntervalSince1970: 1_797_098_400)
  private let locale = Locale(identifier: "en_US_POSIX")

  @Test
  func testUnrecognizedStatusDecodesAsUnknown() throws {
    let statuses = try JSONDecoder().decode(
      [TapeStatus].self, from: Data(#"["completed", "archived"]"#.utf8))

    expectNoDifference(statuses, [.completed, .unknown])
  }

  @Test
  func testDecodesATapeFromTheListResponse() throws {
    let tapes = try JSONDecoderWithIsoFull().decode(
      [Tape].self, from: Data(tapesResponseJSON.utf8))

    expectNoDifference(
      tapes,
      [
        Tape(
          id: "5f0c2a8e-3b1d-4e7a-9c55-1a2b3c4d5e6f",
          stationId: "1b2c3d4e-5f6a-4b7c-8d9e-0f1a2b3c4d5e",
          status: .completed,
          recordedAt: recordedAt,
          durationMS: 42_000,
          videoUrl: URL(string: "https://tapes.example.com/tapes/1b2c/5f0c.mp4"),
          posterUrl: URL(string: "https://tapes.example.com/tapes/1b2c/5f0c.jpg"),
          shareUrl: try #require(URL(string: "https://admin-api.playola.fm/t/a1B2c3D4")),
          seenAt: nil
        )
      ])
  }

  @Test
  func testIsWatchableOnlyWhenCompletedWithVideoAndPoster() {
    #expect(Tape.mockWith(status: .completed).isWatchable)
    for status in [TapeStatus.pending, .processing, .failed, .unknown] {
      #expect(!Tape.mockWith(status: status).isWatchable)
    }
    #expect(!Tape.mockWith(videoUrl: nil).isWatchable)
    #expect(!Tape.mockWith(posterUrl: nil).isWatchable)
  }

  @Test
  func testDisplayTextForAKnownStation() {
    expectNoDifference(
      displayText(for: .mockWith(durationMS: 42_000), stations: [recklessRadio]),
      TapeDisplayText(title: "Reckless Kelly", subtitle: "Reckless Radio · Dec 12 · 0:42"))
  }

  @Test
  func testDisplayTextForAnUnknownStation() {
    expectNoDifference(
      displayText(for: .mockWith(durationMS: 42_000), stations: []),
      TapeDisplayText(title: "On-Air Tape", subtitle: "Dec 12 · 0:42"))
  }

  @Test
  func testDisplayTextLeavesOutAMissingLength() {
    expectNoDifference(
      displayText(for: .mockWith(durationMS: nil), stations: [recklessRadio]),
      TapeDisplayText(title: "Reckless Kelly", subtitle: "Reckless Radio · Dec 12"))
  }

  @Test
  func testDisplayTextRoundsTheLengthToWholeSeconds() {
    expectNoDifference(
      displayText(for: .mockWith(durationMS: 59_600), stations: []),
      TapeDisplayText(title: "On-Air Tape", subtitle: "Dec 12 · 1:00"))
  }

  private var recklessRadio: PlayolaPlayer.Station {
    .mockWith(id: "station-1", name: "Reckless Radio", curatorName: "Reckless Kelly")
  }

  private func displayText(
    for tape: Tape, stations: [PlayolaPlayer.Station]
  ) -> TapeDisplayText {
    tape.displayText(stations: stations, timeZone: .gmt, locale: locale)
  }
}

private let tapesResponseJSON = """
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
      "videoUrl": "https://tapes.example.com/tapes/1b2c/5f0c.mp4",
      "posterUrl": "https://tapes.example.com/tapes/1b2c/5f0c.jpg",
      "ogImageUrl": "https://tapes.example.com/tapes/1b2c/5f0c.og.jpg",
      "audioUrl": "https://tapes.example.com/tapes/1b2c/5f0c.m4a",
      "width": 1080,
      "height": 1920,
      "shareUrl": "https://admin-api.playola.fm/t/a1B2c3D4"
    }
  ]
  """
