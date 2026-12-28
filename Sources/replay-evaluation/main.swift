import CswapCore
import Foundation
import StatSwiftNonparametricRegression

// Replays this Mac's session logs: at many past moments, predicts the use of the next 30 and 60
// minutes from what had been logged by then, and compares ways to estimate the pace.
// Prints errors relative to the mean use, never counts, dates or names.
//
//   swift run -c release replay-evaluation [days] [history hours]

setvbuf(stdout, nil, _IOLBF, 0)
let arguments = CommandLine.arguments.dropFirst().compactMap(Double.init)
let days = arguments.first ?? 14
let history = (arguments.dropFirst().first ?? 24) * 60
let now = Date().timeIntervalSince1970
let begin = now - days * 86400

// MARK: - Requests

final class Collected: @unchecked Sendable {
    private let lock = NSLock()
    private var requests: [UInt64: LoggedRequest] = [:]
    func add(_ more: [LoggedRequest]) {
        lock.withLock { for request in more where requests[request.id].map({ $0.logged > request.logged }) ?? true { requests[request.id] = request } }
    }
    var all: [LoggedRequest] { lock.withLock { requests.values.sorted { $0.logged < $1.logged } } }
}

let folder = SessionLogFolder.standard(environment: ProcessInfo.processInfo.environment)
guard let files = folder.files(changedAfter: Date(timeIntervalSince1970: begin)) else { fatalError("no session logs") }
let collected = Collected()
let clock = ContinuousClock.now
let threads = 4
DispatchQueue.concurrentPerform(iterations: threads) { thread in
    let reader = SessionLogReader()
    for index in stride(from: thread, to: files.count, by: threads) {
        autoreleasepool {
            let file = open(files[index], O_RDONLY | O_CLOEXEC)
            guard file >= 0 else { return }
            defer { close(file) }
            _ = fcntl(file, F_NOCACHE, 1)
            var info = stat()
            fstat(file, &info)
            var found: [LoggedRequest] = []
            let start = SessionLogReader.offset(in: file, size: info.st_size, of: begin)
            _ = reader.read(file, from: .init(offset: start), since: begin) { found.append($0) }
            collected.add(found)
        }
    }
}
let requests = collected.all
print("read \(files.count) files in \(ContinuousClock.now - clock)")

// MARK: - Methods

/// Units per minute, from the bins before the moment and the average since the week began.
struct Method: Sendable {
    let name: String
    let rate: @Sendable (_ bins: [Double], _ weekAverage: Double) -> Double?
}

let width = Double(UsagePace.binMinutes)

let candidates: [Double] = [5, 7.5, 10, 15, 20, 30, 45, 60, 90, 120, 180, 240, 360, 720]

@Sendable func kernel(_ bins: [Double], from least: Double = 0, to most: Double = .infinity) -> Double? {
    UsagePace.now(bins: bins, bandwidths: candidates.filter { $0 >= least && $0 <= most }).map { $0.rate * 60 }
}

@Sendable func localLinear(_ bins: [Double]) -> Double? {
    let minutes = bins.indices.map { (Double($0 - bins.count) + 0.5) * width }
    guard let model = try? LocalLinearSmoother(x: minutes, y: bins),
          let best = try? model.generalizedCrossValidation(candidates.dropFirst().map { .fixed($0) }).best,
          let fit = try? model.fit(at: 0, bandwidth: best.bandwidth)
    else { return nil }
    return fit.estimate / width
}

@Sendable func last(_ minutes: Double, _ bins: [Double]) -> Double {
    let recent = bins.suffix(Int(minutes / width))
    return recent.reduce(0, +) / (Double(recent.count) * width)
}

let methods = [
    Method(name: "kernel, GCV") { bins, _ in kernel(bins) },
    Method(name: "kernel, GCV, at most 15 min") { bins, _ in kernel(bins, to: 15) },
    Method(name: "kernel, GCV, at most 60 min") { bins, _ in kernel(bins, to: 60) },
    Method(name: "kernel, GCV, at least 15 min") { bins, _ in kernel(bins, from: 15) },
    Method(name: "kernel, GCV, at least 20 min") { bins, _ in kernel(bins, from: 20) },
    Method(name: "kernel, GCV, at least 30 min") { bins, _ in kernel(bins, from: 30) },
    Method(name: "kernel, GCV, at least 45 min") { bins, _ in kernel(bins, from: 45) },
    Method(name: "kernel, GCV, at least 60 min") { bins, _ in kernel(bins, from: 60) },
    Method(name: "kernel, GCV, 30 to 60 min") { bins, _ in kernel(bins, from: 30, to: 60) },
    Method(name: "local linear, GCV") { bins, _ in localLinear(bins) },
    Method(name: "local linear, GCV, not below 0") { bins, _ in localLinear(bins).map { max(0, $0) } },
    Method(name: "average since the week began") { _, week in week },
    Method(name: "last 30 min") { bins, _ in last(30, bins) },
    Method(name: "last 60 min") { bins, _ in last(60, bins) },
]

// MARK: - Replay

let bySent = requests.sorted { $0.sent < $1.sent }
let sentTimes = bySent.map(\.sent)
let totals = bySent.reduce(into: [0.0]) { $0.append($0.last! + $1.units) }
func firstIndex(_ time: Double) -> Int {
    var low = 0, high = sentTimes.count
    while low < high { let middle = (low + high) / 2; if sentTimes[middle] < time { low = middle + 1 } else { high = middle } }
    return low
}
/// Units per minute of requests sent in this period.
func actual(_ from: Double, _ to: Double) -> Double { (totals[firstIndex(to)] - totals[firstIndex(from)]) / ((to - from) / 60) }

