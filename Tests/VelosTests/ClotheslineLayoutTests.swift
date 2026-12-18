import CoreGraphics
import ImageIO
import Testing
@testable import Velos

/// 晾衣绳的排列：居中、间隔一致、挂不下时挤近一点但不出屏幕；绳子中间往下坠
@Suite struct ClotheslineLayoutTests {
    @Test func 照片居中_间隔一致() {
        let xs = (0..<3).map { ClotheslineLayout.x(index: $0, count: 3, width: 1440, visible: 8) }
        #expect(abs(xs[1] - 720) < 0.01)
        #expect(abs((xs[1] - xs[0]) - ClotheslineLayout.spacing) < 0.01)
    }

    /// 20 张、一屏 8 张：每一张都能滑到完整露出来的位置
    @Test(arguments: [0, 3, 7]) func 比一屏多时_每张都滑得到(pinned: Int) {
        let width: CGFloat = 1710, count = 20, visible = 8
        let end = ClotheslineLayout.maxScroll(count: count, visible: visible)
        func shown(_ index: Int, _ scroll: CGFloat) -> CGFloat {
            let x = ClotheslineLayout.x(index: index, count: count, width: width, visible: visible, scroll: scroll, pinned: pinned)
            #expect(scroll > 0 || index < count - 1 || x < width - ClotheslineLayout.cardWidth / 2)
            return ClotheslineLayout.visibility(x: x, index: index, count: count, width: width, visible: visible, pinned: pinned)
        }
        for index in 0..<count {
            let best = stride(from: 0, through: end, by: ClotheslineLayout.spacing).map { shown(index, $0) }.max() ?? 0
            #expect(best > 0.99, "第 \(index) 张滑不到")
        }
        #expect(shown(count - 1, 0) > 0.99)                        // 一放下来最新的就在
        if pinned == 0 { #expect(shown(count - visible - 1, 0) > 0.05) }   // 再早一张露个边，看得出左边还有
    }

    @Test func 屏幕越宽挂得越多() {
        #expect(ClotheslineLayout.capacity(width: 1440) > ClotheslineLayout.capacity(width: 800))
        // 再窄也至少 3 张，再宽最多 12 张
        #expect(ClotheslineLayout.capacity(width: 100) == 3)
        #expect(ClotheslineLayout.capacity(width: 10000) == 12)
    }

    @Test func 绳子中间最低_两头最高() {
        let w: CGFloat = 1440
        #expect(ClotheslineLayout.ropeY(x: w / 2, width: w) > ClotheslineLayout.ropeY(x: 10, width: w))
        #expect(ClotheslineLayout.ropeY(x: 0, width: w) == ClotheslineLayout.ropeTop)
    }

    @Test(arguments: [(3000, 60), (40, 3000), (1600, 20000), (800, 600), (1170, 2532), (5, 5)])
    func 再扁再长的图_按钮也放得下(width: Int, height: Int) {
        let photo = ClotheslineLayout.photoSize(for: CGSize(width: width, height: height))
        #expect(photo.width >= ClotheslineLayout.photoMinSize.width - 0.01 && photo.height >= ClotheslineLayout.photoMinSize.height - 0.01)
        #expect(photo.width <= ClotheslineLayout.photoMaxSize.width + 0.01 && photo.height <= ClotheslineLayout.photoMaxSize.height + 0.01)
        let card = CGRect(x: 0, y: 0, width: photo.width + CardFrame.inset * 2, height: photo.height + CardFrame.inset * 2)
        #expect(card.contains(CornerButton.hitRect) && CornerButton.hitRect.contains(CornerButton.frame))
    }

    @Test func 太长显示开头_太扁显示左边_一般的图显示整张() {
        #expect(ClotheslineLayout.shownRect(of: CGSize(width: 800, height: 600)) == CGRect(x: 0, y: 0, width: 800, height: 600))
        let long = ClotheslineLayout.shownRect(of: CGSize(width: 1600, height: 20000))
        #expect(long.origin == .zero && long.width == 1600 && long.height < 3000)
        let flat = ClotheslineLayout.shownRect(of: CGSize(width: 3000, height: 60))
        #expect(flat.origin == .zero && flat.height == 60 && flat.width < 200)
    }

    /// 浮着的窗口：比例不变，四边留的空就是规定的那么多，加上留边不超过最大尺寸
    @Test(arguments: [(1400, 900), (480, 340), (500, 800), (1200, 400)])
    func 浮着的窗口_卡片正好包住它(width: CGFloat, height: CGFloat) {
        let photo = ClotheslineLayout.photoSize(for: CGSize(width: width, height: height), floats: true), room = CardFrame.floatInsets
        let window = CGSize(width: photo.width - room.leading - room.trailing, height: photo.height - room.top - room.bottom)
        #expect(abs(window.width / window.height - width / height) < 0.001)
        #expect(photo.width <= ClotheslineLayout.photoMaxSize.width + 0.01 && photo.height <= ClotheslineLayout.photoMaxSize.height + 0.01)
    }

    @Test func 完整的窗口截图才浮在框里() throws {
        func plain(_ width: Int, _ height: Int) -> CGImage {
            let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
            context.setFillColor(CGColor(gray: 0.5, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            return context.makeImage()!
        }
        let window = try #require(ImageEncoder.rounded(plain(800, 600), radius: 24))
        #expect(CardFrame.floats(window))
        #expect(!CardFrame.floats(plain(800, 600)))                                                        // 框选的区域：铺满
        let shadowed = try #require(ImageEffects.windowWithShadow(window, scale: 2, cornerRadius: 24))
        #expect(!CardFrame.floats(shadowed))                                                               // 自己带阴影：原样放
        let long = try #require(ImageEncoder.rounded(plain(600, 4000), radius: 24))
        #expect(!CardFrame.floats(long))                                                                   // 只显示一部分：铺满
        // 卡片用的是缩略图，飞的时候用的是原图：两边判断要一样，落下时才不会跳
        for image in [window, long, plain(800, 600)] {
            let data = try #require(ScreenshotHistory.thumbnail(of: image))
            let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
            let thumbnail = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
            #expect(CardFrame.floats(thumbnail) == CardFrame.floats(image))
        }
    }
}
