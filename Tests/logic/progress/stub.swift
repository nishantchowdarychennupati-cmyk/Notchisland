import Foundation
var clock = 100.0; func CACurrentMediaTime() -> Double { clock }
typealias CGColor = String
class CALayer { var anchorPoint = CGPoint.zero, cornerCurve = Curve.continuous, actions: [String: Any] = [:], backgroundColor: CGColor?, bounds = CGRect.zero, position = CGPoint.zero, cornerRadius: CGFloat = 0
  enum Curve { case continuous }; var anim: CAKeyframeAnimation?, animAt = 0.0, adds = 0, removes = 0
  func addSublayer(_ l: CALayer) {}; func removeAnimation(forKey: String) { anim = nil; removes += 1 }
  func add(_ a: CAKeyframeAnimation, forKey: String) { anim = a; animAt = clock; adds += 1 }
  /// The width on screen now.
  func presentation() -> CALayer? { let l = CALayer(); l.bounds = bounds; guard let a = anim else { return l }
    let t = min((clock - animAt) / a.duration, 1), k = a.keyTimes!.map(\.doubleValue), v = a.values as! [CGFloat]
    if t >= 1 { return l }; let i = k.lastIndex { $0 <= t } ?? 0, n = min(i + 1, k.count - 1), f = k[n] > k[i] ? (t - k[i]) / (k[n] - k[i]) : 0
    l.bounds.size.width = v[i] + (v[n] - v[i]) * CGFloat(f); return l } }
class CAKeyframeAnimation { init(keyPath: String) {}; var values: [Any]?, keyTimes: [NSNumber]?, timingFunctions: [CAMediaTimingFunction]?, duration = 0.0, preferredFrameRateRange = CAFrameRateRange(minimum: 0, maximum: 0, preferred: 0) }
struct CAFrameRateRange { var minimum: Float, maximum: Float, preferred: Float? }
class CAMediaTimingFunction { enum Name { case easeOut, linear }; init(name: Name) {} }
typealias NSRect = CGRect; typealias NSPoint = CGPoint
class NSView: NSObject { var wantsLayer = false; var layer: CALayer? = CALayer(); var window: NSObject? = NSObject(); var bounds = CGRect.zero; override init() {}; init(frame: NSRect) { bounds = frame }; required init?(coder: NSCoder) {}
  func hitTest(_ p: NSPoint) -> NSView? { self }; func layout() {}; func viewDidMoveToWindow() {} }
extension CGRect { var midY: CGFloat { origin.y + size.height / 2 } }
