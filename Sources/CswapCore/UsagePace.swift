import Foundation
import StatSwiftNonparametricRegression

/// How fast this Mac uses tokens now, in units per second, from the use per time bin.
package struct UsagePace: Codable, Equatable, Sendable {
    package let rate: Double
    /// The standard error of `rate`.
    package let error: Double

    package static let binMinutes = 5
    /// The shown range is the pace plus and minus this many standard errors. In `replay-evaluation` it contained
    /// the use of the next hour 81% of the time; two standard errors contained only 64%, because the
    /// standard error does not cover that the pace itself changes.
    package static let rangeErrors = 3.5
    /// How far back bins are used.
    static let historyHours = 24
    /// Candidate bandwidths in minutes. GCV chooses, nearly always the smallest: use in neighbouring bins
    /// is correlated, which GCV takes for signal. Below 20 minutes that made worse predictions in `replay-evaluation`.
    package static let bandwidths: [Double] = [20, 30, 45, 60, 90, 120, 180, 240, 360, 720]

    /// Nadaraya–Watson regression with a Gaussian kernel at the end of the last bin, bandwidth by GCV.
    /// `bins` holds the use per bin, oldest first, with zeros. nil when it cannot be estimated.
    package static func now(bins: [Double], bandwidths: [Double] = bandwidths) -> UsagePace? {
        guard let model = model(bins),
              let best = try? model.generalizedCrossValidation(bandwidths.map { .fixed($0) }).best,
              let variance = best.residualVariance,
              let fit = try? model.fit(at: 0, bandwidth: best.bandwidth), fit.effectiveCount > 0
        else { return nil }
        let seconds = Double(binMinutes) * 60
        return UsagePace(rate: fit.estimate / seconds, error: (variance / fit.effectiveCount).squareRoot() / seconds)
    }

    /// The bandwidth that GCV chooses, in minutes.
    package static func bandwidth(bins: [Double], among bandwidths: [Double]) -> Double? {
        guard let best = try? model(bins)?.generalizedCrossValidation(bandwidths.map { .fixed($0) }).best,
              case .fixed(let minutes) = best.bandwidth else { return nil }
        return minutes
    }

    private static func model(_ bins: [Double]) -> KernelRegression? {
        guard bins.count > 2 else { return nil }
        return try? KernelRegression(x: bins.indices.map { (Double($0 - bins.count) + 0.5) * Double(binMinutes) }, y: bins)
    }
}
