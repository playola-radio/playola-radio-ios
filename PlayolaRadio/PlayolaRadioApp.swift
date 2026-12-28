//
//  PlayolaRadioApp.swift
//  PlayolaRadio
//
//  Created by Brian D Keane on 5/19/24.
//

import Dependencies
import GoogleSignIn
import GoogleSignInSwift
import PostHog
import SDWebImage
import SDWebImageSVGCoder
import Sharing
import SwiftUI
import UIKit
import UserNotifications

#if canImport(Sentry)
  import Sentry
#endif

extension Notification.Name {
  static let refreshSupportMessages = Notification.Name("refreshSupportMessages")
  static let scheduleUpdated = Notification.Name("scheduleUpdated")
  static let recordedShowsChanged = Notification.Name("recordedShowsChanged")
}

/// Screenshot captures must stay deterministic: skip live startup work
/// (Sentry, analytics, connectivity probe) that would run outside the
/// harness's fixture dependency scope.
@MainActor
private var isScreenshotMode: Bool {
  #if DEBUG
    ScreenshotHarness.requestedPage != nil
  #else
    false
  #endif
}

@MainActor
class AppDelegate: NSObject, UIApplicationDelegate, @preconcurrency UNUserNotificationCenterDelegate
{
  @Dependency(\.pushNotifications) var pushNotifications
  @Dependency(\.appleAdsAttribution) var appleAdsAttribution
  @Dependency(\.upsideDownKeyboard) var upsideDownKeyboard
  @Dependency(\.upsideDownNotificationBanner) var upsideDownNotificationBanner

