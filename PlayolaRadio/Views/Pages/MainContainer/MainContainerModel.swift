//
//  MainContainerModel.swift
//  PlayolaRadio
//
//  Created by Brian D Keane on 7/22/25.
//

import Combine
import Dependencies
import IdentifiedCollections
import PlayolaPlayer
import Sharing
import SwiftUI

@MainActor
@Observable
class MainContainerModel: ViewModel {
  var cancellables: Set<AnyCancellable> = []

  @ObservationIgnored @Dependency(\.api) var api
  @ObservationIgnored @Dependency(\.analytics) var analytics
  @ObservationIgnored @Dependency(\.toast) var toast
  @ObservationIgnored @Dependency(\.date.now) var now
  @ObservationIgnored @Dependency(\.pushNotifications) var pushNotifications
  @ObservationIgnored @Dependency(\.siriShortcuts) var siriShortcuts
  @ObservationIgnored @Dependency(\.appRating) var appRating
  @ObservationIgnored @Dependency(\.stationPlayer) var stationPlayer
  @ObservationIgnored @Dependency(\.errorReporting) var errorReporting
  @ObservationIgnored @Shared(.stationLists) var stationLists
  @ObservationIgnored @Shared(.stationListsLoaded) var stationListsLoaded: Bool = false
  @ObservationIgnored @Shared(.airings) var airings: IdentifiedArrayOf<Airing> = []
  @ObservationIgnored @Shared(.listeningTracker) var listeningTracker
  @ObservationIgnored @Shared(.welcomeMessageEligible) var welcomeMessageEligible: Bool = false
  @ObservationIgnored @Shared(.sampleBufferRendererEnabled) var sampleBufferRendererEnabled
  @ObservationIgnored @Shared(.sampleBufferRendererAllowed)
  var sampleBufferRendererAllowed: Bool = true
  @ObservationIgnored @Shared(.auth) var auth
  @ObservationIgnored @Shared(.activeTab) var activeTab
  @ObservationIgnored @Shared(.mainContainerNavigationCoordinator)
  var mainContainerNavigationCoordinator
  @ObservationIgnored @Shared(.unreadSupportCount) var unreadSupportCount
  @ObservationIgnored @Shared(.isBroadcaster) var isBroadcaster
  @ObservationIgnored @Shared(.appVersionRequirements) var appVersionRequirements
  @ObservationIgnored @Shared(.giveawayParticipations) var giveawayParticipations
  @ObservationIgnored @Shared(.pendingCongratsActions) var pendingCongratsActions
  @ObservationIgnored @Shared(.fulfillmentRequests) var fulfillmentRequests

  @ObservationIgnored private var isPresentingGiveawayClaim = false
  @ObservationIgnored private var needsGiveawayClaimRerun = false

  /// Client-side ceiling for presenting a congrats whose push carried no `congratsExpiresAt`. After
  /// this long past `startedAt` we stop prompting the owner (the schedule slot is almost certainly gone).
  private static let congratsClientCutoff: TimeInterval = 60 * 60

  /// Congrats sheets the owner closed (or finished) this foreground. Prevents the publisher-driven
  /// re-run from immediately re-presenting a just-dismissed sheet. Cleared on each foreground.
  @ObservationIgnored private var dismissedCongratsThisForeground: Set<String> = []

  enum ActiveTab {
    // Listening mode tabs
    case home
    case stationsList
    case yourLibrary
    case profile
    // Broadcast mode tabs
    case artistDashboard
    case artistStation
    case settings
  }

  var presentedAlert: PlayolaAlert?
  var presentedToast: PlayolaToast?
  @ObservationIgnored private var shownStandardSheets: [PlayolaSheet] = []

  var homeTabTitle: String { "Home" }
  var stationsTabTitle: String { "Radio Stations" }
  var yourLibraryTabTitle: String { "Your Library" }
  var profileTabTitle: String { "Your Profile" }
  var artistDashboardTabTitle: String { "Dashboard" }
  var artistStationTabTitle: String { "Station" }
  var settingsTabTitle: String { "Profile" }

  var homePageModel = HomePageModel()
  var presetsModel: PresetsModel
  var stationListModel: StationListModel
  var yourLibraryPageModel: YourLibraryPageModel
  var contactPageModel = ContactPageModel()
  var liveStationsPoller = LiveStationsPoller()
  var giveawayCoordinator = GiveawayCoordinator()

  @ObservationIgnored private var toastObservationTask: Task<Void, Never>?

