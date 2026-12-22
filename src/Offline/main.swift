// hpcam-offline: runs the exact production pipeline on one frame and writes before/after PNGs.
//   hpcam-offline <outdir>                      capture one frame from the HP camera (a few seconds), then process it
//   hpcam-offline <outdir> --input native.png   process a saved native frame instead of using the camera
//   add --gpu to use the Core Image GPU renderer (default is the CPU software renderer)
import Foundation
import AVFoundation
import CoreImage
import CoreVideo
import ImageIO
import UniformTypeIdentifiers

setvbuf(stdout, nil, _IOLBF, 0)
let argv = Array(CommandLine.arguments.dropFirst())
guard let outDir = argv.first else { print("usage: hpcam-offline <outdir> [--input native.png] [--gpu]"); exit(64) }
let useGPU = argv.contains("--gpu")
var inputPath: String?
if let i = argv.firstIndex(of: "--input"), i + 1 < argv.count { inputPath = argv[i + 1] }
try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

let swCtx = CIContext(options: [.useSoftwareRenderer: true])
let srgb = CGColorSpace(name: CGColorSpace.sRGB)!

func newBuffer(_ w: Int, _ h: Int) -> CVPixelBuffer {
    var pb: CVPixelBuffer?
    let attrs: [CFString: Any] = [kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any]]
    CVPixelBufferCreate(kCFAllocatorDefault, w, h, kCVPixelFormatType_32BGRA, attrs as CFDictionary, &pb)
    return pb!
}

func savePNG(_ image: CIImage, _ name: String) {
    let url = URL(fileURLWithPath: outDir).appendingPathComponent(name)
    do { try swCtx.writePNGRepresentation(of: image, to: url, format: .RGBA8, colorSpace: srgb); print("wrote \(name)") }
    catch { print("FAILED to write \(name): \(error)") }
}

// 1. Obtain the native frame.
var native: CVPixelBuffer?
if let p = inputPath {
    guard let img = CIImage(contentsOf: URL(fileURLWithPath: p)) else { print("cannot read \(p)"); exit(1) }
    let w = Int(img.extent.width), h = Int(img.extent.height)
    let pb = newBuffer(w, h)
    swCtx.render(img, to: pb, bounds: img.extent, colorSpace: srgb)
    FramePipeline.tag(pb)
    native = pb
    print("input \(w)x\(h) from file")
} else {
    guard AVCaptureDevice.authorizationStatus(for: .video) != .denied else { print("camera access denied for this tool's host (Terminal)"); exit(1) }
    let sem = DispatchSemaphore(value: 0)
    if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
        AVCaptureDevice.requestAccess(for: .video) { _ in sem.signal() }
        _ = sem.wait(timeout: .now() + 20)
    }
    let cap = CameraCapture()
    var n = 0
    let got = DispatchSemaphore(value: 0)
    let t0 = DispatchTime.now()
    cap.onFrame = { pb in
        n += 1
        // Skip the first frames so auto exposure / white balance can settle.
        if n == 30 {
            let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb)
            let dst = newBuffer(w, h)
            try? FramePipeline(renderer: .cpu).renderFull(pb, into: dst)
            native = dst
            got.signal()
        }
    }
    if let err = cap.start() { print("capture failed: \(err)"); exit(1) }
    let r = got.wait(timeout: .now() + 8)
    cap.stop()
    let ms = Double(DispatchTime.now().uptimeNanoseconds - t0.uptimeNanoseconds) / 1e6
    if r == .timedOut { print("timeout: only \(n) frames in \(Int(ms)) ms"); exit(1) }
    print("captured \(CVPixelBufferGetWidth(native!))x\(CVPixelBufferGetHeight(native!)) frame #\(n) after \(Int(ms)) ms")
}
guard let src = native else { exit(1) }
let sw = CVPixelBufferGetWidth(src), sh = CVPixelBufferGetHeight(src)
savePNG(CIImage(cvPixelBuffer: src), "before-native-\(sw)x\(sh).png")

// 2. Run the production pipeline.
let pipe = FramePipeline(renderer: useGPU ? .gpu : .cpu)
func run(_ w: Int, _ h: Int, enhance: Bool, lanczos: Bool, name: String) -> CVPixelBuffer {
    let dst = newBuffer(w, h)
    let t = DispatchTime.now()
    do { try pipe.render(src, into: dst, enhance: enhance, lanczos: lanczos) } catch { print("render \(name) failed: \(error)"); exit(1) }
    let ms = Double(DispatchTime.now().uptimeNanoseconds - t.uptimeNanoseconds) / 1e6
    print(String(format: "%@ (%@): %.0f ms", name, pipe.renderer.rawValue, ms))
    savePNG(CIImage(cvPixelBuffer: dst), name)
    return dst
}
let base = run(1920, 1080, enhance: false, lanczos: false, name: "before-baseline-1080p.png")
let after = run(1920, 1080, enhance: true, lanczos: true, name: "after-1080p.png")
_ = run(2560, 1440, enhance: true, lanczos: true, name: "after-1440p.png")

// 3. 1:1 detail comparison (centre 640x360 region, baseline on the left, processed on the right, 2x nearest-neighbour zoom).
let rect = CGRect(x: 640, y: 360, width: 640, height: 360)
func detail(_ pb: CVPixelBuffer) -> CIImage {
    CIImage(cvPixelBuffer: pb).cropped(to: rect).transformed(by: CGAffineTransform(translationX: -rect.minX, y: -rect.minY))
        .samplingNearest().transformed(by: CGAffineTransform(scaleX: 2, y: 2))
}
let left = detail(base)
let right = detail(after).transformed(by: CGAffineTransform(translationX: left.extent.width + 8, y: 0))
let bg = CIImage(color: CIColor(red: 0, green: 0, blue: 0)).cropped(to: CGRect(x: 0, y: 0, width: left.extent.width * 2 + 8, height: left.extent.height))
savePNG(right.composited(over: left).composited(over: bg), "compare-detail-baseline-left-processed-right.png")

// 4. Optional tiny timing check (10 renders of the 1080p output), to see whether the renderer can sustain 30 fps.
if argv.contains("--bench") {
    let dst = newBuffer(1920, 1080)
    for (label, enh, lz) in [("lanczos+sharpen", true, true), ("bilinear+sharpen", true, false), ("crop+scale only", false, false)] {
        var times: [Double] = []
        for _ in 0..<10 {
            let t = DispatchTime.now()
            try? pipe.render(src, into: dst, enhance: enh, lanczos: lz)
            times.append(Double(DispatchTime.now().uptimeNanoseconds - t.uptimeNanoseconds) / 1e6)
        }
        let steady = times.dropFirst(2)
        print(String(format: "bench (%@) %@: first %.0f ms, steady avg %.1f ms, max %.1f ms (budget at 30 fps: 33 ms)",
                     pipe.renderer.rawValue, label, times[0], steady.reduce(0, +) / Double(steady.count), steady.max() ?? 0))
    }
}
