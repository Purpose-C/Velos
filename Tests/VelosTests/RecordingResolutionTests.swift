import Testing
@testable import Velos

/// 录屏画质按分辨率分档：超过的按比例缩小，不放大
@Suite struct RecordingResolutionTests {
    private func size(_ resolution: RecordingResolution, _ width: Int, _ height: Int) -> [Int] {
        let size = resolution.size(fitting: width, height)
        return [size.width, size.height]
    }

    @Test func 原始_有多少像素录多少() {
        #expect(size(.native, 3420, 2214) == [3420, 2214])
        #expect(size(.native, 5120, 2880) == [5120, 2880])
    }

    @Test func 超过的按比例缩小() {
        #expect(size(.p1080, 2560, 1440) == [1920, 1080])
        #expect(size(.p1080, 3420, 2214) == [1668, 1080])
        #expect(size(.p1440, 3840, 2160) == [2560, 1440])
    }

    @Test func 小的不放大() {
        #expect(size(.p1080, 800, 600) == [800, 600])
        #expect(size(.p1440, 2560, 1440) == [2560, 1440])
    }

    @Test func 竖着的按竖着的1080p算() {
        #expect(size(.p1080, 1440, 2560) == [1080, 1920])
        #expect(size(.p1080, 1000, 1800) == [1000, 1800])
    }

    @Test func 宽高都是偶数() {
        for resolution in RecordingResolution.allCases {
            for (width, height) in [(3420, 2214), (2002, 1234), (2, 2), (4000, 302)] {
                let size = resolution.size(fitting: width, height)
                #expect(size.width % 2 == 0 && size.height % 2 == 0 && size.width >= 2 && size.height >= 2)
            }
        }
    }
}
