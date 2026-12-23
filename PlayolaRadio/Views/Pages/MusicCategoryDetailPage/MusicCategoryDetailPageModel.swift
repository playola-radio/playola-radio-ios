//
//  MusicCategoryDetailPageModel.swift
//  PlayolaRadio
//

import Dependencies
import Foundation
import IdentifiedCollections
import PlayolaPlayer
import Sharing
import SwiftUI

@MainActor
@Observable
class MusicCategoryDetailPageModel: ViewModel {

  // MARK: - Dependencies

  @ObservationIgnored @Dependency(\.analytics) var analytics
  @ObservationIgnored @Dependency(\.api) var api
  @ObservationIgnored @Dependency(\.errorReporting) var errorReporting

  // MARK: - Shared State

  @ObservationIgnored @Shared(.auth) var auth
  @ObservationIgnored @Shared(.mainContainerNavigationCoordinator)
  var mainContainerNavigationCoordinator

  // MARK: - Initialization

  init(stationId: String, title: String, songs: [AudioBlock]) {
    self.stationId = stationId
    self.title = title
    self.songs = IdentifiedArray(songs, uniquingIDsWith: { first, _ in first })
    let preview = SongPreviewPlayer()
    self.preview = preview
    super.init()
    refreshDisplayedSongs()
    preview.onPlaybackError = { [weak self] message in
      self?.presentedAlert = .audioPlaybackError(message)
    }
  }

  // MARK: - Sort

  enum SortMode: String, CaseIterable {
    case title
    case artist
  }

  // MARK: - Properties

  let stationId: String
  let title: String
  let songs: IdentifiedArrayOf<AudioBlock>
  let preview: SongPreviewPlayer

  var sortMode: SortMode = .title {
    didSet { refreshDisplayedSongs() }
  }
  var searchText: String = "" {
    didSet { refreshDisplayedSongs() }
  }
  private(set) var displayedSongs: IdentifiedArrayOf<AudioBlock> = []
  private(set) var availableSectionLetters: [String] = []
  var presentedAlert: PlayolaAlert?
  /// Intros recorded per song (`AudioBlock.id`). Empty means unknown: still loading, or failed.
  var songIntroCounts: [String: Int] = [:]
  /// True while an Intros tap waits for the preview to stop. Leaving the page clears it, which
  /// cancels the pending presentation.
  @ObservationIgnored private var isIntrosPresentationPending = false

  var navigationTitle: String { title }
  var sortLabel: String { "SORT BY" }
  var sortModes: [SortMode] { SortMode.allCases }
  var searchPrompt: String { "Search songs" }

