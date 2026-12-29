//
//  MusicCategoryDetailPageView.swift
//  PlayolaRadio
//

import PlayolaPlayer
import PostHog
import SwiftUI

struct MusicCategoryDetailPageView: View {
  @Bindable var model: MusicCategoryDetailPageModel

  var body: some View {
    ScrollViewReader { proxy in
      ScrollView {
        LazyVStack(spacing: 0) {
          sortControls
          songList
          emptyState
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
      }
      .background(Color.black)
      .overlay(alignment: .trailing) {
        SectionIndexView(
          letters: model.availableSectionLetters,
          onSelectLetter: { letter in
            withAnimation {
              proxy.scrollTo(model.scrollTargetId(forLetter: letter), anchor: .top)
            }
          }
        )
        .padding(.trailing, 4)
      }
      .navigationTitle(model.navigationTitle)
      .navigationBarTitleDisplayMode(.inline)
      .safeAreaInset(edge: .bottom) { searchBar }
      .playolaAlert($model.presentedAlert)
      .task { await model.viewAppeared() }
      .onDisappear { Task { await model.viewDisappeared() } }
    }
  }

  private var searchBar: some View {
    HStack(spacing: 8) {
      Image(systemName: "magnifyingglass")
        .font(.system(size: 16))
        .foregroundColor(.playolaGray)

      TextField(model.searchPrompt, text: $model.searchText)
        .postHogMask()
        .font(.custom(FontNames.Inter_400_Regular, size: 16))
        .foregroundColor(.white)
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)

      Button {
        model.clearSearchTapped()
      } label: {
        Image(systemName: "xmark.circle.fill")
          .font(.system(size: 16))
          .foregroundColor(.playolaGray)
      }
      .opacity(model.clearButtonOpacity)
      .disabled(!model.isSearching)
      .accessibilityHidden(!model.isSearching)
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 10)
    .background(Color(hex: "#333333"))
    .clipShape(.rect(cornerRadius: 8))
    .padding(.horizontal, 16)
    .padding(.vertical, 12)
    .background(Color.black)
  }

  private var sortControls: some View {
    HStack {
      Text(model.sortLabel)
        .font(.custom(FontNames.Inter_600_SemiBold, size: 11))
        .foregroundColor(.playolaGray)

      Spacer()

      HStack(spacing: 0) {
        ForEach(model.sortModes, id: \.self) { mode in
          Button {
            model.sortModeTapped(mode)
          } label: {
            Text(model.sortSegmentTitle(for: mode))
              .font(.custom(FontNames.Inter_600_SemiBold, size: 12))
              .foregroundColor(model.sortSegmentTextColor(for: mode))
              .padding(.horizontal, 16)
              .padding(.vertical, 6)
              .background(model.sortSegmentBackgroundColor(for: mode))
              .cornerRadius(6)
          }
          .buttonStyle(.plain)
          .accessibilityAddTraits(model.sortSegmentAccessibilityTraits(for: mode))
        }
      }
      .padding(3)
      .background(Color(hex: "#1A1A1A"))
      .cornerRadius(8)
    }
    .padding(.vertical, 8)
  }

  private var songList: some View {
    ForEach(model.displayedSongs, id: \.id) { block in
      VStack(spacing: 0) {
        MusicCategorySongRow(model: model, block: block)
        Divider()
          .background(Color.white.opacity(0.07))
      }
      .padding(.trailing, 28)
      .id(block.id)
    }
  }

  private var emptyState: some View {
    VStack(spacing: 8) {
      Image(systemName: model.emptyStateSystemImage)
        .font(.system(size: 32))
        .foregroundColor(.playolaGray)
      Text(model.emptyStateMessage)
        .font(.custom(FontNames.Inter_400_Regular, size: 14))
        .foregroundColor(.playolaGray)
    }
    .frame(maxWidth: .infinity)
    .padding(.top, 60)
    .opacity(model.emptyStateOpacity)
    .accessibilityHidden(model.emptyStateAccessibilityHidden)
  }
}

