//
//  DashboardDemoScene.swift
//  PlayolaRadio
//

#if DEBUG
  import Foundation

  extension DemoSceneController {
    func stubDashboard(into api: inout APIClient) {
      let station = fixtures.station(withId: HarnessFixtures.recklessStationId)
      api.fetchStation = { _, _ in station }
      api.fetchUserStations = { _ in station.map { [$0] } ?? [] }
      api.getProgrammingHealth = { _, stationId in
        ProgrammingHealth(
          stationId: stationId, status: .warning, freshPct: 82,
          checks: [
            ProgrammingHealthCheck(
              kind: "appearances", status: .healthy,
              progress: ProgrammingHealthCheckProgress(current: 4, required: 4)),
            ProgrammingHealthCheck(
              kind: "songCategoryFreshness", status: .warning,
              progress: ProgrammingHealthCheckProgress(current: 5, required: 8)),
            ProgrammingHealthCheck(
              kind: "breakerCategoryFreshness", status: .healthy,
              progress: ProgrammingHealthCheckProgress(current: 6, required: 6)),
            ProgrammingHealthCheck(
              kind: "pendingListenerQuestions", status: .warning,
              progress: ProgrammingHealthCheckProgress(current: 2, required: 0)),
          ])
      }
      api.getActiveListeningSessions = { _, _, airtime, endTime in
        let uniqueUsers = Self.activeListeners(airtime: airtime, endTime: endTime)
        return ActiveListeningSessionsResponse(
          summary: .init(
            totalSessions: uniqueUsers + 6, uniqueUsers: uniqueUsers,
            uniqueDevices: uniqueUsers, anonymousSessions: 0))
      }
      api.getListenerCounts = { _, _, startDate, endDate in
        ListenerCountsResponse(
          granularity: "week", startDate: startDate, endDate: endDate,
          timezone: "America/Chicago", buckets: Self.weeklyBuckets(endingAt: endDate))
      }
      api.getClientConfig = { _ in ClientConfig() }
      api.getSupportConversation = { _ in
        SupportConversationResponse(conversation: nil, unreadCount: 0)
      }
      api.getAirings = { _, _ in [] }
      api.getMyFulfillmentRequests = { _ in [] }
    }

    private nonisolated static func activeListeners(airtime: Date, endTime: Date?) -> Int {
      guard let endTime else { return 37 }
      let spanDays = endTime.timeIntervalSince(airtime) / 86_400
      if spanDays > 20 { return 540 }
      let isPriorWeek = Date().timeIntervalSince(airtime) > 10 * 86_400
      return isPriorWeek ? 174 : 212
    }

    private nonisolated static let weeklyUsers = [112, 134, 128, 151, 169, 183, 207, 241]

    private nonisolated static func weeklyBuckets(endingAt endDate: String)
      -> [ListenerCountsResponse.Bucket]
    {
      var calendar = Calendar(identifier: .gregorian)
      calendar.timeZone = TimeZone(identifier: "America/Chicago") ?? .current
      let formatter = DateFormatter()
      formatter.locale = Locale(identifier: "en_US_POSIX")
      formatter.calendar = calendar
      formatter.timeZone = calendar.timeZone
      formatter.dateFormat = "yyyy-MM-dd"
      let end = formatter.date(from: endDate) ?? Date()
      var currentMonday = end
      calendar.firstWeekday = 2
      if let interval = calendar.dateInterval(of: .weekOfYear, for: end) {
        currentMonday = interval.start
      }
      let lastIndex = weeklyUsers.count - 1
      return weeklyUsers.enumerated().map { index, users in
        let weeksBack = lastIndex - index
        let start = calendar.date(byAdding: .day, value: -7 * weeksBack, to: currentMonday)
        return ListenerCountsResponse.Bucket(
          bucketStart: formatter.string(from: start ?? currentMonday),
          uniqueUsers: users, uniqueDevices: users, totalSessions: users + 20,
          isLive: index == lastIndex)
      }
    }
  }
#endif
