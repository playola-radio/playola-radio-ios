//
//  EditProfilePage.swift
//  PlayolaRadio
//
//  Created by Brian D Keane on 7/31/25.
//

import PostHog
import SwiftUI

struct EditProfilePageView: View {
  @Bindable var model: EditProfilePageModel
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    VStack(spacing: 0) {
      // Form Content
      VStack(spacing: 16) {
        // First Name Section
        VStack(alignment: .leading) {
          Text(model.firstNameLabel)
            .font(.custom(FontNames.Inter_500_Medium, size: 16))
            .foregroundColor(.white)

          TextField("", text: $model.firstName)
            .postHogMask()
            .textFieldStyle(PlainTextFieldStyle())
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
            .background(Color(hex: "#333333"))
            .cornerRadius(8)
            .foregroundColor(.white)
            .font(.custom(FontNames.Inter_500_Medium, size: 16))
        }

        // Last Name Section
        VStack(alignment: .leading) {
          Text(model.lastNameLabel)
            .font(.custom(FontNames.Inter_500_Medium, size: 16))
            .foregroundColor(.white)

          TextField("", text: $model.lastName)
            .postHogMask()
            .textFieldStyle(PlainTextFieldStyle())
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
            .background(Color(hex: "#333333"))
            .cornerRadius(8)
            .foregroundColor(.white)
            .font(.custom(FontNames.Inter_500_Medium, size: 16))
        }

        // Email Section
        VStack(alignment: .leading) {
          Text(model.emailLabel)
            .font(.custom(FontNames.Inter_500_Medium, size: 16))
            .foregroundColor(.white)

          TextField("", text: $model.email)
            .postHogMask()
            .textFieldStyle(PlainTextFieldStyle())
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
            .background(Color(hex: "#333333"))
            .cornerRadius(8)
            .foregroundColor(Color(red: 0.6, green: 0.6, blue: 0.6))
            .font(.custom(FontNames.Inter_500_Medium, size: 16))
            .disabled(true)

          Text(model.emailHelpText)
            .font(.custom(FontNames.Inter_400_Regular, size: 12))
            .foregroundColor(Color(hex: "#BABABA"))
            .padding(.top, 4)
        }

        // Save Button
        Button(
          action: {
            Task { await model.saveButtonTapped() }
          },
          label: {
            Text(model.saveButtonTitle)
              .font(.custom(FontNames.Inter_500_Medium, size: 16))
              .foregroundColor(.white)
              .frame(maxWidth: .infinity)
              .padding(.vertical, 16)
              .background(Color(red: 0.9, green: 0.4, blue: 0.4))
              .cornerRadius(6)
          }
        )
        .disabled(!model.isSaveButtonEnabled)
        .opacity(model.isSaveButtonEnabled ? 1.0 : 0.4)  // dim when disabled
        .padding(.top, 16)

        Spacer()

      }
      .padding(.horizontal, 20)
      .padding(.top, 24)
    }
    .background(Color.black)
    .navigationTitle(model.navigationTitle)
    .navigationBarTitleDisplayMode(.inline)
    .navigationBarBackButtonHidden(true)
    .toolbar {
      ToolbarItem(placement: .navigationBarLeading) {
        Button(
          action: {
            dismiss()
          },
          label: {
            Image(systemName: "chevron.left")
              .foregroundColor(.white)
              .font(.title2)
          }
        )
        .accessibilityLabel(model.backButtonAccessibilityLabel)
      }
    }
    .onAppear {
      // Configure navigation bar appearance
      let appearance = UINavigationBarAppearance()
      appearance.configureWithOpaqueBackground()
      appearance.backgroundColor = UIColor.black
      appearance.titleTextAttributes = [
        .foregroundColor: UIColor.white,
        .font: UIFont.systemFont(ofSize: 18, weight: .medium),
      ]

      UINavigationBar.appearance().standardAppearance = appearance
      UINavigationBar.appearance().scrollEdgeAppearance = appearance
      UINavigationBar.appearance().compactAppearance = appearance

      model.viewAppeared()
    }
    .playolaAlert($model.presentedAlert)
  }
}

// MARK: - Preview
struct EditContactPageView_Previews: PreviewProvider {
  static var previews: some View {
    NavigationStack {
      EditProfilePageView(model: EditProfilePageModel())
    }
  }
}
