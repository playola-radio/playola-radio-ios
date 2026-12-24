import CustomDump
import Dependencies
import Foundation
import Sharing
import Testing

@testable import PlayolaRadio

@Suite(.freshSharedState)
@MainActor
struct YourTapesPageTests {
  @Test
  func testRowsCarryTheDisplayTextInTheOrderGiven() {
    @Shared(.stationLists) var stationLists = tapeStationLists()
    let known = Tape.mockWith(id: "tape-b")
    let unknown = Tape.mockWith(id: "tape-a", stationId: "missing")
    let model = YourTapesPageModel(tapes: [known, unknown])
    let date = known.displayText(stations: []).subtitle

    expectNoDifference(
      model.rows,
      [
        .init(
          tape: known, title: "Reckless Kelly", subtitle: "Reckless Radio · \(date)",
          posterUrl: known.posterUrl),
        .init(
          tape: unknown, title: "On-Air Tape", subtitle: date, posterUrl: unknown.posterUrl),
      ])
  }

  @Test
  func testRowsNameTheArtistOfAHiddenStation() {
    @Shared(.stationLists) var stationLists = tapeStationLists(visibility: .hidden)
    let model = YourTapesPageModel(tapes: [.mockWith()])

    expectNoDifference(model.rows.map(\.title), ["Reckless Kelly"])
  }

  @Test
  func testTapeRowTappedPushesThatTapeOnce() {
    @Shared(.activeTab) var activeTab: MainContainerModel.ActiveTab = .yourLibrary
    @Shared(.mainContainerNavigationCoordinator) var coordinator =
      MainContainerNavigationCoordinator()
    let tape = Tape.mockWith(id: "tape-2")
    let model = YourTapesPageModel(tapes: [.mockWith(), tape])

    model.tapeRowTapped(tape)
    model.tapeRowTapped(tape)

    expectNoDifference(coordinator.yourLibraryPath.count, 1)
    if case .tapePage(let pushedModel) = coordinator.yourLibraryPath.last {
      expectNoDifference(pushedModel.tape, tape)
    } else {
      Issue.record("The tape was not pushed on the Library stack")
    }
  }

  @Test
  func testBackButtonTappedPopsThePath() {
    @Shared(.activeTab) var activeTab: MainContainerModel.ActiveTab = .yourLibrary
    @Shared(.mainContainerNavigationCoordinator) var coordinator =
      MainContainerNavigationCoordinator()
    let model = YourTapesPageModel(tapes: [.mockWith()])
    coordinator.push(.yourTapesPage(model))

    model.backButtonTapped()

    #expect(coordinator.yourLibraryPath.isEmpty)
  }
}
