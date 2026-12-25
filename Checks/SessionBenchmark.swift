import Foundation

/// Same synthetic workload for both builds. Only the classification function is timed.
@main
enum SessionBenchmark {
    static func main() {
        let event = Data(
            "{\"timestamp\":\"2026-01-01T12:00:00Z\",\"type\":\"event_msg\",\"payload\":{\"type\":\"task_started\"}}\n"
                .utf8)
        let unrelated = Data("{\"timestamp\":\"2026-01-01T12:00:00Z\",\"type\":\"other\",\"payload\":{}}\n".utf8)
        var batch = Data()
        for _ in 0..<4000 { batch.append(unrelated) }
        let inputs = [event, batch + event, event + batch, batch]
        for (index, input) in inputs.enumerated() {
            let repeats = index == 0 ? 5000 : 20
            var hits = 0
            var timings = [Double]()
            for _ in 0..<5 {
                let start = ProcessInfo.processInfo.systemUptime
                for _ in 0..<repeats {
                    if TaskSignals.lifecycle(input) == .working { hits += 1 }
                }
                let seconds = ProcessInfo.processInfo.systemUptime - start
                timings.append(seconds / Double(repeats) * 1_000_000)
            }
            precondition(hits == (index == 3 ? 0 : 5 * repeats))
            print(
                ["single", "event last", "event first", "no event"][index],
                String(format: "%.2f microseconds", timings.sorted()[2]))
        }
    }
}