  // Broadcast mode models
  var artistDashboardTabRootModel = ArtistDashboardTabRootModel()
  var artistStationPageModel = ArtistStationPageModel()

  var shouldShowSmallPlayer: Bool = false
  private var hasCheckedRatingPromptThisSession = false

  // MARK: - Initialization

  override init() {
    let presetsModel = PresetsModel()
    self.presetsModel = presetsModel
    self.stationListModel = StationListModel(presetsModel: presetsModel)
    self.yourLibraryPageModel = YourLibraryPageModel(presetsModel: presetsModel)
    super.init()
  }

  // MARK: - Mode-Aware Properties

  var isInBroadcastMode: Bool {
    if case .broadcasting = mainContainerNavigationCoordinator.appMode {
      return true
    }
    return false
  }

  var broadcastStationId: String? {
    if case .broadcasting(let stationId) = mainContainerNavigationCoordinator.appMode {
      return stationId
    }
    return nil
  }

  func activeTabChanged() async {
    guard activeTab == .yourLibrary, !isInBroadcastMode else { return }
    let historyOpen = mainContainerNavigationCoordinator.yourLibraryPath.contains(where: {
      if case .listeningHistoryPage = $0 { return true }
      return false
    })
    let historyState = yourLibraryPageModel.listeningHistoryModel.displayState
    if historyOpen && (historyState == .loaded || historyState == .empty) { return }
    await yourLibraryPageModel.listeningHistoryModel.libraryTabSelected()
  }

  func viewAppeared() async {
    // Kick off the client-config fetch first but do NOT await it: the renderer
    // flag only matters if it beats the first play() of the process (the SDK
    // locks the backend there), so it should be in flight as early as possible —
    // but it is best-effort by design, and a slow config endpoint must not
    // stall station loading for up to the 60s request timeout.
    Task { await loadClientConfig() }
    observeToasts()

    if let userId = auth.currentUser?.id {
      await analytics.identify(userId)
      Task { await startSessionReplayIfNewAccount() }
    }

    // Register for remote notifications (user is now logged in)
    await pushNotifications.registerForRemoteNotifications()

    // Load station lists if not already loaded
    if !stationListsLoaded {
      do {
        let retrievedStationsLists = try await api.getStations()
        applyStationLists(retrievedStationsLists)
        self.$stationListsLoaded.withLock { $0 = true }
      } catch {
        presentedAlert = .errorLoadingStations
        await analytics.track(
          .apiError(
            endpoint: "getStations", method: .get,
            failure: NetworkErrorClassifier.apiFailure(for: error)))
      }
    }

    await fetchUnreadSupportCount()

    // NOTE: For now, this has to stay connected to the Singleton in order to avoid reloading
    // the entire app every time a nowPlaying.publisher event is received.  That seems to be
    // what happens when we use the Shared nowPlaying value.  In the future we should figure out
    // how to get this to work with the nowPlaying shared state.
    stationPlayer.$state.sink { self.processNewStationState($0) }.store(in: &cancellables)

    await loadListeningTracker()
    await loadAirings()

    liveStationsPoller.startPolling()
    giveawayCoordinator.start()
    observeGiveawayResolutions()
    // The publisher only emits on future changes, and the initial `.active` scene phase may not fire
    // `refreshOnForeground()`, so drain any participation resolved before this point (a prior launch,
    // or a winner push handled before the observer installed).
    await processGiveawayResolutions()

    await fetchBroadcasterStatus()
  }

  /// Re-run the resolution arbiter whenever a participation resolves (tap, backstop, or push). The
  /// `.publisher` fires in `willSet`, so defer to a `Task` — by the time it runs the durable write
  /// has completed and `giveawayParticipations` reflects the new value (not the stale one).
  private func observeGiveawayResolutions() {
    $giveawayParticipations.publisher
      .sink { [weak self] _ in
        Task { await self?.processGiveawayResolutions() }
      }
      .store(in: &cancellables)
    // A `giveaway_winner_pending` push writes a new congrats action; surface its sheet immediately
    // (same willSet → Task deferral rationale as the participations observer above).
    $pendingCongratsActions.publisher
      .sink { [weak self] _ in
        Task { await self?.processGiveawayResolutions() }
      }
      .store(in: &cancellables)
  }

