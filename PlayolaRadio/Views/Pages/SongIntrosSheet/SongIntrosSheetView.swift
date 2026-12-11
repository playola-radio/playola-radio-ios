//
//  SongIntrosSheetView.swift
//  PlayolaRadio
//

import PlayolaPlayer
import SDWebImageSwiftUI
import SwiftUI

struct SongIntrosSheetView: View {
  @Bindable var model: SongIntrosSheetModel
  @Environment(\.displayScale) private var displayScale

  var body: some View {
    VStack(spacing: 0) {
      header
        .padding(.top, 34)

      songCard
        .padding(.top, 20)

      content
        .frame(maxHeight: .infinity)

      recordNewIntroButton
        .padding(.top, 12)
        .padding(.bottom, 16)
    }
    .padding(.horizontal, 16)
    .background(Color.black.ignoresSafeArea())
    .presentationDragIndicator(.visible)
    .playolaAlert($model.presentedAlert)
    .task { await model.viewAppeared() }
    .onDisappear { Task { await model.viewDisappeared() } }
  }

  // MARK: - Header

  private var header: some View {
    ZStack {
      Text(model.navigationTitle)
        .font(.custom(FontNames.Inter_600_SemiBold, size: 17))
        .foregroundColor(.white)

      HStack {
        Button {
          model.closeButtonTapped()
        } label: {
          Image(systemName: "xmark")
            .font(.system(size: 16, weight: .medium))
            .foregroundColor(.white)
            .frame(width: 44, height: 44)
            .background(Color(hex: "#2C2C2C"))
            .clipShape(Circle())
        }
        .accessibilityLabel(model.closeButtonAccessibilityLabel)

        Spacer()
      }
    }
  }

  private var songCard: some View {
    HStack(spacing: 12) {
      songArtwork

      VStack(alignment: .leading, spacing: 2) {
        Text(model.songTitle)
          .font(.custom(FontNames.Inter_600_SemiBold, size: 17))
          .foregroundColor(.white)
          .lineLimit(1)
        Text(model.songArtist)
          .font(.custom(FontNames.Inter_400_Regular, size: 15))
          .foregroundColor(.playolaGray)
          .lineLimit(1)
      }

      Spacer(minLength: 0)
    }
    .padding(12)
    .background(Color(hex: "#1C1C1C"))
    .cornerRadius(12)
  }

  private var songArtwork: some View {
    WebImage(
      url: model.songImageUrl,
      context: RemoteArtwork.downsampleContext(CGSize(width: 56, height: 56), scale: displayScale)
    ) { image in
      image.resizable().scaledToFill()
    } placeholder: {
      ZStack {
        Color(hex: "#666666")
        Image(systemName: "music.note")
          .font(.system(size: 20))
          .foregroundColor(Color(hex: "#999999"))
      }
    }
    .frame(width: 56, height: 56)
    .clipShape(RoundedRectangle(cornerRadius: 6))
  }

  // MARK: - Content

  @ViewBuilder
  private var content: some View {
    if model.isLoading {
      ProgressView()
        .tint(.playolaGray)
        .controlSize(.large)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    } else if model.showsLoadError {
      loadErrorState
    } else if model.showsEmptyState {
      emptyState
    } else {
      introList
    }
  }

  private var introList: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        Text(model.introCountHeader)
          .font(.custom(FontNames.Inter_500_Medium, size: 13))
          .foregroundColor(.playolaGray)
          .padding(.top, 24)
          .padding(.bottom, 4)

