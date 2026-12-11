//
//  HarnessFixturesTests.swift
//  PlayolaRadio
//

import Testing

@testable import PlayolaRadio

#if DEBUG
  @Suite(.freshSharedState)
  @MainActor
  struct HarnessFixturesTests {
    @Test func stationListsDecodeAndContainReckless() {
      let fixtures = HarnessFixtures()

      #expect(!fixtures.stationLists.isEmpty)
      #expect(fixtures.station(withId: HarnessFixtures.recklessStationId) != nil)
    }
  }
#endif
