import AVFoundation
import Testing
@testable import Velos

/// 录屏结尾画面静止时，那一段也要有画面
struct RecordingEndTests {
    private func seconds(_ value: Double) -> CMTime { CMTime(seconds: value, preferredTimescale: 600) }

    @Test func 结尾静止时补一帧_放在结尾前一帧() throws {
        let time = try #require(ScreenRecorder.closingFrameTime(last: seconds(1.6), end: seconds(6.6), fps: 60))
        #expect(abs(time.seconds - (6.6 - 1.0 / 60)) < 0.001)
    }

    @Test func 刚写过一帧就停_不补() {
        #expect(ScreenRecorder.closingFrameTime(last: seconds(1.6), end: seconds(1.62), fps: 60) == nil)
        #expect(ScreenRecorder.closingFrameTime(last: seconds(1.6), end: seconds(1.5), fps: 60) == nil)
    }

    /// 只靠 endSession 时系统不会把最后一帧延长到结尾；补一帧就会。系统哪天改了，这里会知道
    @Test func 补了一帧_画面和声音一样长() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("velos-end-\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: url) }
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264,
                                                                           AVVideoWidthKey: 64, AVVideoHeightKey: 64])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        #expect(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, 64, 64, kCVPixelFormatType_32BGRA, nil, &buffer)
        let pixels = try #require(buffer), end = seconds(5)
        for time in [seconds(0), seconds(0.1)] + [ScreenRecorder.closingFrameTime(last: seconds(0.1), end: end, fps: 60)].compactMap({ $0 }) {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            #expect(adaptor.append(pixels, withPresentationTime: time))
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: end)
        await writer.finishWriting()
        let track = try #require(try await AVURLAsset(url: url).loadTracks(withMediaType: .video).first)
        #expect(abs(try await track.load(.timeRange).duration.seconds - 5) < 0.02)
    }
}
