//
//  APIClient.swift
//  PlayolaRadio
//
//  Created by Brian D Keane on 5/21/24.
//

// swiftlint:disable file_length

import Alamofire
import Dependencies
import DependenciesMacros
import Foundation
import IdentifiedCollections
import PlayolaPlayer
import Sharing

// MARK: - API Dependency

@DependencyClient
struct APIClient: Sendable {
  /// Fetches all available radio station lists
  var getStations: @Sendable () async throws -> IdentifiedArrayOf<StationList> = { [] }

  /// Signs in user via Apple authentication
  /// - Parameters:
  ///   - identityToken: The Apple identity token
  ///   - email: User's email address
  ///   - authCode: Apple authorization code
  ///   - firstName: User's first name
  ///   - lastName: Optional last name for the user
  /// - Returns: JWT token string
  var signInViaApple:
    @Sendable (
      _ identityToken: String, _ email: String?, _ authCode: String, _ firstName: String,
      _ lastName: String?
    )
      async throws -> String = { _, _, _, _, _ in ""
      }

  /// Revokes Apple credentials for the user
  /// - Parameter appleUserId: The Apple user ID to revoke
  var revokeAppleCredentials: @Sendable (_ appleUserId: String) async throws -> Void = { _ in }

  /// Signs in user via Google authentication
  /// - Parameter code: Google authentication code
  /// - Returns: JWT token string
  var signInViaGoogle: @Sendable (_ code: String) async throws -> String = { _ in "" }

  /// Fetches the rewards profile for the authenticated user
  /// - Parameter jwtToken: The JWT token for authentication
  /// - Returns: RewardsProfile containing listening time and rewards data
  var getRewardsProfile: @Sendable (_ jwtToken: String) async throws -> RewardsProfile = { _ in
    RewardsProfile(totalTimeListenedMS: 0, totalMSAvailableForRewards: 0, accurateAsOfTime: Date())
  }

  /// Fetches when the signed-in user's account was created
  /// - Parameter jwtToken: The JWT token for authentication
  /// - Returns: The account's creation date
  var getAccountCreatedAt: @Sendable (_ jwtToken: String) async throws -> Date = { _ in
    .distantPast
  }

  /// Fetches the per-user client configuration (server-driven flags).
  /// - Parameter jwtToken: The JWT token for authentication
  /// - Returns: ClientConfig; absent fields fall back to conservative defaults
  var getClientConfig: @Sendable (_ jwtToken: String) async throws -> ClientConfig = { _ in
    ClientConfig()
  }

  /// Marks the welcome message as seen for the authenticated user (write-once, idempotent).
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - stationId: The station that triggered the welcome (stored for attribution)
  /// - Throws: APIError if the request fails
  var markWelcomeMessageSeen:
    @Sendable (_ jwtToken: String, _ stationId: String) async throws ->
      Void = { _, _ in }

  /// Fetches a station's welcome-message recording (AudioBlock with downloadUrl + durationMS).
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - stationId: The station to fetch the welcome message for
  /// - Returns: The welcome-message AudioBlock, or nil when the station has none
  /// - Throws: APIError if the request fails
  var getStationWelcomeMessage:
    @Sendable (_ jwtToken: String, _ stationId: String) async throws -> AudioBlock? = { _, _ in
      nil
    }

  /// Fetches all available prize tiers from the rewards system
  /// - Returns: Array of PrizeTier objects containing tiers and their associated prizes
  var getPrizeTiers: @Sendable () async throws -> [PrizeTier] = { [] }

  /// Fetches the user's redeemed prizes
  /// - Parameter jwtToken: The JWT token for authentication
  /// - Returns: Array of UserPrize objects
  var getUserPrizes: @Sendable (_ jwtToken: String) async throws -> [UserPrize] = { _ in [] }

  /// Prize requests still in progress (`awaiting_info` + `ready_to_ship`), server-ordered.
  var getMyFulfillmentRequests:
    @Sendable (_ jwtToken: String) async throws -> [FulfillmentRequest] =
      { _ in [] }

  /// Saves answers. Any 2xx is success (the body is not decoded — admins get a different shape).
  /// Throws `ClaimAPIError` mapped from the status.
  var submitFulfillmentAnswers:
    @Sendable (_ jwtToken: String, _ requestId: String, _ body: SubmitFulfillmentAnswersRequest)
      async throws -> Void = { _, _, _ in }

  /// Claims a reward prize; returns its new fulfillment request. Throws `ClaimAPIError`.
  var createRewardRedemption:
    @Sendable (_ jwtToken: String, _ prizeId: String) async throws -> FulfillmentRequest = { _, _ in
      .mock(source: .reward, giveawayEventId: nil)
    }

  ///   - jwtToken: Current JWT
  ///   - firstName: New first name
  ///   - lastName: New last name (optional, "" treated as nil)
  /// - Returns: Updated `Auth` containing fresh token & user
  var updateUser:
    @Sendable (
      _ jwtToken: String, _ firstName: String, _ lastName: String?, _ verifiedEmail: String?
    )
      async throws -> Auth = {
        _, _, _, _ in Auth()
      }

  /// Likes a song for the authenticated user
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - songId: The ID of the song to like
  ///   - spinId: Optional ID of the spin context where the like occurred
  /// - Throws: APIError if the request fails
  var likeSong:
    @Sendable (_ jwtToken: String, _ songId: String, _ spinId: String?) async throws -> Void = {
      _, _, _ in
    }

  /// Unlikes a song for the authenticated user
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - songId: The ID of the song to unlike
  /// - Throws: APIError if the request fails
  var unlikeSong: @Sendable (_ jwtToken: String, _ songId: String) async throws -> Void = { _, _ in
  }

