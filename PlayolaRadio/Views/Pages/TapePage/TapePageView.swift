import AVKit
import SwiftUI

struct TapePageView: View {
  @Bindable var model: TapePageModel

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 18) {
        Button(
          action: { model.backButtonTapped() },
          label: {
            Image(systemName: "chevron.left")
              .font(.system(size: 22, weight: .semibold))
              .foregroundColor(.white)
          }
        )
        .accessibilityLabel(model.backButtonLabel)
        Text(model.navigationTitle)
          .font(.custom(FontNames.SpaceGrotesk_700_Bold, size: 32))
          .foregroundColor(.white)
          .lineLimit(1)
          .minimumScaleFactor(0.6)
        Spacer()
      }
      .padding(.horizontal, 20)
      .padding(.top, 20)
      .padding(.bottom, 24)

      VStack(spacing: 18) {
        VideoPlayer(player: model.player)
          .aspectRatio(9.0 / 16.0, contentMode: .fit)
          .frame(maxWidth: 276)
          .clipShape(RoundedRectangle(cornerRadius: 18))
          .shadow(color: Color(hex: "#EF6962").opacity(0.33), radius: 20)

        Text(model.metaText)
          .font(.custom(FontNames.Inter_400_Regular, size: 13))
          .foregroundColor(Color(hex: "#A5A5A5"))
          .multilineTextAlignment(.center)

        shareButton
      }
      .padding(.horizontal, 20)
      .padding(.bottom, 20)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .background(Color.black)
    .navigationBarHidden(true)
    .task { await model.viewAppeared() }
    .onDisappear { model.viewDisappeared() }
    .playolaAlert($model.presentedAlert)
  }

  private var shareButton: some View {
    Button {
      Task { await model.shareButtonTapped() }
    } label: {
      HStack(spacing: 12) {
        ZStack {
          Image(systemName: "square.and.arrow.up")
            .font(.system(size: 17, weight: .medium))
            .opacity(model.shareIconOpacity)
          ProgressView()
            .tint(.white)
            .opacity(model.spinnerOpacity)
        }
        Text(model.shareButtonTitle)
          .font(.custom(FontNames.Inter_600_SemiBold, size: 17))
      }
      .foregroundColor(.white)
      .frame(maxWidth: .infinity)
      .frame(height: 56)
      .background(
        Color(hex: "#EF6962").opacity(model.shareButtonOpacity),
        in: RoundedRectangle(cornerRadius: 12)
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(ShareTapeButtonStyle())
    .disabled(model.isShareButtonDisabled)
  }
}

private struct ShareTapeButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
  }
}

#Preview {
  NavigationStack {
    TapePageView(model: TapePageModel(tape: .mockWith()))
  }
  .preferredColorScheme(.dark)
}
