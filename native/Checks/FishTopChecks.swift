import Foundation
import KoiEngine

func registerFishTop() {
    check("spec-swim-speed-allows-18x") {
        expect(FishSpec(swimSpeed: 18).swimSpeed == 18, "18x kept")
        expect(FishSpec(swimSpeed: 40).swimSpeed == 18, "40x clamps to 18x")
        expect(FishSpec(swimSpeed: 0.1).swimSpeed == 0.45, "0.1x clamps to 0.45x")
    }

    check("store-swim-speed-sanitized-on-load") {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("koi-speed-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("pond-state.json")
        var state = SavedPondState.empty()
        state.customFish = [FishSpec(name: "Zip", swimSpeed: 18), FishSpec(name: "Nap", swimSpeed: 1)]
        PondStore(url: url).save(state)
        var json = try String(contentsOf: url, encoding: .utf8)
        json = json.replacingOccurrences(of: "\"swimSpeed\" : 18", with: "\"swimSpeed\" : 99")
        json = json.replacingOccurrences(of: "\"swimSpeed\" : 1,", with: "\"swimSpeed\" : 0.01,")
        try json.write(to: url, atomically: true, encoding: .utf8)
        let speeds = PondStore(url: url).load().customFish.map(\.swimSpeed).sorted()
        expect(speeds == [0.45, 18], "speeds clamped on load, got \(speeds)")
    }

    check("pond-fast-fish-stays-on-screen") {
        for speed in [9.0, 18.0] {
            let pond = Pond(width: 1600, height: 1000, dpr: 1, water: .pond)
            let spec = FishSpec(id: UUID(uuidString: "00000000-0000-0000-0000-000000000018")!, name: "Zoom", species: .koi, swimSpeed: speed)
            pond.loadRoster(custom: [spec], backgroundCount: 0, care: [:])
            var worst = 0.0
            for _ in 0..<(60 * 30) {
                pond.advance(1.0 / 30)
                guard let s = pond.fishSnapshots().first else { continue }
                worst = max(worst, -s.headY, s.headY - pond.vh)
            }
            expect(worst <= 0, "\(speed)x fish left the screen vertically by \(Int(worst)) px")
        }
    }
}
