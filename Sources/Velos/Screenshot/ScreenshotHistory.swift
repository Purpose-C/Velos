import AppKit
import Combine
import CryptoKit
import ImageIO

/// 最近的截图，也就是晾衣绳上挂的东西。
///
/// - 只存在本机：~/Library/Application Support/<Velos 的标识>/History，每张一个无损 PNG 加一个小缩略图
/// - 钉在绳上的（pinned.json 里记着文件名）不会因为数量超了被挤掉
/// - 除了钉住的，保留最新 25 / 50 / 100 张（设置里选，默认 25），更早的移到废纸篓
/// - 不占内存：平时不读取，只在放下晾衣绳时读缩略图
/// - 设置里关掉晾衣绳时，整个文件夹移到废纸篓（叫「晾衣绳上的截图 日期」，还能放回来）
/// - 文件名就是时间和缩放倍数，例如 20261114-140301-123@2x.png，不另存索引
@MainActor
final class ScreenshotHistory {
    static let shared = ScreenshotHistory()

    /// 保留几张（钉住的不算）
    nonisolated static var retention: Int { keep(AppIdentity.defaults.integer(forKey: "clotheslineKeep")) }
    /// 能选的张数，第一个是默认。不做「不限」：几百张一起挂，放下绳子会明显卡一下，也越来越像图库
    nonisolated static let keepChoices = [25, 50, 100]
    nonisolated static func keep(_ stored: Int) -> Int { keepChoices.contains(stored) ? stored : keepChoices[0] }
    /// 缩略图最长边（像素）：卡片约 150 点宽，2x 屏上要 300 像素以上才清楚
    nonisolated static let thumbnailSize = 420

    /// 最近截图变了（新存了一张、取下、清空）：晾衣绳收到后重新读一遍
    static let didChange = Notification.Name("VelosScreenshotHistoryDidChange")

    nonisolated private static func postChange() {
        DispatchQueue.main.async { NotificationCenter.default.post(name: didChange, object: nil) }
    }

    struct Entry: Equatable {
        let url: URL
        let date: Date
        let scale: CGFloat
        /// 钉在绳上：不会被新的挤掉
        var pinned = false

        var thumbnailURL: URL { ScreenshotHistory.thumbnailURL(for: url) }
    }

    private var observer: AnyCancellable?

    #if DEBUG
    /// 自测：历史存到这里，不碰正式的历史文件夹
    nonisolated(unsafe) static var debugDirectory: URL?
    #endif

    private init() {}

    /// 关掉晾衣绳时移到废纸篓（设置进程里改的也会同步过来）
    func start() {
        observer = Preferences.shared.$clotheslineEnabled.removeDuplicates().dropFirst().sink { enabled in
            if !enabled { ScreenshotHistory.shared.moveAllToTrash() }
        }
    }

    nonisolated static var directory: URL {
        #if DEBUG
        if let debugDirectory { return debugDirectory }
        #endif
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent(AppIdentity.mainBundleID, isDirectory: true)
            .appendingPathComponent("History", isDirectory: true)
    }

    // MARK: - 记录

    /// 记下一张截图（在后台编码、写文件）。没开晾衣绳时什么都不做
    func record(_ image: CGImage, scale: CGFloat, date: Date = Date()) {
        guard Preferences.shared.historyEnabled else { return }
        Task.detached(priority: .utility) {
            guard let png = ImageEncoder.encode(image, format: .png, quality: 1, scale: scale) else { return }
            Self.write(png: png, image: image, scale: scale, date: date)
        }
    }