private struct MusicCategorySongRow: View {
  let model: MusicCategoryDetailPageModel
  let block: AudioBlock

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 12) {
        playButton

        VStack(alignment: .leading, spacing: 4) {
          Text(model.songTitle(for: block))
            .font(.custom(FontNames.Inter_600_SemiBold, size: 15))
            .foregroundColor(.white)
          Text(model.songSubtitle(for: block))
            .font(.custom(FontNames.Inter_400_Regular, size: 12))
            .foregroundColor(.playolaGray)
        }

        Spacer()

        Text(model.durationText(for: block))
          .font(.custom(FontNames.Inter_400_Regular, size: 12))
          .foregroundColor(Color(hex: "#999999"))
          .monospacedDigit()
          .opacity(model.trailingDurationOpacity(for: block))

        introsButton
      }

      scrubber
        .frame(height: model.scrubberAreaHeight(for: block))
        .opacity(model.scrubberOpacity(for: block))
        .clipped()
        .accessibilityHidden(model.scrubberAccessibilityHidden(for: block))
    }
    .padding(.vertical, 12)
    .contentShape(Rectangle())
  }

  private var playButton: some View {
    Button {
      Task { await model.playButtonTapped(block) }
    } label: {
      ZStack {
        Circle()
          .fill(model.playButtonBackgroundColor(for: block))
          .frame(width: 44, height: 44)

        ProgressView()
          .progressViewStyle(.circular)
          .tint(.white)
          .opacity(model.bufferingSpinnerOpacity(for: block))

        Image(systemName: model.playButtonIcon(for: block))
          .font(.system(size: 15))
          .foregroundColor(.white)
          .opacity(model.playIconOpacity(for: block))
      }
    }
    .disabled(!model.isPlayButtonEnabled(for: block))
    .accessibilityLabel(model.playButtonAccessibilityLabel(for: block))
  }

  private var introsButton: some View {
    Button {
      Task { await model.introsButtonTapped(block) }
    } label: {
      HStack(spacing: 5) {
        Image(systemName: "mic")
          .font(.system(size: 13))
        Text(model.introsButtonLabel)
          .font(.custom(FontNames.Inter_600_SemiBold, size: 12))
      }
      .foregroundColor(.white)
      .frame(width: 78, height: 32)
      .background(Capsule().fill(Color(hex: "#444444")))
      .overlay(alignment: .topTrailing) {
        IntroCountBadge(text: model.introCountBadgeText(for: block))
          .offset(x: 4, y: -4)
          .opacity(model.introCountBadgeOpacity(for: block))
          .accessibilityHidden(true)
      }
      .padding(.trailing, 4)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(model.introsButtonAccessibilityLabel(for: block))
  }

  private var scrubber: some View {
    HStack(spacing: 8) {
      Text(model.elapsedText(for: block))
        .font(.custom(FontNames.Inter_400_Regular, size: 11))
        .foregroundColor(Color(hex: "#999999"))
        .monospacedDigit()

      scrubberTrack

      Text(model.durationText(for: block))
        .font(.custom(FontNames.Inter_400_Regular, size: 11))
        .foregroundColor(Color(hex: "#999999"))
        .monospacedDigit()
    }
    .frame(maxHeight: .infinity, alignment: .bottom)
  }

  private var scrubberTrack: some View {
    GeometryReader { geometry in
      ZStack(alignment: .leading) {
        Capsule()
          .fill(Color(hex: "#5E5F5F"))
          .frame(height: 4)

        Capsule()
          .fill(Color.playolaRed)
          .frame(width: geometry.size.width * model.progress(for: block), height: 4)

        Circle()
          .fill(Color.white)
          .frame(width: 10, height: 10)
          .offset(x: geometry.size.width * model.progress(for: block) - 5)
      }
      .frame(maxHeight: .infinity, alignment: .center)
      .contentShape(Rectangle())
      .gesture(
        DragGesture(minimumDistance: 0)
          .onChanged { value in
            Task {
              await model.scrubberDragged(
                block, locationX: value.location.x, trackWidth: geometry.size.width)
            }
          }
      )
      .accessibilityElement()
      .accessibilityLabel(model.scrubberAccessibilityLabel(for: block))
      .accessibilityValue(model.scrubberAccessibilityValue(for: block))
      .accessibilityAdjustableAction { direction in
        Task { await model.scrubberAdjusted(block, increment: direction == .increment) }
      }
    }
    .frame(height: 16)
  }
}

private struct IntroCountBadge: View {
  let text: String

  var body: some View {
    Text(text)
      .font(.custom(FontNames.Inter_700_Bold, size: 10))
      .foregroundColor(.white)
      .lineLimit(1)
      .padding(.horizontal, 4)
      .frame(minWidth: 16, minHeight: 16)
      .background(Capsule().fill(Color.playolaRed))
      .fixedSize()
  }
}

#Preview {
  NavigationStack {
    MusicCategoryDetailPageView(
      model: MusicCategoryDetailPageModel(
        stationId: "preview-station",
        title: "All Songs",
        songs: [
          .mockWith(id: "1", title: "Back Down Home", artist: "Bri Bagwell", durationMS: 222_000),
          .mockWith(
            id: "2", title: "Cheat On Your Man", artist: "Bri Bagwell", durationMS: 198_000),
          .mockWith(id: "3", title: "Hard Times", artist: "Charley Crockett", durationMS: 211_000),
          .mockWith(id: "4", title: "My Boots", artist: "Bri Bagwell", durationMS: 202_000),
        ]
      )
    )
  }
  .preferredColorScheme(.dark)
}
