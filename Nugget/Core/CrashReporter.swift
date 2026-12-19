import Darwin
import Foundation

/// The app's own crash reporter: catches the crashes iOS lets an app see,
/// writes one report, and the next launch shows it in a card.
///
/// A Swift app can die in three shapes, and this handles the two catchable
/// ones:
///
/// - **An uncaught Objective-C exception.** `NSSetUncaughtExceptionHandler`
///   still runs in-process, on the crashing thread, so the report can carry the
///   exception's name, reason and stack.
/// - **A fatal signal** (`SIGABRT`, `SIGSEGV`, `SIGBUS`, `SIGILL`, `SIGFPE`,
///   `SIGTRAP`) -- what a Swift trap (`fatalError`, a force unwrap, an
///   out-of-bounds index), a C assertion or a real memory fault ends in. The
///   handler runs on an alternate stack, because a stack overflow is one of the
///   causes.
///
/// The third, `SIGKILL` (jetsam, the watchdog, a force quit), cannot be caught
/// by anyone, so nothing here claims to report it.
///
/// **The process is already dying, so the handler only writes.** It cannot
/// show UI or negotiate with the system; its one job is to get the reason onto
/// disk before the process goes away. The next launch is the first moment there
/// is a UI to show it in (`CrashReportCard`), and `lastCrash()` is the read.
///
/// **The signal handler assumes the heap may be broken.** It uses POSIX calls
/// only (`open`/`write`/`read`/`lseek`/`fstat`/`close`, `time`, `strlen`), a
/// buffer allocated at install, and paths/fixed text prepared at `install()` --
/// no allocation, no locks, no Foundation. The exception handler runs in an
/// ordinary enough context for Foundation, so it builds a fuller report.
enum CrashReporter {
    // MARK: - What the next launch shows

    /// The report a previous launch left behind, already reduced for the card.
    struct LastCrash: Equatable {
        /// The full report text, for the details sheet and Copy.
        let report: String
        /// The `Cause:` line: the one sentence the card shows.
        let cause: String
        /// When it happened, from the report's own time line (or the file's
        /// modification date when that line cannot be read).
        let date: Date?
    }

    /// The stored crash report, or nil when the last launch ended cleanly (or
    /// the file was already dismissed).
    static func lastCrash() -> LastCrash? {
        guard let data = try? Data(contentsOf: AppPaths.crashReport),
              let report = String(data: data, encoding: .utf8),
              !report.isEmpty else { return nil }
        let lines = report.split(separator: "\n", omittingEmptySubsequences: false)
        let cause = lines.first { $0.hasPrefix("Cause: ") }
            .map { String($0.dropFirst("Cause: ".count)) } ?? "Unknown cause"
        let reported = lines.first { $0.hasPrefix("Time: ") }
            .flatMap { Double(String($0.dropFirst("Time: ".count))) }
            .map { Date(timeIntervalSince1970: $0) }
        let modified = (try? FileManager.default.attributesOfItem(atPath: AppPaths.crashReport.path))?[.modificationDate] as? Date
        return LastCrash(report: report, cause: cause, date: reported ?? modified)
    }

    /// Forget the report the card is showing.
    ///
    /// Only the exact report that was shown is removed: when the app crashes
    /// again between the read and the dismiss, the newer file stays and comes
    /// back on the next launch.
    static func dismiss(_ crash: LastCrash) {
        guard let data = try? Data(contentsOf: AppPaths.crashReport),
              String(data: data, encoding: .utf8) == crash.report else { return }
        try? FileManager.default.removeItem(at: AppPaths.crashReport)
    }

    // MARK: - Install

    /// Install both handlers. Idempotent, and must run before anything that can
    /// crash -- the first line of `GoldenNuggetApp.init`.
    static func install() {
        guard !crashReporterInstalled else { return }
        crashReporterInstalled = true
        prepareSharedState()
        installSignalHandlers()
        NSSetUncaughtExceptionHandler(crashExceptionHandler)
    }