  func refreshOnForeground() async {
    // A new foreground is a fresh chance to prompt: a congrats the owner closed last session
    // re-presents now (if still pending and unexpired).
    dismissedCongratsThisForeground.removeAll()
    do {
      let retrievedStationsLists = try await api.getStations()
      applyStationLists(retrievedStationsLists)
    } catch {
      await analytics.track(
        .apiError(
          endpoint: "getStations", method: .get,
          failure: NetworkErrorClassifier.apiFailure(for: error)))
    }

    await loadAirings()
    await fetchUnreadSupportCount()
    await giveawayCoordinator.pollNow()
    await processGiveawayResolutions()
    await withDependencies(from: self) {
      _ in
    } operation: {
      await refreshFulfillmentRequests()
    }
    homePageModel.presentKoozieClaimIfNeeded()
  }

  private func applyStationLists(_ lists: IdentifiedArrayOf<StationList>) {
    $stationLists.withLock { $0 = lists }
    siriShortcuts.refreshSuggestions()
  }

  func handleScenePhaseChange(_ phase: ScenePhase) {
    switch phase {
    case .active:
      liveStationsPoller.startPolling()
      giveawayCoordinator.start()
    case .background, .inactive:
      liveStationsPoller.stopPolling()
      giveawayCoordinator.stop()
    @unknown default:
      break
    }
  }

  func loadAirings() async {
    guard let token = auth.jwt else { return }
    do {
      let fetchedAirings = try await api.getAirings(token, nil)
      $airings.withLock { $0 = IdentifiedArray(uniqueElements: fetchedAirings) }
    } catch {
      await analytics.track(
        .apiError(
          endpoint: "getAirings", method: .get,
          failure: NetworkErrorClassifier.apiFailure(for: error)))
    }
  }

  /// Session replay records sign-in and an account's first week, to learn how new listeners get
  /// started. An older account stops the recording that sign-in started.
  func startSessionReplayIfNewAccount() async {
    guard let jwt = auth.jwt else { return }
    let identity = auth.identity
    do {
      let createdAt = try await api.getAccountCreatedAt(jwt)
      let sessionReplayWindow: TimeInterval = 7 * 24 * 60 * 60
      guard auth.identity.isSameAccount(as: identity) else { return }
      guard now.timeIntervalSince(createdAt) < sessionReplayWindow else {
        await analytics.stopSessionRecording()
        return
      }
      await analytics.startSessionRecording()
    } catch {
      // Without the account's age, don't keep the recording sign-in started.
      if auth.identity.isSameAccount(as: identity) { await analytics.stopSessionRecording() }
      guard !Task.isCancelled, !NetworkErrorClassifier.isNetworkError(error) else { return }
      var tags = NetworkErrorClassifier.errorTags(for: error)
      tags["endpoint"] = "getAccountCreatedAt"
      await errorReporting.reportError(error, tags)
    }
  }

  func loadClientConfig() async {
    guard let jwt = auth.jwt else { return }
    do {
      let config = try await api.getClientConfig(jwt)
      // A response for a stale token must not leak one account's flags into the
      // next session: if the user signed out (or switched accounts) while the
      // request was in flight, drop it — the new session refetches on launch.
      guard auth.jwt == jwt else { return }
      $sampleBufferRendererEnabled.withLock {
        $0 = config.sampleBufferRendererEnabled ?? true
      }
      $sampleBufferRendererAllowed.withLock {
        $0 = config.sampleBufferRendererAllowed ?? true
      }
    } catch {
      // Deliberately quiet: the defaults (sample-buffer renderer, plus any
      // persisted kill-gate) are the correct behavior when the fetch fails —
      // analytics noise would drown real errors.
    }
  }

  func loadListeningTracker() async {
    guard let authJWT = auth.jwt else {
      print("Error not signed in")
      return
    }
    do {
      let rewards = try await api.getRewardsProfile(authJWT)
      self.$listeningTracker.withLock { $0 = ListeningTracker(rewardsProfile: rewards) }
      self.$welcomeMessageEligible.withLock { $0 = rewards.shouldShowWelcomeMessage ?? false }
      // Koozie-only users must never reach the legacy Rewards page, even via restored nav state.
      mainContainerNavigationCoordinator.sanitizeRewardsRouteForKoozie()
    } catch let err {
      // TODO: Show inline error state on the listening hours tile (instead of
      // a modal alert) — see PR #272 review. Background tile loads shouldn't
      // interrupt the user with a popup. The same pattern is needed for
      // loadAirings and fetchUnreadSupportCount.
      await analytics.track(
        .apiError(
          endpoint: "getRewardsProfile", method: .get,
          failure: NetworkErrorClassifier.apiFailure(for: err)))
    }
  }