  func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
  ) -> Bool {
    let isRunningTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    #if canImport(Sentry)
      if !isRunningTests && !isScreenshotMode {
        SentrySDK.start { options in
          options.dsn =
            "https://c024cbc3afc46a4539e4cd73ea4f32c0@o4511043985801216.ingest.us.sentry.io/4511043987898368"
          options.sendDefaultPii = false
          options.tracesSampleRate = 0.1
          options.configureProfiling = {
            $0.sessionSampleRate = 0.1
            $0.lifecycle = .trace
          }
          options.enableLogs = true

          // Skip auto-capturing the Cloudflare edge-error band (520–524) as
          // failed HTTP requests. A 520–524 is emitted by Cloudflare's edge —
          // not our origin — when a response can't be delivered cleanly back to
          // a backgrounded/suspended app. It's transient connection noise on the
          // high-frequency listening-session heartbeat (verified: origin logged
          // 200s for the matching requests). Genuine origin 5xx (500–519, 525+)
          // still report here, and real backend errors still surface via our
          // explicit APIError reporting. (Sentry APPLE-IOS-A / APPLE-IOS-20.)
          options.failedRequestStatusCodes = [
            HttpStatusCodeRange(min: 500, max: 519),
            HttpStatusCodeRange(min: 525, max: 599),
          ]

          // App Hang Tracking: capture the real main-thread blocking stack so
          // hangs resolve to named functions instead of collapsing into the
          // generic `$main` bucket (Sentry APPLE-IOS-V / 7460768272).
          //
          // App Hang Tracking V2 captures the stack at hang onset and is the
          // default on iOS/tvOS as of sentry-cocoa 9.x — the old
          // `enableAppHangTrackingV2` toggle was removed (#5615), so no flag is
          // needed to turn it on.
          //
          // 2.0s is the SDK default; set explicitly as the tuning knob if these
          // turn out noisy.
          options.appHangTimeoutInterval = 2.0
        }
      }
    #endif

    if !isRunningTests && !isScreenshotMode {
      setUpPostHog()
    }

    UNUserNotificationCenter.current().delegate = self
    upsideDownKeyboard.start()
    if !isRunningTests && !isScreenshotMode {
      Task { await appleAdsAttribution.sendIfNeeded() }
    }
    return true
  }

  private func setUpPostHog() {
    guard let projectToken = Config.shared.postHogProjectToken else {
      assertionFailure(
        "POSTHOG_PROJECT_TOKEN variable required by PostHog is missing or un-configured, "
          + "this causes events to be silently missed. "
          + "This error stops appearing once POSTHOG_PROJECT_TOKEN is configured")
      return
    }
    guard let host = Config.shared.postHogHost else {
      assertionFailure(
        "POSTHOG_HOST variable required by PostHog is missing or un-configured, "
          + "this causes events to be silently missed. "
          + "This error stops appearing once POSTHOG_HOST is configured")
      return
    }
    let config = PostHogConfig(projectToken: projectToken, host: host)
    // Logs carry only the lines written with `PostHogSDK.shared.logger`.
    config.logs.serviceName = "playola-radio-ios"
    config.logs.environment = Config.shared.environment.rawValue
    // Replay stays off until the sign-in page starts it, or MainContainerModel starts it for an
    // account in its first week.
    // Network telemetry is off because request URLs can carry search text.
    config.sessionReplayConfig.captureNetworkTelemetry = false
    // Masking every text and image hides the whole SwiftUI screen. Views that show personal
    // data mask themselves with `.postHogMask()` instead; secure fields stay masked regardless.
    config.sessionReplayConfig.maskAllTextInputs = false
    config.sessionReplayConfig.maskAllImages = false
    PostHogSDK.shared.setup(config)
    // Staging and production share one PostHog project; `environment` keeps them apart in
    // reports. `$geoip_disable` stops PostHog guessing a location from the IP address.
    PostHogSDK.shared.register([
      "environment": Config.shared.environment.rawValue,
      "$geoip_disable": true,
    ])
    PostHogSDK.shared.logger?.info("app launched")
  }

  func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    Task {
      await pushNotifications.handleDeviceToken(deviceToken)
    }
  }

  func application(
    _ application: UIApplication,
    didFailToRegisterForRemoteNotificationsWithError error: Error
  ) {
    print("Failed to register for remote notifications: \(error)")
  }

  func application(
    _ application: UIApplication,
    didReceiveRemoteNotification userInfo: [AnyHashable: Any],
    fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
  ) {
    if userInfo["type"] as? String == "schedule_updated",
      let stationId = userInfo["stationId"] as? String
    {
      var info: [String: Any] = ["stationId": stationId]
      if let editorName = userInfo["editorName"] as? String {
        info["editorName"] = editorName
      }
      NotificationCenter.default.post(
        name: .scheduleUpdated,
        object: nil,
        userInfo: info
      )
      completionHandler(.newData)
    } else if userInfo["type"] as? String == "giveaway_winner" {
      let payload = userInfo.sendablePayload()
      Task {
        let handled = await pushNotifications.handleGiveawayWinnerPush(payload)
        completionHandler(handled ? .newData : .noData)
      }
    } else if userInfo["type"] as? String == "giveaway_winner_pending" {
      let payload = userInfo.sendablePayload()
      Task {
        let handled = await pushNotifications.handleGiveawayWinnerPendingPush(payload)
        completionHandler(handled ? .newData : .noData)
      }
    } else {
      completionHandler(.noData)
    }
  }

  // MARK: - UNUserNotificationCenterDelegate

  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    let userInfo = notification.request.content.userInfo
    print("📬 Notification received in foreground: \(notification.request.content.title)")

    if userInfo["type"] as? String == "schedule_updated" {
      completionHandler([])
      return
    }

    if userInfo["type"] as? String == "giveaway_winner" {
      let payload = userInfo.sendablePayload()
      Task {
        _ = await pushNotifications.handleGiveawayWinnerPush(payload)
      }
      // The arbiter presents the winner sheet in-app; no redundant OS banner.
      completionHandler([])
      return
    }

    if userInfo["type"] as? String == "giveaway_winner_pending" {
      let payload = userInfo.sendablePayload()
      Task {
        _ = await pushNotifications.handleGiveawayWinnerPendingPush(payload)
      }
      // The arbiter presents the congrats sheet in-app; no redundant OS banner.
      completionHandler([])
      return
    }

    if userInfo["type"] as? String == "support_message" {
      let badgeFromPayload = userInfo["badge"] as? Int
      Task {
        await pushNotifications.handleSupportNotificationBadge(badgeFromPayload)
      }

      @Shared(.mainContainerNavigationCoordinator) var navCoordinator
      let isSupportPageVisible = navCoordinator.path.contains { pathItem in
        if case .supportPage = pathItem { return true }
        return false
      }

      if isSupportPageVisible {
        NotificationCenter.default.post(name: .refreshSupportMessages, object: nil)
        completionHandler([])
      } else {
        completionHandler(
          bannerPresentationOptions(
            identifier: notification.request.identifier,
            content: notification.request.content
          ))
      }
    } else {
      completionHandler(
        bannerPresentationOptions(
          identifier: notification.request.identifier,
          content: notification.request.content
        ))
    }
  }

  /// The system banner appears right-side up even while the app is flipped, so when upside down
  /// we show an in-app copy instead and only let the system play the sound.
  func bannerPresentationOptions(
    identifier: String,
    content: UNNotificationContent
  ) -> UNNotificationPresentationOptions {
    let userInfo = content.userInfo.sendablePayload()
    let isShowingCopy = upsideDownNotificationBanner.showBanner(content.title, content.body) {
      [weak self] in
      self?.handleNotificationResponse(
        identifier: identifier, userInfo: userInfo, completionHandler: {})
    }
    return isShowingCopy ? [.sound] : [.banner, .sound]
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    let request = response.notification.request
    handleNotificationResponse(
      identifier: request.identifier,
      userInfo: request.content.userInfo.sendablePayload(),
      completionHandler: completionHandler
    )
  }

  func handleNotificationResponse(
    identifier: String,
    userInfo: [String: any Sendable],
    completionHandler: @escaping () -> Void
  ) {
    Task {
      let handled: Bool
      if userInfo["type"] as? String == "giveaway_winner" {
        // Defer completion until the participation mutation persists, so the system doesn't suspend
        // mid-write and drop the win.
        handled = await pushNotifications.handleGiveawayWinnerPush(userInfo)
      } else if userInfo["type"] as? String == "giveaway_winner_pending" {
        handled = await pushNotifications.handleGiveawayWinnerPendingPush(userInfo)
      } else {
        handled = await pushNotifications.handleNotificationTap(userInfo)
      }

      if handled {
        pushNotifications.removeDeliveredNotification(identifier)
      }
      completionHandler()
    }
  }
}

