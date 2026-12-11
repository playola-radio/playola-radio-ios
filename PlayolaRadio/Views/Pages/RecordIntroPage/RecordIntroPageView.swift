//
//  RecordIntroPageView.swift
//  PlayolaRadio
//

import SDWebImageSwiftUI
import SwiftUI

struct RecordIntroPageView: View {
  @Environment(\.displayScale) private var displayScale
  @Bindable var model: RecordIntroPageModel

  var body: some View {
    ZStack {
      Color.black
        .edgesIgnoringSafeArea(.all)

      VStack(spacing: 0) {
        customNavigationBar
          .padding(.horizontal, 20)

        songInfoHeader
          .padding(.top, 16)
          .padding(.horizontal, 20)

        if model.shouldShowInstructions {
          instructionsSection
            .padding(.top, 16)
            .padding(.horizontal, 20)
        }

        waveformSection
          .frame(height: 120)
          .padding(.top, 20)
          .padding(.horizontal, 20)

        if model.isReviewActive {
          playbackRow
            .padding(.top, 12)
            .padding(.horizontal, 20)

          Text(model.trimHint)
            .font(.custom(FontNames.Inter_400_Regular, size: 14))
            .foregroundColor(.playolaGray)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 16)
            .padding(.horizontal, 20)
        }

        Spacer()

        if model.shouldShowMainButton {
          statusSection

          mainButtonSection
            .padding(.top, 24)

          buttonLabelSection
            .frame(height: 44)
            .padding(.top, 8)
        } else {
          uploadSection
            .padding(.horizontal, 20)
        }

        Spacer()

        bottomSection
      }
    }
    .background(Color.black.ignoresSafeArea())
    .navigationBarHidden(true)
    .flipToRecordOverlay(model.flipToRecord)
    .playolaAlert($model.presentedAlert)
    .task {
      await model.viewAppeared()
    }
    .onDisappear {
      Task { await model.viewDisappeared() }
    }
  }

  // MARK: - Custom Navigation Bar

  private var customNavigationBar: some View {
    ZStack {
      Text(model.navigationTitle)
        .font(.custom(FontNames.Inter_600_SemiBold, size: 17))
        .foregroundColor(.white)

      HStack {
        Spacer()
        if model.shouldShowDoneButton {
          Button {
            model.onDoneTapped()
          } label: {
            Text(model.doneButtonLabel)
              .font(.custom(FontNames.Inter_600_SemiBold, size: 14))
              .foregroundColor(.white)
              .padding(.horizontal, 16)
              .padding(.vertical, 8)
              .background(Color(hex: "#333333"))
              .clipShape(Capsule())
          }
        }
      }
    }
    .frame(height: 44)
  }

  // MARK: - Song Info Header

  private var songInfoHeader: some View {
    HStack(spacing: 12) {
      if let imageUrl = model.songImageUrl {
        WebImage(
          url: imageUrl,
          context: RemoteArtwork.downsampleContext(
            CGSize(width: 56, height: 56), scale: displayScale)
        )
        .resizable()
        .scaledToFill()
        .frame(width: 56, height: 56)
        .cornerRadius(6)
        .clipped()
      } else {
        RoundedRectangle(cornerRadius: 6)
          .fill(Color(hex: "#666666"))
          .frame(width: 56, height: 56)
          .overlay(
            Image(systemName: "music.note")
              .foregroundColor(Color(hex: "#999999"))
          )
      }

      VStack(alignment: .leading, spacing: 4) {
        Text(model.songTitle)
          .font(.custom(FontNames.Inter_600_SemiBold, size: 16))
          .foregroundColor(.white)
          .lineLimit(1)

        Text(model.songArtist)
          .font(.custom(FontNames.Inter_400_Regular, size: 14))
          .foregroundColor(.playolaGray)
          .lineLimit(1)
      }

      Spacer()
    }
    .padding(12)
    .background(Color(hex: "#1A1A1A"))
    .cornerRadius(10)
  }

  // MARK: - Instructions Section

  private var instructionsSection: some View {
    VStack(alignment: .leading, spacing: 8) {
      ForEach(Array(model.instructionItems.enumerated()), id: \.offset) { index, instruction in
        HStack(alignment: .top, spacing: 8) {
          Text("\(index + 1).")
            .font(.custom(FontNames.Inter_600_SemiBold, size: 14))
            .foregroundColor(.playolaGray)
            .frame(width: 20, alignment: .trailing)

          Text(instruction)
            .font(.custom(FontNames.Inter_400_Regular, size: 14))
            .foregroundColor(.playolaGray)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
    }
  }

  // MARK: - Waveform Section

  @ViewBuilder
  private var waveformSection: some View {
    switch model.recordingPhase {
    case .idle:
      RoundedRectangle(cornerRadius: 8)
        .fill(Color(hex: "#1A1A1A"))
        .overlay(
          Text(model.idleWaveformPlaceholder)
            .font(.custom(FontNames.Inter_400_Regular, size: 14))
            .foregroundColor(Color(hex: "#4A4A4A"))
        )
    case .recording:
      LiveWaveformView(samples: model.waveformSamples)
    case .review:
      TrimWaveformView(
        bars: model.bars,
        barsInSelection: model.barsInSelection,
        trimStartFraction: model.trimStartFraction,
        trimEndFraction: model.trimEndFraction,
        isInteractive: model.isReviewActive,
        onDragChanged: { start, current in
          Task { await model.trimDragChanged(startFraction: start, currentFraction: current) }
        },
        onDragEnded: { model.trimDragEnded() },
        leadingHandleAccessibility: .init(
          label: model.leadingHandleAccessibilityLabel,
          value: model.leadingHandleAccessibilityValue,
          onIncrement: { Task { await model.leadingHandleIncremented() } },
          onDecrement: { Task { await model.leadingHandleDecremented() } }
        ),
        trailingHandleAccessibility: .init(
          label: model.trailingHandleAccessibilityLabel,
          value: model.trailingHandleAccessibilityValue,
          onIncrement: { Task { await model.trailingHandleIncremented() } },
          onDecrement: { Task { await model.trailingHandleDecremented() } }
        )
      )
    }
  }

  // MARK: - Status Section

  @ViewBuilder
  private var statusSection: some View {
    switch model.recordingPhase {
    case .idle:
      Color.clear.frame(height: 60)
    case .recording:
      VStack(spacing: 8) {
        HStack(spacing: 8) {
          Circle()
            .fill(Color.playolaRed)
            .frame(width: 10, height: 10)
          Text(model.recordingStatusLabel)
            .font(.custom(FontNames.Inter_600_SemiBold, size: 14))
            .foregroundColor(.playolaRed)
        }
        Text(model.displayTime)
          .font(.custom(FontNames.Inter_400_Regular, size: 32))
          .foregroundColor(.white)
          .monospacedDigit()
      }
      .frame(height: 60)
    case .review:
      Color.clear.frame(height: 60)
    }
  }

  // MARK: - Main Button Section

  @ViewBuilder
  private var mainButtonSection: some View {
    switch model.recordingPhase {
    case .idle:
      Button {
        Task { await model.onRecordTapped() }
      } label: {
        ZStack {
          Circle()
            .fill(Color.playolaRed)
            .frame(width: 100, height: 100)
          Image(systemName: "mic")
            .font(.system(size: 40))
            .foregroundColor(.white)
        }
      }
    case .recording:
      Button {
        Task { await model.onStopTapped() }
      } label: {
        ZStack {
          Circle()
            .fill(Color.playolaRed)
            .frame(width: 100, height: 100)
          RoundedRectangle(cornerRadius: 6)
            .fill(Color.white)
            .frame(width: 32, height: 32)
        }
      }
    case .review:
      Button {
        Task { await model.onReRecordTapped() }
      } label: {
        ZStack {
          Circle()
            .fill(Color.playolaRed)
            .frame(width: 100, height: 100)
          Image(systemName: "mic")
            .font(.system(size: 40))
            .foregroundColor(.white)
        }
      }
    }
  }

  // MARK: - Button Label Section

  @ViewBuilder
  private var buttonLabelSection: some View {
    switch model.recordingPhase {
    case .idle:
      Text(model.tapToRecordLabel)
        .font(.custom(FontNames.Inter_400_Regular, size: 16))
        .foregroundColor(.playolaGray)
    case .recording:
      Text(model.tapToStopLabel)
        .font(.custom(FontNames.Inter_400_Regular, size: 16))
        .foregroundColor(.playolaGray)
    case .review:
      Text(model.tryAgainLabel)
        .font(.custom(FontNames.Inter_400_Regular, size: 16))
        .foregroundColor(.playolaGray)
    }
  }

  // MARK: - Playback Row

  private var playbackRow: some View {
    HStack(spacing: 12) {
      Button {
        Task { await model.onPlayPauseTapped() }
      } label: {
        Image(systemName: model.playPauseIconName)
          .font(.system(size: 16, weight: .semibold))
          .foregroundColor(.white)
          .frame(width: 40, height: 40)
          .background(Circle().fill(Color(hex: "#3A3A3A")))
      }

      Text(model.playbackElapsedLabel)
        .font(.custom(FontNames.Inter_400_Regular, size: 12))
        .foregroundColor(.playolaGray)
        .monospacedDigit()

      GeometryReader { geometry in
        ZStack(alignment: .leading) {
          Capsule()
            .fill(Color(hex: "#4A4A4A"))
            .frame(height: 4)

          Capsule()
            .fill(Color.playolaRed)
            .frame(width: geometry.size.width * model.playbackProgress, height: 4)

          Circle()
            .fill(Color.white)
            .frame(width: 12, height: 12)
            .offset(x: geometry.size.width * model.playbackProgress - 6)
        }
        .frame(height: geometry.size.height)
        .contentShape(Rectangle())
        .gesture(
          DragGesture(minimumDistance: 0)
            .onChanged { value in
              let fraction = value.location.x / max(geometry.size.width, 1)
              Task { await model.scrubberDragged(toFraction: fraction) }
            }
        )
      }
      .frame(height: 24)

      Text(model.playbackTotalLabel)
        .font(.custom(FontNames.Inter_400_Regular, size: 12))
        .foregroundColor(.playolaGray)
        .monospacedDigit()
    }
  }

  // MARK: - Bottom Section

  @ViewBuilder
  private var bottomSection: some View {
    if model.isReviewActive {
      HStack(spacing: 12) {
        Button {
          Task { await model.onDiscardTapped() }
        } label: {
          Text(model.discardButtonLabel)
            .font(.custom(FontNames.Inter_600_SemiBold, size: 16))
            .foregroundColor(.playolaRed)
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .overlay(
              RoundedRectangle(cornerRadius: 24)
                .stroke(Color.playolaRed, lineWidth: 2)
            )
        }

        Button {
          Task { await model.onAcceptRecordingTapped() }
        } label: {
          Text(model.useRecordingButtonLabel)
            .font(.custom(FontNames.Inter_600_SemiBold, size: 16))
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .background(Color.playolaRed)
            .cornerRadius(24)
        }
      }
      .padding(.horizontal, 20)
      .padding(.bottom, 32)
      .transition(.move(edge: .bottom).combined(with: .opacity))
    }
  }

  // MARK: - Upload Section

  private var uploadSection: some View {
    VStack(spacing: 16) {
      if let progress = model.uploadProgress {
        ProgressView(value: progress)
          .tint(.playolaRed)
      }

      if model.shouldShowUploadSpinner {
        ProgressView()
          .tint(.playolaRed)
          .controlSize(.large)
      }

      if model.isUploadComplete {
        Image(systemName: "checkmark.circle")
          .font(.system(size: 40))
          .foregroundColor(.success)
      }

      VStack(spacing: 8) {
        Text(model.uploadStatusLabel)
          .font(.custom(FontNames.Inter_600_SemiBold, size: 16))
          .foregroundColor(.white)

        if model.isUploadComplete {
          Text(model.uploadSuccessSubtitle)
            .font(.custom(FontNames.Inter_400_Regular, size: 14))
            .foregroundColor(.playolaGray)
            .multilineTextAlignment(.center)
        }
      }
    }
  }
}

#Preview("Review") {
  NavigationStack {
    RecordIntroPageView(model: makeReviewPreviewModel())
  }
  .preferredColorScheme(.dark)
}

@MainActor
private func makeReviewPreviewModel() -> RecordIntroPageModel {
  let model = RecordIntroPageModel(
    songTitle: "Cheat On Your Man",
    songArtist: "Bri Bagwell",
    songImageUrl: nil,
    stationId: "preview-station",
    audioBlockId: "preview-song"
  )
  model.recordingPhase = .review
  model.recordingDuration = 9
  model.trimStart = 0.9
  model.trimEnd = 8
  model.playbackPosition = 3
  model.bars = (0..<60).map { Float(0.35 + 0.65 * abs(sin(Double($0) * 0.9))) }
  return model
}

#Preview("Idle") {
  NavigationStack {
    RecordIntroPageView(
      model: RecordIntroPageModel(
        songTitle: "Bohemian Rhapsody",
        songArtist: "Queen",
        songImageUrl: nil,
        stationId: "preview-station",
        audioBlockId: "preview-song"
      )
    )
  }
  .preferredColorScheme(.dark)
}
