import AppKit
import Testing
@testable import VelosOCRKit

/// 大画面分块识别：切块、接句子、去掉重复的行
struct TiledPageTests {
    private func line(_ text: String, x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat = 16) -> OCRLine {
        OCRLine(id: 0, text: text, box: CGRect(x: x, y: y, width: width, height: height), confidence: 1)
    }
    private func tile(_ x: CGFloat, _ y: CGFloat, _ lines: [OCRLine]) -> TiledPage.Tile {
        .init(rect: CGRect(x: x, y: y, width: 1400, height: 770), lines: lines)
    }

    @Test func 平时框选的大小不分块() {
        #expect(TiledPage.rects(for: CGSize(width: 800, height: 600)).isEmpty)
        #expect(TiledPage.rects(for: CGSize(width: 1200, height: 780)).isEmpty)
    }

    @Test(arguments: [CGSize(width: 1710, height: 1107), CGSize(width: 2560, height: 1440), CGSize(width: 3840, height: 2160),
                      CGSize(width: 5120, height: 1440), CGSize(width: 900, height: 3000)])
    func 块铺满整屏_不超过上限_相邻的有重叠(_ size: CGSize) {
        let rows = TiledPage.rects(for: size), all = rows.flatMap { $0 }
        #expect(all.reduce(CGRect.null) { $0.union($1) } == CGRect(origin: .zero, size: size))
        #expect(all.allSatisfy { $0.width <= TiledPage.largest.width + 1 && $0.height <= TiledPage.largest.height + 1 })
        for row in rows {
            for (a, b) in zip(row, row.dropFirst()) { #expect(a.maxX - b.minX >= TiledPage.overlap.width - 1) }
        }
        for (a, b) in zip(rows, rows.dropFirst()) { #expect(b[0].maxY - a[0].minY >= TiledPage.overlap.height - 1) }
    }

    @Test func 被切断的长句接回一行_切口旁边认错的字不要() {
        // 左块看到 1400 为止，最后半个字认错；右块从 1160 开始，第一个字认错
        let left = line("把屏幕上的内容截下来马上就能用文字识别x", x: 1000, y: 700, width: 400)
        let right = line("y马上就能用文字识别和翻译都在本机完成", x: 1160, y: 700, width: 400)
        let merged = TiledPage.merge([[tile(0, 670, [left]), tile(1160, 670, [right])]])
        #expect(merged.map(\.text) == ["把屏幕上的内容截下来马上就能用文字识别和翻译都在本机完成"])
        #expect(merged.first?.box == CGRect(x: 1000, y: 700, width: 560, height: 16))
    }

    @Test func 重叠处两边都认全的只留一份() {
        let same = line("保存", x: 1200, y: 700, width: 40)
        #expect(TiledPage.merge([[tile(0, 670, [same]), tile(1160, 670, [same])]]).count == 1)
        // 上下两块都看得到的一行，也只留一份
        #expect(TiledPage.merge([[tile(0, 670, [same])], [tile(0, 0, [same])]]).count == 1)
    }

    @Test func 左右两栏的字不混在一起() {
        let a = [line("左一", x: 100, y: 1000, width: 300), line("左二", x: 100, y: 970, width: 300)]
        let b = [line("右一", x: 1500, y: 1000, width: 300), line("右二", x: 1500, y: 970, width: 300)]
        #expect(TiledPage.merge([[tile(0, 670, a), tile(1160, 670, b)]]).map(\.text) == ["左一", "左二", "右一", "右二"])
    }

    @Test func 漏掉的行放回同一栏里原来的位置() {
        var lines = [line("左一", x: 100, y: 1000, width: 300), line("左三", x: 100, y: 940, width: 300),
                     line("右一", x: 1500, y: 1000, width: 300)]
        TiledPage.insert(line("左二", x: 100, y: 970, width: 300), into: &lines)
        #expect(lines.map(\.text) == ["左一", "左二", "左三", "右一"])
    }

    /// 2560×1440 的一整屏，四处散着 12 号小字
    private func screen(_ texts: [(String, CGPoint)], upsideDown: Bool = false) throws -> CGImage {
        let context = try #require(CGContext(data: nil, width: 2560, height: 1440, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 2560, height: 1440))
        if upsideDown {
            context.translateBy(x: 2560, y: 1440)
            context.rotate(by: .pi)
        }
        for (text, point) in texts {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
                .font: NSFont.systemFont(ofSize: 12), .foregroundColor: CGColor(gray: 0, alpha: 1)]))
            context.textPosition = point
            CTLineDraw(line, context)
        }
        return try #require(context.makeImage())
    }

    private let texts: [(String, CGPoint)] = [
        ("Open the settings window", CGPoint(x: 40, y: 1400)), ("Share this picture with friends", CGPoint(x: 2300, y: 1400)),
        ("Every sentence crosses the border between two parts of the screen", CGPoint(x: 860, y: 720)),
        ("Save the current document", CGPoint(x: 40, y: 30)), ("Nothing leaves your computer", CGPoint(x: 2300, y: 30)),
    ]

    /// 查的是一行不漏、不多，长句不断。个别字母认错不算：那是系统的识别模型，每版 macOS 不一样
    /// （macOS 26 会把 of 认成 or），最多容许十分之一
    @Test func 大屏幕上的小字认得全() async throws {
        let result = try await TextRecognizer().recognize(try screen(texts), pointSize: CGSize(width: 2560, height: 1440))
        #expect(result.lines.count == texts.count)
        for (text, _) in texts {
            #expect(result.lines.contains { isSameSentence($0.text, text) }, "没认全：\(text)")
        }
    }

    private func isSameSentence(_ a: String, _ b: String) -> Bool {
        let changes = Array(a).difference(from: Array(b))
        return max(changes.insertions.count, changes.removals.count) <= b.count / 10
    }

    @Test func 判断是不是同一句_少半截的不算() {
        let sentence = "Every sentence crosses the border between two parts of the screen"
        #expect(isSameSentence("every sentence crosses the border between two parts or the screen", sentence))
        #expect(!isSameSentence("Every sentence crosses the border between two parts", sentence))
        #expect(!isSameSentence("Every sentence crosses the border the border between two parts of the screen", sentence))
    }

    @Test func 整张图是倒着的_照样认得() async throws {
        let result = try await TextRecognizer().recognize(try screen(texts, upsideDown: true), pointSize: CGSize(width: 2560, height: 1440))
        #expect(result.text.contains("Open the settings window"))
    }
}