    /// Everything the signal handler may not compute is computed here, while
    /// the process is healthy: the directory, the two paths as C strings, the
    /// fixed header text, and the buffers.
    private static func prepareSharedState() {
        try? FileManager.default.createDirectory(at: AppPaths.crashReport.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        crashReportPath = strdup(AppPaths.crashReport.path)
        crashLogPath = strdup(AppPaths.appLog.path)
        crashHeader = strdup(headerText())
        crashTailBuffer = .allocate(capacity: tailByteCount)
        crashEpochBuffer = .allocate(capacity: 24)
    }

    /// One handler per catchable signal, on an alternate stack.
    ///
    /// `signal()` is not enough here: it cannot ask for `SA_ONSTACK`, and
    /// without that a stack-overflow `SIGSEGV` runs the handler on the stack
    /// that just overflowed -- the report would never be written. The previous
    /// dispositions are deliberately not chained; `crashSignalHandler` puts the
    /// default back before re-raising.
    private static func installSignalHandlers() {
        crashAltStack = .allocate(byteCount: altStackByteCount, alignment: 16)
        var stack = stack_t()
        stack.ss_sp = crashAltStack
        stack.ss_size = altStackByteCount
        stack.ss_flags = 0
        _ = sigaltstack(&stack, nil)

        for number in caughtSignals {
            var action = sigaction()
            action.__sigaction_u.__sa_handler = crashSignalHandler
            action.sa_flags = SA_ONSTACK
            _ = sigemptyset(&action.sa_mask)
            _ = sigaction(number, &action, nil)
        }
    }

    /// The signals a crash can end in.
    ///
    /// `SIGKILL` is not here because it cannot be caught; `SIGTERM`/`SIGINT`
    /// are not crashes (the system or the user asked the process to stop), so
    /// they keep their default behaviour.
    private static let caughtSignals: [Int32] = [SIGABRT, SIGSEGV, SIGBUS, SIGILL, SIGFPE, SIGTRAP]

    // MARK: - Signal report (async-signal-safe)

    /// Write the signal report. Called only from `crashSignalHandler`, and
    /// only touches preallocated state -- see the type's note.
    fileprivate static func recordSignal(_ signalNumber: Int32) {
        guard let path = crashReportPath else { return }
        let descriptor = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        guard descriptor >= 0 else { return }
        signalWriteCString(descriptor, crashHeader)
        signalWrite(descriptor, "\nTime: ")
        signalWriteEpoch(descriptor)
        signalWrite(descriptor, "\n")
        signalWrite(descriptor, signalCause(signalNumber))
        signalWrite(descriptor, "\n--- recent app log ---\n")
        signalAppendLogTail(descriptor)
        close(descriptor)
    }

    /// The cause sentence for a signal, as compile-time text: building a
    /// `String` here would allocate.
    private static func signalCause(_ signalNumber: Int32) -> StaticString {
        switch signalNumber {
        case SIGABRT:
            return "Cause: SIGABRT (abort) - the app aborted: an assertion, a Swift fatalError, or an uncaught C++ exception"
        case SIGSEGV:
            return "Cause: SIGSEGV (segmentation fault) - invalid memory access: a bad pointer, a stack overflow, or use-after-free"
        case SIGBUS:
            return "Cause: SIGBUS (bus error) - an invalid or misaligned memory access"
        case SIGILL:
            return "Cause: SIGILL (illegal instruction) - often a Swift runtime trap"
        case SIGFPE:
            return "Cause: SIGFPE (arithmetic fault) - a division by zero or an overflow trap"
        case SIGTRAP:
            return "Cause: SIGTRAP (trap) - often a Swift runtime trap: fatalError, a force unwrap, or a failed precondition"
        default:
            return "Cause: signal"
        }
    }

    /// Unix seconds, written by hand: the date formatters all allocate.
    /// `lastCrash()` turns the number back into a date.
    private static func signalWriteEpoch(_ descriptor: Int32) {
        guard let buffer = crashEpochBuffer else { return }
        var value = Int(time(nil))
        var count = 0
        repeat {
            buffer[count] = UInt8(48 + value % 10)
            value /= 10
            count += 1
        } while value > 0
        var low = 0
        var high = count - 1
        while low < high {
            let swap = buffer[low]
            buffer[low] = buffer[high]
            buffer[high] = swap
            low += 1
            high -= 1
        }
        _ = write(descriptor, buffer, count)
    }

    /// Append the tail of `goldennugget.log` -- the run's last lines are the
    /// context the signal itself cannot give (what was happening when the
    /// process died). Read directly from the file rather than through
    /// `AppLog`, whose lock may be held by the thread that crashed.
    private static func signalAppendLogTail(_ descriptor: Int32) {
        guard let path = crashLogPath, let buffer = crashTailBuffer else { return }
        let logDescriptor = open(path, O_RDONLY)
        guard logDescriptor >= 0 else { return }
        defer { close(logDescriptor) }

        var info = stat()
        guard fstat(logDescriptor, &info) == 0, info.st_size > 0 else { return }
        let size = Int64(info.st_size)
        let start = size > Int64(tailByteCount) ? size - Int64(tailByteCount) : 0
        guard lseek(logDescriptor, off_t(start), SEEK_SET) >= 0 else { return }
        let count = read(logDescriptor, buffer, tailByteCount)
        guard count > 0 else { return }
        _ = write(descriptor, buffer, count)
    }

    private static func signalWrite(_ descriptor: Int32, _ text: StaticString) {
        text.withUTF8Buffer { buffer in
            guard let base = buffer.baseAddress else { return }
            _ = write(descriptor, base, buffer.count)
        }
    }

    private static func signalWriteCString(_ descriptor: Int32, _ text: UnsafeMutablePointer<CChar>?) {
        guard let text else { return }
        _ = write(descriptor, text, strlen(text))
    }

    // MARK: - Exception report (Foundation is available)

    /// Write the exception report. Runs in the dying process but in an
    /// ordinary enough context for Foundation: no lock the app holds is
    /// touched, because the log is read straight from the file.
    fileprivate static func recordException(_ exception: NSException) {
        let name = exception.name.rawValue
        let reason = exception.reason ?? "no reason given"
        var lines = [
            headerText(),
            "Time: \(Int(Date().timeIntervalSince1970))",
            "Kind: uncaught exception",
            "Name: \(name)",
            "Cause: \(name): \(oneLine(reason))",
            "",
            "Reason:",
            reason,
        ]
        let stack = exception.callStackSymbols
        if !stack.isEmpty {
            lines.append("")
            lines.append("Stack:")
            lines.append(contentsOf: stack)
        }
        let tail = appLogTail()
        if !tail.isEmpty {
            lines.append("")
            lines.append("--- recent app log ---")
            lines.append(tail)
        }
        let report = lines.joined(separator: "\n") + "\n"
        do {
            try Data(report.utf8).write(to: AppPaths.crashReport, options: .atomic)
            // An uncaught exception ends with abort() -> SIGABRT, so the signal
            // handler runs *after* this one. Its report is poorer (no name, no
            // reason, no stack); this flag keeps it from overwriting the good
            // one. Set only after a successful write, so a failed exception
            // report still leaves the signal one to say something.
            crashExceptionReportWritten = true
        } catch {}
    }

    /// A cause line has to stay one line: the card shows it in a single row,
    /// and a multi-line reason would push everything else off.
    private static func oneLine(_ text: String, limit: Int = 300) -> String {
        let flat = text.replacingOccurrences(of: "\n", with: " ")
        return flat.count <= limit ? flat : String(flat.prefix(limit)) + "..."
    }

    /// The tail of the app log, bounded: a crash report is not worth loading a
    /// 2 MiB file for, and only the lines before the crash matter.
    private static func appLogTail(limit: Int = 64 * 1024) -> String {
        guard let handle = try? FileHandle(forReadingFrom: AppPaths.appLog) else { return "" }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        let start = size > UInt64(limit) ? size - UInt64(limit) : 0
        try? handle.seek(toOffset: start)
        let data: Data
        do {
            data = try handle.readToEnd() ?? Data()
        } catch {
            return ""
        }
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: - Header

    /// The fixed part of every report, identical for both handlers.
    private static func headerText() -> String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return """
        GoldenNugget Mobile Crash Report
        App: \(version) (\(build))
        Device: \(machineIdentifier())
        OS: \(ProcessInfo.processInfo.operatingSystemVersionString)
        """
    }

    /// The hardware identifier (`iPhone16,2`), read with `uname` so the
    /// reporter needs no UIKit (or a started device session) at launch.
    private static func machineIdentifier() -> String {
        var info = utsname()
        guard uname(&info) == 0 else { return "unknown device" }
        return withUnsafeBytes(of: &info.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
    }
}

// MARK: - State the signal handler can reach

// File-scope storage rather than fields on the enum: the handler reads these
// without a Swift accessor. They are filled once at install() and never freed
// -- the process they belong to is ending.
private var crashReporterInstalled = false
/// Set by the exception handler once its report is on disk; read by the signal
/// handler that abort() raises right after. A plain Bool on purpose: the signal
/// handler may not take a lock to read it.
private var crashExceptionReportWritten = false
private var crashReportPath: UnsafeMutablePointer<CChar>?
private var crashLogPath: UnsafeMutablePointer<CChar>?
private var crashHeader: UnsafeMutablePointer<CChar>?
private var crashTailBuffer: UnsafeMutablePointer<UInt8>?
private var crashEpochBuffer: UnsafeMutablePointer<UInt8>?
private var crashAltStack: UnsafeMutableRawPointer?

extension CrashReporter {
    /// How much of `goldennugget.log` rides in a signal report: enough for the
    /// dozens of lines before a crash, small enough for a fixed buffer.
    fileprivate static let tailByteCount = 8 * 1024
    /// The alternate stack the signal handler runs on. `MINSIGSTKSZ` is the
    /// floor; 64 KiB leaves room for the handler's few frames.
    fileprivate static let altStackByteCount = 64 * 1024
}

// MARK: - C entry points

/// The signal entry point.
///
/// Must be a free function: `sigaction` takes a C function pointer, and a
/// closure that captured anything could not convert.
private func crashSignalHandler(_ signalNumber: Int32) {
    // An uncaught exception aborts the process right after its handler ran;
    // when that handler already wrote the better report, this signal is only
    // the epilogue and must not replace it.
    if !crashExceptionReportWritten {
        CrashReporter.recordSignal(signalNumber)
    }
    // Hand the process back to the system instead of exiting here: the
    // device's own crash log is only written for the default disposition, and
    // the app's report is already on disk. Unblocking first makes the re-raise
    // take effect immediately -- a signal is blocked while its handler runs.
    _ = signal(signalNumber, SIG_DFL)
    var mask = sigset_t()
    _ = sigemptyset(&mask)
    _ = sigaddset(&mask, signalNumber)
    _ = sigprocmask(SIG_UNBLOCK, &mask, nil)
    _ = raise(signalNumber)
    _exit(128 + signalNumber)
}

/// The exception entry point, for the same C-pointer reason.
private func crashExceptionHandler(_ exception: NSException) {
    CrashReporter.recordException(exception)
}
