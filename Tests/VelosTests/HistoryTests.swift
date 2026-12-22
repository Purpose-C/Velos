import AppKit
import ImageIO
import Synchronization
import Testing
import VelosOCRKit
@testable import Velos

/// 丢过图的几个地方：都用合成图片、临时文件夹，不碰用户的文件
@Suite(.serialized) @MainActor struct HistoryTests {
    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("velos-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// 每个 seed 一张不同的图
    private func picture(_ seed: Int, width: Int = 400, height: Int = 260) -> CGImage {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.displayP3)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        for i in 0..<60 {
            context.setFillColor(CGColor(red: CGFloat((seed * 37 + i * 11) % 255) / 255, green: CGFloat(i) / 60, blue: 0.4, alpha: 1))
            context.fill(CGRect(x: (seed * 13 + i * 29) % width, y: (i * 17) % height, width: 23, height: 9))
        }
        return context.makeImage()!
    }

    private func hang(_ image: CGImage, date: Date = Date()) throws {
        let png = try #require(ImageEncoder.encode(image, format: .png, quality: 1, scale: 2))
        ScreenshotHistory.write(png: png, image: image, scale: 2, date: date)
    }

    @Test func 同一毫秒挂上几张_一张不少() throws {
        ScreenshotHistory.debugDirectory = try folder()
        let now = Date()
        for seed in 0..<5 { try hang(picture(seed), date: now) }
        #expect(ScreenshotHistory.entries().count == 5)
    }

    @Test func 选几张一起保存_一张不少() async throws {
        ScreenshotHistory.debugDirectory = try folder()
        let output = try folder()
        ScreenshotOutput.dryRunDirectory = output
        defer { ScreenshotOutput.dryRunDirectory = nil }
        for round in 0..<5 {
            let captures = (0..<6).map { CapturedImage(image: picture(round * 10 + $0), scale: 2, sourceRect: .zero) }
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                var left = captures.count
                for capture in captures {
                    ScreenshotOutput.save(capture) { _ in
                        left -= 1
                        if left == 0 { done.resume() }
                    }
                }
            }
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: output.path).count == 30)
    }

    @Test func 取消钉住很旧的图_不会消失_挪到最新() throws {
        ScreenshotHistory.debugDirectory = try folder()
        let start = Date().addingTimeInterval(-10_000)
        try hang(picture(0), date: start)
        ScreenshotHistory.shared.setPinned(ScreenshotHistory.entries(), true)
        for seed in 1...30 { try hang(picture(seed), date: start.addingTimeInterval(Double(seed))) }
        let old = ScreenshotHistory.entries().first { $0.pinned }
        let pinned = try #require(old)
        ScreenshotHistory.shared.setPinned([pinned], false, visible: 8)
        let newest = try #require(ScreenshotHistory.entries().first)
        #expect(!newest.pinned)
        #expect(ScreenshotHistory.shared.image(for: newest).flatMap(ScreenshotHistory.pixelHash) == ScreenshotHistory.pixelHash(picture(0)))
        #expect(FileManager.default.fileExists(atPath: newest.thumbnailURL.path))
    }

    @Test func 超出保留数量_最旧的走_钉住的留着() throws {
        ScreenshotHistory.debugDirectory = try folder()
        let start = Date().addingTimeInterval(-10_000), keep = ScreenshotHistory.retention
        try hang(picture(0), date: start)
        ScreenshotHistory.shared.setPinned(ScreenshotHistory.entries(), true)
        for seed in 1...(keep + 5) { try hang(picture(seed), date: start.addingTimeInterval(Double(seed))) }
        let left = ScreenshotHistory.entries()
        #expect(left.count == keep + 1 && left.filter(\.pinned).count == 1)
        #expect(ScreenshotHistory.keep(0) == 25 && ScreenshotHistory.keep(50) == 50 && ScreenshotHistory.keep(7) == 25)
    }

    @Test func 取消钉住不久前的图_还是同一张_回到按时间该在的位置() throws {
        ScreenshotHistory.debugDirectory = try folder()
        let start = Date().addingTimeInterval(-100)
        for seed in 0..<4 { try hang(picture(seed), date: start.addingTimeInterval(Double(seed))) }
        let before = ScreenshotHistory.entries()
        for entry in before {   // 每个位置都试：最新的、中间的、最旧的
            ScreenshotHistory.shared.setPinned([entry], true)
            ScreenshotHistory.shared.setPinned([entry], false, visible: 8)
            #expect(ScreenshotHistory.entries() == before)
        }
    }

    @Test func 钉住和取消钉住_卡片不重新挂() throws {
        ScreenshotHistory.debugDirectory = try folder()
        try hang(picture(0))
        let model = ClotheslineModel()
        model.reload()
        let card = try #require(model.items.first)
        for pinned in [true, false] {
            ScreenshotHistory.shared.setPinned([card.entry], pinned, visible: 8)
            model.reload()
            #expect(model.items.map(\.id) == [card.id])          // 同一张卡片：不会消失再落下来
            #expect(model.items.first?.thumb === card.thumb)     // 同一张图：不会闪
            #expect(model.items.first?.pinned == pinned)
        }
    }

    @Test func 在访达里移动存好的文件_绳上的不受影响() throws {
        ScreenshotHistory.debugDirectory = try folder()
        let place = try folder(), image = picture(1)
        try hang(image)
        let file = place.appendingPathComponent("a.png")
        try Data("x".utf8).write(to: file)
        ScreenshotHistory.noteSaved(file, image: image)
        #expect(ScreenshotHistory.shared.savedFiles(for: ScreenshotHistory.entries()).count == 1)
        try FileManager.default.moveItem(at: file, to: place.appendingPathComponent("改了名.png"))
        #expect(ScreenshotHistory.entries().count == 1)
        #expect(ScreenshotHistory.shared.savedFiles(for: ScreenshotHistory.entries()).isEmpty)
    }

    @Test func 旧版挂的录屏替身拿掉_原文件不动() throws {
        let directory = try folder(), video = try folder().appendingPathComponent("录屏.mp4")
        ScreenshotHistory.debugDirectory = directory
        try Data("video".utf8).write(to: video)
        try hang(picture(1))
        let link = directory.appendingPathComponent("20261201-120000-000@1x.mp4")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: video)
        ScreenshotHistory.removeLegacyLinks()
        #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: link.path)) == nil)
        #expect(FileManager.default.fileExists(atPath: video.path))
        #expect(ScreenshotHistory.entries().count == 1)
    }

    @Test func PNG像素和DPI不变() throws {
        let image = picture(3)
        let data = try #require(ImageEncoder.encode(image, format: .png, quality: 1, scale: 2))
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let back = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(ScreenshotHistory.pixelHash(back) == ScreenshotHistory.pixelHash(image))
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        #expect(abs((properties?[kCGImagePropertyDPIWidth] as? Double ?? 0) - 144) < 0.5)
        #expect(back.colorSpace?.name == CGColorSpace.displayP3)
    }
}