  /// Fetches all liked songs for the authenticated user
  /// - Parameter jwtToken: The JWT token for authentication
  /// - Returns: Array of UserSongLike objects containing AudioBlocks and timestamps
  /// - Throws: APIError if the request fails
  var getLikedSongs: @Sendable (_ jwtToken: String) async throws -> [UserSongLike] = { _ in [] }

  var getListeningHistory:
    @Sendable (_ jwtToken: String, _ offset: Int) async throws -> ListeningHistoryResponse = {
      _, _ in
      ListeningHistoryResponse(
        spins: [],
        pagination: .init(hasMore: false)
      )
    }

  /// Fetches all shows for the authenticated user
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - includeSegments: Whether to include show segments in the response
  ///   - stationId: Optional station ID to filter shows by station
  /// - Returns: Array of Show objects
  /// - Throws: APIError if the request fails
  var getShows:
    @Sendable (_ jwtToken: String, _ includeSegments: Bool, _ stationId: String?) async throws ->
      [Show] = {
        _, _, _ in []
      }

  /// Fetches a single show by ID
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - showId: The ID of the show to fetch
  ///   - includeSegments: Whether to include show segments in the response (defaults to true)
  /// - Returns: Show object or nil if not found
  /// - Throws: APIError if the request fails
  var getShowById:
    @Sendable (_ jwtToken: String, _ showId: String, _ includeSegments: Bool) async throws -> Show? =
      {
        _, _, _ in nil
      }

  /// Fetches airings (scheduled broadcasts of episodes)
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - stationId: Optional station ID to filter by specific station
  /// - Returns: Array of Airing objects with nested episode, show, and station data
  /// - Throws: APIError if the request fails
  var getAirings: @Sendable (_ jwtToken: String, _ stationId: String?) async throws -> [Airing] =
    { _, _ in [] }

  /// Fetches the schedule for a station
  /// - Parameters:
  ///   - stationId: The station ID to fetch the schedule for
  ///   - extended: Whether to fetch extended schedule (more spins)
  /// - Returns: Array of Spin objects representing the schedule
  /// - Throws: Error if the request fails
  var fetchSchedule: @Sendable (_ stationId: String, _ extended: Bool) async throws -> [Spin] = {
    _, _ in []
  }

  /// Fetches a station by ID
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - stationId: The station ID to fetch
  /// - Returns: Station object or nil if not found
  var fetchStation: @Sendable (_ jwtToken: String, _ stationId: String) async throws -> Station? = {
    _, _ in
    nil
  }

  /// Fetches all stations for a user
  /// - Parameter jwtToken: The JWT token for authentication
  /// - Returns: Array of Station objects the user has access to
  var fetchUserStations: @Sendable (_ jwtToken: String) async throws -> [Station] = { _ in [] }

  /// Deletes a spin from the station's schedule
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - spinId: The ID of the spin to delete
  /// - Returns: Updated array of Spin objects representing the new schedule
  /// - Throws: APIError if the request fails
  var deleteSpin: @Sendable (_ jwtToken: String, _ spinId: String) async throws -> [Spin] = {
    _, _ in []
  }

  /// Moves a spin to a new position in the playlist
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - spinId: The ID of the spin to move
  ///   - placeAfterSpinId: The ID of the spin after which to place the moved spin, or nil to place at the beginning
  /// - Returns: Updated array of Spin objects representing the new schedule
  /// - Throws: APIError if the request fails
  var moveSpin:
    @Sendable (_ jwtToken: String, _ spinId: String, _ placeAfterSpinId: String?) async throws
      -> [Spin] = { _, _, _ in [] }
  /// Inserts a spin into the station's schedule
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - audioBlockId: The ID of the audio block to insert
  ///   - placeAfterSpinId: The ID of the spin to place the new spin after
  /// - Returns: Updated array of Spin objects representing the new schedule
  /// - Throws: APIError if the request fails
  var insertSpin:
    @Sendable (_ jwtToken: String, _ audioBlockId: String, _ placeAfterSpinId: String) async throws
      -> [Spin] =
      { _, _, _ in [] }

  /// Gets a presigned URL for uploading a voicetrack to S3
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - stationId: The station ID to upload the voicetrack for
  /// - Returns: PresignedURLResponse containing the upload URL and S3 key
  /// - Throws: APIError if the request fails
  var getVoicetrackPresignedURL:
    @Sendable (_ jwtToken: String, _ stationId: String) async throws
      -> PresignedURLResponse = { _, _ in
        PresignedURLResponse(
          presignedUrl: URL(string: "https://example.com")!,
          s3Key: "test.m4a",
          voicetrackUrl: URL(string: "https://example.com/test.m4a")!
        )
      }

