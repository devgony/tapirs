import CoreServices
import Foundation
import TapirsCore

final class CodexActivityMonitor {
    private let directoryURL: URL
    private let debounceInterval: TimeInterval
    private let queue = DispatchQueue(label: "dev.hyx.tapirs.codex-activity")
    private var stream: FSEventStreamRef?
    private var debounceWorkItem: DispatchWorkItem?
    private var activityHandler: (() -> Void)?

    init(
        directoryURL: URL = PathExpander.expandTilde(in: "~/.codex"),
        debounceInterval: TimeInterval = 2
    ) {
        self.directoryURL = directoryURL
        self.debounceInterval = debounceInterval
    }

    func start(onActivity: @escaping () -> Void) {
        stop()

        guard FileManager.default.fileExists(atPath: directoryURL.path) else {
            return
        }

        activityHandler = onActivity
        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )
        let paths = [directoryURL.path] as CFArray
        let flags = FSEventStreamCreateFlags(
            kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes
        )

        guard let stream = FSEventStreamCreate(
            nil,
            codexActivityCallback,
            &context,
            paths,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.5,
            flags
        ) else {
            return
        }

        self.stream = stream
        FSEventStreamSetDispatchQueue(stream, queue)
        FSEventStreamStart(stream)
    }

    func stop() {
        debounceWorkItem?.cancel()
        debounceWorkItem = nil
        activityHandler = nil

        guard let stream else {
            return
        }

        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }

    fileprivate func receivedFileEvent() {
        debounceWorkItem?.cancel()

        let workItem = DispatchWorkItem { [weak self] in
            self?.activityHandler?()
        }
        debounceWorkItem = workItem
        queue.asyncAfter(deadline: .now() + debounceInterval, execute: workItem)
    }

    deinit {
        stop()
    }
}

private func codexActivityCallback(
    _ streamRef: ConstFSEventStreamRef,
    _ clientCallBackInfo: UnsafeMutableRawPointer?,
    _ numEvents: Int,
    _ eventPaths: UnsafeMutableRawPointer,
    _ eventFlags: UnsafePointer<FSEventStreamEventFlags>,
    _ eventIds: UnsafePointer<FSEventStreamEventId>
) {
    guard numEvents > 0, let clientCallBackInfo else {
        return
    }

    Unmanaged<CodexActivityMonitor>
        .fromOpaque(clientCallBackInfo)
        .takeUnretainedValue()
        .receivedFileEvent()
}