  func fetchUnreadSupportCount() async {
    guard let jwt = auth.jwt else { return }
    do {
      let response = try await api.getSupportConversation(jwt)
      $unreadSupportCount.withLock { $0 = response.unreadCount }
    } catch {
      // Silently fail
    }
  }

  func dismissButtonInSheetTapped() {
    self.mainContainerNavigationCoordinator.presentedSheet = nil
  }

  func processNewStationState(_ newState: StationPlayer.State) {
    switch newState.playbackStatus {
    case .startingNewStation:
      if case .claim = mainContainerNavigationCoordinator.presentedSheet { break }
      self.mainContainerNavigationCoordinator.presentedSheet = .player(makePlayerModel())
    default: break
    }
    self.setShouldShowSmallPlayer(newState)
  }

  func presentedSheetChanged(to newSheet: PlayolaSheet?) {
    if newSheet == nil,
      case .claim(let claimModel) = mainContainerNavigationCoordinator.presentedSheet
    {
      claimModel.laterTapped()
    }
    $mainContainerNavigationCoordinator.withLock { $0.presentedSheet = newSheet }
  }

  func standardSheetAppeared(_ sheet: PlayolaSheet) {
    guard shownStandardSheets.last != sheet else { return }
    shownStandardSheets.append(sheet)
  }

  /// Tells a sheet that SwiftUI has finished dismissing it, so anything it shows next (an alert
  /// on the screen behind) doesn't collide with the closing sheet.
  func standardSheetDismissed() {
    guard !shownStandardSheets.isEmpty else { return }
    switch shownStandardSheets.removeFirst() {
    case .seriesPicker(let picker): picker.dismissed()
    case .seriesDetails(let details): details.onDismissed()
    case .addShowToSeries(let addShow): addShow.dismissed()
    case .scheduleShow(let schedule): schedule.dismissed()
    case .songIntrosSheet(let songIntros): songIntros.dismissed()
    default: break
    }
  }

  func checkAndShowRatingPromptIfNeeded() {
    guard !hasCheckedRatingPromptThisSession else { return }
    guard let tracker = listeningTracker else { return }

    if appRating.shouldShowRatingPrompt(tracker.totalListenTimeMS) {
      hasCheckedRatingPromptThisSession = true
      showRatingPrompt()
    }
  }

  private func showRatingPrompt() {
    presentedAlert = .ratingPrompt(
      onEnjoying: { [weak self] in
        guard let self else { return }
        await self.analytics.track(.ratingPromptEnjoying)
        self.appRating.markRatingPromptShown()
        await self.appRating.requestAppStoreReview()
      },
      onNotEnjoying: { [weak self] in
        guard let self else { return }
        await self.analytics.track(.ratingPromptNotEnjoying)
        self.appRating.markRatingPromptShown()
        self.appRating.markRatingPromptDismissed()
        self.presentedAlert = nil
        self.showFeedbackSheet()
      },
      onNotNow: { [weak self] in
        guard let self else { return }
        await self.analytics.track(.ratingPromptDismissed)
        self.appRating.markRatingPromptDismissed()
      }
    )
  }

  private func showFeedbackSheet() {
    Task { [weak self] in
      guard let self else { return }
      let feedbackModel = FeedbackSheetModel(
        title: "Would you be up for letting us know what we can do better?",
        placeholderText: "",
        onSuccess: { [weak self] in
          self?.presentedAlert = .thankYouForFeedback
        }
      )
      await analytics.track(.feedbackSheetPresented)
      mainContainerNavigationCoordinator.presentedSheet = .feedbackSheet(feedbackModel)
    }
  }

  func setShouldShowSmallPlayer(_ stationPlayerState: StationPlayer.State) {
    withAnimation {
      switch stationPlayerState.playbackStatus {
      case .playing, .startingNewStation, .loading, .paused:
        self.shouldShowSmallPlayer = true
      default:
        self.shouldShowSmallPlayer = false
      }
    }
  }

  func onSmallPlayerTapped() {
    self.mainContainerNavigationCoordinator.presentedSheet = .player(makePlayerModel())
  }

