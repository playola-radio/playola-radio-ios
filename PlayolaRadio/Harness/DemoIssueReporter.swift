//
//  DemoIssueReporter.swift
//  PlayolaRadio
//

#if DEBUG
  import ConcurrencyExtras
  import Foundation
  import IssueReporting

  struct DemoIssueReporter: IssueReporter {
    static let marker = "[DEMO_UNMOCKED]"

    static let stderr = DemoIssueReporter { line in
      FileHandle.standardError.write(Data((line + "\n").utf8))
    }

    nonisolated(nonsending) static func capturingLines(
      during operation: () async -> Void
    ) async -> [String] {
      let lines = LockIsolated<[String]>([])
      let reporter = DemoIssueReporter { line in lines.withValue { $0.append(line) } }
      await withIssueReporters([reporter]) { await operation() }
      return lines.value
    }

    let emit: @Sendable (String) -> Void

    // swiftlint:disable:next function_parameter_count
    func reportIssue(
      _ message: @autoclosure () -> String?,
      severity: IssueSeverity,
      fileID: StaticString,
      filePath: StaticString,
      line: UInt,
      column: UInt
    ) {
      emit("\(Self.marker) \(message() ?? "Issue reported at \(fileID):\(line)")")
    }
  }
#endif
