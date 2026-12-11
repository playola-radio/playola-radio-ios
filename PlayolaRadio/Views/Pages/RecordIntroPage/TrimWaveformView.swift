//
//  TrimWaveformView.swift
//  PlayolaRadio
//

import SwiftUI

/// The whole take's waveform with the two cut points as drag handles. Bars outside the selection
/// are dimmed. One drag gesture covers the whole waveform; the model decides which handle moves.
/// For VoiceOver each handle is its own adjustable element.
struct TrimWaveformView: View {
  struct HandleAccessibility {
    let label: String
    let value: String
    let onIncrement: () -> Void
    let onDecrement: () -> Void
  }

  let bars: [Float]
  /// Parallel to `bars`: true where the bar is inside the selection that will upload.
  let barsInSelection: [Bool]
  let trimStartFraction: Double
  let trimEndFraction: Double
  let isInteractive: Bool
  /// (fraction where the drag started, fraction under the finger now), both 0…1 of the take.
  let onDragChanged: (Double, Double) -> Void
  let onDragEnded: () -> Void
  let leadingHandleAccessibility: HandleAccessibility
  let trailingHandleAccessibility: HandleAccessibility

  private let horizontalInset: CGFloat = 16
  private let verticalInset: CGFloat = 8
  private let handleWidth: CGFloat = 5
  private let barSpacingRatio: CGFloat = 0.45

  var body: some View {
    GeometryReader { geometry in
      let trackWidth = max(1, geometry.size.width - horizontalInset * 2)
      let trackHeight = geometry.size.height - verticalInset * 2

      ZStack(alignment: .topLeading) {
        barsLayer(trackWidth: trackWidth, height: trackHeight)
          .frame(width: trackWidth, height: trackHeight)
          .offset(x: horizontalInset, y: verticalInset)
          .accessibilityHidden(true)

        handle(height: trackHeight, accessibility: leadingHandleAccessibility)
          .offset(
            x: horizontalInset + trackWidth * trimStartFraction - handleWidth / 2,
            y: verticalInset)

        handle(height: trackHeight, accessibility: trailingHandleAccessibility)
          .offset(
            x: horizontalInset + trackWidth * trimEndFraction - handleWidth / 2,
            y: verticalInset)
      }
      .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
      .contentShape(Rectangle())
      .gesture(
        DragGesture(minimumDistance: 2)
          .onChanged { value in
            onDragChanged(
              fraction(value.startLocation.x, trackWidth: trackWidth),
              fraction(value.location.x, trackWidth: trackWidth))
          }
          .onEnded { _ in onDragEnded() }
      )
      .allowsHitTesting(isInteractive)
    }
    .background(Color(hex: "#1A1A1A"))
    .clipShape(RoundedRectangle(cornerRadius: 12))
  }

  private func barsLayer(trackWidth: CGFloat, height: CGFloat) -> some View {
    let count = max(bars.count, 1)
    let slot = trackWidth / CGFloat(count)
    let barWidth = max(1.5, slot * (1 - barSpacingRatio))

    return HStack(alignment: .center, spacing: slot - barWidth) {
      ForEach(Array(bars.enumerated()), id: \.offset) { index, level in
        Capsule()
          .fill(
            barsInSelection.indices.contains(index) && barsInSelection[index]
              ? Color.playolaRed : Color(hex: "#3A3A3A")
          )
          .frame(width: barWidth, height: max(4, height * 0.92 * CGFloat(level)))
      }
    }
    .frame(width: trackWidth, height: height)
  }

  private func handle(height: CGFloat, accessibility: HandleAccessibility) -> some View {
    Capsule()
      .fill(Color.white)
      .frame(width: handleWidth, height: height)
      .accessibilityElement()
      .accessibilityLabel(accessibility.label)
      .accessibilityValue(accessibility.value)
      .accessibilityAdjustableAction { direction in
        switch direction {
        case .increment: accessibility.onIncrement()
        case .decrement: accessibility.onDecrement()
        @unknown default: break
        }
      }
  }

  private func fraction(_ locationX: CGFloat, trackWidth: CGFloat) -> Double {
    Double((locationX - horizontalInset) / trackWidth)
  }
}

#Preview {
  TrimWaveformView(
    bars: (0..<60).map { Float(0.3 + 0.7 * abs(sin(Double($0) * 0.7))) },
    barsInSelection: (0..<60).map { (6..<51).contains($0) },
    trimStartFraction: 0.1,
    trimEndFraction: 0.85,
    isInteractive: true,
    onDragChanged: { _, _ in },
    onDragEnded: {},
    leadingHandleAccessibility: .init(
      label: "Intro start", value: "1.0 seconds", onIncrement: {}, onDecrement: {}),
    trailingHandleAccessibility: .init(
      label: "Intro end", value: "8.5 seconds", onIncrement: {}, onDecrement: {})
  )
  .frame(height: 120)
  .padding()
  .background(Color.black)
}
