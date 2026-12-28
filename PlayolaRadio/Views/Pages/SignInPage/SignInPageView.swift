//
//  SignInPage.swift
//  PlayolaRadio
//
//  Created by Brian D Keane on 1/21/25.
//
import AuthenticationServices
import Dependencies
import GoogleSignIn
import GoogleSignInSwift
import Sharing
import SwiftUI

@MainActor
struct SignInPage: View {
  @Bindable var model: SignInPageModel

  @Environment(\.horizontalSizeClass) private var horizontalSizeClass

  var body: some View {
    Group {
      if horizontalSizeClass == .regular {
        SignInPadView(model: model)
      } else {
        compactBody
      }
    }
    .playolaAlert($model.presentedAlert)
    .task { await model.viewAppeared() }
  }

  // MARK: - Compact (iPhone) layout — unchanged
  private var compactBody: some View {
    NavigationView {
      ZStack {
        // Background gradient
        LinearGradient(
          gradient: Gradient(colors: [Color.black, Color(hex: "#1C1C1E")]),
          startPoint: .top,
          endPoint: .bottom
        )
        .edgesIgnoringSafeArea(.all)

        VStack(spacing: 30) {
          Spacer()

          // Logo section
          VStack(spacing: 15) {
            Image("LogoMark")
              .resizable()
              .scaledToFit()
              .frame(height: 80)

            Image("PlayolaWordLogo")
              .resizable()
              .scaledToFit()
              .frame(width: 180)
          }
          .padding(.bottom, 40)

          // Welcome text
          Text(model.welcomeTitle)
            .font(.title)
            .fontWeight(.bold)
            .foregroundColor(.white)

          Text(model.welcomeSubtitle)
            .font(.subheadline)
            .foregroundColor(Color.white.opacity(0.7))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 40)
            .padding(.bottom, 20)

          // Auth buttons
          VStack(spacing: 16) {
            CustomGoogleSignInButton(title: model.googleSignInButtonTitle) {
              Task {
                await model.signInWithGoogleButtonTapped()
              }
            }
            .padding(.horizontal, 30)

            SignInWithAppleButton(.signIn) { request in
              model.signInWithAppleButtonTapped(request: request)
            } onCompletion: { result in
              Task { await model.signInWithAppleCompleted(result: result) }
            }
            .signInWithAppleButtonStyle(.white)
            .frame(height: 56)
            .cornerRadius(12)
            .padding(.horizontal, 30)
          }

          Spacer()

          // Footer
          VStack(spacing: 8) {
            Text(model.termsAgreementText)
              .font(.footnote)
              .foregroundColor(Color.white.opacity(0.6))

            HStack(spacing: 4) {
              Text(model.termsOfServiceText)
                .font(.footnote)
                .foregroundColor(.playolaRed)
                .underline()

              Text(model.termsConjunctionText)
                .font(.footnote)
                .foregroundColor(Color.white.opacity(0.6))

              Text(model.privacyPolicyText)
                .font(.footnote)
                .foregroundColor(.playolaRed)
                .underline()
            }
          }
          .padding(.bottom, 20)
        }
        .padding()
      }
      .navigationBarHidden(true)
    }
    .navigationViewStyle(StackNavigationViewStyle())
  }
}

struct CustomGoogleSignInButton: View {
  let title: String
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack {
        Image("google-icon")  // Make sure you have this asset in your asset catalog
          .resizable()
          .scaledToFit()
          .frame(width: 24, height: 24)

        Text(title)
          .font(.system(size: 21, weight: .medium))
          .foregroundColor(.black)
      }
      .frame(maxWidth: .infinity)
      .frame(height: 56)
      .background(Color.white)
      .cornerRadius(12)
      .overlay(
        RoundedRectangle(cornerRadius: 12)
          .stroke(Color.gray.opacity(0.3), lineWidth: 1)
      )
    }
  }
}

#Preview {
  NavigationStack {
    SignInPage(model: SignInPageModel())
  }
  .onAppear {
    UINavigationBar.appearance().barStyle = .black
    UINavigationBar.appearance().tintColor = .white
    UINavigationBar.appearance().prefersLargeTitles = true
  }
}