  /// Builds the player model and wires the giveaway overlay's tap to the coordinator's real tap.
  private func makePlayerModel() -> PlayerPageModel {
    let model = PlayerPageModel(onDismiss: { [weak self] in
      self?.mainContainerNavigationCoordinator.presentedSheet = nil
    })
    model.giveawayOverlayModel.onTap = { [weak self] event in
      try await self?.giveawayCoordinator.tap(event: event)
    }
    // Alert from the player sheet itself; one raised behind the sheet would dismiss it.
    model.giveawayOverlayModel.onError = { [weak model] error in
      model?.presentedAlert =
        error as? GiveawayTapError == .ended ? .giveawayEnded : .giveawayTapFailed
    }
    return model
  }

  // MARK: - Giveaway Resolution Presentation

  /// The single app-wide consumer of resolved giveaway participations. The coordinator and push
  /// handler only mutate `@Shared(.giveawayParticipations)`; this turns those durable facts into a
  /// claim sheet (once per win) or a one-time consolation toast. Idempotent — safe to call on every
  /// dict change and on foreground.
  func processGiveawayResolutions() async {
    await presentPendingGiveawayClaimIfNeeded()
    await fireGiveawayLossToastIfNeeded()
    // The claim sheet wins the stage: if the call above presented one, this sees a non-empty/-player
    // sheet and defers the congrats to the next foreground.
    presentPendingCongratsIfNeeded()
  }

  func presentPendingGiveawayClaimIfNeeded() async {
    guard !isPresentingGiveawayClaim else {
      needsGiveawayClaimRerun = true
      return
    }
    isPresentingGiveawayClaim = true
    await presentPendingGiveawayClaim()
    isPresentingGiveawayClaim = false
    if needsGiveawayClaimRerun {
      needsGiveawayClaimRerun = false
      await presentPendingGiveawayClaimIfNeeded()
    }
  }

  private func presentPendingGiveawayClaim() async {
    guard !unpresentedGiveawayWins.isEmpty, isStageOpenForGiveawayClaim else { return }

    let refreshed = await withDependencies(from: self) {
      _ in
    } operation: {
      await refreshFulfillmentRequests()
    }
    guard refreshed, isStageOpenForGiveawayClaim,
      let (winner, request) = firstUnpresentedWinWithRequest()
    else { return }

    $giveawayParticipations.withLock { $0[winner.id]?.winnerSheetPresentedAt = now }
    mainContainerNavigationCoordinator.presentedSheet = .claim(
      ClaimSheetModel(
        entry: .request(request),
        onClose: { [weak self] model in
          self?.mainContainerNavigationCoordinator.dismissClaimSheet(model)
        }))
  }

  private var unpresentedGiveawayWins: [GiveawayParticipation] {
    giveawayParticipations.values
      .filter {
        guard case .resolvedWon = $0.status else { return false }
        return $0.winnerSheetPresentedAt == nil
      }
      .sorted { $0.tappedAt < $1.tappedAt }
  }

  private func firstUnpresentedWinWithRequest() -> (GiveawayParticipation, FulfillmentRequest)? {
    for winner in unpresentedGiveawayWins {
      if let request = fulfillmentRequests.first(where: { $0.giveawayEventId == winner.id }) {
        return (winner, request)
      }
    }
    return nil
  }

  /// Only take over an empty stage or the player (the immediate-win context). Never clobber another
  /// modal flow (feedback, redeem, welcome, …); those defer the win to the next foreground.
  private var isStageOpenForGiveawayClaim: Bool {
    switch mainContainerNavigationCoordinator.presentedSheet {
    case .none, .player: return true
    default: return false
    }
  }

  private func fireGiveawayLossToastIfNeeded() async {
    // The one-time toast is the GUARANTEED loss feedback ("toast everywhere"); the in-player reveal
    // is a bonus while the player is open. Firing it unconditionally means a loser never misses
    // feedback even if the reveal collapses at song-end.
    let pending = giveawayParticipations.values
      .filter {
        guard case .resolvedLost(let toastShown) = $0.status else { return false }
        return !toastShown
      }
      .sorted { $0.tappedAt < $1.tappedAt }
    guard let loss = pending.first else { return }
    $giveawayParticipations.withLock { $0[loss.id]?.status = .resolvedLost(toastShown: true) }
    await toast.show(
      PlayolaToast(
        message: "You were listener #\(loss.tapNumber) — good luck next time!", buttonTitle: ""))
  }

  // MARK: - Artist Congrats Presentation

