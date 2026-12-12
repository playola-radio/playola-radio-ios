//
//  SharedUserDefaults.swift
//  PlayolaRadio
//
//  Created by Brian D Keane on 1/18/25.
//
import Foundation
import IdentifiedCollections
import PlayolaPlayer
import Sharing

extension SharedKey where Self == AppStorageKey<Bool>.Default {
  static var showSecretStations: Self {
    Self[.appStorage("showSecretStations"), default: false]
  }
}

extension SharedKey
where Self == FileStorageKey<IdentifiedArrayOf<StationList>>.Default {
  static var stationLists: Self {
    Self[
      .fileStorage(
        dump(.documentsDirectory.appending(component: "station-lists.json"))),
      default: []]
  }
}

extension SharedKey where Self == InMemoryKey<Bool>.Default {
  static var stationListsLoaded: Self {
    Self[.inMemory("stationListsLoaded"), default: false]
  }

  /// Server-computed welcome-message eligibility, refreshed from the rewards profile on launch.
  /// In-memory only — the durable "seen" state lives on the server.
  static var welcomeMessageEligible: Self {
    Self[.inMemory("welcomeMessageEligible"), default: false]
  }

  /// Local, refresh-proof suppression: set once the welcome has been presented this launch.
  /// Kept separate from `welcomeMessageEligible` so a rewards-profile refresh (which may still
  /// report eligible until the server records "seen") cannot re-arm a second presentation.
  static var welcomeMessageShownThisSession: Self {
    Self[.inMemory("welcomeMessageShownThisSession"), default: false]
  }

  /// Server-driven flag for the SDK's sample-buffer render backend (AirPlay-2 long-form),
  /// refreshed from the client config on launch. Defaults true so a `play()` that beats the
  /// config fetch (fast tap, CarPlay, Siri, cold resume) doesn't lock the legacy engine for
  /// the whole process. In-memory only: the backend locks at the first `play()`, so a
  /// persisted stale value could not take effect mid-session anyway.
  static var sampleBufferRendererEnabled: Self {
    Self[.inMemory("sampleBufferRendererEnabled"), default: true]
  }

}

extension SharedKey where Self == AppStorageKey<Bool>.Default {
  /// Device-local force-on for the sample-buffer renderer, set from the hidden developer
  /// options sheet. OR'd with the server flag but still behind the server kill-gate.
  /// Deliberately device-scoped (like `showSecretStations`): survives sign-out.
  static var sampleBufferRendererLocalOverride: Self {
    Self[.appStorage("sampleBufferRendererLocalOverride"), default: false]
  }

  /// Server kill-gate for the sample-buffer renderer: when false, neither the server flag nor
  /// the device's local override may select it. Defaults true (absent from the payload ⇒
  /// allowed) so local testing works before the endpoint ships and offline. Persisted so a
  /// received kill survives relaunch and holds before the next config fetch resolves — an
  /// in-memory value would reopen the override-beats-the-fetch race on every cold launch.
  /// This is the real kill switch: with `sampleBufferRendererEnabled` defaulting true, a
  /// kill takes effect from the launch after the app has seen it (plus any not-yet-locked
  /// play after the response lands). Device-level safety, not account state: NOT reset on
  /// sign-out.
  static var sampleBufferRendererAllowed: Self {
    Self[.appStorage("sampleBufferRendererAllowed"), default: true]
  }
}

extension SharedKey
where Self == FileStorageKey<IdentifiedArrayOf<Airing>>.Default {
  static var airings: Self {
    Self[
      .fileStorage(
        dump(.documentsDirectory.appending(component: "airings.json"))),
      default: []]
  }
}

extension SharedKey where Self == FileStorageKey<Auth>.Default {
  static var auth: Self {
    Self[
      .fileStorage(dump(.documentsDirectory.appending(component: "auth.json"))),
      default: Auth()]
  }
}

extension SharedKey where Self == InMemoryKey<NowPlaying?>.Default {
  static var nowPlaying: Self {
    Self[.inMemory("nowPlaying"), default: nil]
  }
}

extension SharedKey where Self == InMemoryKey<ListeningTracker?>.Default {
  static var listeningTracker: Self {
    Self[.inMemory("listeningTracker"), default: nil]
  }
}

// MARK: - Last Played Station

/// Durable snapshot of the last Playola station the user chose to play. Keeps the
/// lock-screen Now Playing entry alive after Stop and lets the car / lock-screen
/// play command resume the last station — including after a cold-but-alive
/// relaunch, before station lists have been fetched. Only `.playola` stations are
/// persisted (the legacy URL backend is being retired). A wrapper struct (rather
/// than a bare `AnyStation?`) leaves room to grow without a storage migration.
struct LastPlayedStation: Codable, Equatable, Sendable {
  var station: AnyStation
}

