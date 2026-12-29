import AppKit

let application = NSApplication.shared
let appDelegate = AppDelegate()
application.delegate = appDelegate
application.setActivationPolicy(.regular)
// NSApplication.delegate is weak; keep our delegate alive for the whole run
// loop even in optimised builds.
withExtendedLifetime(appDelegate) {
    application.run()
}