        ForEach(model.intros) { intro in
          introRow(intro)
          Divider()
            .background(Color.white.opacity(0.07))
        }
      }
    }
    .scrollIndicators(.hidden)
  }

  private func introRow(_ intro: AudioBlock) -> some View {
    VStack(spacing: 0) {
      HStack(spacing: 12) {
        playButton(intro)

        VStack(alignment: .leading, spacing: 4) {
          Text(model.introTitle(for: intro))
            .font(.custom(FontNames.Inter_600_SemiBold, size: 15))
            .foregroundColor(.white)
          Text(model.durationText(for: intro))
            .font(.custom(FontNames.Inter_400_Regular, size: 13))
            .foregroundColor(.playolaGray)
            .monospacedDigit()
        }

        Spacer(minLength: 0)
      }

      if model.isActive(intro) {
        scrubber(intro)
          .padding(.top, 8)
      }
    }
    .padding(.vertical, 10)
    .contentShape(Rectangle())
  }

  private func playButton(_ intro: AudioBlock) -> some View {
    Button {
      Task { await model.playButtonTapped(intro) }
    } label: {
      ZStack {
        Circle()
          .fill(model.playButtonBackgroundColor(for: intro))
          .frame(width: 40, height: 40)

        ProgressView()
          .progressViewStyle(.circular)
          .tint(.white)
          .opacity(model.bufferingSpinnerOpacity(for: intro))

        Image(systemName: model.playButtonIcon(for: intro))
          .font(.system(size: 15, weight: .medium))
          .foregroundColor(.white)
          .opacity(model.playIconOpacity(for: intro))
      }
    }
    .disabled(!model.isPlayButtonEnabled(for: intro))
    .accessibilityLabel(model.playButtonAccessibilityLabel(for: intro))
  }

  private func scrubber(_ intro: AudioBlock) -> some View {
    HStack(spacing: 8) {
      Text(model.elapsedText(for: intro))
        .font(.custom(FontNames.Inter_400_Regular, size: 11))
        .foregroundColor(.playolaGray)
        .monospacedDigit()

      scrubberTrack(intro)

      Text(model.durationText(for: intro))
        .font(.custom(FontNames.Inter_400_Regular, size: 11))
        .foregroundColor(.playolaGray)
        .monospacedDigit()
    }
  }

  private func scrubberTrack(_ intro: AudioBlock) -> some View {
    GeometryReader { geometry in
      ZStack(alignment: .leading) {
        Capsule()
          .fill(Color(hex: "#5E5F5F"))
          .frame(height: 4)

        Capsule()
          .fill(Color.playolaRed)
          .frame(width: geometry.size.width * model.progress(for: intro), height: 4)

        Circle()
          .fill(Color.white)
          .frame(width: 10, height: 10)
          .overlay(Circle().stroke(Color.playolaRed, lineWidth: 2))
          .offset(x: geometry.size.width * model.progress(for: intro) - 5)
      }
      .frame(maxHeight: .infinity, alignment: .center)
      .contentShape(Rectangle())
      .gesture(
        DragGesture(minimumDistance: 0)
          .onChanged { value in
            Task {
              await model.scrubberDragged(
                intro, locationX: value.location.x, trackWidth: geometry.size.width)
            }
          }
      )
      .accessibilityElement()
      .accessibilityLabel(model.scrubberAccessibilityLabel(for: intro))
      .accessibilityValue(model.scrubberAccessibilityValue(for: intro))
      .accessibilityAdjustableAction { direction in
        Task { await model.scrubberAdjusted(intro, increment: direction == .increment) }
      }
    }
    .frame(height: 16)
  }

  private var loadErrorState: some View {
    VStack(spacing: 12) {
      Image(systemName: "exclamationmark.circle")
        .font(.system(size: 26))
        .foregroundColor(.playolaGray)

      Text(model.loadErrorMessage)
        .font(.custom(FontNames.Inter_600_SemiBold, size: 16))
        .foregroundColor(.white)

      Button {
        Task { await model.retryButtonTapped() }
      } label: {
        HStack(spacing: 8) {
          Image(systemName: "arrow.clockwise")
            .font(.system(size: 13, weight: .semibold))
          Text(model.retryButtonLabel)
            .font(.custom(FontNames.Inter_600_SemiBold, size: 15))
        }
        .foregroundColor(.playolaRed)
        .padding(.horizontal, 24)
        .frame(height: 38)
        .overlay(Capsule().stroke(Color.playolaRed, lineWidth: 1.5))
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private var emptyState: some View {
    VStack(spacing: 8) {
      Image(systemName: "mic")
        .font(.system(size: 26))
        .foregroundColor(.playolaGray)
        .padding(.bottom, 4)

      Text(model.emptyStateTitle)
        .font(.custom(FontNames.Inter_600_SemiBold, size: 16))
        .foregroundColor(.white)

      Text(model.emptyStateMessage)
        .font(.custom(FontNames.Inter_400_Regular, size: 13))
        .foregroundColor(.playolaGray)
        .multilineTextAlignment(.center)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private var recordNewIntroButton: some View {
    Button {
      Task { await model.recordNewIntroButtonTapped() }
    } label: {
      HStack(spacing: 10) {
        Image(systemName: "mic")
          .font(.system(size: 17, weight: .medium))
        Text(model.recordNewIntroButtonLabel)
          .font(.custom(FontNames.Inter_600_SemiBold, size: 17))
      }
      .foregroundColor(.white)
      .frame(maxWidth: .infinity)
      .frame(height: 50)
      .background(Capsule().fill(Color.playolaRed))
    }
  }
}

#Preview {
  Color.black
    .sheet(isPresented: .constant(true)) {
      SongIntrosSheetView(
        model: SongIntrosSheetModel(
          stationId: "preview-station",
          song: LibrarySong.mockWith(
            id: "preview-song", title: "Cheat On Your Man", artist: "Bri Bagwell",
            imageUrl: nil)
        )
      )
    }
}
