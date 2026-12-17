// Run against a fresh, booted simulator with the ordinary game installed.
// The title check is independent of XCTest, LLDB and app telemetry.
import CoreGraphics
import Foundation
import ImageIO

func showsTitle(_ capture: URL) -> Bool {
    guard let source = CGImageSourceCreateWithURL(capture as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
          let space = CGColorSpace(name: CGColorSpace.sRGB) else { return false }
    let w = image.width, h = image.height
    let format = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
    guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                  bytesPerRow: 4 * w, space: space, bitmapInfo: format),
          let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { return false }
    context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    defer { withExtendedLifetime(context) {} }

    // The title and the Play key are gold, above and below the blue skyline.
    // Handle captures rotated in either direction and require the dark floor.
    var floor = 0, samples = 0
    var ink = [Int](repeating: 0, count: (min(w, h) + 4) / 5)
    for y in stride(from: 0, to: h, by: 5) {
        for x in stride(from: 0, to: w, by: 5) {
            let i = (y * w + x) * 4
            let r = Int(pixels[i]), g = Int(pixels[i + 1]), b = Int(pixels[i + 2])
            let row = w > h ? y : x
            if abs(r - 255) <= 12 && abs(g - 220) <= 12 && abs(b - 130) <= 12 {
                ink[row / 5] += 1
            }
            if abs(r - 24) <= 6 && abs(g - 22) <= 6 && abs(b - 30) <= 6 { floor += 1 }
            samples += 1
        }
    }
    let third = ink.count / 3
    let first = ink.prefix(third), last = ink.suffix(third)
    let width = (max(w, h) + 4) / 5
    let narrower = min(first.max() ?? 0, last.max() ?? 0)
    let filled = max(first.reduce(0, +), last.reduce(0, +))
    return narrower * 100 > width * 18 && filled * 1000 > samples * 23 && floor * 10 > samples
}

func startSimctl(_ args: [String], stdout: FileHandle? = nil) throws -> Process {
    let command = Process()
    command.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
    command.arguments = ["simctl"] + args
    if let stdout {
        command.standardOutput = stdout
        command.standardError = stdout
    }
    try command.run()
    return command
}

func simctl(_ args: String...) throws {
    let command = try startSimctl(args)
    command.waitUntilExit()
    guard command.terminationStatus == 0 else {
        throw NSError(domain: "simctl", code: Int(command.terminationStatus),
                      userInfo: [NSLocalizedDescriptionKey: args.joined(separator: " ")])
    }
}

guard CommandLine.arguments.count == 3 else {
    fatalError("Expected a simulator ID and a new output directory")
}
let device = CommandLine.arguments[1]
let output = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: false)
let bundle = "com.knightscroll.game"
let clock = ContinuousClock()
for trial in 1...2 {
    let image = output.appendingPathComponent("Title-\(trial).png")
    let log = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try Data().write(to: log, options: .withoutOverwriting)
    let stream = try FileHandle(forWritingTo: log)
    defer {
        try? stream.close()
        try? FileManager.default.removeItem(at: log)
    }
    // --console keeps simctl attached until termination. Only export our
    // three timestamps, never the rest of the application log.
    let start = clock.now
    print("Trial \(trial) request timestamp \(Date().timeIntervalSince1970)")
    let process = try startSimctl(["launch", "--console", device, bundle, "-profile-launch"], stdout: stream)
    while true {
        try simctl("io", device, "screenshot", "--type=png", image.path)
        let elapsed = start.duration(to: clock.now)
        let marks = String(decoding: try Data(contentsOf: log), as: UTF8.self).split(separator: "\n")
            .filter { $0.contains("KnightScroll clock |") }
        if showsTitle(image), marks.contains(where: { $0.contains("Second display callback") }) {
            for line in marks { print("Trial \(trial) \(line)") }
            print("KnightScroll direct launch \(trial). Title verified by \(elapsed) including capture.")
            break
        }
        guard process.isRunning, elapsed < .seconds(180) else {
            for line in marks { print("Trial \(trial) \(line)") }
            throw NSError(domain: "KnightScroll", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "No responsive KnightScroll title or Play key"])
        }
        try FileManager.default.removeItem(at: image)
    }
    try simctl("terminate", device, bundle)
    process.waitUntilExit()
}
