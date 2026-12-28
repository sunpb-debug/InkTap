import Foundation

// Uses the normalized centroid and force-dependent smoothing from PencilPad.
// Reject capacitive touches and their release tails instead of using an anchor.
struct Track {
    var total = 0, full = 0, contacts = 0, blocked = 0, usable = 0
    var peak = 0.0, span = 0.0, longest = 0.0
    var threshold = 18.0
    var touching = false
    var guardUntil = -1.0
    var recent = [Reading]()
    var stable: Reading?
    var rejected = 0
    var last: Reading?
    mutating func lift() {
        recent.removeAll(keepingCapacity:true)
        last = nil
        stable = nil
    }
    mutating func countFrame(_ time:Double) {
        total += 1
        signalSlices.insert(min(119,max(0,Int((time-origin)*10))))
        perSecond[min(11,max(0,Int(time-origin)))][0] += 1
    }
    // A single erroneous centroid must not pull the smoothed path off course.
    // Use medians before smoothing, then limit displacement in time.
    mutating func screen(_ input:Reading) -> Reading? {
        if let prev = recent.last, input.time-prev.time > 0.065 || input.time < prev.time {
            lift()
        }
        guard (0...1).contains(input.x), (0...1).contains(input.y),
              input.force >= (last == nil ? threshold : threshold * 0.78) else {
            if input.force < threshold * 0.55 { lift() }
            rejected += 1
            return nil
        }
        recent.append(input)
        if recent.count > 3 { recent.removeFirst() }
        guard recent.count == 3 else { return nil }
        var candidate = recent[1]
        candidate.x = recent.map { $0.x }.sorted()[1]
        candidate.y = recent.map { $0.y }.sorted()[1]
        candidate.force = recent.map { $0.force }.sorted()[1]
        let neighborhood = recent.filter {
            hypot($0.x-candidate.x, $0.y-candidate.y) <= min(0.11, 0.029 + abs($0.time-candidate.time)*4.2)
        }
        guard neighborhood.count >= 2 else {
            rejected += 1
            return nil
        }
        if let p = stable {
            let dt = candidate.time - p.time
            let distance = hypot(p.x-candidate.x, p.y-candidate.y)
            if dt > 0.065 || distance > min(0.12, 0.023 + 4.4 * dt) {
                lift()
                recent.append(input)
                rejected += 1
                return nil
            }
            if distance < 0.0035 {
                candidate.x = p.x
                candidate.y = p.y
            }
        }
        stable = candidate
        return candidate
    }
    var firstTime = 0.0
    var minX = 1.0, maxX = 0.0, minY = 1.0, maxY = 0.0
    var signalSlices = Set<Int>()
    var usableSlices = Set<Int>()
    var continuous: Bool {
        usableSlices.count >= 90 && longest >= 1.2 && span > 0.18 && contacts == 0
    }
    var windows = Set<Int>()
    var origin = 0.0
    var perSecond = Array(repeating: Array(repeating: 0, count: 6), count: 12)
    var summary: String {
        "frames=\(full) force=\(total) touch=\(contacts) excluded=\(blocked) filtered=\(rejected) usable=\(usable) peak=\(Int(peak)) span=\(Int(span*100))% longest=\(String(format: "%.2f", longest))s bins=\(windows.sorted()) raw100ms=\(signalSlices.count)/120 ink100ms=\(usableSlices.count)/120 sustained=\(continuous)\n秒序：每秒的压力帧、峰值、轻阈值内点、标准阈值内点、有效点、越界点\n\(perSecond)"
    }
    var verdict: String {
        if continuous { return "多数时段有笔迹，请核对轨迹" }
        if contacts > 0 { return "有触碰干扰，请悬起手掌重试" }
        if total == 0 { return "未收到压力帧" }
        if usable == 0 { return "没有达到落笔条件的坐标" }
        if signalSlices.count < 85 { return "部分时段没有压力帧" }
        return "有效笔迹较短或断续"
    }
    mutating func accept(_ input: Input) -> (Reading, Bool)? {
        switch input {
        case .frame:
            full += 1
        case .contacts(let count, let time):
            if count > 0 || touching {
                lift()
                guardUntil = time + 0.16
            }
            touching = count > 0
            if touching { contacts += 1 }
        case .force(let r):
            countFrame(r.time)
            let bin = min(11, max(0, Int(r.time - origin)))
            let slice = min(119,max(0,Int((r.time - origin) * 10)))
            guard !touching, r.time >= guardUntil else { blocked += 1; return nil }
            guard r.force.isFinite, (0...10000).contains(r.force) else { return nil }
            peak = max(peak, r.force)
            perSecond[bin][1] = max(perSecond[bin][1],Int(r.force))
            if (0...1).contains(r.x), (0...1).contains(r.y) {
                if r.force >= 8 { perSecond[bin][2] += 1 }
                if r.force >= 18 { perSecond[bin][3] += 1 }
            } else { perSecond[bin][5] += 1 }
            guard var point = screen(r) else { return nil }
            let delta = point.time - (last?.time ?? -1)
            let begin = last == nil
            if let p = last {
                let gain = 1 - pow(0.85 - 0.5 * min(1, point.force / 100), max(1, min(6, delta * 120)))
                point.x = p.x + gain * (point.x - p.x)
                point.y = p.y + gain * (point.y - p.y)
            } else {
                firstTime = point.time
                minX = point.x; maxX = point.x; minY = point.y; maxY = point.y
            }
            minX = min(minX, point.x); maxX = max(maxX, point.x)
            minY = min(minY, point.y); maxY = max(maxY, point.y)
            let extent = max(maxX - minX, maxY - minY)
            let duration = point.time - firstTime
            longest = max(longest, duration)
            span = max(span, extent)
            usable += 1
            perSecond[bin][4] += 1
            windows.insert(bin)
            usableSlices.insert(slice)
            last = point
            return (point, begin)
        }
        return nil
    }
}
