//
//  APIClient+DemoStrict.swift
//  PlayolaRadio
//

// swiftlint:disable function_body_length identifier_name

#if DEBUG
  import Foundation
  import IssueReporting

  extension APIClient {
    /// Every endpoint, in declaration order. `DemoStrictAPIClientTests` fails when this drifts
    /// from `APIClient`, so a new endpoint forces a decision here.
    static let demoEndpointNames: [String] = [
      "getStations",
      "signInViaApple",
      "revokeAppleCredentials",
      "signInViaGoogle",
      "getRewardsProfile",
      "getClientConfig",
      "markWelcomeMessageSeen",
      "getStationWelcomeMessage",
      "getPrizeTiers",
      "getUserPrizes",
      "getMyFulfillmentRequests",
      "submitFulfillmentAnswers",
      "createRewardRedemption",
      "updateUser",
      "likeSong",
      "unlikeSong",
      "getLikedSongs",
      "getListeningHistory",
      "getShows",
      "getShowById",
      "getAirings",
      "fetchSchedule",
      "fetchStation",
      "fetchUserStations",
      "deleteSpin",
      "moveSpin",
      "insertSpin",
      "getVoicetrackPresignedURL",
      "uploadToS3",
      "createVoicetrack",
      "getVoicetrackStatus",
      "getPresets",
      "createPreset",
      "movePreset",
      "deletePreset",
      "getListenerQuestions",
      "getListenerQuestionPresignedURL",
      "createListenerQuestion",
      "registerListenerQuestionAnswer",
      "updateListenerQuestionTrailingAudioBlock",
      "insertListenerQuestionSpin",
      "declineListenerQuestion",
      "getMyListenerQuestionAirings",
      "searchSongs",
      "searchSongRequests",
      "requestSong",
      "getSongSuggestions",
      "registerDevice",
      "unregisterDevice",
      "sendStationNotification",
      "getPushNotificationSubscriptions",
      "subscribeToStationNotifications",
      "unsubscribeFromStationNotifications",
      "fetchLiveStations",
      "giveawayEventsFeed",
      "giveawayEvent",
      "activeGiveawayEvent",
      "tapGiveawayEvent",
      "giveawayEventMyResult",
      "recordGiveawayEventCongrats",
      "getSupportConversation",
      "createSupportConversation",
      "getConversationMessages",
      "sendConversationMessage",
      "markConversationRead",
      "getConversations",
      "getIntroPresignedURL",
      "createIntroSourceTape",
      "getStationLibrary",
      "getStationLibraryRequests",
      "createAddLibraryRequest",
      "createRemoveLibraryRequest",
      "dismissStationLibraryRequest",
      "cancelStationLibraryRequest",
      "getStationCategories",
      "getArtistRecordingAudioBlockIds",
      "getArtistSuggestions",
      "createArtistSuggestion",
      "voteForArtistSuggestion",
      "removeArtistSuggestionVote",
      "getProgrammingHealth",
      "getStationSetupProgress",
      "getDraftStationCategoryProgress",
      "startLiveShow",
      "endLiveShow",
      "getActiveListeningSessions",
      "getListenerCounts",
      "getAppVersionRequirements",
      "getCuratorEpisodes",
      "getCuratorEpisode",
      "createStandaloneEpisode",
      "createEpisodeInSeries",
      "updateEpisode",
      "addEpisodeSegments",
      "moveEpisodeSegment",
      "removeEpisodeSegment",
      "getCuratorSeries",
      "getCuratorSeriesById",
      "createSeries",
      "updateSeries",
      "scheduleEpisode",
      "moveAiring",
      "unscheduleAiring",
      "getStationSchedulingSettings",
    ]

    /// An `APIClient` where no endpoint can answer silently: those with a built-in default
    /// report `Unstubbed APIClient.<name>` before running it, and the rest are already unimplemented.
    static func demoStrict() -> APIClient {
      var api = APIClient()
      let getStationsDefault = api.getStations
      api.getStations = {
        reportIssue("Unstubbed APIClient.getStations")
        return try await getStationsDefault()
      }
      let signInViaAppleDefault = api.signInViaApple
      api.signInViaApple = { a0, a1, a2, a3, a4 in
        reportIssue("Unstubbed APIClient.signInViaApple")
        return try await signInViaAppleDefault(a0, a1, a2, a3, a4)
      }
      let revokeAppleCredentialsDefault = api.revokeAppleCredentials
      api.revokeAppleCredentials = { a0 in
        reportIssue("Unstubbed APIClient.revokeAppleCredentials")
        return try await revokeAppleCredentialsDefault(a0)
      }
      let signInViaGoogleDefault = api.signInViaGoogle
      api.signInViaGoogle = { a0 in
        reportIssue("Unstubbed APIClient.signInViaGoogle")
        return try await signInViaGoogleDefault(a0)
      }
      let getRewardsProfileDefault = api.getRewardsProfile
      api.getRewardsProfile = { a0 in
        reportIssue("Unstubbed APIClient.getRewardsProfile")
        return try await getRewardsProfileDefault(a0)
      }
      let getClientConfigDefault = api.getClientConfig
      api.getClientConfig = { a0 in
        reportIssue("Unstubbed APIClient.getClientConfig")
        return try await getClientConfigDefault(a0)
      }
      let markWelcomeMessageSeenDefault = api.markWelcomeMessageSeen
      api.markWelcomeMessageSeen = { a0, a1 in
        reportIssue("Unstubbed APIClient.markWelcomeMessageSeen")
        return try await markWelcomeMessageSeenDefault(a0, a1)
      }
      let getStationWelcomeMessageDefault = api.getStationWelcomeMessage
      api.getStationWelcomeMessage = { a0, a1 in
        reportIssue("Unstubbed APIClient.getStationWelcomeMessage")
        return try await getStationWelcomeMessageDefault(a0, a1)
      }
      let getPrizeTiersDefault = api.getPrizeTiers
      api.getPrizeTiers = {
        reportIssue("Unstubbed APIClient.getPrizeTiers")
        return try await getPrizeTiersDefault()
      }
      let getUserPrizesDefault = api.getUserPrizes
      api.getUserPrizes = { a0 in
        reportIssue("Unstubbed APIClient.getUserPrizes")
        return try await getUserPrizesDefault(a0)
      }
      let getMyFulfillmentRequestsDefault = api.getMyFulfillmentRequests
      api.getMyFulfillmentRequests = { a0 in
        reportIssue("Unstubbed APIClient.getMyFulfillmentRequests")
        return try await getMyFulfillmentRequestsDefault(a0)
      }
      let submitFulfillmentAnswersDefault = api.submitFulfillmentAnswers
      api.submitFulfillmentAnswers = { a0, a1, a2 in
        reportIssue("Unstubbed APIClient.submitFulfillmentAnswers")
        return try await submitFulfillmentAnswersDefault(a0, a1, a2)
      }
      let createRewardRedemptionDefault = api.createRewardRedemption
      api.createRewardRedemption = { a0, a1 in
        reportIssue("Unstubbed APIClient.createRewardRedemption")
        return try await createRewardRedemptionDefault(a0, a1)
      }
      let updateUserDefault = api.updateUser
      api.updateUser = { a0, a1, a2, a3 in
        reportIssue("Unstubbed APIClient.updateUser")
        return try await updateUserDefault(a0, a1, a2, a3)
      }
      let likeSongDefault = api.likeSong
      api.likeSong = { a0, a1, a2 in
        reportIssue("Unstubbed APIClient.likeSong")
        return try await likeSongDefault(a0, a1, a2)
      }
      let unlikeSongDefault = api.unlikeSong
      api.unlikeSong = { a0, a1 in
        reportIssue("Unstubbed APIClient.unlikeSong")
        return try await unlikeSongDefault(a0, a1)
      }
      let getLikedSongsDefault = api.getLikedSongs
      api.getLikedSongs = { a0 in
        reportIssue("Unstubbed APIClient.getLikedSongs")
        return try await getLikedSongsDefault(a0)
      }
      let getListeningHistoryDefault = api.getListeningHistory
      api.getListeningHistory = { a0, a1 in
        reportIssue("Unstubbed APIClient.getListeningHistory")
        return try await getListeningHistoryDefault(a0, a1)
      }
      let getShowsDefault = api.getShows
      api.getShows = { a0, a1, a2 in
        reportIssue("Unstubbed APIClient.getShows")
        return try await getShowsDefault(a0, a1, a2)
      }
      let getShowByIdDefault = api.getShowById
      api.getShowById = { a0, a1, a2 in
        reportIssue("Unstubbed APIClient.getShowById")
        return try await getShowByIdDefault(a0, a1, a2)
      }
      let getAiringsDefault = api.getAirings
      api.getAirings = { a0, a1 in
        reportIssue("Unstubbed APIClient.getAirings")
        return try await getAiringsDefault(a0, a1)
      }
      let fetchScheduleDefault = api.fetchSchedule
      api.fetchSchedule = { a0, a1 in
        reportIssue("Unstubbed APIClient.fetchSchedule")
        return try await fetchScheduleDefault(a0, a1)
      }
      let fetchStationDefault = api.fetchStation
      api.fetchStation = { a0, a1 in
        reportIssue("Unstubbed APIClient.fetchStation")
        return try await fetchStationDefault(a0, a1)
      }
      let fetchUserStationsDefault = api.fetchUserStations
      api.fetchUserStations = { a0 in
        reportIssue("Unstubbed APIClient.fetchUserStations")
        return try await fetchUserStationsDefault(a0)
      }
      let deleteSpinDefault = api.deleteSpin
      api.deleteSpin = { a0, a1 in
        reportIssue("Unstubbed APIClient.deleteSpin")
        return try await deleteSpinDefault(a0, a1)
      }
      let moveSpinDefault = api.moveSpin
      api.moveSpin = { a0, a1, a2 in
        reportIssue("Unstubbed APIClient.moveSpin")
        return try await moveSpinDefault(a0, a1, a2)
      }
      let insertSpinDefault = api.insertSpin
      api.insertSpin = { a0, a1, a2 in
        reportIssue("Unstubbed APIClient.insertSpin")
        return try await insertSpinDefault(a0, a1, a2)
      }
      let getVoicetrackPresignedURLDefault = api.getVoicetrackPresignedURL
      api.getVoicetrackPresignedURL = { a0, a1 in
        reportIssue("Unstubbed APIClient.getVoicetrackPresignedURL")
        return try await getVoicetrackPresignedURLDefault(a0, a1)
      }
      let uploadToS3Default = api.uploadToS3
      api.uploadToS3 = { a0, a1, a2, a3 in
        reportIssue("Unstubbed APIClient.uploadToS3")
        return try await uploadToS3Default(a0, a1, a2, a3)
      }
      let createVoicetrackDefault = api.createVoicetrack
      api.createVoicetrack = { a0, a1, a2, a3 in
        reportIssue("Unstubbed APIClient.createVoicetrack")
        return try await createVoicetrackDefault(a0, a1, a2, a3)
      }
      let getVoicetrackStatusDefault = api.getVoicetrackStatus
      api.getVoicetrackStatus = { a0, a1, a2 in
        reportIssue("Unstubbed APIClient.getVoicetrackStatus")
        return try await getVoicetrackStatusDefault(a0, a1, a2)
      }
      let getPresetsDefault = api.getPresets
      api.getPresets = { a0 in
        reportIssue("Unstubbed APIClient.getPresets")
        return try await getPresetsDefault(a0)
      }
      let createPresetDefault = api.createPreset
      api.createPreset = { a0, a1, a2 in
        reportIssue("Unstubbed APIClient.createPreset")
        return try await createPresetDefault(a0, a1, a2)
      }
      let movePresetDefault = api.movePreset
      api.movePreset = { a0, a1, a2 in
        reportIssue("Unstubbed APIClient.movePreset")
        return try await movePresetDefault(a0, a1, a2)
      }
      let deletePresetDefault = api.deletePreset
      api.deletePreset = { a0, a1 in
        reportIssue("Unstubbed APIClient.deletePreset")
        return try await deletePresetDefault(a0, a1)
      }
      let getListenerQuestionsDefault = api.getListenerQuestions
      api.getListenerQuestions = { a0, a1 in
        reportIssue("Unstubbed APIClient.getListenerQuestions")
        return try await getListenerQuestionsDefault(a0, a1)
      }
      let getListenerQuestionPresignedURLDefault = api.getListenerQuestionPresignedURL
      api.getListenerQuestionPresignedURL = { a0, a1 in
        reportIssue("Unstubbed APIClient.getListenerQuestionPresignedURL")
        return try await getListenerQuestionPresignedURLDefault(a0, a1)
      }
      let createListenerQuestionDefault = api.createListenerQuestion
      api.createListenerQuestion = { a0, a1, a2 in
        reportIssue("Unstubbed APIClient.createListenerQuestion")
        return try await createListenerQuestionDefault(a0, a1, a2)
      }
      let registerListenerQuestionAnswerDefault = api.registerListenerQuestionAnswer
      api.registerListenerQuestionAnswer = { a0, a1, a2, a3 in
        reportIssue("Unstubbed APIClient.registerListenerQuestionAnswer")
        return try await registerListenerQuestionAnswerDefault(a0, a1, a2, a3)
      }
      let updateListenerQuestionTrailingAudioBlockDefault = api
        .updateListenerQuestionTrailingAudioBlock
      api.updateListenerQuestionTrailingAudioBlock = { a0, a1, a2, a3 in
        reportIssue("Unstubbed APIClient.updateListenerQuestionTrailingAudioBlock")
        return try await updateListenerQuestionTrailingAudioBlockDefault(a0, a1, a2, a3)
      }
      let insertListenerQuestionSpinDefault = api.insertListenerQuestionSpin
      api.insertListenerQuestionSpin = { a0, a1, a2 in
        reportIssue("Unstubbed APIClient.insertListenerQuestionSpin")
        return try await insertListenerQuestionSpinDefault(a0, a1, a2)
      }
      let declineListenerQuestionDefault = api.declineListenerQuestion
      api.declineListenerQuestion = { a0, a1, a2 in
        reportIssue("Unstubbed APIClient.declineListenerQuestion")
        return try await declineListenerQuestionDefault(a0, a1, a2)
      }
      let getMyListenerQuestionAiringsDefault = api.getMyListenerQuestionAirings
      api.getMyListenerQuestionAirings = { a0 in
        reportIssue("Unstubbed APIClient.getMyListenerQuestionAirings")
        return try await getMyListenerQuestionAiringsDefault(a0)
      }
      let searchSongsDefault = api.searchSongs
      api.searchSongs = { a0, a1 in
        reportIssue("Unstubbed APIClient.searchSongs")
        return try await searchSongsDefault(a0, a1)
      }
      let searchSongRequestsDefault = api.searchSongRequests
      api.searchSongRequests = { a0, a1 in
        reportIssue("Unstubbed APIClient.searchSongRequests")
        return try await searchSongRequestsDefault(a0, a1)
      }
      let requestSongDefault = api.requestSong
      api.requestSong = { a0, a1 in
        reportIssue("Unstubbed APIClient.requestSong")
        return try await requestSongDefault(a0, a1)
      }
      let getSongSuggestionsDefault = api.getSongSuggestions
      api.getSongSuggestions = { a0, a1 in
        reportIssue("Unstubbed APIClient.getSongSuggestions")
        return try await getSongSuggestionsDefault(a0, a1)
      }
      let registerDeviceDefault = api.registerDevice
      api.registerDevice = { a0, a1, a2, a3 in
        reportIssue("Unstubbed APIClient.registerDevice")
        return try await registerDeviceDefault(a0, a1, a2, a3)
      }
      let unregisterDeviceDefault = api.unregisterDevice
      api.unregisterDevice = { a0, a1 in
        reportIssue("Unstubbed APIClient.unregisterDevice")
        return try await unregisterDeviceDefault(a0, a1)
      }
      let sendStationNotificationDefault = api.sendStationNotification
      api.sendStationNotification = { a0, a1, a2 in
        reportIssue("Unstubbed APIClient.sendStationNotification")
        return try await sendStationNotificationDefault(a0, a1, a2)
      }
      let getPushNotificationSubscriptionsDefault = api.getPushNotificationSubscriptions
      api.getPushNotificationSubscriptions = { a0 in
        reportIssue("Unstubbed APIClient.getPushNotificationSubscriptions")
        return try await getPushNotificationSubscriptionsDefault(a0)
      }
      let subscribeToStationNotificationsDefault = api.subscribeToStationNotifications
      api.subscribeToStationNotifications = { a0, a1 in
        reportIssue("Unstubbed APIClient.subscribeToStationNotifications")
        return try await subscribeToStationNotificationsDefault(a0, a1)
      }
      let unsubscribeFromStationNotificationsDefault = api.unsubscribeFromStationNotifications
      api.unsubscribeFromStationNotifications = { a0, a1 in
        reportIssue("Unstubbed APIClient.unsubscribeFromStationNotifications")
        return try await unsubscribeFromStationNotificationsDefault(a0, a1)
      }
      let fetchLiveStationsDefault = api.fetchLiveStations
      api.fetchLiveStations = { a0 in
        reportIssue("Unstubbed APIClient.fetchLiveStations")
        return try await fetchLiveStationsDefault(a0)
      }
      let giveawayEventsFeedDefault = api.giveawayEventsFeed
      api.giveawayEventsFeed = { a0 in
        reportIssue("Unstubbed APIClient.giveawayEventsFeed")
        return try await giveawayEventsFeedDefault(a0)
      }
      let giveawayEventDefault = api.giveawayEvent
      api.giveawayEvent = { a0, a1 in
        reportIssue("Unstubbed APIClient.giveawayEvent")
        return try await giveawayEventDefault(a0, a1)
      }
      let activeGiveawayEventDefault = api.activeGiveawayEvent
      api.activeGiveawayEvent = { a0, a1 in
        reportIssue("Unstubbed APIClient.activeGiveawayEvent")
        return try await activeGiveawayEventDefault(a0, a1)
      }
      let tapGiveawayEventDefault = api.tapGiveawayEvent
      api.tapGiveawayEvent = { a0, a1 in
        reportIssue("Unstubbed APIClient.tapGiveawayEvent")
        return try await tapGiveawayEventDefault(a0, a1)
      }
      let giveawayEventMyResultDefault = api.giveawayEventMyResult
      api.giveawayEventMyResult = { a0, a1 in
        reportIssue("Unstubbed APIClient.giveawayEventMyResult")
        return try await giveawayEventMyResultDefault(a0, a1)
      }
      let recordGiveawayEventCongratsDefault = api.recordGiveawayEventCongrats
      api.recordGiveawayEventCongrats = { a0, a1, a2 in
        reportIssue("Unstubbed APIClient.recordGiveawayEventCongrats")
        return try await recordGiveawayEventCongratsDefault(a0, a1, a2)
      }
      let getSupportConversationDefault = api.getSupportConversation
      api.getSupportConversation = { a0 in
        reportIssue("Unstubbed APIClient.getSupportConversation")
        return try await getSupportConversationDefault(a0)
      }
      let createSupportConversationDefault = api.createSupportConversation
      api.createSupportConversation = { a0 in
        reportIssue("Unstubbed APIClient.createSupportConversation")
        return try await createSupportConversationDefault(a0)
      }
      let getConversationMessagesDefault = api.getConversationMessages
      api.getConversationMessages = { a0, a1 in
        reportIssue("Unstubbed APIClient.getConversationMessages")
        return try await getConversationMessagesDefault(a0, a1)
      }
      let sendConversationMessageDefault = api.sendConversationMessage
      api.sendConversationMessage = { a0, a1, a2 in
        reportIssue("Unstubbed APIClient.sendConversationMessage")
        return try await sendConversationMessageDefault(a0, a1, a2)
      }
      let markConversationReadDefault = api.markConversationRead
      api.markConversationRead = { a0, a1 in
        reportIssue("Unstubbed APIClient.markConversationRead")
        return try await markConversationReadDefault(a0, a1)
      }
      let getConversationsDefault = api.getConversations
      api.getConversations = { a0, a1 in
        reportIssue("Unstubbed APIClient.getConversations")
        return try await getConversationsDefault(a0, a1)
      }
      let getIntroPresignedURLDefault = api.getIntroPresignedURL
      api.getIntroPresignedURL = { a0, a1, a2 in
        reportIssue("Unstubbed APIClient.getIntroPresignedURL")
        return try await getIntroPresignedURLDefault(a0, a1, a2)
      }
      let createIntroSourceTapeDefault = api.createIntroSourceTape
      api.createIntroSourceTape = { a0, a1, a2, a3, a4, a5 in
        reportIssue("Unstubbed APIClient.createIntroSourceTape")
        return try await createIntroSourceTapeDefault(a0, a1, a2, a3, a4, a5)
      }
      let getStationLibraryDefault = api.getStationLibrary
      api.getStationLibrary = { a0, a1 in
        reportIssue("Unstubbed APIClient.getStationLibrary")
        return try await getStationLibraryDefault(a0, a1)
      }
      let getStationLibraryRequestsDefault = api.getStationLibraryRequests
      api.getStationLibraryRequests = { a0, a1, a2 in
        reportIssue("Unstubbed APIClient.getStationLibraryRequests")
        return try await getStationLibraryRequestsDefault(a0, a1, a2)
      }
      let createAddLibraryRequestDefault = api.createAddLibraryRequest
      api.createAddLibraryRequest = { a0, a1, a2 in
        reportIssue("Unstubbed APIClient.createAddLibraryRequest")
        return try await createAddLibraryRequestDefault(a0, a1, a2)
      }
      let createRemoveLibraryRequestDefault = api.createRemoveLibraryRequest
      api.createRemoveLibraryRequest = { a0, a1, a2 in
        reportIssue("Unstubbed APIClient.createRemoveLibraryRequest")
        return try await createRemoveLibraryRequestDefault(a0, a1, a2)
      }
      let dismissStationLibraryRequestDefault = api.dismissStationLibraryRequest
      api.dismissStationLibraryRequest = { a0, a1, a2 in
        reportIssue("Unstubbed APIClient.dismissStationLibraryRequest")
        return try await dismissStationLibraryRequestDefault(a0, a1, a2)
      }
      let cancelStationLibraryRequestDefault = api.cancelStationLibraryRequest
      api.cancelStationLibraryRequest = { a0, a1, a2 in
        reportIssue("Unstubbed APIClient.cancelStationLibraryRequest")
        return try await cancelStationLibraryRequestDefault(a0, a1, a2)
      }
      let getStationCategoriesDefault = api.getStationCategories
      api.getStationCategories = { a0, a1 in
        reportIssue("Unstubbed APIClient.getStationCategories")
        return try await getStationCategoriesDefault(a0, a1)
      }
      let getArtistRecordingAudioBlockIdsDefault = api.getArtistRecordingAudioBlockIds
      api.getArtistRecordingAudioBlockIds = { a0, a1 in
        reportIssue("Unstubbed APIClient.getArtistRecordingAudioBlockIds")
        return try await getArtistRecordingAudioBlockIdsDefault(a0, a1)
      }
      let getArtistSuggestionsDefault = api.getArtistSuggestions
      api.getArtistSuggestions = { a0, a1 in
        reportIssue("Unstubbed APIClient.getArtistSuggestions")
        return try await getArtistSuggestionsDefault(a0, a1)
      }
      let createArtistSuggestionDefault = api.createArtistSuggestion
      api.createArtistSuggestion = { a0, a1 in
        reportIssue("Unstubbed APIClient.createArtistSuggestion")
        return try await createArtistSuggestionDefault(a0, a1)
      }
      let voteForArtistSuggestionDefault = api.voteForArtistSuggestion
      api.voteForArtistSuggestion = { a0, a1 in
        reportIssue("Unstubbed APIClient.voteForArtistSuggestion")
        return try await voteForArtistSuggestionDefault(a0, a1)
      }
      let removeArtistSuggestionVoteDefault = api.removeArtistSuggestionVote
      api.removeArtistSuggestionVote = { a0, a1 in
        reportIssue("Unstubbed APIClient.removeArtistSuggestionVote")
        return try await removeArtistSuggestionVoteDefault(a0, a1)
      }
      let getProgrammingHealthDefault = api.getProgrammingHealth
      api.getProgrammingHealth = { a0, a1 in
        reportIssue("Unstubbed APIClient.getProgrammingHealth")
        return try await getProgrammingHealthDefault(a0, a1)
      }
      let getStationSetupProgressDefault = api.getStationSetupProgress
      api.getStationSetupProgress = { a0, a1 in
        reportIssue("Unstubbed APIClient.getStationSetupProgress")
        return try await getStationSetupProgressDefault(a0, a1)
      }
      let getDraftStationCategoryProgressDefault = api.getDraftStationCategoryProgress
      api.getDraftStationCategoryProgress = { a0, a1 in
        reportIssue("Unstubbed APIClient.getDraftStationCategoryProgress")
        return try await getDraftStationCategoryProgressDefault(a0, a1)
      }
      let startLiveShowDefault = api.startLiveShow
      api.startLiveShow = { a0, a1, a2 in
        reportIssue("Unstubbed APIClient.startLiveShow")
        return try await startLiveShowDefault(a0, a1, a2)
      }
      let endLiveShowDefault = api.endLiveShow
      api.endLiveShow = { a0, a1, a2, a3 in
        reportIssue("Unstubbed APIClient.endLiveShow")
        return try await endLiveShowDefault(a0, a1, a2, a3)
      }
      let getActiveListeningSessionsDefault = api.getActiveListeningSessions
      api.getActiveListeningSessions = { a0, a1, a2, a3 in
        reportIssue("Unstubbed APIClient.getActiveListeningSessions")
        return try await getActiveListeningSessionsDefault(a0, a1, a2, a3)
      }
      let getListenerCountsDefault = api.getListenerCounts
      api.getListenerCounts = { a0, a1, a2, a3 in
        reportIssue("Unstubbed APIClient.getListenerCounts")
        return try await getListenerCountsDefault(a0, a1, a2, a3)
      }
      let getAppVersionRequirementsDefault = api.getAppVersionRequirements
      api.getAppVersionRequirements = {
        reportIssue("Unstubbed APIClient.getAppVersionRequirements")
        return try await getAppVersionRequirementsDefault()
      }
      return api
    }
  }
#endif

// swiftlint:enable function_body_length identifier_name
