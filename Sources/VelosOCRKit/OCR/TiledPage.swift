import CoreGraphics

/// 大画面分块识别。
///
/// Vision 会先把整张图缩小再认字，画面越大，小字缩得越糊（实测 12 号字）：长边 1600 点以内认得出 99%，
/// 2560×1440 的整块屏幕只剩一两成，3840×2160 一个字都认不出，而且和 1 倍、2 倍屏无关。
/// 所以大画面切成几块分别认，再拼回一页。相邻两块留一段重叠，被切断的长句靠重叠处相同的字接起来。
///
/// 坐标都用「点」，原点在左下角（和 Vision 一致，y 越大越靠上）。
enum TiledPage {
    /// 一块最大多少，超过就分块。要扁不要高：字多时 Vision 会把一些行倒着认（见 TextRecognizer.recognizeUpright），
    /// 块越高越容易，扁块加上白边实测都认得全。也不能太宽：加上白边超过 1500 点，小字又会缩糊
    static let largest = CGSize(width: 1200, height: 780)
    /// 每块四周补多宽的白边（占长边的比例）；还有倒着的行就换后一个再认
    static let margins: [CGFloat] = [0.12, 0.2]
    /// 相邻两块重叠多少：左右要放得下十几个字（用来接句子），上下要放得下一行大标题
    static let overlap = CGSize(width: 240, height: 100)

    /// 一块画面和里面认出的行（行的位置是整页里的「点」，不是 0~1）
    struct Tile {
        let rect: CGRect
        var lines: [OCRLine]
    }

    /// 从上到下一排排，每排从左到右；不用分块时返回空
    static func rects(for size: CGSize) -> [[CGRect]] {
        guard size.width > largest.width || size.height > largest.height else { return [] }
        let columns = split(size.width, largest: largest.width, overlap: overlap.width)
        let rows = split(size.height, largest: largest.height, overlap: overlap.height)
        return rows.reversed().map { row in
            columns.map { CGRect(x: $0.lowerBound, y: row.lowerBound, width: $0.upperBound - $0.lowerBound,
                                 height: row.upperBound - row.lowerBound) }
        }
    }

    /// 切成一样长的几段，相邻的重叠 overlap
    private static func split(_ length: CGFloat, largest: CGFloat, overlap: CGFloat) -> [ClosedRange<CGFloat>] {
        guard length > largest else { return [0...length] }
        let count = ((length - overlap) / (largest - overlap)).rounded(.up)
        let size = (length + (count - 1) * overlap) / count
        return (0..<Int(count)).map { index in
            let start = (CGFloat(index) * (size - overlap)).rounded(.down)
            return start...min(length, (start + size).rounded(.up))
        }
    }

    /// 拼回一页：先把每一排左右接起来，再把上下几排合起来。返回的位置还是「点」
    static func merge(_ rows: [[Tile]]) -> [OCRLine] {
        let strips = rows.compactMap { row -> Tile? in
            guard var strip = row.first else { return nil }
            for next in row.dropFirst() { strip = joinSideways(strip, next) }
            return strip
        }
        guard var page = strips.first else { return [] }
        for next in strips.dropFirst() { page = stack(page, next) }
        return page.lines.enumerated().map { OCRLine(id: $0, text: $1.text, box: $1.box, confidence: $1.confidence) }
    }

    // MARK: - 左右

    /// 左边一块和右边一块：重叠处两边都认到的只留一份，被切断的接成一行
    private static func joinSideways(_ left: Tile, _ right: Tile) -> Tile {
        var lines = left.lines
        for line in right.lines {
            var line = line
            var isCovered = false
            var place: Int?          // 接好的句子放回左边那一半原来的位置，两栏的字才不会混在一起
            // 重叠区之外的行不会和左边撞上
            for index in lines.indices.reversed() where isSameRow(lines[index].box, line.box) {
                let other = lines[index], slack = min(other.box.height, line.box.height) * 0.6
                if line.box.maxX <= other.box.maxX + slack, line.box.minX >= other.box.minX - slack {
                    isCovered = true          // 左边已经认全了，右边只看到后半截
                    break
                }
                lines.remove(at: index)       // 左边只看到前半截：用右边的，或者两截接起来
                place = index
                if other.box.minX < line.box.minX - slack { line = stitch(other, line) }
            }
            if !isCovered { lines.insert(line, at: min(place ?? lines.count, lines.count)) }
        }
        return Tile(rect: left.rect.union(right.rect), lines: lines)
    }

