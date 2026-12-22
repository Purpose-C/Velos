import AppKit
import Testing
@testable import Velos

/// 编辑窗口跟着窗口大小自动缩放时的适配比例
@MainActor
@Suite struct EditorFitTests {
    @Test func 整张放得下取宽高里较小的比例() {
        let m = EditorZoomView.fitMagnification(desk: CGSize(width: 400, height: 300), clip: CGSize(width: 800, height: 450), axis: .all)
        #expect(m == 1.5)
    }

    @Test func 竖着长的长截图按宽度适配() {
        let m = EditorZoomView.fitMagnification(desk: CGSize(width: 400, height: 3000), clip: CGSize(width: 600, height: 500), axis: .width)
        #expect(m == 1.5)
    }

    @Test func 横着长的长截图按高度适配() {
        let m = EditorZoomView.fitMagnification(desk: CGSize(width: 3000, height: 200), clip: CGSize(width: 600, height: 100), axis: .height)
        #expect(m == 0.5)
    }

    @Test func 空的桌面不出错() {
        #expect(EditorZoomView.fitMagnification(desk: .zero, clip: CGSize(width: 10, height: 10), axis: .all) == 1)
    }

    // MARK: 拉窗口

    /// 打开时的样子：image 是图片大小，四周边距另算；view 是图片区域的大小
    private func makeZoomView(image: CGSize, view: CGSize, axis: EditorZoomView.FitAxis = .all) -> EditorZoomView {
        let zoom = EditorZoomView(frame: CGRect(origin: .zero, size: view), canvas: NSView(frame: CGRect(origin: .zero, size: image)),
                                  maxMagnification: 4)
        zoom.fitAxis = axis
        zoom.scrollToStart()
        return zoom
    }

    @Test func 拉窗口时图片跟着缩放_整张都看得见() {
        let zoom = makeZoomView(image: CGSize(width: 600, height: 400), view: CGSize(width: 660, height: 460))
        zoom.maxFitMagnification = 2   // 原图比显示的大一倍
        #expect(zoom.magnification == 1 && zoom.minMagnification == 1)
        // 一点一点往里拉、再往外拉，宽和高各来一遍：不冒出滚动条，也不切掉边，一直在正中间
        let steps = Array(stride(from: 660, through: 300, by: -7)) + Array(stride(from: 303, through: 1200, by: 7))
        for size in steps.map({ CGSize(width: $0, height: 460) }) + steps.map({ CGSize(width: 660, height: $0) }) {
            zoom.setFrameSize(size)
            let visible = zoom.contentView.documentVisibleRect
            #expect(visible.width > 659.9 && visible.height > 459.9, "\(size) 时只看得见 \(visible)")
            #expect(abs(visible.midX - 330) < 1 && abs(visible.midY - 230) < 1, "\(size) 时没居中 \(visible)")
        }
        zoom.setFrameSize(CGSize(width: 660, height: 460))
        #expect(zoom.magnification == 1)
        // 手动放大后滚动条回来（还是自己画的那种），缩到最小又拿掉
        zoom.zoom(by: 2)
        #expect(zoom.verticalScroller is DeskScroller && zoom.horizontalScroller is DeskScroller)
        #expect(zoom.contentView.frame.width < 650 && zoom.contentView.frame.height < 450)
        zoom.zoom(by: 0.1)
        #expect(zoom.contentView.frame.size == CGSize(width: 660, height: 460))
    }

    @Test func 窗口拉矮时长截图还停在最上面_也能缩到看全() {
        let width = 360 + NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)
        let zoom = makeZoomView(image: CGSize(width: 300, height: 3000), view: CGSize(width: width, height: 1100), axis: .width)
        zoom.setFrameSize(CGSize(width: width, height: 800))
        #expect(zoom.magnification == 1)
        #expect(zoom.contentView.frame.size == CGSize(width: 360, height: 800))   // 右边有滚动条，下面没有
        #expect(abs(zoom.contentView.documentVisibleRect.maxY - 3060) < 1, "\(zoom.contentView.documentVisibleRect)")
        for _ in 0..<20 { zoom.zoom(by: 0.8) }
        #expect(zoom.contentView.documentVisibleRect.height > 3059.9, "\(zoom.contentView.documentVisibleRect)")
    }

    @Test func 手动缩放过_拉窗口不改比例() {
        let zoom = makeZoomView(image: CGSize(width: 600, height: 400), view: CGSize(width: 660, height: 460))
        zoom.zoom(by: 1.25)
        zoom.setFrameSize(CGSize(width: 500, height: 400))
        #expect(zoom.magnification == 1.25)
        zoom.zoomToFit()
        #expect(abs(zoom.magnification - 500.0 / 660) < 0.001)
        // 窗口比图片大时按 ⌘0：图片在正中间
        zoom.setFrameSize(CGSize(width: 1000, height: 900))
        zoom.zoom(by: 2)
        zoom.zoomToFit()
        let visible = zoom.contentView.documentVisibleRect
        #expect(zoom.magnification == 1 && abs(visible.midX - 330) < 1 && abs(visible.midY - 230) < 1, "\(visible)")
    }
}

/// 录屏预览窗口打开时多大
@MainActor
@Suite struct VideoPreviewSizeTests {
    private let screen = CGSize(width: 1600, height: 1000)

    private func size(_ width: CGFloat, _ height: CGFloat) -> CGSize {
        VideoPreviewWindowController.contentSize(video: CGSize(width: width, height: height), visible: screen)
    }

    @Test func 大的缩进屏幕_小的放大到看得清() {
        #expect(size(1600, 900) == CGSize(width: 1200, height: 675))
        #expect(size(800, 450) == CGSize(width: 800, height: 450))
        #expect(size(240, 180) == CGSize(width: 480, height: 360))
    }

    @Test func 又窄又高的不超出屏幕() {
        #expect(size(390, 844) == CGSize(width: 347, height: 750))   // 手机形状的窗口
        #expect(size(100, 900) == CGSize(width: 320, height: 750))   // 只留够播放控件的宽度
    }
}