  /// Uploads a file to S3 using a presigned URL
  /// - Parameters:
  ///   - presignedURL: The presigned URL to upload to
  ///   - fileURL: The local file URL to upload
  ///   - contentType: The content type of the file
  ///   - onProgress: Callback for upload progress (0.0 to 1.0)
  /// - Throws: APIError if the upload fails
  var uploadToS3:
    @Sendable (
      _ presignedURL: URL, _ fileURL: URL, _ contentType: String,
      _ onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> Void = { _, _, _, _ in }

  /// Creates a voicetrack AudioBlock after uploading to S3
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - stationId: The station ID to create the voicetrack for
  ///   - s3Key: The S3 key where the file was uploaded
  ///   - durationMS: The duration in milliseconds
  /// - Returns: The created AudioBlock
  /// - Throws: APIError if the request fails
  var createVoicetrack:
    @Sendable (_ jwtToken: String, _ stationId: String, _ s3Key: String, _ durationMS: Int)
      async throws
      -> AudioBlock = { _, _, _, _ in
        AudioBlock.mockWith()
      }

  /// Checks if a voicetrack file has been normalized and is ready in the voicetracks bucket
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - stationId: The station ID
  ///   - s3Key: The S3 key to check
  /// - Returns: VoicetrackStatusResponse indicating if the file is ready
  /// - Throws: APIError if the request fails
  var getVoicetrackStatus:
    @Sendable (_ jwtToken: String, _ stationId: String, _ s3Key: String) async throws
      -> VoicetrackStatusResponse = { _, _, _ in
        VoicetrackStatusResponse(ready: true, s3Key: "test.m4a")
      }

  // MARK: - Presets

  /// Fetches the user's presets, sorted by position ascending.
  /// - Parameter jwtToken: The JWT token for authentication
  /// - Returns: Array of Preset objects with embedded station data
  /// - Throws: APIError if the request fails
  var getPresets: @Sendable (_ jwtToken: String) async throws -> [Preset] = { _ in [] }

  /// Creates a new preset. Exactly one of stationId / urlStationId must be non-nil.
  /// Server appends at the end (position = max + 1).
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - stationId: The playola station id, or nil
  ///   - urlStationId: The url station id, or nil
  /// - Returns: The created Preset with station data populated
  /// - Throws: APIError.validationError on 409 duplicate or other failure
  var createPreset:
    @Sendable (_ jwtToken: String, _ stationId: String?, _ urlStationId: String?)
      async throws -> Preset = { _, _, _ in
        Preset.mockPlayola()
      }

  /// Moves a preset to a new position. Server shifts the affected range.
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - presetId: The id of the preset to move
  ///   - position: The new zero-based position
  /// - Returns: The updated Preset
  /// - Throws: APIError.validationError on 400 out-of-range / not-owner
  var movePreset:
    @Sendable (_ jwtToken: String, _ presetId: String, _ position: Int)
      async throws -> Preset = { _, _, _ in Preset.mockPlayola() }

  /// Deletes a preset. Server closes the gap by decrementing every position > deleted.position.
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - presetId: The id of the preset to delete
  /// - Throws: APIError if the request fails
  var deletePreset: @Sendable (_ jwtToken: String, _ presetId: String) async throws -> Void = {
    _, _ in
  }

  // MARK: - Listener Questions

  /// Fetches listener questions for a station
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - stationId: The station ID to fetch questions for
  /// - Returns: Array of ListenerQuestion objects
  /// - Throws: APIError if the request fails
  var getListenerQuestions:
    @Sendable (_ jwtToken: String, _ stationId: String) async throws -> [ListenerQuestion] = {
      _, _ in []
    }

  /// Gets a presigned URL for uploading a listener question to S3
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - stationId: The station ID to upload the question for
  /// - Returns: ListenerQuestionPresignedURLResponse containing the upload URL and S3 key
  /// - Throws: APIError if the request fails
  var getListenerQuestionPresignedURL:
    @Sendable (_ jwtToken: String, _ stationId: String) async throws
      -> ListenerQuestionPresignedURLResponse = { _, _ in
        ListenerQuestionPresignedURLResponse(
          presignedUrl: URL(string: "https://example.com")!,
          s3Key: "test.m4a",
          questionUrl: URL(string: "https://example.com/test.m4a")!
        )
      }

  /// Creates a listener question linking to an existing AudioBlock
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - stationId: The station ID
  ///   - audioBlockId: The AudioBlock ID for the question audio
  /// - Returns: The created ListenerQuestion
  /// - Throws: APIError if the request fails
  var createListenerQuestion:
    @Sendable (_ jwtToken: String, _ stationId: String, _ audioBlockId: String) async throws
      -> ListenerQuestion = { _, _, _ in
        ListenerQuestion.mock
      }

  /// Registers an answer to a listener question with a recorded response
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - stationId: The station ID
  ///   - questionId: The ID of the question being answered
  ///   - answerAudioBlockId: The AudioBlock ID of the recorded answer
  /// - Returns: The updated ListenerQuestion
  /// - Throws: APIError if the request fails
  var registerListenerQuestionAnswer:
    @Sendable (
      _ jwtToken: String, _ stationId: String, _ questionId: String, _ answerAudioBlockId: String
    )
      async throws -> ListenerQuestion = { _, _, _, _ in
        ListenerQuestion.mock
      }

  /// Sets (or clears) the permanent trailing AudioBlock a listener question's answer leads into.
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - stationId: The station ID
  ///   - questionId: The ID of the question
  ///   - trailingAudioBlockId: The AudioBlock ID to lead into, or `nil` to clear (sent as JSON null)
  /// - Returns: The updated ListenerQuestion
  /// - Throws: APIError if the request fails
  var updateListenerQuestionTrailingAudioBlock:
    @Sendable (
      _ jwtToken: String, _ stationId: String, _ questionId: String,
      _ trailingAudioBlockId: String?
    )
      async throws -> ListenerQuestion = { _, _, _, _ in
        ListenerQuestion.mock
      }

  /// Airs an answered listener question by inserting its question+answer (+trailing) group into
  /// the live schedule. The server pulls the question/answer/trailing content.
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - listenerQuestionId: The ID of the question to air
  ///   - placeAfterSpinId: The ID of the spin to place the Q&A group after
  /// - Returns: Updated array of Spin objects representing the new schedule
  /// - Throws: APIError if the request fails
  var insertListenerQuestionSpin:
    @Sendable (
      _ jwtToken: String, _ listenerQuestionId: String, _ placeAfterSpinId: String
    )
      async throws -> [Spin] = { _, _, _ in [] }

  /// Declines a listener question
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - stationId: The station ID
  ///   - questionId: The ID of the question to decline
  /// - Returns: The updated ListenerQuestion with declined status
  /// - Throws: APIError if the request fails
  var declineListenerQuestion:
    @Sendable (_ jwtToken: String, _ stationId: String, _ questionId: String) async throws
      -> ListenerQuestion = { _, _, _ in
        ListenerQuestion.mock
      }

  /// Fetches upcoming listener question airings for the authenticated user
  /// - Parameter jwtToken: The JWT token for authentication
  /// - Returns: Array of ListenerQuestionAiring objects scheduled in the future
  /// - Throws: APIError if the request fails
  var getMyListenerQuestionAirings:
    @Sendable (_ jwtToken: String) async throws -> [ListenerQuestionAiring] =
      { _ in [] }

  /// Searches for songs by keywords
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - keywords: The search keywords
  /// - Returns: Array of AudioBlocks matching the search
  /// - Throws: APIError if the request fails
  var searchSongs: @Sendable (_ jwtToken: String, _ keywords: String) async throws -> [AudioBlock] =
    { _, _ in
      []
    }

  /// Searches for song requests by keywords
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - keywords: The search keywords
  /// - Returns: Array of SongRequests matching the search
  /// - Throws: APIError if the request fails
  var searchSongRequests:
    @Sendable (_ jwtToken: String, _ keywords: String) async throws -> [SongRequest] = {
      _, _ in
      []
    }

  /// Requests a song to be added to the library
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - songRequest: The song request containing song details
  /// - Throws: APIError if the request fails
  var requestSong: @Sendable (_ jwtToken: String, _ songRequest: SongRequest) async throws -> Void =
    { _, _ in
    }

  /// Fetches curated song suggestions for a station
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - stationId: The station to suggest songs for
  /// - Returns: Array of SongSuggestions ordered least→most burned out
  /// - Throws: APIError if the request fails
  var getSongSuggestions:
    @Sendable (_ jwtToken: String, _ stationId: String) async throws -> [SongSuggestion] = {
      _, _ in []
    }

  /// Registers a device for push notifications
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - deviceToken: The APNs device token as a hex string
  ///   - platform: The platform (ios or android)
  ///   - appVersion: The app version string
  /// - Returns: RegisteredDevice containing the device ID
  /// - Throws: APIError if the request fails
  var registerDevice:
    @Sendable (_ jwtToken: String, _ deviceToken: String, _ platform: String, _ appVersion: String)
      async throws
      -> RegisteredDevice = { _, _, _, _ in
        RegisteredDevice(id: "", deviceToken: "", platform: "ios", isActive: true)
      }

  /// Sends this device's Apple Ads (AdServices) attribution token for the signed-in user
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - token: A fresh token from `AAAttribution.attributionToken()`
  /// - Throws: APIError if the request fails
  var sendAppleAdsAttribution: @Sendable (_ jwtToken: String, _ token: String) async throws -> Void

  /// Unregisters a device from push notifications
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - deviceId: The device ID to unregister
  /// - Throws: APIError if the request fails
  var unregisterDevice: @Sendable (_ jwtToken: String, _ deviceId: String) async throws -> Void = {
    _, _ in
  }

  /// Sends a push notification to all listeners of a station
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - stationId: The station ID to send notification for
  ///   - message: The notification message
  /// - Throws: APIError if the request fails
  var sendStationNotification:
    @Sendable (_ jwtToken: String, _ stationId: String, _ message: String) async throws -> Void = {
      _, _, _ in
    }

  /// Fetches all push notification subscriptions for the current user
  /// - Parameter jwtToken: The JWT token for authentication
  /// - Returns: Array of PushNotificationSubscriptionWithStation objects
  /// - Throws: APIError if the request fails
  var getPushNotificationSubscriptions:
    @Sendable (_ jwtToken: String) async throws -> [PushNotificationSubscriptionWithStation] = {
      _ in []
    }

  /// Subscribes to push notifications for a station
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - stationId: The station ID to subscribe to
  /// - Returns: The updated PushNotificationSubscription
  /// - Throws: APIError if the request fails
  var subscribeToStationNotifications:
    @Sendable (_ jwtToken: String, _ stationId: String) async throws -> PushNotificationSubscription =
      {
        _, _ in
        PushNotificationSubscription(
          id: "",
          userId: "",
          stationId: "",
          isSubscribed: true,
          optedOutAt: nil,
          autoSubscribedAt: nil,
          manualSubscribedAt: nil,
          createdAt: Date(),
          updatedAt: Date()
        )
      }

  /// Unsubscribes from push notifications for a station
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - stationId: The station ID to unsubscribe from
  /// - Returns: The updated PushNotificationSubscription
  /// - Throws: APIError if the request fails
  var unsubscribeFromStationNotifications:
    @Sendable (_ jwtToken: String, _ stationId: String) async throws -> PushNotificationSubscription =
      {
        _, _ in
        PushNotificationSubscription(
          id: "",
          userId: "",
          stationId: "",
          isSubscribed: false,
          optedOutAt: nil,
          autoSubscribedAt: nil,
          manualSubscribedAt: nil,
          createdAt: Date(),
          updatedAt: Date()
        )
      }

  /// Fetches currently live stations
  /// - Parameter jwtToken: The JWT token for authentication
  /// - Returns: Array of LiveStationInfo containing stations that are currently live
  /// - Throws: APIError if the request fails
  var fetchLiveStations: @Sendable (_ jwtToken: String) async throws -> [LiveStationInfo] = { _ in
    []
  }

  // MARK: - Giveaway Events

  /// Cross-station feed of live + upcoming giveaway events (status open or scheduled).
  /// Drives the in-app banner and pre-arm discovery.
  var giveawayEventsFeed: @Sendable (_ jwtToken: String) async throws -> [GiveawayEvent] = {
    _ in []
  }

  /// Authoritative per-viewer giveaway event by id. Includes `serverTime` for clock-skew
  /// correction and reconciles open/close on demand. Nil when the event was cancelled or deleted
  /// (404).
  var giveawayEvent:
    @Sendable (_ jwtToken: String, _ eventId: String) async throws -> GiveawayEvent? =
      { _, _ in .mock }

  /// The currently-open giveaway event for a station, or nil. Late-joiner check on tune-in.
  var activeGiveawayEvent:
    @Sendable (_ jwtToken: String, _ stationId: String) async throws -> GiveawayEvent? = { _, _ in
      nil
    }

  /// Taps into a giveaway event. Accepted at server `opensAt` (open-on-demand); 400 if not open.
  var tapGiveawayEvent:
    @Sendable (_ jwtToken: String, _ eventId: String) async throws -> GiveawayTapResponse = {
      _, _ in .mock
    }

  /// The viewer's authoritative final outcome for an event. Reconciles a due close on demand, so
  /// the last-tapper promotion is reflected without waiting for the worker. 404 if the event is gone.
  var giveawayEventMyResult:
    @Sendable (_ jwtToken: String, _ eventId: String) async throws -> GiveawayMyResult = { _, _ in
      .mock
    }

  /// Owner submits a recorded congrats (an uploaded voicetrack `audioBlockId`) for an event; the
  /// server inserts it as a spin. Idempotent per (eventId, audioBlockId) on the server.
  var recordGiveawayEventCongrats:
    @Sendable (_ jwtToken: String, _ eventId: String, _ audioBlockId: String) async throws -> Void =
      { _, _, _ in }

  /// Gets the user's support conversation (may be nil if none exists)
  /// - Parameter jwtToken: The JWT token for authentication
  /// - Returns: SupportConversationResponse containing the conversation (nullable) and unread count
  /// - Throws: APIError if the request fails
  var getSupportConversation:
    @Sendable (_ jwtToken: String) async throws -> SupportConversationResponse = {
      _ in
      SupportConversationResponse(
        conversation: nil,
        unreadCount: 0
      )
    }

  /// Creates a support conversation for the user
  /// - Parameter jwtToken: The JWT token for authentication
  /// - Returns: CreateSupportConversationResponse containing the conversation and unread count
  /// - Throws: APIError if the request fails
  var createSupportConversation:
    @Sendable (_ jwtToken: String) async throws -> CreateSupportConversationResponse = {
      _ in
      CreateSupportConversationResponse(
        conversation: Conversation(
          id: "",
          type: "support",
          contextType: nil,
          contextId: nil,
          status: "open",
          createdAt: Date(),
          updatedAt: Date(),
          participants: nil
        ),
        unreadCount: 0
      )
    }

  /// Fetches messages for a conversation
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - conversationId: The ID of the conversation
  /// - Returns: Array of Message objects
  /// - Throws: APIError if the request fails
  var getConversationMessages:
    @Sendable (_ jwtToken: String, _ conversationId: String) async throws -> [Message] = { _, _ in
      []
    }

  /// Sends a message to a conversation
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - conversationId: The ID of the conversation
  ///   - message: The message text to send
  /// - Returns: The created Message
  /// - Throws: APIError if the request fails
  var sendConversationMessage:
    @Sendable (_ jwtToken: String, _ conversationId: String, _ message: String) async throws ->
      Message = {
        _, _, _ in
        Message(
          id: "",
          conversationId: "",
          senderId: "",
          message: "",
          createdAt: Date(),
          updatedAt: Date(),
          sender: nil
        )
      }

  /// Marks a conversation as read
  /// - Parameters:
  ///   - jwtToken: The user's JWT token
  ///   - conversationId: The conversation ID
  /// - Throws: APIError if the request fails
  var markConversationRead:
    @Sendable (_ jwtToken: String, _ conversationId: String) async throws -> Void = {
      _, _ in
    }

  /// Gets all conversations for admin users
  /// - Parameters:
  ///   - jwtToken: The user's JWT token
  ///   - status: Optional status filter ("open" or "closed")
  /// - Returns: Array of AdminConversationResponse with unread counts
  /// - Throws: APIError if the request fails
  var getConversations:
    @Sendable (_ jwtToken: String, _ status: String?) async throws -> [AdminConversationResponse] =
      { _, _ in
        []
      }

  // MARK: - Song Intros

  /// Gets a presigned URL for uploading a song intro to the intake bucket
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - stationId: The station ID to upload the intro for
  ///   - originalFilename: The filename sent to the server (only its extension matters)
  /// - Returns: IntroPresignedURLResponse with the upload URL and the normalized output S3 key
  /// - Throws: APIError if the request fails
  var getIntroPresignedURL:
    @Sendable (_ jwtToken: String, _ stationId: String, _ originalFilename: String) async throws
      -> IntroPresignedURLResponse = { _, _, _ in
        IntroPresignedURLResponse(
          presignedUrl: URL(string: "https://example.com")!,
          s3Key: "test.m4a"
        )
      }

  /// Checks whether an uploaded intro has finished loudness normalization
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - s3Key: The normalized output S3 key returned with the presigned URL
  /// - Returns: VoicetrackStatusResponse indicating if the file is ready
  /// - Throws: APIError if the request fails
  var getIntroStatus:
    @Sendable (_ jwtToken: String, _ s3Key: String) async throws -> VoicetrackStatusResponse =
      { _, s3Key in
        VoicetrackStatusResponse(ready: true, s3Key: s3Key)
      }

  /// Creates a song intro from a normalized upload. The server titles it after the song.
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - stationId: The station ID
  ///   - s3Key: The normalized output S3 key
  ///   - durationMS: Duration of the uploaded file in milliseconds
  ///   - songAudioBlockId: The song the intro precedes
  /// - Returns: The created intro AudioBlock
  /// - Throws: APIError if the request fails
  var createIntro:
    @Sendable (
      _ jwtToken: String, _ stationId: String, _ s3Key: String, _ durationMS: Int,
      _ songAudioBlockId: String
    ) async throws -> AudioBlock = { _, _, _, _, _ in
      AudioBlock.mockWith()
    }

  /// Lists the intros recorded for one song of a station, newest first
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - stationId: The station ID
  ///   - songAudioBlockId: The song's audio block ID
  /// - Returns: The song's intro AudioBlocks
  /// - Throws: APIError if the request fails
  var getSongIntros:
    @Sendable (_ jwtToken: String, _ stationId: String, _ songAudioBlockId: String) async throws
      -> [AudioBlock] = { _, _, _ in [] }

  // MARK: - Station Library

  /// Fetches all songs in a station's library with song intro information
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - stationId: The station ID to fetch library for
  /// - Returns: LibraryResponse containing songs and IDs of songs with intros
  /// - Throws: APIError if the request fails
  var getStationLibrary:
    @Sendable (_ jwtToken: String, _ stationId: String) async throws -> LibraryResponse =
      {
        _, _ in .mockWith()
      }

  /// Fetches library requests for a station
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - stationId: The station ID to fetch requests for
  ///   - status: Optional status filter (pending, completed, dismissed)
  /// - Returns: Array of StationLibraryRequest objects
  /// - Throws: APIError if the request fails
  var getStationLibraryRequests:
    @Sendable (_ jwtToken: String, _ stationId: String, _ status: String?) async throws
      -> [StationLibraryRequest] = { _, _, _ in [] }

  /// Creates a request to add a song to the station's library
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - stationId: The station ID
  ///   - body: The request body containing song details
  /// - Returns: The created StationLibraryRequest
  /// - Throws: APIError if the request fails
  var createAddLibraryRequest:
    @Sendable (_ jwtToken: String, _ stationId: String, _ body: CreateAddLibraryRequestBody)
      async throws
      -> StationLibraryRequest = { _, _, _ in .mock }

  /// Creates a request to remove a song from the station's library
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - stationId: The station ID
  ///   - audioBlockId: The audio block ID of the song to remove
  /// - Returns: The created StationLibraryRequest
  /// - Throws: APIError if the request fails
  var createRemoveLibraryRequest:
    @Sendable (_ jwtToken: String, _ stationId: String, _ audioBlockId: String) async throws
      -> StationLibraryRequest = { _, _, _ in .mock }

  /// Dismisses a library request
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - stationId: The station ID
  ///   - requestId: The library request ID to dismiss
  /// - Returns: The updated StationLibraryRequest
  /// - Throws: APIError if the request fails
  var dismissStationLibraryRequest:
    @Sendable (_ jwtToken: String, _ stationId: String, _ requestId: String) async throws
      -> StationLibraryRequest = { _, _, _ in .mock }

  /// Cancels a pending library request
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - stationId: The station ID
  ///   - requestId: The library request ID to cancel
  /// - Throws: APIError if the request fails
  var cancelStationLibraryRequest:
    @Sendable (_ jwtToken: String, _ stationId: String, _ requestId: String) async throws
      -> Void = { _, _, _ in }

  /// Fetches all categories for a station
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - stationId: The station ID to fetch categories for
  /// - Returns: Array of StationCategory objects
  /// - Throws: APIError if the request fails
  var getStationCategories:
    @Sendable (_ jwtToken: String, _ stationId: String) async throws -> [StationCategory] =
      { _, _ in [] }

  // MARK: - Artist Suggestions

  /// Fetches all artist suggestions, ordered by vote count descending
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - search: Optional search query to filter suggestions
  /// - Returns: Array of ArtistSuggestion objects with hasVoted status
  var getArtistSuggestions:
    @Sendable (_ jwtToken: String, _ search: String?) async throws -> [ArtistSuggestion] = { _, _ in
      []
    }

  /// Creates a new artist suggestion (auto-votes for it)
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - artistName: The name of the artist to suggest
  /// - Returns: The created ArtistSuggestion
  var createArtistSuggestion:
    @Sendable (_ jwtToken: String, _ artistName: String) async throws -> ArtistSuggestion = {
      _, _ in
      ArtistSuggestion(
        id: "", artistName: "", createdByUserId: "", voteCount: 0, hasVoted: false,
        status: .suggested, createdAt: Date(), updatedAt: Date())
    }

  /// Votes for an artist suggestion
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - artistSuggestionId: The ID of the suggestion to vote for
  var voteForArtistSuggestion:
    @Sendable (_ jwtToken: String, _ artistSuggestionId: String) async throws -> Void = { _, _ in }

  /// Removes a vote from an artist suggestion
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - artistSuggestionId: The ID of the suggestion to unvote
  var removeArtistSuggestionVote:
    @Sendable (_ jwtToken: String, _ artistSuggestionId: String) async throws -> Void = { _, _ in }

  // MARK: - Station Health

  /// Fetches a station's programming health (freshness score plus the server-owned check list),
  /// computed from the station's published (live) version.
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication (caller needs edit access to the station)
  ///   - stationId: The station UUID
  /// - Returns: ProgrammingHealth with status, freshPct, and checks
  /// - Throws: APIError if the request fails (401 unauthorized, 403 no edit access, 404 not found)
  var getProgrammingHealth:
    @Sendable (_ jwtToken: String, _ stationId: String) async throws -> ProgrammingHealth = {
      _, stationId in
      ProgrammingHealth(stationId: stationId, status: .unknown, freshPct: nil, checks: [])
    }

  // MARK: - Station Setup

  /// Fetches a station's overall setup-completion progress.
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - stationId: The station UUID
  /// - Returns: StationSetupProgress with the overall progress and its weighted factors
  /// - Throws: APIError if the request fails
  var getStationSetupProgress:
    @Sendable (_ jwtToken: String, _ stationId: String) async throws -> StationSetupProgress = {
      _, _ in
      StationSetupProgress(
        stationId: "",
        progress: 0,
        displayPercentage: 0,
        factors: StationSetupProgress.Factors(
          sourceTapes: StationSetupProgress.Factor(current: 0, required: 0, progress: 0, weight: 0),
          welcome: StationSetupProgress.Factor(current: 0, required: 0, progress: 0, weight: 0),
          songs: StationSetupProgress.Factor(current: 0, required: 0, progress: 0, weight: 0),
          breakers: StationSetupProgress.Factor(current: 0, required: 0, progress: 0, weight: 0)
        )
      )
    }

  /// Fetches a station's draft category progress (fill status toward each category's minimum
  /// audio-block count). Always requests the `draft` version, since a station in setup only has
  /// a draft category version.
  /// - Parameters:
  ///   - jwtToken: The JWT token for authentication
  ///   - stationId: The station UUID
  /// - Returns: StationCategoryProgressResponse with readiness and per-category progress
  /// - Throws: APIError if the request fails
  var getDraftStationCategoryProgress:
    @Sendable (_ jwtToken: String, _ stationId: String) async throws ->
      StationCategoryProgressResponse = { _, _ in
        StationCategoryProgressResponse(usesCategoryProgress: false, readiness: nil, categories: [])
      }

  // MARK: - Live Shows (Ask Me Anything)

  /// Schedules an Ask-Me-Anything live show: the ordered opening `audioBlockIds` plus three
  /// trailing fillers at a safe song boundary ≥2 min ahead. Duplicates allowed, order preserved.
  /// - Throws: `APIError.liveShowUnavailable(delayUntil:)` on a 409 conflict (unfinished show or a
  ///   materialized Episode/Q&A airing spin blocks go-live); the envelope's `delayUntil` is nil for
  ///   the unfinished-show case.
  var startLiveShow:
    @Sendable (_ token: String, _ stationId: String, _ audioBlockIds: [String]) async throws ->
      StartLiveShowResponse = { _, _, _ in
        StartLiveShowResponse(
          liveShowId: "", scheduledStartsAt: .distantPast, scheduledEndsAt: .distantPast)
      }

  /// Ends a live show by appending the outro `audioBlockId`; removes replaceable fillers. Idempotent.
  /// - Throws: `APIError.liveShowReplaced` on a 409 (the show was replaced);
  ///   `APIError.liveShowFinished` on a 400 (already finished / unsafe placement).
  var endLiveShow:
    @Sendable (_ token: String, _ stationId: String, _ liveShowId: String, _ audioBlockId: String)
      async throws -> EndLiveShowResponse = { _, _, _, _ in
        EndLiveShowResponse(endingSpinId: "", effectiveEndsAt: .distantPast)
      }

  // MARK: - Station Listener Analytics

  /// Fetches active-listener summary counts for a station over a time window. Pass `airtime` as
  /// the window start (or point-in-time) and `endTime` as the window end (omit for point-in-time).
  /// The headline is `summary.uniqueUsers`. `stationId` is passed as a query parameter against
  /// the global `/v1/listening-sessions/active` endpoint.
  /// - Throws: APIError (401 unauthorized, 403 no access, 404 not found, 400 malformed)
  var getActiveListeningSessions:
    @Sendable (_ jwtToken: String, _ stationId: String, _ airtime: Date, _ endTime: Date?)
      async throws -> ActiveListeningSessionsResponse = { _, _, _, _ in
        ActiveListeningSessionsResponse(
          summary: .init(
            totalSessions: 0, uniqueUsers: 0, uniqueDevices: 0, anonymousSessions: 0))
      }

  /// Fetches weekly unique-listener buckets for the station chart, against the station-scoped
  /// `/v1/stations/:stationId/listener-counts` endpoint. Buckets are Monday-anchored,
  /// America/Chicago. `startDate`/`endDate` are `YYYY-MM-DD` strings computed by the caller in
  /// America/Chicago (see `ArtistDashboardPageModel.listenerCountsDateRange`).
  /// - Throws: APIError (401 unauthorized, 403 no access, 404 not found, 400 malformed)
  var getListenerCounts:
    @Sendable (_ jwtToken: String, _ stationId: String, _ startDate: String, _ endDate: String)
      async throws -> ListenerCountsResponse = {
        _, _, _, _ in
        ListenerCountsResponse(
          granularity: "week", startDate: "", endDate: "", timezone: "America/Chicago",
          buckets: [])
      }

  // MARK: - App Version Requirements

  /// Fetches minimum app version requirements (no auth required)
  /// - Returns: AppVersionRequirements containing minimum versions
  /// - Throws: APIError if the request fails
  var getAppVersionRequirements: @Sendable () async throws -> AppVersionRequirements = {
    AppVersionRequirements(minimumVersion: "1.0.0", minimumBroadcasterVersion: "1.0.0")
  }

  // MARK: - Recorded Shows (curator)

  // UX "Show" = server `Episode`; UX "Series" = server `Show`. Refusals throw `APIError`:
  // `.recordedShowLocked(message)` for `AIRING_EDIT_LOCKED`, `.serverError(message)` otherwise.

  /// Lists a station's Shows (episodes) with their Airings. `GET /v1/episodes?includeAirings=true`.
  var getCuratorEpisodes:
    @Sendable (_ jwtToken: String, _ stationId: String?, _ showId: String?) async throws ->
      [CuratorEpisode]

  /// Loads one Show with its segments and Airings.
  var getCuratorEpisode:
    @Sendable (_ jwtToken: String, _ episodeId: String) async throws -> CuratorEpisode

  /// Creates a standalone Show: a one-time Series wrapper plus its first Show.
  var createStandaloneEpisode:
    @Sendable (_ jwtToken: String, _ stationId: String, _ title: String) async throws ->
      CuratorEpisode

  /// Creates a draft Show inside an existing Series.
  var createEpisodeInSeries:
    @Sendable (_ jwtToken: String, _ showId: String, _ title: String) async throws ->
      CuratorEpisode

  /// Renames a Show and/or moves it into or out of a Series. Never edit-locked.
  var updateEpisode:
    @Sendable (_ jwtToken: String, _ episodeId: String, _ update: CuratorEpisodeUpdate)
      async throws -> CuratorEpisode

  /// Inserts one or more AudioBlocks, in order, at `position`; all or nothing.
  var addEpisodeSegments:
    @Sendable (
      _ jwtToken: String, _ episodeId: String, _ audioBlockIds: [String], _ position: Int
    ) async throws -> CuratorEpisode

  var moveEpisodeSegment:
    @Sendable (_ jwtToken: String, _ episodeId: String, _ segmentId: String, _ position: Int)
      async throws -> CuratorEpisode

  var removeEpisodeSegment:
    @Sendable (_ jwtToken: String, _ episodeId: String, _ segmentId: String) async throws ->
      CuratorEpisode

  /// Lists a station's Series, including the one-time wrappers (`isOneTime == true`).
  var getCuratorSeries:
    @Sendable (_ jwtToken: String, _ stationId: String) async throws -> [CuratorSeries]

  /// Loads one Series. `GET /v1/shows/:showId`.
  var getCuratorSeriesById:
    @Sendable (_ jwtToken: String, _ showId: String) async throws -> CuratorSeries

  var createSeries:
    @Sendable (_ jwtToken: String, _ stationId: String, _ title: String, _ rrule: String?)
      async throws -> CuratorSeries

  /// Renames a Series and optionally changes its schedule. `rrule`: outer nil leaves the
  /// schedule alone, `.some(nil)` clears it, `.some(value)` sets it.
  var updateSeries:
    @Sendable (_ jwtToken: String, _ showId: String, _ title: String, _ rrule: String??)
      async throws -> CuratorSeries

  /// `POST /v1/airings`. Never locked: overlaps and a missing-audio refusal are `.serverError`.
  var scheduleEpisode:
    @Sendable (_ jwtToken: String, _ episodeId: String, _ stationId: String, _ airtime: Date)
      async throws -> Void

  var moveAiring:
    @Sendable (_ jwtToken: String, _ airingId: String, _ airtime: Date) async throws -> Void

  var unscheduleAiring: @Sendable (_ jwtToken: String, _ airingId: String) async throws -> Void

  /// `GET /v1/stations/:id`, decoding only the time zone and edit-lock length.
  var getStationSchedulingSettings:
    @Sendable (_ jwtToken: String, _ stationId: String) async throws ->
      StationSchedulingSettings

  /// `GET /v1/tapes`. The signed-in listener's on-air tapes, in every status.
  var getTapes: @Sendable (_ jwtToken: String) async throws -> [Tape] = { _ in [] }

  /// `POST /v1/tapes/:id/seen`. Marks one of the listener's tapes seen; safe to repeat.
  var markTapeSeen: @Sendable (_ jwtToken: String, _ tapeId: String) async throws -> Void = {
    _, _ in
  }
}

/// Body of `PUT /v1/episodes/:id`. Nil fields are not sent.
struct CuratorEpisodeUpdate: Encodable, Equatable, Sendable {
  var title: String?
  var series: SeriesChange?

