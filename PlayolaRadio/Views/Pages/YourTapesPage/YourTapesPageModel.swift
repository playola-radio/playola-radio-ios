import Foundation
import Observation
import PlayolaPlayer
import Sharing

@MainActor
@Observable
final class YourTapesPageModel: ViewModel {

  // MARK: - Shared State
  @ObservationIgnored @Shared(.stationLists) private var stationLists
  @ObservationIgnored @Shared(.mainContainerNavigationCoordinator)
  private var mainContainerNavigationCoordinator

  // MARK: - Initialization
  init(tapes: [Tape]) {
    self.tapes = tapes
    super.init()
  }

  // MARK: - Properties
  struct Row: Equatable, Identifiable {
    let tape: Tape
    let title: String
    let subtitle: String
    let posterUrl: URL?
    var id: String { tape.id }
  }

  private let tapes: [Tape]

  // MARK: - User Actions
  func tapeRowTapped(_ tape: Tape) {
    let isTapeOpen = mainContainerNavigationCoordinator.path.contains {
      if case .tapePage = $0 { return true }
      return false
    }
    guard !isTapeOpen else { return }
    mainContainerNavigationCoordinator.push(.tapePage(TapePageModel(tape: tape)))
  }

  func backButtonTapped() {
    mainContainerNavigationCoordinator.pop()
  }

  // MARK: - View Helpers
  var navigationTitle: String { "Your Tapes" }
  var backButtonLabel: String { "Back to Your Library" }

  var rows: [Row] {
    let stations = stationLists.flatMap(\.allPlayolaStations)
    return tapes.map { tape in
      let text = tape.displayText(stations: stations)
      return Row(
        tape: tape, title: text.title, subtitle: text.subtitle, posterUrl: tape.posterUrl)
    }
  }
}