@main
struct PlayolaRadioApp: App {
  @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

  init() {
    // Register SVG coder for SDWebImage
    SDImageCodersManager.shared.addCoder(SDImageSVGCoder.shared)

    // Cap SDWebImage's in-memory decoded-image cache so cached artwork can't
    // dominate graphics memory and trigger jetsam during long sessions.
    // maxMemoryCost is decoded pixel bytes (~width*height*4); 64 MB holds a
    // few hundred downsampled thumbnails, well under the device pressure point.
    SDImageCache.shared.config.maxMemoryCost = 64 * 1024 * 1024
    SDImageCache.shared.config.maxMemoryCount = 100

    @Dependency(\.nowPlayingUpdater) var nowPlayingUpdater
    nowPlayingUpdater.setupRemoteControlCenter()

    guard !isScreenshotMode else { return }

    // Initialize analytics
    Task {
      @Dependency(\.analytics) var analytics
      await analytics.initialize()
    }

    // Once per build per device, probe how this user's network handles TLS to our API
    // (1.3 / 1.2 / HTTP/3) plus a control host. The aggregated `tls13_probe` Sentry events
    // (see `ConnectivityProbe`) tell us which remediation helps and when the iOS 26 middlebox
    // issue has cleared enough to revert the global TLS 1.2 cap.
    @Dependency(\.connectivityProbe) var connectivityProbe
    Task {
      await connectivityProbe.run()
    }
  }

  var body: some Scene {
    WindowGroup {
      if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
        // NB: Don't run application in tests to avoid interference between the app and the test.
        EmptyView()
      } else {
        #if DEBUG
          if let screenshotPage = ScreenshotHarness.requestedPage {
            ScreenshotHarness(page: screenshotPage)
          } else {
            appContent
          }
        #else
          appContent
        #endif
      }
    }
  }

  private var appContent: some View {
    ContentView()
      // Playola is a dark-only app (every screen draws on black). Lock the
      // interface style so system semantic colors (e.g. the glass mini
      // player's `.primary`/`.secondary` text) resolve to the dark palette
      // on light-mode devices instead of rendering black-on-black.
      .preferredColorScheme(.dark)
      .onOpenURL { url in
        GIDSignIn.sharedInstance.handle(url)
      }
      .onAppear {
        GIDSignIn.sharedInstance.restorePreviousSignIn { _, _ in
          // Check if `user` exists; otherwise, do something with `error`
        }
      }
  }
}
