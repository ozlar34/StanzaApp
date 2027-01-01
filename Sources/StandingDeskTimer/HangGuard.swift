import Foundation

/// The break covers every screen. If Stanza hangs then, nothing could take the
/// cover away. This guard runs beside the main thread: no answer for eight
/// seconds ends the app, so the screens are free, and opens it again without the cover.
final class HangGuard {
    static let argument = "--after-hang"
    private static let step: TimeInterval = 2
    private static let patience = 4

    private let queue = DispatchQueue(label: "stanza.hang-guard", qos: .userInitiated)
    private var timer: DispatchSourceTimer?
    private var missed = 0
    private var generation = 0
    private let onHang: () -> Void

    init(onHang: @escaping () -> Void = HangGuard.restart) {
        self.onHang = onHang
    }

    func start() {
        queue.async { [self] in
            guard timer == nil else { return }
            missed = 0
            generation += 1
            let current = generation
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + Self.step, repeating: Self.step, leeway: .milliseconds(200))
            timer.setEventHandler { [weak self] in self?.ask(current) }
            self.timer = timer
            timer.resume()
        }
    }

    func stop() {
        queue.async { [self] in
            timer?.cancel()
            timer = nil
            generation += 1
        }
    }

    private func ask(_ current: Int) {
        guard current == generation else { return }
        missed += 1
        if missed > Self.patience {
            timer?.cancel()
            timer = nil
            return onHang()
        }
        DispatchQueue.main.async { [weak self] in
            self?.queue.async { if self?.generation == current { self?.missed = 0 } }
        }
    }

    private static func restart() {
        if let folder = TestCopy.folder {
            // Opening a test copy again would lose its test folder.
            try? Data(argument.utf8).write(to: folder.appendingPathComponent("restarted"))
        } else {
            let open = Process()
            open.executableURL = URL(fileURLWithPath: "/bin/sh")
            open.arguments = ["-c", "sleep 1; /usr/bin/open -g \"$0\" --args \(argument)", Bundle.main.bundlePath]
            try? open.run()
        }
        _exit(1)
    }
}