  var isSearching: Bool {
    !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  var clearButtonOpacity: Double { isSearching ? 1 : 0 }

  var showsEmptyState: Bool { displayedSongs.isEmpty }
  var emptyStateOpacity: Double { showsEmptyState ? 1 : 0 }

  var emptyStateMessage: String {
    isSearching ? "No songs match your search." : "No songs in this category yet."
  }

  var emptyStateSystemImage: String {
    isSearching ? "magnifyingglass" : "music.note"
  }

  var introsButtonLabel: String { "Intros" }

  // MARK: - View Helpers

  func songTitle(for block: AudioBlock) -> String {
    block.title
  }

  func songSubtitle(for block: AudioBlock) -> String {
    block.artist
  }

  func sortSegmentTitle(for mode: SortMode) -> String {
    switch mode {
    case .title: return "Title"
    case .artist: return "Artist"
    }
  }

  func isSortSelected(_ mode: SortMode) -> Bool {
    sortMode == mode
  }

  func sortSegmentBackgroundColor(for mode: SortMode) -> Color {
    isSortSelected(mode) ? Color(hex: "#444444") : .clear
  }

  func sortSegmentTextColor(for mode: SortMode) -> Color {
    isSortSelected(mode) ? .white : .playolaGray
  }

  func sortSegmentAccessibilityTraits(for mode: SortMode) -> AccessibilityTraits {
    isSortSelected(mode) ? .isSelected : []
  }

  func firstSongId(forLetter letter: String) -> String? {
    displayedSongs.first { sortKey(for: $0).uppercased().hasPrefix(letter.uppercased()) }?.id
  }

  // The section-index letters are derived from displayedSongs, so a tapped letter always resolves
  // to a song. Returning a non-optional target keeps the view free of control flow — it can scroll
  // unconditionally, and the empty-string fallback is a harmless no-op if no row matches.
  func scrollTargetId(forLetter letter: String) -> String {
    firstSongId(forLetter: letter) ?? ""
  }

  func isActive(_ block: AudioBlock) -> Bool {
    preview.isActive(block)
  }

  func isPlaying(_ block: AudioBlock) -> Bool {
    preview.isPlaying(block)
  }

  func isBuffering(_ block: AudioBlock) -> Bool {
    preview.isBuffering(block)
  }

  func playButtonIcon(for block: AudioBlock) -> String {
    preview.playButtonIcon(for: block)
  }

  func bufferingSpinnerOpacity(for block: AudioBlock) -> Double {
    preview.bufferingSpinnerOpacity(for: block)
  }

  func playIconOpacity(for block: AudioBlock) -> Double {
    preview.playIconOpacity(for: block)
  }

  func playButtonBackgroundColor(for block: AudioBlock) -> Color {
    isActive(block) ? .playolaRed : Color(hex: "#444444")
  }

  func isPlayButtonEnabled(for block: AudioBlock) -> Bool {
    preview.isPlayButtonEnabled(for: block)
  }

  func elapsedText(for block: AudioBlock) -> String {
    preview.elapsedText(for: block)
  }

  func durationText(for block: AudioBlock) -> String {
    preview.durationText(for: block)
  }

  func progress(for block: AudioBlock) -> Double {
    preview.progress(for: block)
  }

  // The active song reveals its scrubber below the title row; inactive songs show only the
  // trailing duration. Both are driven off `isActive` so the view stays free of control flow.
  func trailingDurationOpacity(for block: AudioBlock) -> Double {
    isActive(block) ? 0 : 1
  }

  func scrubberOpacity(for block: AudioBlock) -> Double {
    isActive(block) ? 1 : 0
  }

  func scrubberAreaHeight(for block: AudioBlock) -> CGFloat {
    isActive(block) ? 26 : 0
  }

  // During buffering isActive is already true and the icon shows pause.fill; keep the label
  // action-oriented ("Pause") to match the visible control and the stop-on-tap behavior, rather
  // than announcing passive "Loading" status on an actionable button.
  func playButtonAccessibilityLabel(for block: AudioBlock) -> String {
    isActive(block) ? "Pause \(songTitle(for: block))" : "Play \(songTitle(for: block))"
  }

  // The scrubber only exists (height/opacity > 0) for the active song; hide the collapsed,
  // zero-height copy under every inactive row from assistive tech.
  func scrubberAccessibilityHidden(for block: AudioBlock) -> Bool {
    !isActive(block)
  }

  var emptyStateAccessibilityHidden: Bool {
    !showsEmptyState
  }

  func scrubberAccessibilityLabel(for block: AudioBlock) -> String {
    "\(songTitle(for: block)) scrubber"
  }

  func scrubberAccessibilityValue(for block: AudioBlock) -> String {
    "\(elapsedText(for: block)) of \(durationText(for: block))"
  }

  func introCount(for block: AudioBlock) -> Int {
    songIntroCounts[block.id] ?? 0
  }

  func introCountBadgeText(for block: AudioBlock) -> String {
    "\(introCount(for: block))"
  }

  func introCountBadgeOpacity(for block: AudioBlock) -> Double {
    introCount(for: block) > 0 ? 1 : 0
  }

  func introsButtonAccessibilityLabel(for block: AudioBlock) -> String {
    let count = introCount(for: block)
    let base = "Intros for \(songTitle(for: block))"
    return count > 0 ? "\(base), \(count) recorded" : base
  }

  // MARK: - User Actions

  func viewAppeared() async {
    await analytics.track(.viewedScreen(screen: .musicCategoryDetail, stationId: stationId))
    await loadIntroCounts()
  }

  func sortModeTapped(_ mode: SortMode) {
    sortMode = mode
  }

  func clearSearchTapped() {
    searchText = ""
  }

  func playButtonTapped(_ block: AudioBlock) async {
    await preview.toggle(block)
  }

  func scrubberDragged(_ block: AudioBlock, locationX: CGFloat, trackWidth: CGFloat) async {
    await preview.scrubberDragged(block, locationX: locationX, trackWidth: trackWidth)
  }

  func scrubberAdjusted(_ block: AudioBlock, increment: Bool) async {
    await preview.scrubberAdjusted(block, increment: increment)
  }

  func introsButtonTapped(_ block: AudioBlock) async {
    guard !isIntrosPresentationPending else { return }
    isIntrosPresentationPending = true
    defer { isIntrosPresentationPending = false }
    await preview.stop()
    guard isIntrosPresentationPending, mainContainerNavigationCoordinator.presentedSheet == nil
    else { return }
    guard introCount(for: block) > 0 else {
      presentRecorder(for: block)
      return
    }
    let model = SongIntrosSheetModel(stationId: stationId, song: block)
    model.onRecordNewIntro = { [weak self] in
      self?.presentRecorder(for: block)
    }
    mainContainerNavigationCoordinator.presentedSheet = .songIntrosSheet(model)
  }

  func viewDisappeared() async {
    isIntrosPresentationPending = false
    await preview.stop()
  }

  // MARK: - Private Helpers

  private func refreshDisplayedSongs() {
    let sorted = filteredSongs().sorted(by: sortsBefore)
    displayedSongs = IdentifiedArray(uniqueElements: sorted)
    availableSectionLetters = Set(sorted.compactMap { sortKey(for: $0).first?.uppercased() })
      .sorted()
  }

  private func filteredSongs() -> [AudioBlock] {
    let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !query.isEmpty else { return Array(songs) }
    return songs.filter {
      $0.title.localizedCaseInsensitiveContains(query)
        || $0.artist.localizedCaseInsensitiveContains(query)
    }
  }

  private func sortsBefore(_ lhs: AudioBlock, _ rhs: AudioBlock) -> Bool {
    switch sortMode {
    case .title:
      return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
    case .artist:
      let byArtist = lhs.artist.localizedCaseInsensitiveCompare(rhs.artist)
      if byArtist == .orderedSame {
        return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
      }
      return byArtist == .orderedAscending
    }
  }

  private func presentRecorder(for block: AudioBlock) {
    let model = RecordIntroPageModel(
      songTitle: block.title,
      songArtist: block.artist,
      songImageUrl: block.imageUrl,
      stationId: stationId,
      audioBlockId: block.id
    )
    model.onUploadCompleted = { [weak self] in
      self?.songIntroCounts[block.id, default: 0] += 1
    }
    mainContainerNavigationCoordinator.presentedSheet = .recordIntroPage(model)
  }

  private func loadIntroCounts() async {
    guard let jwt = auth.jwt else { return }
    do {
      let response = try await api.getStationLibrary(jwt, stationId)
      songIntroCounts = introCounts(from: response)
    } catch {
      guard !isCancellation(error) else { return }
      songIntroCounts = [:]
      guard !NetworkErrorClassifier.isNetworkError(error) else { return }
      var tags = NetworkErrorClassifier.errorTags(for: error)
      tags["operation"] = "getStationLibrary"
      await errorReporting.reportError(error, tags)
    }
  }

  /// A song listed in `songIdsWithSongIntros` with no positive count still has at least one.
  private func introCounts(from response: LibraryResponse) -> [String: Int] {
    var counts = response.songIntroCounts ?? [:]
    for songId in response.songIdsWithSongIntros where (counts[songId] ?? 0) == 0 {
      counts[songId] = 1
    }
    return counts
  }

  /// Alamofire surfaces a cancelled `.task` as `AFError.explicitlyCancelled`, which only
  /// `Task.isCancelled` catches.
  private func isCancellation(_ error: Error) -> Bool {
    Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled
  }

  private func sortKey(for block: AudioBlock) -> String {
    switch sortMode {
    case .title: return block.title
    case .artist: return block.artist
    }
  }
}
