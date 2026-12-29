import AuthenticationServices
import Dependencies
@preconcurrency import GoogleSignIn
import GoogleSignInSwift
import Sharing
//
//  SignInPageModel.swift
//  PlayolaRadio
//
//  Created by Brian D Keane on 8/20/25.
//
import SwiftUI

@MainActor
@Observable
class SignInPageModel: ViewModel {

  // MARK: - Dependencies
  @ObservationIgnored @Dependency(\.api) var api
  @ObservationIgnored @Dependency(\.analytics) var analytics
  @ObservationIgnored @Dependency(\.appRating) var appRating
  @ObservationIgnored @Dependency(\.appleAdsAttribution) var appleAdsAttribution
  @ObservationIgnored @Dependency(\.errorReporting) var errorReporting

  // MARK: - Shared State
  @ObservationIgnored @Shared(.auth) var auth: Auth

  // MARK: - Initialization
  @MainActor
  override init() {
    super.init()
  }

  // MARK: - Properties
  var presentedAlert: PlayolaAlert?

  var googleSignInButtonTitle: String { "Sign in with Google" }
  var welcomeTitle: String { "Welcome to Playola" }
  var welcomeSubtitle: String { "Sign in to access your personalized radio stations" }
  var termsAgreementText: String { "By signing in, you agree to our" }
  var termsOfServiceText: String { "Terms of Service" }
  var termsConjunctionText: String { "and" }
  var privacyPolicyText: String { "Privacy Policy" }

  @ObservationIgnored
  var keyWindowProvider: @MainActor () -> UIViewController? = {
    UIApplication.shared.keyWindowPresentedController
  }

  // MARK: - User Actions

  /// Sign-in is always recorded, to learn where new listeners drop off.
  func viewAppeared() async {
    await analytics.startSessionRecording()
  }

  func signInWithAppleButtonTapped(request: ASAuthorizationAppleIDRequest) {
    request.requestedScopes = [.email, .fullName]
    Task { await analytics.track(.signInStarted(method: .apple)) }
  }

  func signInWithAppleCompleted(result: Result<ASAuthorization, any Error>) async {
    switch result {
    case .success(let authorization):
      guard let appleIDCredential = authorization.credential as? ASAuthorizationAppleIDCredential,
        let identityTokenData = appleIDCredential.identityToken,
        let identityToken = String(data: identityTokenData, encoding: .utf8),
        let authCodeData = appleIDCredential.authorizationCode,
        let authCode = String(data: authCodeData, encoding: .utf8)
      else {
        print("Error decoding signin info from apple")
        presentedAlert = .signInError
        await errorReporting.reportMessage(
          "Error decoding sign-in info from Apple",
          ["auth_method": "apple", "sign_in_step": "credential_decode"])
        return
      }

      let email = appleIDCredential.email

      do {
        let firstName = appleIDCredential.fullName?.givenName ?? ""
        let lastName = appleIDCredential.fullName?.familyName
        let token = try await api.signInViaApple(
          identityToken,
          email,
          authCode,
          firstName,
          lastName)
        await signInSucceeded(jwt: token, method: .apple, userId: appleIDCredential.user)
      } catch {
        print("Sign in failed: \(error)")
        await handleSignInAPIFailure(error, authMethod: .apple, step: "api_call")
      }
    case .failure(let error):
      await handleAppleAuthorizationFailure(error)
    }
  }

  func signInWithGoogleButtonTapped() async {
    await analytics.track(.signInStarted(method: .google))
    guard let presentingVC = keyWindowProvider() else {
      print("Error presenting VC -- no key window")
      presentedAlert = .signInError
      await errorReporting.reportMessage(
        "Unable to present Google sign-in: no key window",
        ["auth_method": "google", "sign_in_step": "present_view_controller"])
      return
    }
    do {
      let signInResult = try await GIDSignIn.sharedInstance.signIn(withPresenting: presentingVC)
      print(signInResult)

      _ = try await signInResult.user.refreshTokensIfNeeded()
      guard let serverAuthCode = signInResult.serverAuthCode else {
        print("Error signing into Google -- no serverAuthCode on signInResult.")
        presentedAlert = .signInError
        await errorReporting.reportMessage(
          "Google sign-in missing serverAuthCode",
          ["auth_method": "google", "sign_in_step": "server_auth_code"])
        return
      }
      let userId = signInResult.user.userID ?? "unknown"
      let token = try await api.signInViaGoogle(serverAuthCode)
      await signInSucceeded(jwt: token, method: .google, userId: userId)
    } catch {
      print("Google sign in failed: \(error)")
      let nsError = error as NSError
      // Match the prior callback behavior: silently drop user-cancelled sign-ins
      // (GIDSignInError.canceled = -5) instead of tracking them as failures.
      if nsError.domain != kGIDSignInErrorDomain
        || nsError.code != GIDSignInError.canceled.rawValue
      {
        await handleSignInAPIFailure(error, authMethod: .google, step: "google_sign_in_flow")
      }
    }
  }

  // MARK: - Internal Helpers

  // Internal (not private) so SignInPageTests can drive both success paths without a real
  // ASAuthorization or Google sign-in.
  func signInSucceeded(jwt: String, method: AuthMethod, userId: String) async {
    $auth.withLock { $0 = Auth(jwtToken: jwt) }
    appRating.recordInstallDateIfNeeded()
    await analytics.track(.signInCompleted(method: method, userId: userId))
    // Last, after the user is already signed in, so it can never delay sign-in.
    await appleAdsAttribution.sendIfNeeded()
  }

  // Internal (not private) so SignInPageTests can drive the alert/analytics/reporting routing
  // directly without needing to fabricate an ASAuthorization for the Apple .success branch.
  func handleSignInAPIFailure(_ error: Error, authMethod: AuthMethod, step: String) async {
    presentedAlert =
      NetworkErrorClassifier.isNetworkError(error) ? .signInNetworkError : .signInError
    await analytics.track(.signInFailed(method: authMethod, error: error.localizedDescription))
    await reportSignInError(error, authMethod: authMethod, step: step)
  }

  // MARK: - Private Helpers

  private func handleAppleAuthorizationFailure(_ error: any Error) async {
    print(error)
    if let authError = error as? ASAuthorizationError, authError.code == .canceled {
      return
    }
    presentedAlert = .signInError
    await reportSignInError(error, authMethod: .apple, step: "authorization_failure")
  }

  private func reportSignInError(_ error: Error, authMethod: AuthMethod, step: String) async {
    let report = SignInErrorReport(error: error, authMethod: authMethod, step: step)
    await errorReporting.reportErrorWithContext(
      error, report.tags, report.contextKey, report.context)
  }
}
