import AppKit
import AVKit

/// 录屏预览窗口：单击录屏缩略图打开，用系统播放器（AVPlayerView）播放。
/// 窗口关闭后播放器立即释放，不占内存。
@MainActor
final class VideoPreviewWindowController: NSWindowController, NSWindowDelegate {
    private static var openControllers: [VideoPreviewWindowController] = []

    let url: URL
    private let playerView = AVPlayerView()

    /// 打开（同一个文件已经打开时直接提到最前）
    /// - Parameter videoSize: 视频的显示尺寸（点）
    @discardableResult
    static func show(_ url: URL, videoSize: CGSize) -> VideoPreviewWindowController {
        let controller = openControllers.first { $0.url == url } ?? {
            let controller = VideoPreviewWindowController(url: url, videoSize: videoSize)
            openControllers.append(controller)
            return controller
        }()
        controller.window?.bringToFront()
        controller.playerView.player?.play()
        return controller
    }

    /// 文件被删除时关闭对应的预览
    static func close(for url: URL) {
        openControllers.first { $0.url == url }?.close()
    }

    /// 再窄播放控件就挤坏了
    private static let narrowest: CGFloat = 320

    /// 打开时多大：按视频比例放进屏幕可用区域的 75% 以内；小的放大到 480 宽，但不超出这个范围。
    /// 又窄又高的视频只留够播放控件的宽度，两边是黑的
    static func contentSize(video: CGSize, visible: CGSize) -> CGSize {
        let room = min(visible.width * 0.75 / video.width, visible.height * 0.75 / video.height)
        let factor = min(room, max(1, 480 / video.width))
        return CGSize(width: max(video.width * factor, narrowest).rounded(), height: (video.height * factor).rounded())
    }

    private init(url: URL, videoSize: CGSize) {
        self.url = url
        let size = videoSize.width > 0 && videoSize.height > 0 ? videoSize : CGSize(width: 16, height: 9)
        let content = Self.contentSize(video: size, visible: NSScreen.forNewWindow.visibleFrame.size)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: content),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = url.lastPathComponent
        window.identifier = .velosCapturable
        window.appearance = .velos
        window.allowFullScreen()
        window.isReleasedWhenClosed = false
        // 拖边缘时保持视频的比例；两边有黑边的（又窄又高）随便拉
        let narrow = content.width * size.height > content.height * size.width + size.height
        if !narrow { window.contentAspectRatio = size }
        window.contentMinSize = CGSize(width: Self.narrowest, height: narrow ? 240 : (Self.narrowest * size.height / size.width).rounded())
        window.centerOnScreen()

        playerView.player = AVPlayer(url: url)
        playerView.controlsStyle = .floating
        playerView.showsFullScreenToggleButton = true
        window.contentView = playerView

        // 标题栏右侧：在访达中显示
        let reveal = NSButton(title: "在访达中显示", image: NSImage(systemSymbolName: "folder", accessibilityDescription: nil)!,
                              target: nil, action: nil)
        reveal.bezelStyle = .accessoryBarAction
        reveal.controlSize = .small
        reveal.imagePosition = .imageLeading
        let accessory = NSTitlebarAccessoryViewController()
        let container = NSView(frame: CGRect(x: 0, y: 0, width: reveal.fittingSize.width + 12, height: 28))
        reveal.frame = CGRect(x: 0, y: (28 - reveal.fittingSize.height) / 2, width: reveal.fittingSize.width, height: reveal.fittingSize.height)
        container.addSubview(reveal)
        accessory.view = container
        accessory.layoutAttribute = .trailing
        window.addTitlebarAccessoryViewController(accessory)

        super.init(window: window)
        window.delegate = self
        reveal.target = self
        reveal.action = #selector(revealInFinder)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func revealInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func windowWillClose(_ notification: Notification) {
        playerView.player?.pause()
        playerView.player = nil
        Self.openControllers.removeAll { $0 === self }
        if let window { FrontmostAppGuard.returnAfterClosing(window) }
    }

    #if DEBUG
    static var debugOpenCount: Int { openControllers.count }
    #endif
}
