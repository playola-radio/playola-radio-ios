//
//  PlayolaSheet.swift
//  PlayolaRadio
//
//  Created by Brian D Keane on 1/17/25.
//

import CasePaths
import Foundation

struct ShareSheetModel: Hashable, Equatable {
  let items: [String]
  var fileURLs: [URL] = []
  var links: [URL] = []
  /// Called once the share sheet closes. Left out of equality because closures can't be compared.
  var onCompleted:
    (@MainActor @Sendable (_ activityType: String?, _ completed: Bool) async -> Void)?

  init(
    items: [String],
    fileURLs: [URL] = [],
    links: [URL] = [],
    onCompleted: (
      @MainActor @Sendable (_ activityType: String?, _ completed: Bool) async -> Void
    )? = nil
  ) {
    self.items = items
    self.fileURLs = fileURLs
    self.links = links
    self.onCompleted = onCompleted
  }

  static func == (lhs: ShareSheetModel, rhs: ShareSheetModel) -> Bool {
    lhs.items == rhs.items && lhs.fileURLs == rhs.fileURLs && lhs.links == rhs.links
  }

  func hash(into hasher: inout Hasher) {
    hasher.combine(items)
    hasher.combine(fileURLs)
    hasher.combine(links)
  }
}

@CasePathable
enum PlayolaSheet: Hashable, Identifiable, Equatable {
  var id: Self {
    self
  }

  case player(PlayerPageModel)
  case recordPage(RecordPageModel)
  case recordIntroPage(RecordIntroPageModel)
  case songSearchPage(SongSearchPageModel)
  case curatorSongPicker(CuratorSongPickerPageModel)
  case feedbackSheet(FeedbackSheetModel)
  case share(ShareSheetModel)
  case artistSuggestion(StationSuggestionPageModel)
  case welcomeMessage(WelcomeMessagePageModel)
  case giveawayCongrats(GiveawayCongratsSheetModel)
  case developerOptions(DeveloperOptionsSheetModel)
  case claim(ClaimSheetModel)
  case scheduleShow(ScheduleShowSheetModel)
  case unscheduleShow(UnscheduleShowSheetModel)
  case seriesPicker(SeriesPickerSheetModel)
  case seriesDetails(SeriesDetailsSheetModel)
  case addShowToSeries(AddShowToSeriesSheetModel)
  case songIntrosSheet(SongIntrosSheetModel)
}