extension SharedKey where Self == FileStorageKey<LastPlayedStation?>.Default {
  static var lastPlayedStation: Self {
    Self[
      .fileStorage(.documentsDirectory.appending(component: "last-played-station.json")),
      default: nil]
  }
}

extension SharedKey where Self == InMemoryKey<MainContainerModel.ActiveTab>.Default {
  static var activeTab: Self {
    Self[.inMemory("activeTab"), default: .home]
  }
}

extension SharedKey where Self == InMemoryKey<MainContainerNavigationCoordinator>.Default {
  static var mainContainerNavigationCoordinator: Self {
    Self[
      .inMemory("mainContainerNavigationCoordinator"), default: MainContainerNavigationCoordinator()
    ]
  }
}

// MARK: - Likes

extension SharedKey where Self == FileStorageKey<[String: UserSongLike]>.Default {
  static var userLikes: Self {
    Self[
      .fileStorage(.documentsDirectory.appending(component: "user-likes.json")),
      default: [:]
    ]
  }
}

extension SharedKey where Self == FileStorageKey<[LikeOperation]>.Default {
  static var pendingLikeOperations: Self {
    Self[
      .fileStorage(.documentsDirectory.appending(component: "pending-like-operations.json")),
      default: []
    ]
  }
}

// MARK: - Live Stations

extension SharedKey where Self == InMemoryKey<[LiveStationInfo]>.Default {
  static var liveStations: Self {
    Self[.inMemory("liveStations"), default: []]
  }
}

// MARK: - Giveaways

extension SharedKey where Self == InMemoryKey<GiveawayEvent?>.Default {
  /// The open giveaway for the currently-playing station. Drives the player overlay.
  static var activeGiveaway: Self {
    Self[.inMemory("activeGiveaway"), default: nil]
  }
}

extension SharedKey
where Self == InMemoryKey<IdentifiedArrayOf<UpcomingGiveawayInfo>>.Default {
  /// The soonest upcoming (`.scheduled`) giveaway per station, projected from the full feed. Drives
  /// the "coming up" badge (station list / Home) and the player banner. In-memory, keyed by
  /// stationId (mirrors `liveStations`). Never carries an open/closed/canceled event.
  static var upcomingGiveaways: Self {
    Self[.inMemory("upcomingGiveaways"), default: []]
  }
}

extension SharedKey where Self == InMemoryKey<GiveawayBannerState?>.Default {
  /// The app-wide "Tap In" invite banner.
  static var giveawayBanner: Self {
    Self[.inMemory("giveawayBanner"), default: nil]
  }
}

extension SharedKey where Self == FileStorageKey<[String: GiveawayParticipation]>.Default {
  /// Durable participation keyed by the **per-airing event id** (each airing is a separate
  /// contest, so a tap on one airing must not mark you "tapped" on a rerun). Survives an app kill;
  /// cleared on sign-out so one account never sees another's state.
  static var giveawayParticipations: Self {
    Self[
      .fileStorage(.documentsDirectory.appending(component: "giveaway-participations.json")),
      default: [:]
    ]
  }
}

extension SharedKey where Self == FileStorageKey<Set<String>>.Default {
  /// Stable `giveawayId` values (NOT the ephemeral per-airing event id) whose banner the user
  /// dismissed — so a dismissal sticks across reruns/airings of the same giveaway.
  static var dismissedGiveawayBannerIds: Self {
    Self[
      .fileStorage(.documentsDirectory.appending(component: "dismissed-giveaway-banners.json")),
      default: []
    ]
  }
}

extension SharedKey where Self == FileStorageKey<[String: CongratsAction]>.Default {
  /// Durable artist congrats progress, keyed by per-airing event id. Survives a kill and holds the
  /// recorded file path (`.recorded`) and uploaded audioBlockId (`.uploaded`) for resume/retry.
  static var pendingCongratsActions: Self {
    Self[
      .fileStorage(.documentsDirectory.appending(component: "pending-congrats-actions.json")),
      default: [:]
    ]
  }
}

// MARK: - Push Notifications

extension SharedKey where Self == AppStorageKey<String?>.Default {
  static var registeredDeviceId: Self {
    Self[.appStorage("registeredDeviceId"), default: nil]
  }
}

extension SharedKey where Self == AppStorageKey<Bool>.Default {
  static var hasAskedForNotificationPermission: Self {
    Self[.appStorage("hasAskedForNotificationPermission"), default: false]
  }
}

extension SharedKey where Self == FileStorageKey<[String: Date]>.Default {
  static var lastNotificationSentAt: Self {
    Self[
      .fileStorage(.documentsDirectory.appending(component: "last-notification-sent.json")),
      default: [:]
    ]
  }
}

// MARK: - Apple Ads Attribution

