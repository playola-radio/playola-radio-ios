//
//  TouchIndicatorOverlay.swift
//  PlayolaRadio
//

#if DEBUG
  import UIKit

  @MainActor
  enum TouchIndicatorOverlay {
    private static var installedWindows = Set<ObjectIdentifier>()

    static func install() {
      let windows = UIApplication.shared.connectedScenes
        .compactMap { $0 as? UIWindowScene }
        .flatMap(\.windows)
      for window in windows where installedWindows.insert(ObjectIdentifier(window)).inserted {
        window.addGestureRecognizer(TouchIndicatorRecognizer())
      }
    }
  }

  private final class TouchIndicatorRecognizer: UIGestureRecognizer {
    private static let diameter: CGFloat = 44
    private var rings: [UITouch: UIView] = [:]

    init() {
      super.init(target: nil, action: nil)
      cancelsTouchesInView = false
      delaysTouchesBegan = false
      delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
      guard let window = view else { return }
      for touch in touches {
        let ring = makeRing()
        ring.center = touch.location(in: window)
        window.addSubview(ring)
        rings[touch] = ring
        ring.transform = CGAffineTransform(scaleX: 0.6, y: 0.6)
        UIView.animate(withDuration: 0.12) { ring.transform = .identity }
      }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
      guard let window = view else { return }
      for touch in touches {
        rings[touch]?.center = touch.location(in: window)
      }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
      fadeOut(touches)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
      fadeOut(touches)
    }

    private func fadeOut(_ touches: Set<UITouch>) {
      for touch in touches {
        guard let ring = rings.removeValue(forKey: touch) else { continue }
        UIView.animate(
          withDuration: 0.35,
          animations: {
            ring.alpha = 0
            ring.transform = CGAffineTransform(scaleX: 1.4, y: 1.4)
          },
          completion: { _ in ring.removeFromSuperview() })
      }
    }

    private func makeRing() -> UIView {
      let size = Self.diameter
      let ring = UIView(frame: CGRect(x: 0, y: 0, width: size, height: size))
      ring.isUserInteractionEnabled = false
      ring.layer.cornerRadius = size / 2
      ring.backgroundColor = UIColor.white.withAlphaComponent(0.3)
      ring.layer.borderColor = UIColor.white.withAlphaComponent(0.7).cgColor
      ring.layer.borderWidth = 2
      return ring
    }
  }
#endif