  /// Presents the most-urgent pending congrats (owner side) when the stage is clear. Lower priority
  /// than the claim sheet and unrelated modals, and never re-prompts a sheet dismissed this
  /// foreground.
  private func presentPendingCongratsIfNeeded() {
    switch mainContainerNavigationCoordinator.presentedSheet {
    case .none, .player: break
    default: return
    }
    let candidate = pendingCongratsActions.values
      .filter { !$0.isTerminal }
      .filter { !dismissedCongratsThisForeground.contains($0.eventId) }
      .filter { !isCongratsExpired($0) }
      .sorted(by: Self.congratsIsMoreUrgent)
      .first
    guard let action = candidate else { return }
    let model = GiveawayCongratsSheetModel(
      action: action,
      onClose: { [weak self] in self?.dismissGiveawayCongratsSheet(eventId: action.eventId) })
    mainContainerNavigationCoordinator.presentedSheet = .giveawayCongrats(model)
  }

  private func dismissGiveawayCongratsSheet(eventId: String) {
    // Suppress re-presentation for the rest of this foreground (the action may still be non-terminal
    // if the owner closed without sending). A future foreground clears this and re-prompts.
    dismissedCongratsThisForeground.insert(eventId)
    if case .giveawayCongrats = mainContainerNavigationCoordinator.presentedSheet {
      mainContainerNavigationCoordinator.presentedSheet = nil
    }
  }

  private func isCongratsExpired(_ action: CongratsAction) -> Bool {
    let cutoff =
      action.congratsExpiresAt ?? action.startedAt.addingTimeInterval(Self.congratsClientCutoff)
    return now >= cutoff
  }

  /// Soonest expiry first; nil-expiry actions sort last; `startedAt` breaks ties.
  private static func congratsIsMoreUrgent(_ lhs: CongratsAction, _ rhs: CongratsAction) -> Bool {
    switch (lhs.congratsExpiresAt, rhs.congratsExpiresAt) {
    case (let left?, let right?):
      return left == right ? lhs.startedAt < rhs.startedAt : left < right
    case (nil, _?): return false
    case (_?, nil): return true
    case (nil, nil): return lhs.startedAt < rhs.startedAt
    }
  }

  // Test method for showing toasts
  func testShowToast() {
    Task {
      await toast.show(
        PlayolaToast(
          message: "Added to Liked Songs",
          buttonTitle: "View all",
          action: {
            print("View all tapped!")
          }
        )
      )
    }
  }

  func fetchBroadcasterStatus() async {
    guard let jwt = auth.jwt else { return }
    do {
      let stations = try await api.fetchUserStations(jwt)
      guard auth.jwt == jwt else { return }
      let wasBroadcaster = isBroadcaster
      $isBroadcaster.withLock { $0 = !stations.isEmpty }
      await analytics.setUserProperties(["is_broadcaster": !stations.isEmpty])

      if !wasBroadcaster, !stations.isEmpty, let requirements = appVersionRequirements,
        let currentVersion = Bundle.main.releaseVersionNumber,
        isVersion(currentVersion, lessThan: requirements.minimumBroadcasterVersion)
      {
        NotificationCenter.default.post(name: .requiresAppUpdate, object: nil)
      }
    } catch {
      // Fail silently — keep existing isBroadcaster value
    }
  }

  func observeToasts() {
    toastObservationTask?.cancel()
    toastObservationTask = Task { [weak self] in
      guard let stream = self?.toast.stream() else { return }
      for await toast in stream {
        guard !Task.isCancelled else { return }
        self?.presentedToast = toast
      }
    }
  }

  deinit {
    toastObservationTask?.cancel()
  }
}

extension PlayolaAlert {
  static var errorLoadingStations: PlayolaAlert {
    PlayolaAlert(
      title: "Error Loading Stations",
      message:
        "There was an error loading the stations. Please check your connection and try again.",
      dismissButton: .cancel(Text("OK"))
    )
  }

  static var thankYouForFeedback: PlayolaAlert {
    PlayolaAlert(
      title: "Thank You for the Feedback!",
      message:
        "Thank you so much. Someone will get back to you soon.",
      dismissButton: .cancel(Text("OK"))
    )
  }

  static var giveawayTapFailed: PlayolaAlert {
    PlayolaAlert(
      title: "Tap Didn't Go Through",
      message: "Something went wrong tapping in. Please check your connection and try again.",
      dismissButton: .cancel(Text("OK"))
    )
  }

  static var giveawayEnded: PlayolaAlert {
    PlayolaAlert(
      title: "Giveaway Ended",
      message: "This giveaway has ended.",
      dismissButton: .cancel(Text("OK"))
    )
  }
}
