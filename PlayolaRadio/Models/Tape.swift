import Foundation
import PlayolaPlayer

enum TapeStatus: String, Decodable, Sendable, Equatable {
  case pending
  case processing
  case completed
  case failed
  case unknown

  init(from decoder: Decoder) throws {
    let raw = try decoder.singleValueContainer().decode(String.self)
    self = TapeStatus(rawValue: raw) ?? .unknown
  }
}

struct Tape: Decodable, Sendable, Equatable, Hashable, Identifiable {
  let id: String
  let stationId: String
  let status: TapeStatus
  let recordedAt: Date
  let durationMS: Int?
  let videoUrl: URL?
  let posterUrl: URL?
  let shareUrl: URL
  let seenAt: Date?

  var isWatchable: Bool {
    status == .completed && videoUrl != nil && posterUrl != nil
  }
}

struct TapeDisplayText: Equatable {
  let title: String
  let subtitle: String
}

extension Tape {
  func displayText(
    stations: [PlayolaPlayer.Station],
    timeZone: TimeZone = .current,
    locale: Locale = .current
  ) -> TapeDisplayText {
    let station = stations.first { $0.id == stationId }
    let formatter = DateFormatter()
    formatter.locale = locale
    formatter.timeZone = timeZone
    formatter.dateFormat = "MMM d"
    let details = [station?.name, formatter.string(from: recordedAt), lengthText]
    return TapeDisplayText(
      title: station?.curatorName ?? "On-Air Tape",
      subtitle: details.compactMap { $0 }.joined(separator: " · ")
    )
  }

  private var lengthText: String? {
    durationMS.map { durationMS in
      let seconds = Int((Double(durationMS) / 1000).rounded())
      return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
  }
}

extension Tape {
  static func mockWith(
    id: String = "tape-1",
    stationId: String = "station-1",
    status: TapeStatus = .completed,
    recordedAt: Date = Date(timeIntervalSince1970: 1_797_098_400),
    durationMS: Int? = 42_000,
    videoUrl: URL? = URL(string: "file:///tmp/tape-1.mp4"),
    posterUrl: URL? = URL(string: "file:///tmp/tape-1.jpg"),
    shareUrl: URL = URL(filePath: "/t/a1B2c3D4"),
    seenAt: Date? = nil
  ) -> Tape {
    Tape(
      id: id,
      stationId: stationId,
      status: status,
      recordedAt: recordedAt,
      durationMS: durationMS,
      videoUrl: videoUrl,
      posterUrl: posterUrl,
      shareUrl: shareUrl,
      seenAt: seenAt
    )
  }
}
