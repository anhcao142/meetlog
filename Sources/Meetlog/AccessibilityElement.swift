import ApplicationServices

struct AccessibilityFailure: Error {
    let code: AXError
}

extension AXUIElement {
    func values(of names: [String]) throws -> [String: CFTypeRef] {
        var copiedValues: CFArray?
        let code = AXUIElementCopyMultipleAttributeValues(self, names as CFArray, [], &copiedValues)
        guard code == .success, let copiedValues = copiedValues as? [CFTypeRef] else {
            throw AccessibilityFailure(code: code)
        }
        var values: [String: CFTypeRef] = [:]
        for (name, value) in zip(names, copiedValues) {
            guard let code = Self.value(AXError.success, of: .axError, in: value) else {
                values[name] = value
                continue
            }
            if code == .cannotComplete { throw AccessibilityFailure(code: code) }
        }
        return values
    }

    /// Returns nil for an element that is gone, and throws only when the app did not answer in time.
    func valuesIfPresent(of names: [String]) throws -> [String: CFTypeRef]? {
        do {
            return try values(of: names)
        } catch let failure as AccessibilityFailure where failure.code != .cannotComplete {
            return nil
        }
    }

    static func frame(in values: [String: CFTypeRef]) -> CGRect? {
        guard
            let origin = value(CGPoint.zero, of: .cgPoint, in: values[kAXPositionAttribute]),
            let size = value(CGSize.zero, of: .cgSize, in: values[kAXSizeAttribute])
        else { return nil }
        return CGRect(origin: origin, size: size)
    }

    private static func value<Value: BitwiseCopyable>(
        _ initial: Value, of type: AXValueType, in value: CFTypeRef?
    ) -> Value? {
        guard let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var result = initial
        return AXValueGetValue(value as! AXValue, type, &result) ? result : nil
    }
}
