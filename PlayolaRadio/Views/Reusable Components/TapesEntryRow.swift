import PostHog
import SDWebImageSwiftUI
import SwiftUI

struct TapesEntryRow: View {
  let isVisible: Bool
  let title: String
  let subtitle: String
  let posterUrl: URL?
  let onTap: () -> Void

  var body: some View {
    if isVisible {
      Button(action: onTap) {
        HStack(spacing: 0) {
          WebImage(url: posterUrl) { image in
            image.resizable().scaledToFill()
          } placeholder: {
            Color(hex: "#696969")
          }
          .frame(width: 36, height: 62)
          .clipShape(RoundedRectangle(cornerRadius: 6))
          // The poster shows the listener's name and question.
          .postHogMask()

          VStack(alignment: .leading, spacing: 5) {
            Text(title)
              .font(.custom(FontNames.Inter_600_SemiBold, size: 18))
              .foregroundColor(.white)
            Text(subtitle)
              .font(.custom(FontNames.Inter_400_Regular, size: 14))
              .foregroundColor(Color(hex: "#C7C7C7"))
              .lineLimit(1)
              .minimumScaleFactor(0.75)
          }
          .padding(.leading, 14)
          Spacer(minLength: 8)
          Image(systemName: "chevron.right")
            .font(.system(size: 16, weight: .semibold))
            .foregroundColor(Color(hex: "#C7C7C7"))
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(hex: "#242424"), in: RoundedRectangle(cornerRadius: 16))
      }
      .buttonStyle(.plain)
      .padding(.horizontal, 20)
    }
  }
}