struct Moment: Sendable { let bins: [Double]; let week: Double; let next30: Double; let next60: Double }
var moments: [Moment] = []
var time = begin + max(history * 60, 86400)
while time < now - 3600 {
    defer { time += 900 }
    let start = time - history * 60
    var bins = [Double](repeating: 0, count: Int(history / width))
    // Only what had been logged by then: answers still being written are missing, as they are live.
    for request in bySent[firstIndex(start)..<firstIndex(time)] where request.logged <= time {
        bins[min(bins.count - 1, Int((request.sent - start) / (width * 60)))] += request.units
    }
    // Without use in the last hour there is nothing to warn about.
    guard bins.suffix(12).contains(where: { $0 > 0 }) else { continue }
    let week = begin + ((time - begin) / (7 * 86400)).rounded(.down) * 7 * 86400
    guard time - week >= 21600 else { continue }
    moments.append(Moment(bins: bins, week: actual(week, time), next30: actual(time, time + 1800), next60: actual(time, time + 3600)))
}
let all = moments
print("\(all.count) moments with use in the hour before, history \(Int(history / 60)) h")

final class Results: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [[Double?]]
    init(_ count: Int) { values = Array(repeating: [], count: count) }
    func set(_ index: Int, _ row: [Double?]) { lock.withLock { values[index] = row } }
    var rows: [[Double?]] { lock.withLock { values } }
}
let results = Results(all.count)
DispatchQueue.concurrentPerform(iterations: threads) { thread in
    for index in stride(from: thread, to: all.count, by: threads) {
        results.set(index, methods.map { $0.rate(all[index].bins, all[index].week) })
    }
}
let rows = results.rows

// Errors as a share of the mean use in the same periods.
func column(_ text: String) -> String { String(repeating: " ", count: max(1, 9 - text.count)) + text }
print("method" + String(repeating: " ", count: 28) + ["MAE 30", "RMSE 30", "bias 30", "MAE 60", "RMSE 60", "bias 60", "below 0", "none"].map(column).joined())
for (index, method) in methods.enumerated() {
    var cells: [String] = []
    for next in [\Moment.next30, \Moment.next60] {
        let pairs = zip(rows, all).compactMap { row, moment in row[index].map { ($0, moment[keyPath: next]) } }
        let mean = pairs.map(\.1).reduce(0, +) / Double(pairs.count)
        let errors = pairs.map { ($0 - $1) / mean }
        let n = Double(errors.count)
        cells += [errors.map(abs).reduce(0, +) / n, (errors.map { $0 * $0 }.reduce(0, +) / n).squareRoot(), errors.reduce(0, +) / n].map { String(format: "%.3f", $0) }
    }
    let share = { (test: (Double?) -> Bool) in String(format: "%.1f%%", 100 * Double(rows.filter { test($0[index]) }.count) / Double(rows.count)) }
    cells += [share { $0.map { $0 < 0 } ?? false }, share { $0 == nil }]
    print(method.name.padding(toLength: 34, withPad: " ", startingAt: 0) + cells.map(column).joined())
}

// How often the use of the next hour lay in a range of so many standard errors around the pace.
// The two halves of the replay show how much this depends on the period.
let paces = all.map { UsagePace.now(bins: $0.bins) }
print("next hour in the range: standard errors, inside, above, below, inside in the first and second half; median half-width / pace")
for multiplier in [UsagePace.rangeErrors, 1.5, 2, 2.5, 3, 3.5, 4, 5] {
    let sides = zip(all, paces).map { moment, pace -> Int in
        guard let pace else { return 1 }
        let off = moment.next60 - pace.rate * 60 // per minute
        return abs(off) <= multiplier * pace.error * 60 ? 0 : (off > 0 ? 1 : -1)
    }
    let share = { (sides: ArraySlice<Int>, side: Int) in 100 * Double(sides.filter { $0 == side }.count) / Double(sides.count) }
    let half = sides.count / 2
    let widths = paces.compactMap { $0 }.filter { $0.rate > 0 }.map { multiplier * $0.error / $0.rate }.sorted()
    print(String(format: "%4.1f %6.1f%% %6.1f%% %6.1f%% %6.1f%% %6.1f%%   %.2f", multiplier, share(sides[...], 0), share(sides[...], 1), share(sides[...], -1),
                 share(sides[..<half], 0), share(sides[half...], 0), widths[widths.count / 2]))
}
for least in [0, UsagePace.bandwidths[0]] {
    let chosen = all.map { UsagePace.bandwidth(bins: $0.bins, among: candidates.filter { $0 >= least }) ?? 0 }
    let shares = Dictionary(grouping: chosen) { $0 }.sorted { $0.key < $1.key }
        .map { String(format: "%g min %.0f%%", $0.key, 100 * Double($0.value.count) / Double(chosen.count)) }
    print("bandwidth chosen from \(Int(least)) min on: \(shares.joined(separator: ", "))")
}
let begun = ContinuousClock.now
for moment in all.prefix(20) { _ = UsagePace.now(bins: moment.bins) }
print("one estimate takes \((ContinuousClock.now - begun) / min(20, max(1, all.count)))")
