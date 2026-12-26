import AppKit
import ServiceManagement
setbuf(stdout,nil)
let args=CommandLine.arguments
if args.contains("--bench") { Bench.run(); exit(0) }
if args.contains("--shot") { Shot.run(); exit(0) }
if args.contains("--login") { print(SMAppService.mainApp.status == .enabled ? "opens at login":"does not open at login"); exit(0) }
let app=NSApplication.shared
let delegate=AppDelegate()
app.delegate=delegate
app.setActivationPolicy(.accessory)
app.run()