extension SharedKey where Self == FileStorageKey<Set<String>>.Default {
  /// Users whose Apple Ads attribution token the server has accepted. Kept across sign-out so a
  /// returning user is not sent again.
  static var appleAdsAttributionSentUserIds: Self {
    Self[
      .fileStorage(
        .documentsDirectory.appending(component: "apple-ads-attribution-sent-users.json")),
      default: []
    ]
  }
}

// MARK: - Support

extension SharedKey where Self == InMemoryKey<Int>.Default {
  static var unreadSupportCount: Self {
    Self[.inMemory("unreadSupportCount"), default: 0]
  }
}

// MARK: - Version Enforcement

extension SharedKey where Self == AppStorageKey<Bool>.Default {
  static var isBroadcaster: Self {
    Self[.appStorage("isBroadcaster"), default: false]
  }
}

extension SharedKey where Self == InMemoryKey<AppVersionRequirements?>.Default {
  static var appVersionRequirements: Self {
    Self[.inMemory("appVersionRequirements"), default: nil]
  }
}

// MARK: - App Rating

extension SharedKey where Self == AppStorageKey<Date?>.Default {
  static var appInstallDate: Self {
    Self[.appStorage("appInstallDate"), default: nil]
  }
}

extension SharedKey where Self == AppStorageKey<String?>.Default {
  static var lastRatingPromptVersion: Self {
    Self[.appStorage("lastRatingPromptVersion"), default: nil]
  }
}

extension SharedKey where Self == AppStorageKey<Date?>.Default {
  static var lastRatingPromptDismissDate: Self {
    Self[.appStorage("lastRatingPromptDismissDate"), default: nil]
  }
}

// MARK: - TLS Probe

extension SharedKey where Self == AppStorageKey<String?>.Default {
  static var tls13ProbeLastSentBuild: Self {
    Self[.appStorage("tls13ProbeLastSentBuild"), default: nil]
  }
}

// MARK: - Presets

extension SharedKey where Self == InMemoryKey<IdentifiedArrayOf<Preset>>.Default {
  static var presets: Self {
    Self[.inMemory("presets"), default: []]
  }
}

extension SharedKey where Self == InMemoryKey<Set<String>>.Default {
  /// Station ids (playola or url) for which a preset create is currently in flight.
  static var pendingPresetStationIds: Self {
    Self[.inMemory("pendingPresetStationIds"), default: []]
  }

  /// Station ids (playola or url) for which a preset delete is currently in
  /// flight. Indexed by station id rather than preset id so the guard in
  /// `starTapped` survives the optimistic removal of the preset from
  /// `presets` before the network call completes.
  static var pendingPresetRemovalStationIds: Self {
    Self[.inMemory("pendingPresetRemovalStationIds"), default: []]
  }
}

extension SharedKey where Self == InMemoryKey<[String: [String: Set<UUID>]]>.Default {
  static var pendingAMAOpeningDeletionIds: Self {
    Self[.inMemory("pendingAMAOpeningDeletionIds"), default: [:]]
  }
}

extension SharedKey
where Self == FileStorageKey<[String: [String: IdentifiedArrayOf<AMAOpeningItem>]]>.Default {
  static var amaOpeningDrafts: Self {
    Self[
      .fileStorage(.documentsDirectory.appending(component: "ama-opening-drafts.json")),
      default: [:]
    ]
  }
}

extension SharedKey where Self == FileStorageKey<[String: Date]>.Default {
  /// Start time of the curator's current Ask Me Anything show, keyed by live show id, so
  /// re-entering the show mid-way still knows which questions were asked during it.
  static var amaShowStartTimes: Self {
    Self[
      .fileStorage(.documentsDirectory.appending(component: "ama-show-start-times.json")),
      default: [:]
    ]
  }
}

extension SharedKey where Self == InMemoryKey<[FulfillmentRequest]>.Default {
  /// Last successfully fetched prize requests. Kept when a refetch fails; never persisted.
  static var fulfillmentRequests: Self {
    Self[.inMemory("fulfillmentRequests"), default: []]
  }
}

extension SharedKey where Self == FileStorageKey<[String: [String: InfoAnswer]]>.Default {
  /// Unsent claim form answers keyed by fulfillment request id, so "finish later" keeps what the
  /// winner typed. Cleared on sign-out since it holds a shipping address.
  static var claimFormDrafts: Self {
    Self[
      .fileStorage(.documentsDirectory.appending(component: "claim-form-drafts.json")),
      default: [:]
    ]
  }
}

extension SharedKey where Self == FileStorageKey<Set<String>>.Default {
  /// User ids that have already seen the up-front koozie Claim sheet on this device. Not cleared on
  /// sign-out, so each account is prompted once and re-signing-in doesn't re-prompt.
  static var koozieClaimPromptShownUserIds: Self {
    Self[
      .fileStorage(.documentsDirectory.appending(component: "koozie-claim-prompt-shown.json")),
      default: []
    ]
  }
}
