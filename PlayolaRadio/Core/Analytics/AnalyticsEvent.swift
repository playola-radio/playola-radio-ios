//
//  AnalyticsEvent.swift
//  PlayolaRadio
//
//  Created by Brian D Keane on 8/14/25.
//

import Alamofire
import Foundation
import Mixpanel

// MARK: - API Failure

/// Why a request failed, as sent on the "API Error" event.
struct APIFailure: Equatable {
  enum Kind: String {
    case http, timeout, offline, cancelled, decoding, other
  }

  /// Free text: sent to Mixpanel only, because it can carry PII.
  let message: String
  let statusCode: Int?
  let kind: Kind
}

// MARK: - Analytics Event

enum AnalyticsEvent: Equatable {
  // MARK: App Lifecycle
  case appOpened(source: AppOpenSource, isFirstOpen: Bool)
  case appBackgrounded
  case appForegrounded

  // MARK: App Version Gate
  case updateGateShown(currentVersion: String, requiredVersion: String, trigger: UpdateGateTrigger)
  case updateGateUpdateTapped(currentVersion: String, requiredVersion: String)

  // MARK: Authentication
  case signInStarted(method: AuthMethod)
  case signInCompleted(method: AuthMethod, userId: String)
  case signInFailed(method: AuthMethod, error: String)
  case signedOut

  // MARK: Station Discovery
  case viewedStationList(listName: String, screen: String)
  case tappedStationCard(station: StationInfo, position: Int, totalStations: Int)
  case viewedStationDetail(station: StationInfo)

  // MARK: Playback
  case startedStation(station: StationInfo, entryPoint: String)
  /// `renderBackend` is the SDK renderer locked for this process ("legacyEngine"
  /// or "sampleBuffer"); nil for URL streams, which never touch the SDK.
  case listeningSessionStarted(station: StationInfo, renderBackend: String?)
  case listeningSessionEnded(station: StationInfo, sessionLengthSec: Int)
  case switchedStation(
    from: StationInfo, to: StationInfo, timeBeforeSwitchSec: Int, reason: SwitchReason)
  case playbackError(station: StationInfo, error: String, renderBackend: String?)

  // MARK: Rewards
  case viewedRewardsScreen(currentHours: Double)
  case tappedRedeemRewards(currentHours: Double)
  case unlockedRewardTier(tierName: String, hoursRequired: Int)
  case navigatedToRewardsFromListeningTile

  // MARK: Profile
  case viewedProfile
  case updatedProfile(fields: [String])
  case uploadedProfilePhoto

  // MARK: Broadcasting
  case viewedBroadcastScreen(stationId: String, stationName: String)
  case broadcastNotificationSent(stationId: String, stationName: String, messageLength: Int)
  case broadcastVoicetrackRecorded(stationId: String, stationName: String)
  case broadcastVoicetrackUploaded(stationId: String, stationName: String)
  case broadcastSongSearchTapped(stationId: String, stationName: String)
  case broadcastSongAdded(
    stationId: String, stationName: String, songTitle: String, artistName: String)

  // MARK: Station Dashboard
  /// `healthStatus` is the server status raw value, or "unavailable" when health failed to load.
  case viewedStationDashboard(
    stationId: String, healthStatus: String, healthScore: Int?, checksDone: Int, checksTotal: Int)
  case tappedStationHealthItem(stationId: String, checkKind: String, checkStatus: String)

  // MARK: Screens
  case viewedScreen(screen: AnalyticsScreen, stationId: String)

  // MARK: Engagement
  case audioOutputChanged(outputTypes: [String])
  case carPlayInitialized
  case stationChanged(from: String?, to: String)
  case notifyMeRequested(showId: String, showName: String, stationName: String)

  // MARK: Presets
  case presetAdded(station: StationInfo)
  case presetRemoved(station: StationInfo)
  case presetMoved(station: StationInfo, fromIndex: Int, toIndex: Int)
  case presetTileTapped(station: StationInfo, position: Int)

  // MARK: Prize Claim
  case claimSheetShown(source: String)
  case claimSheetLater(source: String)
  case claimSheetSubmitted(source: String)
  case claimSheetSubmitFailed(source: String, reason: String)
  case prizeTileShown(source: String)
  case prizeTileTapped(source: String)

  // MARK: Errors
  case apiError(endpoint: String, method: HTTPMethod, failure: APIFailure)

  // MARK: App Rating
  case ratingPromptEnjoying
  case ratingPromptNotEnjoying
  case ratingPromptDismissed
  case feedbackSheetPresented

