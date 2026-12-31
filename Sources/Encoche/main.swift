import AppKit

let app = NSApplication.shared
#if DEMO
let delegate: NSApplicationDelegate = Demo.requested ?? VolumeCheck(CommandLine.arguments) ?? AppDelegate()
#else
let delegate: NSApplicationDelegate = AppDelegate()
#endif
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
