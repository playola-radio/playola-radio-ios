//
//  AppleAdsAttributionTests.swift
//  PlayolaRadio
//

import ConcurrencyExtras
import CustomDump
import Dependencies
import Foundation
import Sharing
import Testing

@testable import PlayolaRadio

@Suite(.freshSharedState)
@MainActor
struct AppleAdsAttributionTests {
  private struct ServerError: Error {}
  private struct NoTokenError: Error {}

  private let user = LoggedInUser(id: "user-1", firstName: "Ann", email: "ann@example.com")

  @Test
  func testSignedInUnsentUserPostsFreshTokenAndIsMarkedSent() async {
    @Shared(.auth) var auth = Auth(loggedInUser: user)
    @Shared(.appleAdsAttributionSentUserIds) var sentUserIds = []
    let posts = LockIsolated<[[String]]>([])

    await withDependencies {
      $0.appleAdsAttribution.attributionToken = { "token-1" }
      $0.api.sendAppleAdsAttribution = { jwt, token in posts.withValue { $0.append([jwt, token]) } }
    } operation: {
      await sendAppleAdsAttributionIfNeeded()
    }

    expectNoDifference(posts.value, [[user.jwt, "token-1"]])
    expectNoDifference(sentUserIds, ["user-1"])
  }

  @Test
  func testAlreadySentUserRequestsNoTokenAndPostsNothing() async {
    @Shared(.auth) var auth = Auth(loggedInUser: user)
    @Shared(.appleAdsAttributionSentUserIds) var sentUserIds = ["user-1"]

    // The unimplemented test values fail the test if either is called.
    await sendAppleAdsAttributionIfNeeded()

    expectNoDifference(sentUserIds, ["user-1"])
  }

  @Test
  func testSecondCallAfterSuccessPostsOnlyOnce() async {
    @Shared(.auth) var auth = Auth(loggedInUser: user)
    @Shared(.appleAdsAttributionSentUserIds) var sentUserIds = []
    let postCount = LockIsolated(0)

    await withDependencies {
      $0.appleAdsAttribution.attributionToken = { "token" }
      $0.api.sendAppleAdsAttribution = { _, _ in postCount.withValue { $0 += 1 } }
    } operation: {
      await sendAppleAdsAttributionIfNeeded()
      await sendAppleAdsAttributionIfNeeded()
    }

    expectNoDifference(postCount.value, 1)
  }

  @Test
  func testServerFailureLeavesUserUnsentAndNextLaunchRetriesWithNewToken() async {
    @Shared(.auth) var auth = Auth(loggedInUser: user)
    @Shared(.appleAdsAttributionSentUserIds) var sentUserIds = []
    let reportedErrors = LockIsolated(0)

    await withDependencies {
      $0.appleAdsAttribution.attributionToken = { "first-token" }
      $0.api.sendAppleAdsAttribution = { _, _ in throw ServerError() }
      $0.errorReporting.reportError = { _, _ in reportedErrors.withValue { $0 += 1 } }
    } operation: {
      await sendAppleAdsAttributionIfNeeded()
    }
    expectNoDifference(sentUserIds, [])
    expectNoDifference(reportedErrors.value, 1)

    let postedTokens = LockIsolated<[String]>([])
    await withDependencies {
      $0.appleAdsAttribution.attributionToken = { "second-token" }
      $0.api.sendAppleAdsAttribution = { _, token in postedTokens.withValue { $0.append(token) } }
    } operation: {
      await sendAppleAdsAttributionIfNeeded()
    }
    expectNoDifference(postedTokens.value, ["second-token"])
    expectNoDifference(sentUserIds, ["user-1"])
  }

  @Test
  func testNetworkFailureIsNotReported() async {
    @Shared(.auth) var auth = Auth(loggedInUser: user)
    @Shared(.appleAdsAttributionSentUserIds) var sentUserIds = []
    let reportedErrors = LockIsolated(0)

    await withDependencies {
      $0.appleAdsAttribution.attributionToken = { "token" }
      $0.api.sendAppleAdsAttribution = { _, _ in throw URLError(.notConnectedToInternet) }
      $0.errorReporting.reportError = { _, _ in reportedErrors.withValue { $0 += 1 } }
    } operation: {
      await sendAppleAdsAttributionIfNeeded()
    }

    expectNoDifference(sentUserIds, [])
    expectNoDifference(reportedErrors.value, 0)
  }

  @Test
  func testTokenFailureSkipsQuietly() async {
    @Shared(.auth) var auth = Auth(loggedInUser: user)
    @Shared(.appleAdsAttributionSentUserIds) var sentUserIds = []

    let reportedErrors = LockIsolated(0)

    await withDependencies {
      $0.appleAdsAttribution.attributionToken = { throw NoTokenError() }
      $0.errorReporting.reportError = { _, _ in reportedErrors.withValue { $0 += 1 } }
    } operation: {
      await sendAppleAdsAttributionIfNeeded()
    }

    expectNoDifference(sentUserIds, [])
    expectNoDifference(reportedErrors.value, 0)
  }

  @Test
  func testSignedOutRequestsNoToken() async {
    @Shared(.auth) var auth = Auth()

    await sendAppleAdsAttributionIfNeeded()
  }

  @Test
  func testEachUserIsSentSeparately() async {
    @Shared(.auth) var auth = Auth(loggedInUser: user)
    @Shared(.appleAdsAttributionSentUserIds) var sentUserIds = ["another-user"]

    await withDependencies {
      $0.appleAdsAttribution.attributionToken = { "token" }
      $0.api.sendAppleAdsAttribution = { _, _ in }
    } operation: {
      await sendAppleAdsAttributionIfNeeded()
    }

    expectNoDifference(sentUserIds, ["another-user", "user-1"])
  }
}
