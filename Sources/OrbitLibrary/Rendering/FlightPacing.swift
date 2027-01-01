/// One guided flight, timed immediately after the renderer commits each
/// drawable. Completion counts qualify the run, never timestamp a frame.
struct FlightPacing {
    enum Status: String, Encodable {
        case complete, interrupted, failed, renderError, timeout, gpuError, drainTimeout
    }

    struct Target: Encodable, Equatable {
        let frame, tick, width, height, samples: Int
    }

    struct Report: Encodable {
        var status = Status.interrupted
        var frames = 0
        var ticks = 0
        var flightSeconds = 0.0
        var intervalsMs = [Double]()
        var frameTicks = [Int]()
        var targets = [Target]()
        var stages = [String]()
        var won = false
        var failures = 0
        var voices = 0
        var gpuCompleted = 0
        var gpuErrors = 0
        var gpuPending = 0
    }

    private var report = Report()
    private var first: Double?
    private var last: Double?
    private(set) var measuring = false
    private(set) var stopped = false
    private var sent = false

    /// Ignore all title and warm-up frames. Reaching Dawn clears watching
    /// before the final draw, so include that submission explicitly.
    mutating func prepare(watching: Bool, complete: Bool) {
        guard !stopped else { return }
        if !measuring && watching {
            measuring = true
            report.frameTicks.reserveCapacity(6_000)
            report.intervalsMs.reserveCapacity(6_000)
        } else if measuring && !watching && !complete {
            stop(.interrupted)
        }
    }

    mutating func submitted(at time: Double, flight: Flight, width: Int, height: Int, samples: Int) {
        guard measuring, width > 0, height > 0 else { return }
        if let last { report.intervalsMs.append((time - last) * 1_000) }
        last = time
        if let first { report.flightSeconds = time - first }
        else { first = time }
        let target = report.targets.last
        if target?.width != width || target?.height != height || target?.samples != samples {
            report.targets.append(Target(frame: report.frames, tick: flight.tick, width: width,
                                         height: height, samples: samples))
        }
        report.frames += 1
        report.gpuPending += 1
        report.ticks = flight.tick
        report.frameTicks.append(flight.tick)
        let objective = flight.objective.rawValue
        if report.stages.last != objective { report.stages.append(objective) }
        report.won = flight.won
        report.failures = flight.failures
        report.voices = flight.lit.count
        if flight.reachedDawn {
            stop(report.voices == 6 && report.failures == 0 ? .complete : .failed)
        } else if report.flightSeconds >= 115 || report.frames >= 24_000 {
            // Bound the storage even on a clock that stops advancing.
            stop(.timeout)
        }
    }

    mutating func completed(success: Bool) {
        guard !sent, report.gpuPending > 0 else { return }
        report.gpuPending -= 1
        if success { report.gpuCompleted += 1 }
        else { report.gpuErrors += 1 }
    }

    mutating func stop(_ status: Status) {
        guard measuring else { return }
        measuring = false
        stopped = true
        report.status = status
    }

    /// Emit once. Never count a timeout as a successful completion.
    mutating func takeReport(expired: Bool = false) -> Report? {
        guard stopped, !sent, report.gpuPending == 0 || expired else { return nil }
        sent = true
        if report.gpuPending > 0 { report.status = .drainTimeout }
        else if report.gpuErrors > 0 { report.status = .gpuError }
        defer { report = Report() }
        return report
    }
}