    /// 后台：写入 PNG 和缩略图，删掉超出数量的旧截图。已经有编码好的 PNG 时直接用（截图输出流程里调用）
    nonisolated static func write(png: Data, image: CGImage, scale: CGFloat, date: Date) {
        // 几张同时写：排队一张一张来，免得「同一张只挂一次」的记录写乱
        writeLock.lock()
        defer { writeLock.unlock() }
        let manager = FileManager.default
        do {
            try manager.createDirectory(at: directory, withIntermediateDirectories: true)
            let name = freeName(date: date, scale: scale)
            // 同一张图（像素完全一样）已经挂着：不再挂一份，把原来那张挪到最新（移到绳子最右边）
            let hash = pixelHash(image)
            var hashes = loadHashes()
            if let hash, let existing = hashes.first(where: { $0.value == hash })?.key,
               FileManager.default.fileExists(atPath: directory.appendingPathComponent(existing).path) {
                if existing != name { renameEntry(existing, to: name, hashes: &hashes) }
                saveHashes(hashes)
                Log.capture.notice("最近截图：这张已经挂着，挪到最新")
                postChange()
                return
            }
            let url = directory.appendingPathComponent(name)
            try png.write(to: url, options: .atomic)
            if let data = thumbnail(of: image) {
                try data.write(to: thumbnailURL(for: url), options: .atomic)
            }
            if let hash { hashes[name] = hash }
            prune()
            // 只留还在的文件的记录
            let names = Set((try? manager.contentsOfDirectory(atPath: directory.path)) ?? [])
            saveHashes(hashes.filter { names.contains($0.key) })
            postChange()
        } catch {
            Log.capture.error("最近截图写入失败：\(error.localizedDescription, privacy: .public)")
        }
    }

    /// 卡片上的缩略图（PNG）：太扁、太长的图只留显示出来的那一块，缩小后才清楚
    nonisolated static func thumbnail(of image: CGImage) -> Data? {
        let shown = ClotheslineLayout.shownRect(of: CGSize(width: image.width, height: image.height))
        guard let part = image.cropping(to: shown) else { return nil }
        let factor = CGFloat(max(part.width, part.height)) / CGFloat(thumbnailSize)
        return ImageEncoder.downscaled(part, by: max(1, factor)).flatMap {
            ImageEncoder.encode($0, format: .png, quality: 1, scale: 2)
        }
    }

    // MARK: - 同一张图只挂一次（移植自 Picline 的去重：按解码后的像素精确比较）

    nonisolated private static let writeLock = NSLock()
    nonisolated private static var hashesFile: URL { directory.appendingPathComponent("hashes.json") }

    /// 文件名 → 像素指纹
    nonisolated private static func loadHashes() -> [String: String] {
        guard let data = try? Data(contentsOf: hashesFile) else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
    }

    nonisolated private static func saveHashes(_ hashes: [String: String]) {
        try? JSONEncoder().encode(hashes).write(to: hashesFile, options: .atomic)
    }

    /// 像素指纹：画成统一的 sRGB 8 位 RGBA 再算 SHA-256（像素一样指纹就一样；
    /// 裁剪过、标注过、重新压缩过的算不同的图）
    // MARK: - 存成的文件（右键「在访达中显示」用）

    /// 截图存到截图文件夹的哪个文件：按像素指纹记（同一张图换了名字也找得到；改过的图指纹变了，就不再算存过）
    nonisolated private static var savedFilesFile: URL { directory.appendingPathComponent("saved.json") }

    /// 记下：这张图存成了这个文件
    nonisolated static func noteSaved(_ file: URL, image: CGImage) {
        guard let hash = pixelHash(image) else { return }
        writeLock.lock()
        defer { writeLock.unlock() }
        var saved = loadSavedFiles().filter { FileManager.default.fileExists(atPath: $0.value) }   // 顺手清掉已经不在的
        saved[hash] = file.path
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(saved).write(to: savedFilesFile, options: .atomic)
    }

    nonisolated private static func loadSavedFiles() -> [String: String] {
        (try? Data(contentsOf: savedFilesFile)).flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
    }

