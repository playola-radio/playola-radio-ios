//
//  FeedbackSheetView.swift
//  PlayolaRadio
//

import PostHog
import SwiftUI

struct FeedbackSheetView: View {
  @Bindable var model: FeedbackSheetModel
  @FocusState private var isTextFieldFocused: Bool

  var body: some View {
    NavigationStack {
      ZStack {
        Color.black.ignoresSafeArea()

        VStack(spacing: 20) {
          Text(model.title)
            .font(.custom(FontNames.Inter_400_Regular, size: 14))
            .foregroundColor(.playolaGray)
            .multilineTextAlignment(.center)
            .padding(.horizontal)

          ZStack(alignment: .topLeading) {
            if model.message.isEmpty && !model.placeholderText.isEmpty {
              Text(model.placeholderText)
                .font(.custom(FontNames.Inter_400_Regular, size: 16))
                .foregroundColor(Color(hex: "#666666"))
                .padding(.horizontal, 12)
                .padding(.vertical, 12)
            }

            TextEditor(text: $model.message)
              .postHogMask()
              .font(.custom(FontNames.Inter_400_Regular, size: 16))
              .foregroundColor(.white)
              .scrollContentBackground(.hidden)
              .padding(8)
              .focused($isTextFieldFocused)
          }
          .frame(height: 150)
          .background(Color(hex: "#1A1A1A"))
          .cornerRadius(8)
          .overlay(
            RoundedRectangle(cornerRadius: 8)
              .stroke(Color(hex: "#333333"), lineWidth: 1)
          )
          .padding(.horizontal)

          Spacer()

          Button {
            Task {
              await model.sendButtonTapped()
            }
          } label: {
            if model.isSending {
              ProgressView()
                .tint(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
            } else {
              Text(model.sendButtonText)
                .font(.custom(FontNames.Inter_600_SemiBold, size: 16))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
            }
          }
          .background(model.canSend ? Color.playolaRed : Color(hex: "#666666"))
          .cornerRadius(8)
          .disabled(!model.canSend)
          .padding(.horizontal)
          .padding(.bottom)
        }
        .padding(.top, 20)
      }
      .navigationTitle(model.navigationTitle)
      .navigationBarTitleDisplayMode(.inline)
      .toolbarBackground(.visible, for: .navigationBar)
      .toolbarBackground(Color.black, for: .navigationBar)
      .toolbarColorScheme(.dark, for: .navigationBar)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(model.cancelButtonText) {
            model.cancelButtonTapped()
          }
          .foregroundColor(.white)
        }
      }
    }
    .presentationDetents([.medium])
    .onAppear {
      isTextFieldFocused = true
    }
    .playolaAlert($model.presentedAlert)
  }
}
