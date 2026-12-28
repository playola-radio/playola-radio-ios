//
//  ShareSheet.swift
//  PlayolaRadio
//
//  Created by Brian D Keane on 8/21/25.
//

import SwiftUI

struct ShareSheet: UIViewControllerRepresentable {
  let items: [Any]
  var onCompleted: (@MainActor @Sendable (String?, Bool) async -> Void)?

  func makeUIViewController(context: Context) -> UIActivityViewController {
    let controller = UIActivityViewController(
      activityItems: items,
      applicationActivities: nil
    )
    controller.completionWithItemsHandler = { activityType, completed, _, _ in
      Task { @MainActor in await onCompleted?(activityType?.rawValue, completed) }
    }
    return controller
  }

  func updateUIViewController(
    _ uiViewController: UIActivityViewController,
    context: Context
  ) {}
}