    /// 同一行，而且左右有重叠
    private static func isSameRow(_ a: CGRect, _ b: CGRect) -> Bool {
        let shared = a.intersection(b)
        return !shared.isNull && shared.width > 0 && shared.height > min(a.height, b.height) * 0.5
    }

    /// 把同一行的前半截和后半截接起来：找重叠处两边都认对的最长一段字，前面用左边的，后面用右边的
    /// （切口旁边的字可能只剩半个，认不准，这样正好都不用）
    static func stitch(_ left: OCRLine, _ right: OCRLine) -> OCRLine {
        let a = Array(left.text), b = Array(right.text)
        let shared = left.box.maxX - right.box.minX
        // 重叠处大概是左边的最后几个字、右边的前几个字；中英文宽窄不同，多看几个
        let from = max(0, index(in: a, at: 1 - shared / left.box.width) - 6)
        let upTo = min(b.count, index(in: b, at: shared / right.box.width) + 6)
        var best = (length: 0, a: 0, b: 0)
        var previous = [Int](repeating: 0, count: upTo + 1)
        for i in from..<a.count {
            var current = [Int](repeating: 0, count: upTo + 1)
            for j in 0..<upTo where a[i] == b[j] {
                current[j + 1] = previous[j] + 1
                if current[j + 1] > best.length { best = (current[j + 1], i + 1, j + 1) }
            }
            previous = current
        }
        let text: String
        if best.length >= 3 || (best.length == 2 && !a[best.a - 1].isASCII) {
            text = String(a[..<best.a]) + String(b[best.b...])
        } else {
            // 重叠处没有认得一样的字：按位置从正中间切
            let middle = right.box.minX + shared / 2
            text = String(a[..<index(in: a, at: (middle - left.box.minX) / left.box.width)])
                + String(b[index(in: b, at: (middle - right.box.minX) / right.box.width)...])
        }
        return OCRLine(id: left.id, text: text, box: left.box.union(right.box), confidence: min(left.confidence, right.confidence))
    }

    /// 一行字里，从左数占到这个比例的位置是第几个字（汉字、假名算两个字母宽）
    private static func index(in text: [Character], at fraction: CGFloat) -> Int {
        let widths = text.map { $0.isASCII ? 1.0 : 2.0 }
        let target = Double(fraction) * widths.reduce(0, +)
        var sum = 0.0
        for (index, width) in widths.enumerated() {
            if sum + width / 2 >= target { return index }
            sum += width
        }
        return text.count
    }

    // MARK: - 上下

    /// 上面一排和下面一排：重叠区从中间分开，上半归上面、下半归下面；刚好在中间的行两边都看得全，留一份
    private static func stack(_ upper: Tile, _ lower: Tile) -> Tile {
        let middle = (upper.rect.minY + lower.rect.maxY) / 2
        var kept = upper.lines.filter { $0.box.midY >= middle }
        let below = lower.lines.filter { $0.box.midY < middle }
        kept += below.filter { !isCovered($0.box, by: kept) }
        // 两边都以为归对方的：不能漏掉
        for line in upper.lines where line.box.midY < middle && !isCovered(line.box, by: kept) { insert(line, into: &kept) }
        for line in lower.lines where line.box.midY >= middle && !isCovered(line.box, by: kept) { insert(line, into: &kept) }
        return Tile(rect: upper.rect.union(lower.rect), lines: kept)
    }

    static func isCovered(_ box: CGRect, by lines: [OCRLine]) -> Bool {
        let shared = lines.reduce(CGFloat(0)) { sum, line in
            let part = line.box.intersection(box)
            return part.isNull ? sum : sum + part.width * part.height
        }
        return shared > box.width * box.height * 0.4
    }

    /// 把漏掉的一行放回去：插在同一栏里它下面那一行的前面
    static func insert(_ line: OCRLine, into lines: inout [OCRLine]) {
        let next = lines.firstIndex { $0.box.midY < line.box.midY && $0.box.minX < line.box.maxX && $0.box.maxX > line.box.minX }
        lines.insert(line, at: next ?? lines.count)
    }
}