  // MARK: Listener Engagement
  case listenerQuestionSubmitted(stationId: String)
  case supportMessageSent(source: String)
  case stationNotificationsSubscribed(stationId: String, source: String)
  case stationNotificationsUnsubscribed(stationId: String, source: String)

  // MARK: On-Air Tapes
  case tapeViewed(tapeId: String, stationId: String)
  case tapeLinkShareTapped(tapeId: String, stationId: String)
  case tapeLinkShared(tapeId: String, stationId: String, destination: String)
  case tapeVideoSaved(tapeId: String, stationId: String)
}

// MARK: - Event Properties

extension AnalyticsEvent {
  var name: String {
    switch self {
    case .appOpened: return "App Opened"
    case .appBackgrounded: return "App Backgrounded"
    case .appForegrounded: return "App Foregrounded"
    case .updateGateShown: return "Update Gate Shown"
    case .updateGateUpdateTapped: return "Update Gate Update Tapped"
    case .signInStarted: return "Sign In Started"
    case .signInCompleted: return "Sign In Completed"
    case .signInFailed: return "Sign In Failed"
    case .signedOut: return "Signed Out"
    case .viewedStationList: return "Viewed Station List"
    case .tappedStationCard: return "Tapped Station Card"
    case .viewedStationDetail: return "Viewed Station Detail"
    case .startedStation: return "Started Station"
    case .listeningSessionStarted: return "Listening Session Started"
    case .listeningSessionEnded: return "Listening Session Ended"
    case .switchedStation: return "Switched Station"
    case .playbackError: return "Playback Error"
    case .viewedRewardsScreen: return "Viewed Rewards Screen"
    case .tappedRedeemRewards: return "Tapped Redeem Rewards"
    case .unlockedRewardTier: return "Unlocked Reward Tier"
    case .navigatedToRewardsFromListeningTile: return "Navigated To Rewards From Listening Tile"
    case .viewedProfile: return "Viewed Profile"
    case .updatedProfile: return "Updated Profile"
    case .uploadedProfilePhoto: return "Uploaded Profile Photo"
    case .viewedBroadcastScreen: return "Viewed Broadcast Screen"
    case .broadcastNotificationSent: return "Broadcast Notification Sent"
    case .broadcastVoicetrackRecorded: return "Broadcast Voicetrack Recorded"
    case .broadcastVoicetrackUploaded: return "Broadcast Voicetrack Uploaded"
    case .broadcastSongSearchTapped: return "Broadcast Song Search Tapped"
    case .broadcastSongAdded: return "Broadcast Song Added"
    case .viewedStationDashboard: return "Viewed Station Dashboard"
    case .tappedStationHealthItem: return "Tapped Station Health Item"
    case .viewedScreen: return "Viewed Screen"
    case .audioOutputChanged: return "Audio Output Changed"
    case .carPlayInitialized: return "CarPlay Initialized"
    case .stationChanged: return "Station Changed"
    case .notifyMeRequested: return "Notify Me Requested"
    case .claimSheetShown: return "Claim Sheet Shown"
    case .claimSheetLater: return "Claim Sheet Later"
    case .claimSheetSubmitted: return "Claim Sheet Submitted"
    case .claimSheetSubmitFailed: return "Claim Sheet Submit Failed"
    case .prizeTileShown: return "Prize Tile Shown"
    case .prizeTileTapped: return "Prize Tile Tapped"
    case .apiError: return "API Error"
    case .ratingPromptEnjoying: return "Rating Prompt Enjoying"
    case .ratingPromptNotEnjoying: return "Rating Prompt Not Enjoying"
    case .ratingPromptDismissed: return "Rating Prompt Dismissed"
    case .feedbackSheetPresented: return "Feedback Sheet Presented"
    case .presetAdded: return "Preset Added"
    case .presetRemoved: return "Preset Removed"
    case .presetMoved: return "Preset Moved"
    case .presetTileTapped: return "Preset Tile Tapped"
    case .listenerQuestionSubmitted: return "Listener Question Submitted"
    case .supportMessageSent: return "Support Message Sent"
    case .stationNotificationsSubscribed: return "Station Notifications Subscribed"
    case .stationNotificationsUnsubscribed: return "Station Notifications Unsubscribed"
    case .tapeViewed: return "Tape Viewed"
    case .tapeLinkShareTapped: return "Tape Link Share Tapped"
    case .tapeLinkShared: return "Tape Link Shared"
    case .tapeVideoSaved: return "Tape Video Saved"
    }
  }

