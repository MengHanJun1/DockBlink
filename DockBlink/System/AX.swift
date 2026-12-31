import AppKit
import ApplicationServices

extension NSRunningApplication {
    var processKey: ProcessKey {
        ProcessKey(pid: processIdentifier, launched: launchDate, bundleID: bundleIdentifier ?? "")
    }
}

enum AX {
    static func app(_ pid: pid_t) -> AXUIElement {
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, 0.14)
        return element
    }

    static func read<T>(_ element: AXUIElement, _ name: String) -> T? {
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &raw) == .success else { return nil }
        return raw as? T
    }

    static func element(_ source: AXUIElement, _ name: String) -> AXUIElement? {
        guard let raw: CFTypeRef = read(source, name),
              CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
        return (raw as! AXUIElement)
    }

    static func snapshot(_ element: AXUIElement, _ keys: [String]) -> [String: Any]? {
        var result: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(element, keys as CFArray, [], &result) == .success,
              let attributes = result as? [Any], attributes.count == keys.count else { return nil }
        return Dictionary(uniqueKeysWithValues: zip(keys, attributes))
    }

    static func frame(_ data: [String: Any]) -> CGRect? {
        guard let p = data[kAXPositionAttribute] as CFTypeRef?, let s = data[kAXSizeAttribute] as CFTypeRef?,
              CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero, size = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &origin),
              AXValueGetValue(s as! AXValue, .cgSize, &size), size.width > 0, size.height > 0,
              origin.x.isFinite, origin.y.isFinite, size.width.isFinite, size.height.isFinite else { return nil }
        return CGRect(origin: origin, size: size)
    }

    static func owner(_ item: AXUIElement) -> pid_t? {
        var pid: pid_t = 0
        return AXUIElementGetPid(item, &pid) == .success ? pid : nil
    }

    @discardableResult
    static func writeBool(_ target: AXUIElement, _ key: String, _ value: Bool) -> Bool {
        var writable = DarwinBoolean(false)
        guard AXUIElementIsAttributeSettable(target, key as CFString, &writable) == .success,
              writable.boolValue else { return false }
        return AXUIElementSetAttributeValue(target, key as CFString, value as CFBoolean) == .success
    }
}
