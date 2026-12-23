// 用 macOS 自带的快速查看看绳上的截图，思路来自 Tendedero（https://github.com/alejandrobujan/tendedero）的 QuickLook，
// Copyright (c) 2026 Alejandro Buján，MIT 许可证（全文见仓库根目录 THIRD_PARTY_NOTICES.md）。
// 改动：加了「按住空格看、松开就关」和「点按一下一直开着、再点按关上」。

import AppKit
import Carbon.HIToolbox
import Quartz

/// 晾衣绳上的空格键：用系统自带的「快速查看」（和访达里按空格一样）看截图。
///
/// - 按住空格：打开预览，松开就关，回到原来的地方
/// - 点按空格（预览出来前后很快就松开）：预览一直开着；再点按一次空格关上（Esc 也行）
/// - 预览开着时 ← → 看绳上前一张、后一张
///
/// 空格只在鼠标停在卡片上（或正看着预览）时借用：注册成临时的全局快捷键，这时按空格不会传给当前的 App；
/// 鼠标一离开卡片就还回去，平时打字完全不受影响。不需要辅助功能权限。
/// 预览窗口要成为焦点窗口才能接收 Esc、方向键，所以打开时把 Velos 切到前台，关上后把焦点还给原来的 App。
@MainActor
final class ClotheslineQuickLook: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    static let shared = ClotheslineQuickLook()

    /// 预览出来后按住超过这么久再松开 = 按住看；更短 = 点按（预览一直开着）
    nonisolated static let holdThreshold: TimeInterval = 0.3

    typealias Item = (entry: ScreenshotHistory.Entry, url: URL)
    /// 预览里能翻的图和各自的副本（文件名是「截图 2026-11-14 14.03.01.png」，预览标题好看）。
    /// 关上后也留着：缩回卡片的动画还要问，下次打开时换掉
    private var items: [Item] = []
    /// 正在看第几张
    private var current = 0
    /// 绳上现在挂着的全部（由晾衣绳提供）：按空格的那一刻才问，← → 可以翻
    var cards: (() -> [ScreenshotHistory.Entry])?
    /// 卡片在屏幕上的位置（由晾衣绳提供）：预览从这张卡片放大出来，关上时缩回到这里，和访达里一样
    var cardFrame: ((ScreenshotHistory.Entry) -> CGRect?)?
    /// 卡片上的缩略图：放大、缩回的动画里显示它
    var cardImage: ((ScreenshotHistory.Entry) -> NSImage?)?
    /// 鼠标停在哪张卡片上：按空格就看这张
    private var hovered: ScreenshotHistory.Entry?
    private var spaceKey: UInt32?
    /// 这次按下空格打开的预览出来的时刻（和按键的时刻是同一个钟）；nil 表示这次按下不是打开
    private var openedAt: TimeInterval?
    /// 打开预览前在前台的 App：关上后把焦点还回去
    private var frontmost: FrontmostAppGuard?
    /// 打开预览前正在打字的文字框（Velos 自己的窗口里）：关上后把键盘还给它
    private var typing: [NSTextView] = []

    /// 打开了、还没关。关上的动画放完之前窗口还在，所以自己记着，不只看窗口
    private var isShowing = false
    var isOpen: Bool { isShowing && QLPreviewPanel.shared().isVisible }

    private override init() {
        super.init()
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { note in
                guard note.object is QLPreviewPanel else { return }
                MainActor.assumeIsolated { ClotheslineQuickLook.shared.updateSpaceKey() }
            }
        }
    }

    // MARK: - 空格借还

    /// 鼠标停到了这张卡片上（nil 表示不在任何卡片上，或绳子收起了）：在卡片上或正看着预览时借用空格，否则还回去
    func pointerOver(_ entry: ScreenshotHistory.Entry?) {
        hovered = entry
        updateSpaceKey()
    }

    private func updateSpaceKey() {
        // 正按着打开的：等松开。松开以后只在键盘归预览时借：点到聊天窗口里对着图写回复，空格要打得出来，预览也不能因此关掉
        let wanted = hovered != nil || openedAt != nil || (isOpen && QLPreviewPanel.shared().isKeyWindow)
        if wanted, spaceKey == nil {
            spaceKey = HotkeyManager.shared.addTemporary(keyCode: kVK_Space, onRelease: { [weak self] in self?.spaceReleased(at: $0) }) {
                [weak self] in self?.spacePressed()
            }
        } else if !wanted, let number = spaceKey {
            HotkeyManager.shared.removeTemporary(number)
            spaceKey = nil
        }
    }

    private func spacePressed() {
        if isOpen {
            close()   // 预览开着（之前点按打开的）：这一下是关
        } else if let hovered {
            show(hovered)
        }
    }

    private func spaceReleased(at time: TimeInterval) {
        guard let openedAt else { return }
        self.openedAt = nil
        let held = Self.isHold(openedAt: openedAt, releasedAt: time)
        Log.capture.notice("晾衣绳：预览出来 \(time - openedAt, format: .fixed(precision: 2)) 秒后松开空格，\(held ? "关上" : "一直开着", privacy: .public)")
        if held { close() }
        updateSpaceKey()
    }

    /// 按住看还是点按：预览出来后又按了一会儿才松开，是按住看。
    /// - 从预览真正出来算起：系统打开预览要 0.1～0.5 秒，从按下就算的话，点按也会超过 holdThreshold，预览闪一下就没了
    /// - 松开的时刻要用按键自己带的，不用「轮到 Velos 处理」的时刻：慢一点的电脑上 Velos 正忙着打开预览，
    ///   处理得晚，点按也会被当成按住
    nonisolated static func isHold(openedAt: TimeInterval, releasedAt: TimeInterval) -> Bool {
        releasedAt - openedAt >= holdThreshold
    }

    // MARK: - 预览窗口

    private func show(_ entry: ScreenshotHistory.Entry) {
        guard let panel = QLPreviewPanel.shared(),
              let (items, index) = Self.previewable(cards?() ?? [], from: entry, copy: ScreenshotHistory.shared.sharingFile)
        else { return Log.capture.error("晾衣绳：指着的这张打不开预览") }
        self.items = items
        current = index
        editedBaseline = Self.modificationDates(items)
        if !FrontmostAppGuard.isFrontmost {
            frontmost = FrontmostAppGuard()
            NSApp.takeFront()
        }
        // 快速查看按响应链找谁来提供内容，问到 AppDelegate 就转给这里。但键盘在 Velos 自己的文字框里时（翻译窗口的原文、
        // 编辑窗口打字）先问到文字框，它会接过去，图就出不来：请它先放下键盘
        typing = NSApp.windows.compactMap { $0.isVisible ? $0.firstResponder as? NSTextView : nil }
        for editor in typing { editor.window?.makeFirstResponder(nil) }
        panel.collectionBehavior.insert(.fullScreenAuxiliary)   // 盖得在全屏 App 上面（系统默认不行，绳子自己是行的）
        panel.updateController()
        panel.reloadData()
        panel.currentPreviewItemIndex = index
        panel.makeKeyAndOrderFront(nil)
        isShowing = true
        openedAt = GetCurrentEventTime()
        updateSpaceKey()
        Log.capture.notice("晾衣绳：快速查看第 \(index + 1) 张")
    }

    /// 能翻的有哪些、从第几张看起。副本做不出来的（原图被清理软件删了、磁盘满了）跳过，不连累别的；指着的那张自己不行才打不开
    static func previewable(_ entries: [ScreenshotHistory.Entry], from hovered: ScreenshotHistory.Entry,
                            copy: (ScreenshotHistory.Entry) -> URL?) -> (items: [Item], index: Int)? {
        let items = entries.compactMap { entry in copy(entry).map { Item(entry: entry, url: $0) } }
        return items.firstIndex { $0.entry.url == hovered.url }.map { (items, $0) }
    }

    func close() {
        guard isShowing else { return }
        // close（而不是 orderOut）：系统会播放缩回到卡片的动画
        QLPreviewPanel.shared().close()
        didClose()
    }

    /// 预览关上了（空格、Esc、点关闭按钮）：焦点还给原来的 App，空格按需还回去
    private func didClose() {
        guard isShowing else { return }
        isShowing = false
        saveEdits()
        for editor in typing where editor.window?.firstResponder === editor.window { editor.window?.makeFirstResponder(editor) }
        typing = []
        // 看完：绳子多等几秒再收
        ClotheslineController.shared.lingerAfterAction()
        frontmost?.restorePreviousApp()   // 看的时候自己切到了别的 App：不抢回来
        frontmost = nil
        updateSpaceKey()
    }

    // MARK: - 标记、旋转后的保存

    /// 打开预览时各个文件的修改时间：关上时比一比，改过的（标记、旋转后系统直接存回这个文件）写回「最近截图」
    private var editedBaseline: [URL: Date?] = [:]

    private func saveEdits() {
        for item in items {
            guard let before = editedBaseline[item.url], Self.modificationDate(item.url) != before else { continue }
            ScreenshotHistory.shared.replace(item.entry, withContentsOf: item.url)
        }
        editedBaseline = Self.modificationDates(items)
    }

    private static func modificationDates(_ items: [Item]) -> [URL: Date?] {
        Dictionary(items.map { ($0.url, modificationDate($0.url)) }, uniquingKeysWith: { first, _ in first })
    }

    private static func modificationDate(_ url: URL) -> Date? {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    // MARK: - 响应链（AppDelegate 转过来）

    func take(_ panel: QLPreviewPanel) {
        panel.dataSource = self
        panel.delegate = self
        // 中途换过手的话系统会从第一张重新开始：指定回正在看的那张
        if items.indices.contains(current) { panel.currentPreviewItemIndex = current }
    }

    func release(_ panel: QLPreviewPanel) {
        saveEdits()
        panel.dataSource = nil
        panel.delegate = nil
        // Esc、关闭按钮关上的（空格关的已经收尾了）：缩回去的动画长短不一，等窗口真的不在了再收尾
        Task { @MainActor [weak self] in
            while let self, self.isShowing {
                if !panel.isVisible { return self.didClose() }
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }

    // MARK: QLPreviewPanelDataSource

    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        MainActor.assumeIsolated { items.count }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        MainActor.assumeIsolated { items.indices.contains(index) ? items[index].url as NSURL : nil }
    }

    // MARK: QLPreviewPanelDelegate

    /// 打开时从这张卡片放大出来、关上时缩回这里（返回 .zero 就是系统默认的淡入淡出）
    nonisolated func previewPanel(_ panel: QLPreviewPanel!, sourceFrameOnScreenFor item: QLPreviewItem!) -> NSRect {
        MainActor.assumeIsolated { entry(for: item).flatMap { cardFrame?($0) } ?? .zero }
    }

    /// 放大、缩回的动画里显示卡片上的缩略图
    nonisolated func previewPanel(_ panel: QLPreviewPanel!, transitionImageFor item: QLPreviewItem!,
                                  contentRect: UnsafeMutablePointer<NSRect>!) -> Any! {
        MainActor.assumeIsolated { entry(for: item).flatMap { cardImage?($0) } }
    }

    /// 允许「向左旋转」「标记」，和访达里一样。
    /// 注意：这是快速查看未公开的委托方法（公开的头文件里没有，访达用的就是它）。
    /// 以后系统改了名字，最坏情况是这两个按钮不再出现，其他照常
    @objc(previewPanel:canEditItem:)
    nonisolated func previewPanel(_ panel: QLPreviewPanel!, canEditItem item: QLPreviewItem!) -> Bool { true }

    private func entry(for item: QLPreviewItem?) -> ScreenshotHistory.Entry? {
        guard let url = item?.previewItemURL else { return nil }
        return items.first { $0.url == url }?.entry
    }

    /// ← → 看绳上前一张、后一张
    nonisolated func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        guard event.type == .keyDown, let panel else { return false }
        let step: Int
        switch Int(event.keyCode) {
        case kVK_LeftArrow: step = -1
        case kVK_RightArrow: step = 1
        default: return false
        }
        return MainActor.assumeIsolated {
            let next = panel.currentPreviewItemIndex + step
            if items.indices.contains(next) {
                current = next
                panel.currentPreviewItemIndex = next
            }
            return true
        }
    }
}
