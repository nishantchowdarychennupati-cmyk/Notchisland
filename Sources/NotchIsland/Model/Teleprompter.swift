import CoreGraphics
import Foundation

/// Scroll state for the teleprompter.
///
/// The position is calculated from a start time and speed rather than ticked forward, so nothing runs
/// in the background: the view redraws while it's playing and on screen, and a single scheduled
/// callback handles reaching the end.
final class Teleprompter: ObservableObject {
    @Published private(set) var isPlaying = false
    @Published private(set) var countdown: Int?
    /// Bumped whenever the paused position changes, so views redraw.
    @Published private(set) var revision = 0
    /// Moving to where your voice has got to.
    @Published private(set) var isGliding = false
    private var glide: (from: CGFloat, to: CGFloat, start: Date, time: Double)?
    private var glideWork: DispatchWorkItem?

    var loop = false

    private var baseOffset: CGFloat = 0
    private var startedAt: Date?
    private var speed: Double = 40
    private var contentHeight: CGFloat = 0
    private var endWork: DispatchWorkItem?
    private var countdownTimer: Timer?

    var isActive: Bool { isPlaying || countdown != nil }

    /// How far the script has scrolled, in points.
    func offset(at date: Date) -> CGFloat {
        if let glide {
            let t = min(max(date.timeIntervalSince(glide.start) / glide.time, 0), 1)
            // Eases in and out, so a new line arrives without a jerk.
            let eased = t * t * (3 - 2 * t)
            return glide.from + (glide.to - glide.from) * CGFloat(eased)
        }
        guard let startedAt else { return baseOffset }
        return min(baseOffset + CGFloat(date.timeIntervalSince(startedAt) * speed), max(contentHeight, baseOffset))
    }

    var progress: Double {
        contentHeight > 0 ? Double(min(offset(at: Date()) / contentHeight, 1)) : 0
    }

    /// Follows your voice: slides to a new place in the script.
    func follow(to y: CGFloat, over time: Double = 0.75) {
        let target = max(0, min(y, max(contentHeight, y)))
        let now = offset(at: Date())
        guard abs(target - now) > 1 else { return }
        glide = (now, target, Date(), time)
        baseOffset = target
        if !isGliding { isGliding = true }
        glideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.glide = nil
            self?.isGliding = false
        }
        glideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + time + 0.03, execute: work)
    }

    /// One click of a mouse wheel: a short slide rather than a jump. Several in a row add up.
    func roll(by delta: CGFloat) {
        guard startedAt == nil else { return nudge(by: delta) }
        follow(to: max(0, min(contentHeight, (glide?.to ?? baseOffset) + delta)), over: 0.16)
        revision += 1
    }

    func toggle(speed: Double, countdown: Int) {
        isActive ? pause() : play(speed: speed, countdown: countdown)
    }

    func play(speed: Double, countdown seconds: Int) {
        self.speed = speed
        if contentHeight > 0 && baseOffset >= contentHeight - 1 { baseOffset = 0 } // finished: start over
        guard seconds > 0 else { return begin() }
        countdown = seconds
        countdownTimer?.invalidate()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] timer in
            guard let self, let current = self.countdown else { timer.invalidate(); return }
            if current <= 1 {
                timer.invalidate()
                self.countdownTimer = nil
                self.begin()
            } else {
                self.countdown = current - 1
            }
        }
        RunLoop.main.add(t, forMode: .common)
        countdownTimer = t
    }

    func pause() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        countdown = nil
        if startedAt != nil { baseOffset = offset(at: Date()) }
        startedAt = nil
        isPlaying = false
        endWork?.cancel()
        revision += 1
    }

    func restart() {
        baseOffset = 0
        if isPlaying {
            startedAt = Date()
            scheduleEnd()
        }
        revision += 1
    }

    func reset() {
        pause()
        baseOffset = 0
        revision += 1
    }

    /// Moves the script by hand (trackpad scroll or the skip buttons).
    func nudge(by delta: CGFloat) {
        let now = Date()
        baseOffset = max(0, min(contentHeight, offset(at: now) + delta))
        if startedAt != nil {
            startedAt = now
            scheduleEnd()
        }
        revision += 1
    }

    func setSpeed(_ newSpeed: Double) {
        if startedAt != nil {
            baseOffset = offset(at: Date())
            startedAt = Date()
        }
        speed = newSpeed
        if isPlaying { scheduleEnd() }
    }

    func setContentHeight(_ height: CGFloat) {
        guard abs(height - contentHeight) > 0.5 else { return }
        contentHeight = height
        if isPlaying { scheduleEnd() }
    }

    private func begin() {
        countdown = nil
        startedAt = Date()
        isPlaying = true
        scheduleEnd()
    }

    private func scheduleEnd() {
        endWork?.cancel()
        guard contentHeight > 0, speed > 0 else { return }
        let remaining = Double(contentHeight - offset(at: Date())) / speed
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isPlaying else { return }
            if self.loop {
                self.baseOffset = 0
                self.startedAt = Date()
                self.scheduleEnd()
                self.revision += 1
            } else {
                self.pause()
            }
        }
        endWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(remaining, 0), execute: work)
    }
}