    /// 这几张存成了哪些文件（没存过、或存的文件已经不在了就没有）：键是绳上那张的 url
    func savedFiles(for entries: [Entry]) -> [URL: URL] {
        let hashes = Self.loadHashes()
        let saved = Self.loadSavedFiles()
        var result: [URL: URL] = [:]
        for entry in entries {
            guard let path = hashes[entry.url.lastPathComponent].flatMap({ saved[$0] }),
                  FileManager.default.fileExists(atPath: path) else { continue }
            result[entry.url] = URL(fileURLWithPath: path)
        }
        return result
    }

    nonisolated static func pixelHash(_ image: CGImage) -> String? {
        let width = image.width, height = image.height
        guard width > 0, height > 0,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { return nil }
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        var hasher = SHA256()
        withUnsafeBytes(of: (width, height)) { hasher.update(bufferPointer: $0) }
        hasher.update(bufferPointer: UnsafeRawBufferPointer(start: data, count: width * height * 4))
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// 改过的图（快速查看里标记、旋转）换新的指纹
    nonisolated static func updateHash(for name: String, image: CGImage) {
        writeLock.lock()
        defer { writeLock.unlock() }
        var hashes = loadHashes()
        hashes[name] = pixelHash(image)
        saveHashes(hashes)
    }

    /// 没被占用的文件名：同一毫秒来了两张时往后挪 1 毫秒，不互相覆盖
    nonisolated private static func freeName(date: Date, scale: CGFloat) -> String {
        var date = date
        while true {
            let name = fileName(date: date, scale: scale)
            if !FileManager.default.fileExists(atPath: directory.appendingPathComponent(name).path) { return name }
            date.addTimeInterval(0.001)
        }
    }

    /// 把已有的一张改成新的文件名（时间变成现在，挪到最新）；钉住的照样钉住
    nonisolated private static func renameEntry(_ old: String, to new: String, hashes: inout [String: String]) {
        let manager = FileManager.default
        let oldURL = directory.appendingPathComponent(old), newURL = directory.appendingPathComponent(new)
        guard (try? manager.moveItem(at: oldURL, to: newURL)) != nil else { return }
        try? manager.moveItem(at: thumbnailURL(for: oldURL), to: thumbnailURL(for: newURL))
        if let hash = hashes.removeValue(forKey: old) { hashes[new] = hash }
        var pinned = pinnedNames()
        if let index = pinned.firstIndex(of: old) {
            pinned[index] = new
            try? JSONEncoder().encode(pinned).write(to: pinnedFile, options: .atomic)
        }
    }

    /// 只留最新的 retention 张（钉住的不算、也不动），更早的原图移到废纸篓，还能找回来
    nonisolated private static func prune() {
        for old in entries().filter({ !$0.pinned }).dropFirst(retention) {
            #if DEBUG
            // 自测的图直接删掉，不放进用户的废纸篓
            if debugDirectory != nil { try? FileManager.default.removeItem(at: old.url) }
            #endif
            try? FileManager.default.trashItem(at: old.url, resultingItemURL: nil)
            try? FileManager.default.removeItem(at: old.thumbnailURL)
        }
    }

    /// 2.8.4 及以前录屏、GIF 也挂在绳上，存的是指向原文件的替身：只拿掉替身和它的缩略图，原文件不动
    nonisolated static func removeLegacyLinks() {
        let manager = FileManager.default
        let files = (try? manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files where ["mov", "mp4", "gif"].contains(file.pathExtension.lowercased())
            && (try? manager.destinationOfSymbolicLink(atPath: file.path)) != nil {
            try? manager.removeItem(at: file)
            try? manager.removeItem(at: thumbnailURL(for: file))
        }
    }

    // MARK: - 钉在绳上

    nonisolated private static var pinnedFile: URL { directory.appendingPathComponent("pinned.json") }

    nonisolated private static func pinnedNames() -> [String] {
        guard let data = try? Data(contentsOf: pinnedFile) else { return [] }
        return (try? JSONDecoder().decode([String].self, from: data)) ?? []
    }

    /// 钉住 / 取消钉住：钉住的挂在绳子最左边，不会被新的挤掉。
    /// 取消钉住后回到按时间该在的位置，还是同一张卡片（位置没变就不动）。
    /// - Parameter visible: 绳上挂得下几张。取消钉住的图太旧、回去就挂不下了：当作刚截的，挪到最右边，免得一取消就不见了；
    ///   拿去暂存撤销时不传
    func setPinned(_ entries: [Entry], _ pinned: Bool, visible: Int? = nil) {
        Self.writeLock.lock()
        defer { Self.writeLock.unlock() }
        let changed = Set(entries.map(\.url.lastPathComponent))
        var names = Self.pinnedNames().filter { !changed.contains($0) }
        if pinned { names += entries.map(\.url.lastPathComponent) }
        try? FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(names).write(to: Self.pinnedFile, options: .atomic)
        if !pinned, let visible {
            let tooOld = Self.entries().filter { !$0.pinned }.dropFirst(visible).filter { changed.contains($0.url.lastPathComponent) }
            if !tooOld.isEmpty {
                var hashes = Self.loadHashes()
                for entry in tooOld.reversed() {
                    Self.renameEntry(entry.url.lastPathComponent, to: Self.freeName(date: Date(), scale: entry.scale), hashes: &hashes)
                }
                Self.saveHashes(hashes)
            }
        }
        Self.postChange()
    }

    /// 绳上的东西变了（撤销取下等在外面改了文件夹）：通知晾衣绳重新读
    static func notifyChanged() { postChange() }

    // MARK: - 读取

    /// 最新的在前
    nonisolated static func entries() -> [Entry] {
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        else { return [] }
        let pinned = Set(pinnedNames())
        return files.compactMap(parse)
            .map { entry in
                var entry = entry
                entry.pinned = pinned.contains(entry.url.lastPathComponent)
                return entry
            }
            .sorted { $0.date > $1.date }
    }

    /// 钉住的，按钉上的先后
    nonisolated static func pinnedOrder() -> [String] { pinnedNames() }

    /// 解码出原图（钉图用）
    func image(for entry: Entry) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(entry.url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }

    // MARK: - 操作

    /// 重新复制到剪贴板（无损 PNG）
    func copy(_ entry: Entry) {
        var pasteboard = NSPasteboard.general
        #if DEBUG
        if ScreenshotOutput.dryRun { pasteboard = NSPasteboard(name: .init("local.velos.selftest")) }
        #endif
        guard let data = try? Data(contentsOf: entry.url) else { return }
        ClipboardWriter.write(png: data, to: pasteboard, onFirstRead: nil)
        Log.capture.notice("最近截图：已重新复制")
    }

    /// 钉到鼠标所在屏幕的中央，原像素、原大小（只有比整块屏幕还大才缩小，和普通钉图一样）
    @discardableResult
    func pin(_ entry: Entry) -> PinWindow? {
        guard let capture = capture(of: entry) else { return nil }
        return PinManager.shared.pin(capture)
    }

    /// 这张截图当作「刚截的」：原像素、原大小，位置在鼠标所在屏幕的正中（按整块屏幕居中，
    /// 不是菜单栏和程序坞之间那块：那块放不下一张整屏截图，会被缩小）
    func capture(of entry: Entry) -> CapturedImage? {
        guard let image = image(for: entry) else { return nil }
        let size = CGSize(width: CGFloat(image.width) / entry.scale, height: CGFloat(image.height) / entry.scale)
        let screen = (NSScreen.underMouse ?? NSScreen.main ?? NSScreen.screens[0]).frame
        let origin = CGPoint(x: (screen.midX - size.width / 2).rounded(), y: (screen.midY - size.height / 2).rounded())
        return CapturedImage(image: image, scale: entry.scale, sourceRect: CGRect(origin: origin, size: size))
    }

    /// 关掉晾衣绳时：整个文件夹移到废纸篓，不直接删——只是想暂时关一下的话，东西还能从废纸篓放回来。
    /// 先改名成「晾衣绳上的截图 2026-11-26 10.03.01」再移过去，在废纸篓里一眼认得出
    func moveAllToTrash() {
        let directory = Self.directory
        let name = SaveLocation.fileName(prefix: "晾衣绳上的截图", fileExtension: "", date: Date())
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
        Task.detached(priority: .utility) {
            let manager = FileManager.default
            guard manager.fileExists(atPath: directory.path) else { return }
            let renamed = directory.deletingLastPathComponent().appendingPathComponent(name, isDirectory: true)
            do {
                try manager.moveItem(at: directory, to: renamed)
                try manager.trashItem(at: renamed, resultingItemURL: nil)
            } catch {
                // 移不进废纸篓（例如改名失败）：原样留着，不删
                if manager.fileExists(atPath: renamed.path), !manager.fileExists(atPath: directory.path) {
                    try? manager.moveItem(at: renamed, to: directory)
                }
                Log.capture.error("最近截图：移到废纸篓失败 \(error.localizedDescription, privacy: .public)")
            }
            Self.postChange()
        }
        Log.capture.notice("最近截图：已移到废纸篓")
    }

    /// 清空（只给自测用：测试自己的临时文件夹）
    func clear() {
        let directory = Self.directory
        Task.detached(priority: .utility) {
            try? FileManager.default.removeItem(at: directory)
            Self.postChange()
        }
        Log.capture.notice("最近截图：已清空")
    }

    /// 在快速查看里标记、旋转过：把改好的图写回这张截图，重新生成缩略图（晾衣绳上的卡片跟着换）
    func replace(_ entry: Entry, withContentsOf url: URL) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let png = ImageEncoder.encode(image, format: .png, quality: 1, scale: entry.scale) else { return }
        Task.detached(priority: .userInitiated) {
            do {
                try png.write(to: entry.url, options: .atomic)
                if let data = Self.thumbnail(of: image) {
                    try data.write(to: entry.thumbnailURL, options: .atomic)
                }
                Self.updateHash(for: entry.url.lastPathComponent, image: image)
                Log.capture.notice("最近截图：快速查看里改过，已保存")
                await MainActor.run { NotificationCenter.default.post(name: Self.didChange, object: entry.url) }
            } catch {
                Log.capture.error("最近截图：保存修改失败 \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// 拖到别的 App、复制成文件时用的副本：文件名和保存的截图一样（「截图 2026-11-14 14.03.01.png」），
    /// 放在拖拽用的临时文件夹里（Velos 启动时清理一天前的）
    func sharingFile(for entry: Entry) -> URL? {
        let url = CapturedImage.sharingURL(key: entry.url.deletingPathExtension().lastPathComponent, date: entry.date)
        if FileManager.default.fileExists(atPath: url.path) { return url }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: entry.url, to: url)
            return url
        } catch {
            Log.capture.error("最近截图：准备拖拽文件失败 \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    // MARK: - 文件名

    nonisolated private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        return formatter
    }()

    nonisolated static func fileName(date: Date, scale: CGFloat) -> String {
        "\(formatter.string(from: date))@\(Int(scale.rounded()))x.png"
    }

    nonisolated static func thumbnailURL(for url: URL) -> URL {
        url.deletingPathExtension().appendingPathExtension("thumb")
    }

    /// 从文件名读出时间和缩放倍数；缩略图和别的文件返回 nil
    nonisolated static func parse(_ url: URL) -> Entry? {
        guard url.pathExtension == "png" else { return nil }
        let name = url.deletingPathExtension().lastPathComponent
        let parts = name.split(separator: "@")
        guard parts.count == 2, parts[1].hasSuffix("x"), let scale = Int(parts[1].dropLast()), scale > 0,
              let date = formatter.date(from: String(parts[0])) else { return nil }
        return Entry(url: url, date: date, scale: CGFloat(scale))
    }
}
