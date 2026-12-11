//
//  DemoScene.swift
//  PlayolaRadio
//

#if DEBUG
  import Foundation

  enum DemoScene: String, CaseIterable {
    case dashboard

    static var requested: DemoScene? {
      guard let value = ProcessInfo.processInfo.environment["DEMO_SCENE"] else { return nil }
      guard let scene = DemoScene(rawValue: value) else {
        let known = allCases.map(\.rawValue).joined(separator: ", ")
        fatalError("Unknown DEMO_SCENE '\(value)'. Known scenes: \(known)")
      }
      return scene
    }
  }
#endif
