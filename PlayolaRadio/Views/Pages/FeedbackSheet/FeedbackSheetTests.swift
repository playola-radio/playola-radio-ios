//
//  FeedbackSheetTests.swift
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
struct FeedbackSheetTests {
  @Test
  func testCanSendReturnsFalseWhenMessageEmpty() {
    let conversation = Conversation(
      id: "conv-1",
      type: "support",
      contextType: nil,
      contextId: nil,
      status: "open",
      createdAt: Date(),
      updatedAt: Date(),
      participants: nil
    )

    let model = FeedbackSheetModel(conversation: conversation)

    model.message = ""
    #expect(model.canSend == false)

    model.message = "   "
    #expect(model.canSend == false)

    model.message = "Hello"
    #expect(model.canSend == true)
  }

  @Test
  func testCanSendReturnsFalseWhenSending() {
    let conversation = Conversation(
      id: "conv-1",
      type: "support",
      contextType: nil,
      contextId: nil,
      status: "open",
      createdAt: Date(),
      updatedAt: Date(),
      participants: nil
    )

    let model = FeedbackSheetModel(conversation: conversation)
    model.message = "Hello"
    model.isSending = true

    #expect(model.canSend == false)
  }

  @Test
  func testSendButtonTappedClearsMessageAndDismissesSheet() async {
    @Shared(.auth) var auth = Auth(
      currentUser: LoggedInUser(
        id: "user-1",
        firstName: "Test",
        lastName: "User",
        email: "test@example.com",
        profileImageUrl: nil,
        role: "user"
      ),
      jwt: "test-jwt"
    )

    @Shared(.mainContainerNavigationCoordinator) var navCoordinator =
      MainContainerNavigationCoordinator()

    let conversation = Conversation(
      id: "conv-1",
      type: "support",
      contextType: nil,
      contextId: nil,
      status: "open",
      createdAt: Date(),
      updatedAt: Date(),
      participants: nil
    )

    let sentMessage = Message(
      id: "msg-1",
      conversationId: "conv-1",
      senderId: "user-1",
      message: "Test message",
      createdAt: Date(),
      updatedAt: Date(),
      sender: nil
    )

    let model = withDependencies {
      $0.api.sendConversationMessage = { _, _, _ in sentMessage }
    } operation: {
      FeedbackSheetModel(conversation: conversation)
    }

    navCoordinator.presentedSheet = .feedbackSheet(model)
    model.message = "Test message"

    await model.sendButtonTapped()

    #expect(model.message.isEmpty)
    #expect(model.isSending == false)
  }

  @Test
  func testSendButtonTappedCallsOnSuccessCallback() async {
    @Shared(.auth) var auth = Auth(
      currentUser: LoggedInUser(
        id: "user-1",
        firstName: "Test",
        lastName: "User",
        email: "test@example.com",
        profileImageUrl: nil,
        role: "user"
      ),
      jwt: "test-jwt"
    )

    @Shared(.mainContainerNavigationCoordinator) var navCoordinator =
      MainContainerNavigationCoordinator()

    let conversation = Conversation(
      id: "conv-1",
      type: "support",
      contextType: nil,
      contextId: nil,
      status: "open",
      createdAt: Date(),
      updatedAt: Date(),
      participants: nil
    )

    let sentMessage = Message(
      id: "msg-1",
      conversationId: "conv-1",
      senderId: "user-1",
      message: "Test message",
      createdAt: Date(),
      updatedAt: Date(),
      sender: nil
    )

    var onSuccessCalled = false

    let model = withDependencies {
      $0.api.sendConversationMessage = { _, _, _ in sentMessage }
    } operation: {
      FeedbackSheetModel(conversation: conversation) {
        onSuccessCalled = true
      }
    }

    navCoordinator.presentedSheet = .feedbackSheet(model)
    model.message = "Test message"

    await model.sendButtonTapped()

    #expect(onSuccessCalled == true)
  }

  @Test
  func testSendButtonTappedShowsErrorOnFailure() async {
    @Shared(.auth) var auth = Auth(
      currentUser: LoggedInUser(
        id: "user-1",
        firstName: "Test",
        lastName: "User",
        email: "test@example.com",
        profileImageUrl: nil,
        role: "user"
      ),
      jwt: "test-jwt"
    )

    let conversation = Conversation(
      id: "conv-1",
      type: "support",
      contextType: nil,
      contextId: nil,
      status: "open",
      createdAt: Date(),
      updatedAt: Date(),
      participants: nil
    )

    let model = withDependencies {
      $0.api.sendConversationMessage = { _, _, _ in
        throw APIError.validationError("Failed")
      }
    } operation: {
      FeedbackSheetModel(conversation: conversation)
    }

    model.message = "Test message"

    await model.sendButtonTapped()

    #expect(model.presentedAlert == .errorSendingMessage)
    #expect(model.isSending == false)
  }

  @Test
  func testSendButtonTappedCreatesConversationLazilyWhenNil() async {
    @Shared(.auth) var auth = Auth(
      currentUser: LoggedInUser(
        id: "user-1",
        firstName: "Test",
        lastName: "User",
        email: "test@example.com",
        profileImageUrl: nil,
        role: "user"
      ),
      jwt: "test-jwt"
    )

    @Shared(.mainContainerNavigationCoordinator) var navCoordinator =
      MainContainerNavigationCoordinator()

    let createdConversation = Conversation(
      id: "lazy-conv",
      type: "support",
      contextType: nil,
      contextId: nil,
      status: "open",
      createdAt: Date(),
      updatedAt: Date(),
      participants: nil
    )

    let sentMessage = Message(
      id: "msg-1",
      conversationId: "lazy-conv",
      senderId: "user-1",
      message: "Hi",
      createdAt: Date(),
      updatedAt: Date(),
      sender: nil
    )

    let model = withDependencies {
      $0.api.createSupportConversation = { _ in
        CreateSupportConversationResponse(conversation: createdConversation, unreadCount: 0)
      }
      $0.api.sendConversationMessage = { _, conversationId, _ in
        #expect(conversationId == "lazy-conv")
        return sentMessage
      }
    } operation: {
      FeedbackSheetModel()
    }

    navCoordinator.presentedSheet = .feedbackSheet(model)
    model.message = "Hi"

    await model.sendButtonTapped()

    #expect(model.conversation?.id == "lazy-conv")
    #expect(model.message.isEmpty)
    #expect(navCoordinator.presentedSheet == nil)
  }