@Suite(.serialized) @MainActor struct TranslationSwitchTests {
    @Test func 换了引擎_先选的慢结果不会盖掉后选的() async throws {
        let returned = Mutex<Set<EngineID>>([])
        EngineID.debugOnline = { engine, _ in
            try? await Task.sleep(for: .milliseconds(engine == .deepl ? 300 : 30))
            returned.withLock { _ = $0.insert(engine) }
            return engine.rawValue
        }
        defer { EngineID.debugOnline = nil }
        let result = OCRResult(text: "hello world, this is a test", language: .english, confidence: 1, lines: [])
        let model = TranslationModel(result: result, recognitionTime: .zero)
        model.use(.deepl)
        try await Task.sleep(for: .milliseconds(20))
        model.use(.baidu)
        // 等两个都回来了再看，不等固定的时间：同时跑着别的测试，忙的时候会来不及
        for _ in 0..<250 where returned.withLock({ $0.count }) < 2 || model.status != .done {
            try await Task.sleep(for: .milliseconds(20))
        }
        try await Task.sleep(for: .milliseconds(50))
        #expect(model.engine == .baidu)
        #expect(model.translation == EngineID.baidu.rawValue)
        #expect(model.status == .done)
    }

    @Test func 指定的识别语言会传给识别服务() throws {
        var options = TextRecognizer.Options()
        options.language = .japanese
        let sent = try JSONEncoder().encode(OCRRequest(pointSize: .zero, options: options))
        #expect(try JSONDecoder().decode(OCRRequest.self, from: sent).options.language == .japanese)
    }

    @Test func 长截图选区对齐到整点_不超出原来的选区() {
        let selection = CGRect(x: 100.5, y: 200.5, width: 1609.5, height: 906.5)   // 右上角正好在 1710×1107 屏幕的角上
        let region = LongCaptureSession.wholePoints(selection)
        #expect(region == CGRect(x: 101, y: 201, width: 1609, height: 906))
        #expect(selection.contains(region))
    }
}
