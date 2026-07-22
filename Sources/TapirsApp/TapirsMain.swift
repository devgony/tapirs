import AppKit

@main
enum TapirsMain {
    @MainActor
    private static var appDelegate: AppDelegate?

    @MainActor
    static func main() {
        if ClaudeStatusLineCommand.runIfRequested()
            || OpenCodeSessionIdleCommand.runIfRequested() {
            return
        }

        let application = NSApplication.shared
        let delegate = AppDelegate()
        appDelegate = delegate
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        application.run()
    }
}
