// Test only. frames <movie> <out.png> <from> <to> <count> <columns> [scale]: pictures from a recording, side by side.
// frames <movie> measure: how tall and wide the black shape at the top is in every frame, to see the spring itself.
import AppKit
import AVFoundation
let a = CommandLine.arguments, asset = AVURLAsset(url: URL(fileURLWithPath: a[1]))
if a[2] == "measure" {
    let track = asset.tracks(withMediaType: .video)[0], reader = try! AVAssetReader(asset: asset)
    let out = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]); reader.add(out); reader.startReading()
    while let s = out.copyNextSampleBuffer(), let b = CMSampleBufferGetImageBuffer(s) {
        CVPixelBufferLockBaseAddress(b, .readOnly); let w = CVPixelBufferGetWidth(b), h = CVPixelBufferGetHeight(b), r = CVPixelBufferGetBytesPerRow(b), p = CVPixelBufferGetBaseAddress(b)!.assumingMemoryBound(to: UInt8.self)
        func dark(_ x: Int, _ y: Int) -> Bool { let q = p + y * r + x * 4; return Int(q[0]) + Int(q[1]) + Int(q[2]) < 60 }
        var tall = 0; let mid = w / 2 + 40; for y in 0..<h where dark(mid, y) || dark(mid - 130, y) { tall = y }
        var left = w / 2, right = w / 2; let y = 14; while left > 0, dark(left, y) { left -= 1 }; while right < w - 1, dark(right, y) { right += 1 }
        print(String(format: "%.4f %d %d", CMSampleBufferGetPresentationTimeStamp(s).seconds, tall, right - left)); CVPixelBufferUnlockBaseAddress(b, .readOnly)
    }
    exit(0)
}
if a[2] == "row" {  // frames <movie> row <y> [<y> …]: where it's dark along these rows, in every frame
    let track = asset.tracks(withMediaType: .video)[0], reader = try! AVAssetReader(asset: asset), ys = a[3...].compactMap(Int.init)
    let out = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]); reader.add(out); reader.startReading()
    while let s = out.copyNextSampleBuffer(), let b = CMSampleBufferGetImageBuffer(s) {
        CVPixelBufferLockBaseAddress(b, .readOnly); let w = CVPixelBufferGetWidth(b), h = CVPixelBufferGetHeight(b), r = CVPixelBufferGetBytesPerRow(b), p = CVPixelBufferGetBaseAddress(b)!.assumingMemoryBound(to: UInt8.self)
        let rows = ys.filter { $0 < h }.map { y -> String in
            var runs: [[Int]] = []; for x in 0..<w { let q = p + y * r + x * 4; if Int(q[0]) + Int(q[1]) + Int(q[2]) < 390 { if let l = runs.last, x - l[1] < 3 { runs[runs.count - 1][1] = x } else { runs.append([x, x]) } } }
            return runs.map { "\($0[0])-\($0[1])" }.joined(separator: " ")
        }
        CVPixelBufferUnlockBaseAddress(b, .readOnly); print(String(format: "%.3f | ", CMSampleBufferGetPresentationTimeStamp(s).seconds) + rows.joined(separator: " | "))
    }
    exit(0)
}
if a[2] == "changes" {  // how much of the picture changes from one frame to the next, sampled
    let track = asset.tracks(withMediaType: .video)[0], reader = try! AVAssetReader(asset: asset)
    let out = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]); reader.add(out); reader.startReading()
    var last: [UInt8] = []
    while let s = out.copyNextSampleBuffer(), let b = CMSampleBufferGetImageBuffer(s) {
        CVPixelBufferLockBaseAddress(b, .readOnly); let w = CVPixelBufferGetWidth(b), h = CVPixelBufferGetHeight(b), r = CVPixelBufferGetBytesPerRow(b), p = CVPixelBufferGetBaseAddress(b)!.assumingMemoryBound(to: UInt8.self)
        var now: [UInt8] = []; for y in stride(from: h / 6, to: h / 2, by: 5) { for x in stride(from: w / 8, to: w * 7 / 8, by: 5) { now.append(p[y * r + x * 4 + 1]) } }
        CVPixelBufferUnlockBaseAddress(b, .readOnly)
        if last.count == now.count { var sum = 0; for i in now.indices { sum += abs(Int(now[i]) - Int(last[i])) }; print(String(format: "%.4f %.3f", CMSampleBufferGetPresentationTimeStamp(s).seconds, Double(sum) / Double(now.count))) }
        last = now
    }
    exit(0)
}
let from = Double(a[3])!, to = Double(a[4])!, count = Int(a[5])!, columns = Int(a[6])!, scale = a.count > 7 ? Double(a[7])! : 1
let make = AVAssetImageGenerator(asset: asset); make.requestedTimeToleranceBefore = .zero; make.requestedTimeToleranceAfter = .zero
var pictures: [CGImage] = []; for i in 0..<count { let t = from + (to - from) * Double(i) / Double(max(count - 1, 1)); if let c = try? make.copyCGImage(at: CMTime(seconds: t, preferredTimescale: 600), actualTime: nil) { pictures.append(c) } }
guard let one = pictures.first else { print("no frames"); exit(1) }
let w = Int(Double(one.width) * scale), h = Int(Double(one.height) * scale), rows = (pictures.count + columns - 1) / columns
let c = CGContext(data: nil, width: columns * (w + 4), height: rows * (h + 4), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
c.setFillColor(CGColor(red: 1, green: 0.2, blue: 0.5, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: c.width, height: c.height)); c.interpolationQuality = .high
for (i, p) in pictures.enumerated() { c.draw(p, in: CGRect(x: (i % columns) * (w + 4), y: c.height - (i / columns + 1) * (h + 4) + 4, width: w, height: h)) }
try! NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2])); print("\(pictures.count) frames")
