// Used by screenshots.sh. window.swift <pid> <title> <width> <height> [bottom]
// Brings that app window to the front, resizes it, scrolls to the end if asked, and prints
// its window number, for screencapture.
import AppKit

let args = CommandLine.arguments
let pid = pid_t(args[1])!, size = CGSize(width: Double(args[3])!, height: Double(args[4])!)
func get(_ e: AXUIElement, _ key: String) -> CFTypeRef? {
    var v: CFTypeRef?
    return AXUIElementCopyAttributeValue(e, key as CFString, &v) == .success ? v : nil
}
for w in get(AXUIElementCreateApplication(pid), "AXWindows") as? [AXUIElement] ?? [] where get(w, "AXTitle") as? String == args[2] {
    var origin = CGPoint(x: 20, y: 40), size = size
    AXUIElementSetAttributeValue(w, "AXPosition" as CFString, AXValueCreate(.cgPoint, &origin)!)
    AXUIElementSetAttributeValue(w, "AXSize" as CFString, AXValueCreate(.cgSize, &size)!)
}
usleep(1_500_000)
if args.last == "bottom" {
    func scroll(_ e: AXUIElement) {
        if let bar = get(e, "AXVerticalScrollBar") { AXUIElementSetAttributeValue(bar as! AXUIElement, "AXValue" as CFString, 1.0 as CFNumber) }
        for child in get(e, "AXChildren") as? [AXUIElement] ?? [] { scroll(child) }
    }
    for w in get(AXUIElementCreateApplication(pid), "AXWindows") as? [AXUIElement] ?? [] {
        for _ in 0..<3 { scroll(w); usleep(400_000) }
    }
}
for _ in 0..<10 where NSWorkspace.shared.frontmostApplication?.processIdentifier != pid {
    NSRunningApplication(processIdentifier: pid)?.activate()
    AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid), "AXFrontmost" as CFString, kCFBooleanTrue)
    RunLoop.current.run(until: .now + 0.3)
}
for w in CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as! [[String: Any]] {
    let bounds = w["kCGWindowBounds"] as! [String: Double]
    if w["kCGWindowOwnerPID"] as? Int32 == pid, bounds["Width"] == size.width, bounds["Height"] == size.height {
        print(w["kCGWindowNumber"]!)
        exit(0)
    }
}
exit(1)
