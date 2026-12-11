//
//  DemoArtworkCache.swift
//  PlayolaRadio
//

// swiftlint:disable line_length

#if DEBUG
  import SDWebImage
  import UIKit

  enum DemoArtworkCache {
    private static let mapping: [(url: String, asset: String)] = [
      (
        "https://playola-static.s3.amazonaws.com/station-images/8750 festival-172655.jpeg",
        "station-8750-festival-172655"
      ),
      (
        "https://playola-static.s3.amazonaws.com/station-images/Rad blue wall hi rez-544064.png",
        "station-rad-blue-wall-hi-rez-544064"
      ),
      (
        "https://playola-static.s3.amazonaws.com/station-images/bart crow station image-749576.jpeg",
        "station-bart-crow-station-image-749576"
      ),
      (
        "https://playola-static.s3.amazonaws.com/station-images/WCG station photo-616524.jpg",
        "station-wcg-station-photo-616524"
      ),
      (
        "https://playola-static.s3.amazonaws.com/station-images/Screenshot 2025-09-16 at 8.09.34 AM-520244.png",
        "station-screenshot-2025-09-16-at-8-09-34-am-5202"
      ),
      (
        "https://playola-static.s3.amazonaws.com/station-images/Screenshot 2026-01-19 at 7.03.36 PM-034992.png",
        "station-screenshot-2026-01-19-at-7-03-36-pm-0349"
      ),
      (
        "https://playola-static.s3.amazonaws.com/station-images/Screenshot 2026-01-06 at 1.25.31 PM-551094.png",
        "station-screenshot-2026-01-06-at-1-25-31-pm-5510"
      ),
      (
        "https://playola-static.s3.amazonaws.com/station-images/Screenshot 2025-12-31 at 12.39.08 PM-365117.png",
        "station-screenshot-2025-12-31-at-12-39-08-pm-365"
      ),
      (
        "https://playola-static.s3.amazonaws.com/station-images/Screenshot 2025-11-19 at 10.00.33 AM-065606.png",
        "station-screenshot-2025-11-19-at-10-00-33-am-065"
      ),
      (
        "https://playola-static.s3.amazonaws.com/station-images/S-Choffel-Daniel-CavazosB&W-152669.jpg",
        "station-s-choffel-daniel-cavazosb-w-152669"
      ),
      (
        "https://playola-static.s3.amazonaws.com/station-images/adamHoodBig-703483.jpg",
        "station-adamhoodbig-703483"
      ),
      (
        "https://playola-static.s3.amazonaws.com/station-images/241709008_873078870018683_5083831661921892201_n-423704.jpg",
        "station-241709008-873078870018683-50838316619218"
      ),
      (
        "https://playola-static.s3.amazonaws.com/station-images/EG-27-255846.jpeg",
        "station-eg-27-255846"
      ),
      (
        "https://playola-static.s3.amazonaws.com/station-images/IMG_0910-948133.jpg",
        "station-img-0910-948133"
      ),
      (
        "https://playola-static.s3.amazonaws.com/station-images/cory morrow photo-524399.webp",
        "station-cory-morrow-photo-524399"
      ),
      (
        "https://playola-static.s3.amazonaws.com/station-images/briBagwell-695143.jpg",
        "station-bribagwell-695143"
      ),
      (
        "https://playola-static.s3.amazonaws.com/station-images/Jacob-Stelly-1-116029.jpg",
        "station-jacob-stelly-1-116029"
      ),
      (
        "https://playola-static.s3.amazonaws.com/station-images/mila_3-768747.jpg",
        "station-mila-3-768747"
      ),
      (
        "https://playola-static.s3.amazonaws.com/station-images/jordan_nix-656485.jpg",
        "station-jordan-nix-656485"
      ),
      (
        "https://playola-static.s3.amazonaws.com/station-images/Screenshot 2025-12-31 at 12.41.09 PM-479455.png",
        "station-screenshot-2025-12-31-at-12-41-09-pm-479"
      ),
      (
        "https://playola-static.s3.amazonaws.com/station-images/Screenshot 2025-09-30 at 7.41.23 AM-016719.png",
        "station-screenshot-2025-09-30-at-7-41-23-am-0167"
      ),
      (
        "https://playola-static.s3.amazonaws.com/station-images/reddirtrebel-101518.jpeg",
        "station-reddirtrebel-101518"
      ),
      (
        "https://playola-static.s3.amazonaws.com/station-images/kpur_95_7_logo-410161.png",
        "station-kpur-95-7-logo-410161"
      ),
      (
        "https://playola-static.s3.amazonaws.com/station-images/koke-fm-logo-809362.png",
        "station-koke-fm-logo-809362"
      ),
      (
        "https://playola-static.s3.amazonaws.com/station-images/102_1_keok-962920.png",
        "station-102-1-keok-962920"
      ),
      (
        "https://playola-static.s3.amazonaws.com/station-images/kftx_logo-111911.png",
        "station-kftx-logo-111911"
      ),
      (
        "https://playola-static.s3.amazonaws.com/station-images/kgfy_logo-378908.png",
        "station-kgfy-logo-378908"
      ),
      (
        "https://playola-static.s3.amazonaws.com/station-images/knes_991_logo-143694.jpg",
        "station-knes-991-logo-143694"
      ),
      (
        "https://playola-static.s3.amazonaws.com/station-images/krun_1400am_logo-312542.jpg",
        "station-krun-1400am-logo-312542"
      ),
      (
        "https://playola-static.s3.amazonaws.com/station-images/ksel_105_9_logo-495320.png",
        "station-ksel-105-9-logo-495320"
      ),
      (
        "https://playola-static.s3.amazonaws.com/station-images/96_7_kxrd_logo-979321.png",
        "station-96-7-kxrd-logo-979321"
      ),
      (
        "https://playola-static.s3.amazonaws.com/station-images/KNONlogoWhite-836114.jpg",
        "station-knonlogowhite-836114"
      ),
      (
        "https://playola-static.s3.amazonaws.com/station-images/94_3_kykm_logo-053237.jpg",
        "station-94-3-kykm-logo-053237"
      ),
      (
        "https://i.scdn.co/image/ab67616d0000b273c842d1c6de8196e1a971fea6",
        "song-ab67616d0000b273c842d1c6de8196e1a971fea6"
      ),
      (
        "https://is1-ssl.mzstatic.com/image/thumb/Music221/v4/8a/52/21/8a52216d-9932-43e3-d0f6-e41c7faf9f0f/886445117806_WCGRinglingRoadDigitalCover.jpg/300x300bb.jpg",
        "song-886445117806-wcgringlingroaddigitalcover"
      ),
      (
        "https://i.scdn.co/image/ab67616d0000b2732f101fef8fbbd6e15a353280",
        "song-ab67616d0000b2732f101fef8fbbd6e15a353280"
      ),
      (
        "https://is1-ssl.mzstatic.com/image/thumb/Music221/v4/54/0f/40/540f405b-dc52-3c8f-887d-ea6744963c25/artwork.jpg/300x300bb.jpg",
        "song-artwork"
      ),
      (
        "https://is1-ssl.mzstatic.com/image/thumb/Music211/v4/c5/38/32/c53832d2-c756-78c7-ccad-96a39e08c381/677937684605.jpg/300x300bb.jpg",
        "song-677937684605"
      ),
      (
        "https://is1-ssl.mzstatic.com/image/thumb/Music211/v4/e4/f4/bf/e4f4bf16-41c6-185a-ffc9-386ba5cef7ee/859719131655_cover.jpg/300x300bb.jpg",
        "song-859719131655-cover"
      ),
      (
        "https://i.scdn.co/image/ab67616d0000b2731609bed030008420b815d7e0",
        "song-ab67616d0000b2731609bed030008420b815d7e0"
      ),
      (
        "https://is1-ssl.mzstatic.com/image/thumb/Music211/v4/da/a3/5a/daa35a49-23cc-e466-abfe-df58fd49c698/820233171267.jpg/300x300bb.jpg",
        "song-820233171267"
      ),
      (
        "https://is1-ssl.mzstatic.com/image/thumb/Music221/v4/cc/4c/08/cc4c08cf-f0ca-8e61-49b1-1e0935ef96f5/18658.jpg/300x300bb.jpg",
        "song-18658"
      ),
    ]

    static var mappedURLs: [URL] {
      mapping.compactMap { URL(string: $0.url) }
    }

    static func image(for url: URL) -> UIImage? {
      guard let entry = mapping.first(where: { URL(string: $0.url) == url }) else { return nil }
      return UIImage(named: entry.asset)
    }

    @MainActor
    static func preseed() {
      for url in mappedURLs {
        guard let image = image(for: url) else { continue }
        let key = SDWebImageManager.shared.cacheKey(for: url)
        SDImageCache.shared.store(image, imageData: image.pngData(), forKey: key, toDisk: true)
      }
    }
  }
#endif

// swiftlint:enable line_length
