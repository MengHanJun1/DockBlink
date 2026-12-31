import AppKit

/// Runs the Finder capture regression without modifying or re-signing the installed application.
/// Only the prepared fixture windows are passed to Capture. Does not request permissions.
@main
struct FinderFrames {
    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        guard args.isEmpty || args == ["--clean-fixtures"], AXIsProcessTrusted(), CGPreflightScreenCaptureAccess() else {
            print("Test runner requires existing AX and screen capture access.")
            exit(2)
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let test = Regression()
        DispatchQueue.main.async { test.run() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) {
            print("Finder frame test timed out.")
            exit(3)
        }
        withExtendedLifetime(test) { app.run() }
    }
}
