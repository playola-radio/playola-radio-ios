//
//  DemoArtworkCacheTests.swift
//  PlayolaRadio
//

#if DEBUG
  import CustomDump
  import Foundation
  import SDWebImage
  import Testing

  @testable import PlayolaRadio

  @Suite(.freshSharedState)
  @MainActor
  struct DemoArtworkCacheTests {
    @Test
    func everyFixtureImageURLHasABundledImage() {
      let fixtures = HarnessFixtures()
      let stationURLs = fixtures.stationLists.flatMap { $0.items ?? [] }.flatMap {
        [$0.station?.imageUrl, $0.urlStation?.imageUrl].compactMap { $0 }
      }
      let songURLs = HarnessFixtures.likedSongs.compactMap { URL(string: $0.imageUrl) }
      let mapped = Set(DemoArtworkCache.mappedURLs)

      let unmapped = (stationURLs + songURLs).filter { !mapped.contains($0) }

      expectNoDifference(unmapped, [])
      #expect(DemoArtworkCache.mappedURLs.allSatisfy { DemoArtworkCache.image(for: $0) != nil })
    }

    @Test
    func preseedStoresImagesInMemoryCache() {
      DemoArtworkCache.preseed()
      let url = DemoArtworkCache.mappedURLs[0]

      let cached = SDImageCache.shared.imageFromMemoryCache(
        forKey: SDWebImageManager.shared.cacheKey(for: url))

      #expect(cached != nil)
    }
  }
#endif