  private enum CodingKeys: String, CodingKey { case title, showId }

  func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encodeIfPresent(title, forKey: .title)
    switch series {
    case .join(let showId): try container.encode(showId, forKey: .showId)
    case .makeStandalone: try container.encodeNil(forKey: .showId)
    case nil: break
    }
  }
}

enum SeriesChange: Equatable, Sendable {
  case join(String)
  case makeStandalone
}

struct StartLiveShowResponse: Decodable, Equatable, Sendable {
  let liveShowId: String
  let scheduledStartsAt: Date
  let scheduledEndsAt: Date
}

struct EndLiveShowResponse: Decodable, Equatable, Sendable {
  let endingSpinId: String
  let effectiveEndsAt: Date
}

enum APIError: Error, LocalizedError {
  case dataNotValid
  case validationError(String)
  case serverError(String)
  case liveShowUnavailable(delayUntil: Date?)
  case liveShowReplaced
  case liveShowFinished
  case recordedShowLocked(String)

  var errorDescription: String? {
    switch self {
    case .dataNotValid:
      return "Invalid data received from server"
    case .validationError(let message):
      return message
    case .serverError(let message):
      return message
    case .liveShowUnavailable:
      return "This station can\u{2019}t go live right now."
    case .liveShowReplaced:
      return "This live show was replaced."
    case .liveShowFinished:
      return "This live show has already finished."
    case .recordedShowLocked(let message):
      return message
    }
  }
}

func parsePlayolaErrorMessage(from data: Data) -> String? {
  guard let errorResponse = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
    let errorObj = errorResponse["error"] as? [String: Any],
    let message = errorObj["message"] as? String
  else {
    return nil
  }
  return message
}

func parsePlayolaErrorCode(from data: Data) -> String? {
  guard let errorResponse = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
    let errorObj = errorResponse["error"] as? [String: Any],
    let errorData = errorObj["data"] as? [String: Any],
    let code = errorData["code"] as? String
  else {
    return nil
  }
  return code
}

extension APIClient: TestDependencyKey {
  static let testValue = Self()
}

extension DependencyValues {
  var api: APIClient {
    get { self[APIClient.self] }
    set { self[APIClient.self] = newValue }
  }
}

struct LoginResponse: Decodable {
  let playolaToken: String
}

struct UpdateUserResponse: Decodable {
  let id: String
  let firstName: String
  let lastName: String?
  let email: String
  let verifiedEmail: String?
  let profileImageUrl: String?
  let role: String
}

struct RegisteredDevice: Decodable, Equatable {
  let id: String
  let deviceToken: String
  let platform: String
  let isActive: Bool
}

struct StationWelcomeMessageResponse: Decodable {
  let welcomeMessage: AudioBlock?
}
