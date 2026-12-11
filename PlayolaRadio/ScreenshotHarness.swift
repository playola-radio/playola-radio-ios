//
//  ScreenshotHarness.swift
//  PlayolaRadio
//
//  Created by Brian D Keane on 8/26/26.
//

#if DEBUG
  import Dependencies
  import Foundation
  import IdentifiedCollections
  import PlayolaPlayer
  import Sharing
  import SwiftUI

  /// Dev-only entry point for automated App Store screenshots.
  ///
  /// Activated by launching the app with the `SCREENSHOT_PAGE` environment variable
  /// (from the host: `SIMCTL_CHILD_SCREENSHOT_PAGE=stations xcrun simctl launch …`).
  /// Renders the real `MainContainer` with every input pinned to fixtures — shared
  /// state is seeded and the API dependency is mocked before any model is created —
  /// so each shot is fully deterministic: no sign-in, no network, no permission
  /// prompts, no live-poller races.
  ///
  /// Pages: `home` | `stations` | `library` | `player` | `player-tap` |
  /// `artist-dashboard` | `artist-station`
  @MainActor
  struct ScreenshotHarness: View {
    static var requestedPage: String? {
      ProcessInfo.processInfo.environment["SCREENSHOT_PAGE"]
    }

    private let model: MainContainerModel

    // The app body re-evaluates several times during launch; seeding and building in
    // plain init would re-seed shared state and orphan the model instance whose
    // `viewAppeared` already ran, leaving the visible page in its initial empty state.
    private static var cachedModel: MainContainerModel?

    init(page: String) {
      if let cached = Self.cachedModel {
        model = cached
        return
      }
      let fixtures = ScreenshotFixtures(page: page)
      fixtures.seedSharedState()
      // Every sub-model (pollers, coordinators, LikesManager, page models) captures
      // its @Dependency values at init, so constructing MainContainerModel inside
      // this scope routes the whole app through the fixture API.
      let built = withDependencies {
        $0.api = fixtures.apiClient()
        $0.analytics = .noop
        $0.appRating.shouldShowRatingPrompt = { _ in false }
        $0.pushNotifications.registerForRemoteNotifications = {}
      } operation: {
        let model = MainContainerModel()
        fixtures.presentPlayerSheetIfNeeded()
        return model
      }
      Self.cachedModel = built
      model = built
    }

    var body: some View {
      MainContainer(model: model)
        .preferredColorScheme(.dark)
    }
  }

  // MARK: - Fixtures

  @MainActor
  private struct ScreenshotFixtures {
    let page: String
    private let base = HarnessFixtures()

    init(page: String) {
      self.page = page
    }

    private var stationLists: IdentifiedArrayOf<StationList> { base.stationLists }
    private var liveStationsFixture: [LiveStationInfo] { base.liveStationsFixture }
    private var scheduledGiveaway: GiveawayEvent { base.scheduledGiveaway }
    private var openGiveaway: GiveawayEvent { base.openGiveaway }
    private var likesFixture: [UserSongLike] { base.likesFixture }
    private var presetsFixture: IdentifiedArrayOf<Preset> { base.presetsFixture }

    private func station(withId id: String) -> Station? { base.station(withId: id) }

    // MARK: Page routing

    private var isPlayerPage: Bool { page == "player" || page == "player-tap" }

    private var isArtistPage: Bool { page.hasPrefix("artist-") }

    private var activeTab: MainContainerModel.ActiveTab {
      switch page {
      case "stations": .stationsList
      case "library": .yourLibrary
      case "profile": .profile
      case "artist-dashboard": .artistDashboard
      case "artist-station": .artistStation
      default: .home
      }
    }

    /// The tap shot runs an open contest; home/stations show the "coming up" badge
    /// via a scheduled one; the plain player shot stays clean.
    private var giveawayFeedFixture: [GiveawayEvent] {
      switch page {
      case "player-tap": [openGiveaway]
      case "player": []
      default: [scheduledGiveaway]
      }
    }

    // MARK: Now playing (player pages)

    private static let whyIChoseThisSong = """
      I just haven't talked enough about my buddies in Silverada — they're gonna be up \
      there at the reunion this year. They got Roger Clyne's old bus — it's got a really \
      cool design on the outside, looks like a Navajo rug to me. It's a great bus. \
      Anyway, this is our pal Silverada — Smoke 'Em If You Got 'Em. We'll see you at the \
      Braun Brothers Reunion, y'all.
      """

    private var nowPlayingSpin: Spin {
      Spin(
        id: "screenshot-spin",
        stationId: HarnessFixtures.recklessStationId,
        airtime: Date().addingTimeInterval(-60),
        startingVolume: 1.0,
        createdAt: Date(),
        updatedAt: Date(),
        audioBlock: HarnessFixtures.audioBlock(
          for: HarnessFixtures.nowPlayingSong, transcription: Self.whyIChoseThisSong),
        fades: [])
    }

    /// The tap-contest shot airs the artist live, so now playing reads just
    /// "Reckless Kelly" (non-song audio block + airing → episode-title path in
    /// `PlayerPageModel.nowPlayingText`) instead of a song line.
    private func liveShowSpin(for station: Station) -> Spin {
      let episode = Episode(
        id: "screenshot-episode",
        showId: "screenshot-show",
        title: station.curatorName,
        durationMS: 3_600_000,
        createdAt: Date(),
        updatedAt: Date())
      let airing = Airing(
        id: "screenshot-airing",
        episodeId: episode.id,
        stationId: station.id,
        airtime: Date().addingTimeInterval(-15 * 60),
        createdAt: Date(),
        updatedAt: Date(),
        episode: episode)
      let voicetrack = AudioBlock(
        id: "screenshot-live-voicetrack",
        title: station.curatorName,
        artist: station.curatorName,
        durationMS: 60_000,
        endOfMessageMS: 60_000,
        beginningOfOutroMS: 50_000,
        endOfIntroMS: 5_000,
        lengthOfOutroMS: 10_000,
        downloadUrl: nil,
        s3Key: "",
        s3BucketName: "",
        type: "voicetrack",
        createdAt: Date(),
        updatedAt: Date(),
        album: nil,
        popularity: nil,
        youTubeId: nil,
        isrc: nil,
        spotifyId: nil,
        imageUrl: station.imageUrl,
        transcription: nil)
      return Spin(
        id: "screenshot-live-spin",
        stationId: station.id,
        airtime: Date().addingTimeInterval(-15),
        startingVolume: 1.0,
        createdAt: Date(),
        updatedAt: Date(),
        audioBlock: voicetrack,
        fades: [],
        airing: airing)
    }

    private var nowPlayingFixture: NowPlaying? {
      guard isPlayerPage, let reckless = station(withId: HarnessFixtures.recklessStationId) else {
        return nil
      }
      let spin = page == "player-tap" ? liveShowSpin(for: reckless) : nowPlayingSpin
      let station = AnyStation.playola(reckless)
      return NowPlaying(
        artistPlaying: spin.audioBlock.artist,
        titlePlaying: spin.audioBlock.title,
        albumArtworkUrl: spin.audioBlock.imageUrl,
        playolaSpinPlaying: spin,
        currentStation: station,
        playbackStatus: .playing(station))
    }

    // MARK: Seeding

    func seedSharedState() {
      @Shared(.auth) var auth
      $auth.withLock {
        $0 = Auth(
          loggedInUser: LoggedInUser(
            id: HarnessFixtures.userId, firstName: "Brian", email: "screenshots@playola.fm"))
      }

      @Shared(.hasAskedForNotificationPermission) var hasAskedForNotificationPermission
      $hasAskedForNotificationPermission.withLock { $0 = true }

      @Shared(.activeTab) var tab
      $tab.withLock { $0 = activeTab }

      seedBroadcastModeIfNeeded()

      @Shared(.stationLists) var lists
      $lists.withLock { $0 = stationLists }
      @Shared(.stationListsLoaded) var stationListsLoaded
      $stationListsLoaded.withLock { $0 = true }

      @Shared(.userLikes) var userLikes
      $userLikes.withLock { likes in
        likes = Dictionary(
          uniqueKeysWithValues: likesFixture.map { ($0.audioBlockId, $0) })
      }
      @Shared(.pendingLikeOperations) var pendingLikeOperations
      $pendingLikeOperations.withLock { $0 = [] }

      @Shared(.presets) var presets
      $presets.withLock { $0 = presetsFixture }

      @Shared(.liveStations) var liveStations
      $liveStations.withLock { $0 = liveStationsFixture }

      @Shared(.upcomingGiveaways) var upcomingGiveaways
      $upcomingGiveaways.withLock {
        $0 = IdentifiedArray(
          uniqueElements:
            giveawayFeedFixture
            .filter { $0.status == .scheduled }
            .map(UpcomingGiveawayInfo.init(event:)))
      }

      // The sim may carry real persisted state from earlier runs; clear anything that
      // could pop a winner sheet, toast, or banner mid-shot.
      @Shared(.giveawayParticipations) var giveawayParticipations
      $giveawayParticipations.withLock { $0 = [:] }
      @Shared(.pendingCongratsActions) var pendingCongratsActions
      $pendingCongratsActions.withLock { $0 = [:] }
      @Shared(.dismissedGiveawayBannerIds) var dismissedGiveawayBannerIds
      $dismissedGiveawayBannerIds.withLock { $0 = [] }

      if let nowPlaying = nowPlayingFixture {
        @Shared(.nowPlaying) var sharedNowPlaying
        $sharedNowPlaying.withLock { $0 = nowPlaying }
      }
      if page == "player-tap" {
        @Shared(.activeGiveaway) var activeGiveaway
        $activeGiveaway.withLock { $0 = openGiveaway }
      }
    }

    private func seedBroadcastModeIfNeeded() {
      guard isArtistPage else { return }
      @Shared(.mainContainerNavigationCoordinator) var coordinator
      coordinator.appMode = .broadcasting(stationId: HarnessFixtures.recklessStationId)
    }

    func presentPlayerSheetIfNeeded() {
      guard isPlayerPage else { return }
      @Shared(.mainContainerNavigationCoordinator) var coordinator
      coordinator.presentedSheet = .player(PlayerPageModel())
    }

    // MARK: Fixture API client

    /// Every endpoint the launch sequence touches answers from the fixtures above, so
    /// pollers and sync passes can only ever rewrite the same seeded state.
    func apiClient() -> APIClient {
      var api = APIClient()
      let lists = stationLists
      api.getStations = { lists }
      let live = liveStationsFixture
      api.fetchLiveStations = { _ in live }
      let feed = giveawayFeedFixture
      api.giveawayEventsFeed = { _ in feed }
      let open = openGiveaway
      api.giveawayEvent = { _, _ in open }
      if page == "player-tap" {
        api.activeGiveawayEvent = { _, _ in open }
      }
      api.getRewardsProfile = { _ in
        RewardsProfile(
          totalTimeListenedMS: 45_240_000,
          totalMSAvailableForRewards: 45_240_000,
          accurateAsOfTime: Date())
      }
      let presets = Array(presetsFixture)
      api.getPresets = { _ in presets }
      let likes = likesFixture
      api.getLikedSongs = { _ in likes }
      return api
    }

  }
#endif
