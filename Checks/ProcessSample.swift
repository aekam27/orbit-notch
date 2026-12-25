import Darwin
import Foundation

/// Test executable only. Read the cost attributed to this process without
/// recording audio, sampling other apps, or requesting elevated privileges.
struct ProcessSample {
    private let uptime = ProcessInfo.processInfo.systemUptime
    private let cpu: Double
    private let counters: rusage_info_v6?

    init() {
        var usage = rusage()
        precondition(getrusage(RUSAGE_SELF, &usage) == 0)
        cpu =
            Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec)
            + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) * 1e-6
        var info = rusage_info_v6()
        let success = withUnsafeMutablePointer(to: &info) { buffer in
            buffer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V6, $0)
            }
        }
        counters = success == 0 ? info : nil
    }

    func report(since start: Self, name: String, frames: Int? = nil) {
        let elapsed = uptime - start.uptime
        guard elapsed > 0 else { return }
        let seconds = cpu - start.cpu
        var result = String(format: "%@ wall=%.3f cpuPercent=%.4f", name, elapsed, 100 * seconds / elapsed)
        if let frames {
            result += String(
                format: " cpuMsPerFrame=%.4f fps=%.2f", seconds * 1000 / Double(frames), Double(frames) / elapsed)
        }
        if let a = start.counters, let b = counters {
            if b.ri_interrupt_wkups >= a.ri_interrupt_wkups {
                result += String(
                    format: " interruptsPerSec=%.3f", Double(b.ri_interrupt_wkups - a.ri_interrupt_wkups) / elapsed
                )
            }
            if b.ri_energy_nj > a.ri_energy_nj {
                result += String(
                    format: " processMW=%.4f", Double(b.ri_energy_nj - a.ri_energy_nj) / (elapsed * 1e6))
            }
        }
        print(result)
        fflush(stdout)
    }
}