  var properties: [String: any MixpanelType] {
    switch self {
    case .appOpened(let source, let isFirstOpen):
      return [
        "source": source.rawValue,
        "is_first_open": isFirstOpen,
      ]

    case .appBackgrounded, .appForegrounded:
      return [:]

    case .updateGateShown(let currentVersion, let requiredVersion, let trigger):
      return [
        "current_version": currentVersion,
        "required_version": requiredVersion,
        "trigger": trigger.rawValue,
      ]

    case .updateGateUpdateTapped(let currentVersion, let requiredVersion):
      return [
        "current_version": currentVersion,
        "required_version": requiredVersion,
      ]

    case .signInStarted(let method):
      return ["method": method.rawValue]

    case .signInCompleted(let method, let userId):
      return [
        "method": method.rawValue,
        "user_id": userId,
      ]

    case .signInFailed(let method, let error):
      return [
        "method": method.rawValue,
        "error": error,
      ]

    case .signedOut:
      return [:]

    case .viewedStationList(let listName, let screen):
      return [
        "list_name": listName,
        "screen": screen,
      ]

    case .tappedStationCard(let station, let position, let totalStations):
      var props = station.properties
      props["station_position"] = position
      props["station_count"] = totalStations
      return props

    case .viewedStationDetail(let station):
      return station.properties

    case .startedStation(let station, let entryPoint):
      var props = station.properties
      props["entry_point"] = entryPoint
      return props

    case .listeningSessionStarted(let station, let renderBackend):
      var props = station.properties
      if let renderBackend {
        props["render_backend"] = renderBackend
      }
      return props

    case .listeningSessionEnded(let station, let sessionLengthSec):
      var props = station.properties
      props["session_length_sec"] = sessionLengthSec
      return props

    case .switchedStation(let from, let to, let timeBeforeSwitchSec, let reason):
      return [
        "from_station_id": from.id,
        "from_station_name": from.name,
        "from_station_type": from.type,
        "to_station_id": to.id,
        "to_station_name": to.name,
        "to_station_type": to.type,
        "time_listened_before_switch_sec": timeBeforeSwitchSec,
        "switch_reason": reason.rawValue,
      ]

    case .playbackError(let station, let error, let renderBackend):
      var props = station.properties
      props["error"] = error
      if let renderBackend {
        props["render_backend"] = renderBackend
      }
      return props

    case .viewedRewardsScreen(let currentHours):
      return ["current_hours": currentHours]

    case .tappedRedeemRewards(let currentHours):
      return ["current_hours": currentHours]

    case .unlockedRewardTier(let tierName, let hoursRequired):
      return [
        "tier_name": tierName,
        "hours_required": hoursRequired,
      ]

    case .navigatedToRewardsFromListeningTile:
      return [:]

    case .viewedProfile:
      return [:]

    case .updatedProfile(let fields):
      return ["updated_fields": fields.joined(separator: ",")]

    case .uploadedProfilePhoto:
      return [:]

    case .viewedBroadcastScreen(let stationId, let stationName):
      return [
        "station_id": stationId,
        "station_name": stationName,
      ]

    case .broadcastNotificationSent(let stationId, let stationName, let messageLength):
      return [
        "station_id": stationId,
        "station_name": stationName,
        "message_length": messageLength,
      ]

    case .broadcastVoicetrackRecorded(let stationId, let stationName):
      return [
        "station_id": stationId,
        "station_name": stationName,
      ]

    case .broadcastVoicetrackUploaded(let stationId, let stationName):
      return [
        "station_id": stationId,
        "station_name": stationName,
      ]

    case .broadcastSongSearchTapped(let stationId, let stationName):
      return [
        "station_id": stationId,
        "station_name": stationName,
      ]

    case .broadcastSongAdded(
      let stationId, let stationName, let songTitle, let artistName):
      return [
        "station_id": stationId,
        "station_name": stationName,
        "song_title": songTitle,
        "artist_name": artistName,
      ]

    case .viewedStationDashboard(
      let stationId, let healthStatus, let healthScore, let checksDone, let checksTotal):
      var props: [String: any MixpanelType] = [
        "station_id": stationId,
        "health_status": healthStatus,
        "checks_done": checksDone,
        "checks_total": checksTotal,
      ]
      if let healthScore {
        props["health_score"] = healthScore
      }
      return props

    case .tappedStationHealthItem(let stationId, let checkKind, let checkStatus):
      return [
        "station_id": stationId,
        "check_kind": checkKind,
        "check_status": checkStatus,
      ]

    case .viewedScreen(let screen, let stationId):
      return [
        "screen": screen.rawValue,
        "station_id": stationId,
      ]

    case .audioOutputChanged(let outputTypes):
      return ["output_types": outputTypes]

    case .carPlayInitialized:
      return [:]

    case .stationChanged(let from, let to):
      var props: [String: any MixpanelType] = ["to": to]
      if let from = from {
        props["from"] = from
      }
      return props

    case .notifyMeRequested(let showId, let showName, let stationName):
      return [
        "show_id": showId,
        "show_name": showName,
        "station_name": stationName,
      ]

    case .claimSheetShown(let source), .claimSheetLater(let source),
      .claimSheetSubmitted(let source), .prizeTileShown(let source), .prizeTileTapped(let source):
      return ["source": source]

    case .claimSheetSubmitFailed(let source, let reason):
      return ["source": source, "reason": reason]

    case .apiError(let endpoint, let method, let failure):
      // A missing status_code reads as null in PostHog; Mixpanel would turn NSNull into "<null>".
      var props: [String: any MixpanelType] = [
        "endpoint": endpoint,
        "error": failure.message,
        "method": method.rawValue,
        "error_kind": failure.kind.rawValue,
      ]
      props["status_code"] = failure.statusCode
      return props

    case .presetAdded(let station), .presetRemoved(let station):
      return station.properties

    case .presetMoved(let station, let fromIndex, let toIndex):
      var props = station.properties
      props["from_index"] = fromIndex
      props["to_index"] = toIndex
      return props

    case .presetTileTapped(let station, let position):
      var props = station.properties
      props["preset_position"] = position
      return props

    case .ratingPromptEnjoying, .ratingPromptNotEnjoying, .ratingPromptDismissed,
      .feedbackSheetPresented:
      return [:]

    case .listenerQuestionSubmitted(let stationId):
      return ["station_id": stationId]

    case .supportMessageSent(let source):
      return ["source": source]

    case .stationNotificationsSubscribed(let stationId, let source),
      .stationNotificationsUnsubscribed(let stationId, let source):
      return ["station_id": stationId, "source": source]

    case .tapeViewed(let tapeId, let stationId),
      .tapeLinkShareTapped(let tapeId, let stationId),
      .tapeVideoSaved(let tapeId, let stationId):
      return ["tape_id": tapeId, "station_id": stationId]

    case .tapeLinkShared(let tapeId, let stationId, let destination):
      return ["tape_id": tapeId, "station_id": stationId, "destination": destination]
    }
  }
}