  @Test
  func testSendButtonTappedShowsErrorWhenLazyCreateFails() async {
    @Shared(.auth) var auth = Auth(
      currentUser: LoggedInUser(
        id: "user-1",
        firstName: "Test",
        lastName: "User",
        email: "test@example.com",
        profileImageUrl: nil,
        role: "user"
      ),
      jwt: "test-jwt"
    )

    let model = withDependencies {
      $0.api.createSupportConversation = { _ in
        throw APIError.validationError("create failed")
      }
    } operation: {
      FeedbackSheetModel()
    }

    model.message = "Hi"

    await model.sendButtonTapped()

    #expect(model.conversation == nil)
    #expect(model.presentedAlert == .errorSendingMessage)
    #expect(model.isSending == false)
  }

  @Test
  func testCancelButtonTappedDismissesSheet() {
    @Shared(.mainContainerNavigationCoordinator) var navCoordinator =
      MainContainerNavigationCoordinator()

    let conversation = Conversation(
      id: "conv-1",
      type: "support",
      contextType: nil,
      contextId: nil,
      status: "open",
      createdAt: Date(),
      updatedAt: Date(),
      participants: nil
    )

    let model = FeedbackSheetModel(conversation: conversation)
    navCoordinator.presentedSheet = .feedbackSheet(model)

    model.cancelButtonTapped()

    #expect(navCoordinator.presentedSheet == nil)
  }

  @Test
  func testSendButtonTappedReportsSendFailureWithEndpointTag() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    let reports = LockIsolated<[String]>([])
    let model = withDependencies {
      $0.api.sendConversationMessage = { _, _, _ in throw APIError.dataNotValid }
      $0.errorReporting.reportError = { _, tags in
        reports.withValue { $0.append(tags["endpoint"] ?? "") }
      }
    } operation: {
      FeedbackSheetModel(conversation: makeConversation())
    }
    model.message = "Hi"

    await model.sendButtonTapped()

    expectNoDifference(reports.value, ["sendConversationMessage"])
    expectNoDifference(model.presentedAlert, .errorSendingMessage)
  }

  @Test
  func testSendButtonTappedReportsCreateFailureWithEndpointTag() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    let reports = LockIsolated<[String]>([])
    let model = withDependencies {
      $0.api.createSupportConversation = { _ in throw APIError.dataNotValid }
      $0.errorReporting.reportError = { _, tags in
        reports.withValue { $0.append(tags["endpoint"] ?? "") }
      }
    } operation: {
      FeedbackSheetModel()
    }
    model.message = "Hi"

    await model.sendButtonTapped()

    expectNoDifference(reports.value, ["createSupportConversation"])
    expectNoDifference(model.presentedAlert, .errorSendingMessage)
  }

  @Test
  func testSendButtonTappedDoesNotReportConnectivityFailure() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    let reportCount = LockIsolated(0)
    let model = withDependencies {
      $0.api.sendConversationMessage = { _, _, _ in throw URLError(.notConnectedToInternet) }
      $0.errorReporting.reportError = { _, _ in reportCount.withValue { $0 += 1 } }
    } operation: {
      FeedbackSheetModel(conversation: makeConversation())
    }
    model.message = "Hi"

    await model.sendButtonTapped()

    expectNoDifference(reportCount.value, 0)
    expectNoDifference(model.presentedAlert, .errorSendingMessage)
  }

  @Test
  func testSendButtonTappedDoesNotReportCancellation() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    let reportCount = LockIsolated(0)
    let model = withDependencies {
      $0.api.sendConversationMessage = { _, _, _ in throw CancellationError() }
      $0.errorReporting.reportError = { _, _ in reportCount.withValue { $0 += 1 } }
    } operation: {
      FeedbackSheetModel(conversation: makeConversation())
    }
    model.message = "Hi"

    await model.sendButtonTapped()

    expectNoDifference(reportCount.value, 0)
  }

  @Test
  func sendButtonTappedTracksSupportMessageSent() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    let capturedEvents = LockIsolated<[AnalyticsEvent]>([])
    let model = withDependencies {
      $0.api.sendConversationMessage = { _, _, _ in
        Message(
          id: "msg-1",
          conversationId: "conv-1",
          senderId: "user-1",
          message: "Hi",
          createdAt: Date(),
          updatedAt: Date(),
          sender: nil
        )
      }
      $0.analytics.track = { event in capturedEvents.withValue { $0.append(event) } }
    } operation: {
      FeedbackSheetModel(conversation: makeConversation())
    }
    model.message = "Hi"

    await model.sendButtonTapped()

    expectNoDifference(capturedEvents.value, [.supportMessageSent(source: "feedback_sheet")])
  }

  private func makeConversation() -> Conversation {
    Conversation(
      id: "conv-1",
      type: "support",
      contextType: nil,
      contextId: nil,
      status: "open",
      createdAt: Date(),
      updatedAt: Date(),
      participants: nil
    )
  }
}
