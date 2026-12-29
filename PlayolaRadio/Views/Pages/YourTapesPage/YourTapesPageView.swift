import PostHog
import SDWebImageSwiftUI
import SwiftUI

struct YourTapesPageView: View {
  let model: YourTapesPageModel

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
        Spacer()
      }
      .padding(.horizontal, 20)
      .padding(.top, 20)
      .padding(.bottom, 24)

      ScrollView {
        LazyVStack(spacing: 4) {
          ForEach(model.rows) { row in
            Button {
              model.tapeRowTapped(row.tape)
            } label: {
              TapeRow(row: row)
            }
            .buttonStyle(.plain)
          }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 24)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color.black)
    .navigationBarHidden(true)
  }
}

private struct TapeRow: View {
  let row: YourTapesPageModel.Row

  var body: some View {
    HStack(spacing: 12) {
      WebImage(url: row.tape.posterUrl) { image in
        image.resizable().scaledToFill()
      } placeholder: {
        Color(hex: "#696969")
      }
      .frame(width: 46, height: 82)
      .clipShape(RoundedRectangle(cornerRadius: 7))
      // The poster shows the listener's name and question.
      .postHogMask()
      .overlay {
        Image(systemName: "play")
          .font(.system(size: 11, weight: .semibold))
          .foregroundColor(.white)
          .frame(width: 24, height: 24)
          .background(Color.black.opacity(0.6), in: Circle())
      }

      VStack(alignment: .leading, spacing: 4) {
        Text(row.title)
          .font(.custom(FontNames.Inter_600_SemiBold, size: 15))
          .foregroundColor(.white)
        Text(row.subtitle)
          .font(.custom(FontNames.Inter_400_Regular, size: 12))
          .foregroundColor(Color(hex: "#A5A5A5"))
      }
      Spacer(minLength: 0)
      Text(verbatim: "›")
        .font(.custom(FontNames.Inter_400_Regular, size: 22))
        .foregroundColor(Color(hex: "#B6B6B6"))
        .accessibilityHidden(true)
    }
    .frame(height: 96)
    .contentShape(Rectangle())
  }
}

#Preview {
  NavigationStack {
    YourTapesPageView(model: YourTapesPageModel(tapes: [.mockWith()]))
  }
  .preferredColorScheme(.dark)
}