// MARK: - Supporting Types

enum AppOpenSource: String {
  case direct = "direct"
  case pushNotification = "push_notification"
  case sharedLink = "shared_link"
  case deepLink = "deep_link"
}

enum UpdateGateTrigger: String {
  /// User's app version is below the general minimum required version.
  case minimumVersion = "minimum_version"
  /// A known broadcaster's app version is below the broadcaster minimum, detected on launch.
  case broadcaster = "broadcaster"
  /// The user was newly discovered to be a broadcaster mid-session while below the broadcaster minimum.
  case broadcasterDiscovered = "broadcaster_discovered"
}

enum AnalyticsScreen: String {
  case askMeAnythingLiveShow = "ama_live_show"
  case askMeAnythingQuestionPicker = "ama_question_picker"
  case askMeAnythingAnswerQuestion = "ama_answer_question"
  case askArtist = "ask_artist"
  case listenerQuestions = "listener_questions"
  case listenerQuestionDetail = "listener_question_detail"
  case musicLibrary = "music_library"
  case musicCategoryDetail = "music_category_detail"
  case breakersLibrary = "breakers_library"
  case breakerCategoryDetail = "breaker_category_detail"
  case curatorSongPicker = "curator_song_picker"
  case shows = "shows"
  case stationSetup = "station_setup"
}

enum AuthMethod: String {
  case apple
  case google
}

enum StationListType: String {
  case all
  case artists
  case fm
  case featured
}

enum SwitchReason: String {
  case userInitiated = "user_initiated"
  case error
  case connectionLost = "connection_lost"
}

// MARK: - Station Info Helper

struct StationInfo: Equatable {
  let id: String
  let name: String
  let type: String

  var properties: [String: any MixpanelType] {
    return [
      "station_id": id,
      "station_name": name,
      "station_type": type,
    ]
  }

  init(from station: AnyStation) {
    self.id = station.id
    self.name = station.name
    switch station {
    case .playola:
      self.type = "artist"
    case .url:
      self.type = "fm"
    }
  }
}

extension AnalyticsEvent {
  static func apiError(endpoint: String, method: HTTPMethod, error: Error) -> Self {
    .apiError(
      endpoint: endpoint, method: method, failure: NetworkErrorClassifier.apiFailure(for: error))
  }
}
