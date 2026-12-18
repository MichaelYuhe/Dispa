import Foundation

extension AlignmentSpec {
    /// Geometry records the external display's edge. Presets describe the Mac.
    public var macPosition: RelativeEdge { edge.opposite }
}

public struct LayoutMemory {
    public static let slots: [RelativeEdge] = [.left, .bottom, .right, .top]
    private static let autoApplyKey = "settings.autoApplyOnReconnect"
    private let defaults: UserDefaults
    private let key: String
    private let lastAppliedKey: String
    public private(set) var layouts: [RelativeEdge: AlignmentSpec] = [:]
    public private(set) var lastAppliedEdge: RelativeEdge?

    public init(pair: String, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        key = "layouts.v2." + pair
        lastAppliedKey = "lastApplied.v2." + pair
        if let data = defaults.data(forKey: key),
           let saved = try? JSONDecoder().decode([AlignmentSpec].self, from: data) {
            for spec in saved where Self.slots.contains(spec.macPosition)
                && spec.referenceAnchor.isFinite && spec.targetAnchor.isFinite
                && (0...1).contains(spec.referenceAnchor) && (0...1).contains(spec.targetAnchor) {
                layouts[spec.macPosition] = spec
            }
        }
        if let raw = defaults.string(forKey: lastAppliedKey),
           let edge = RelativeEdge(rawValue: raw),
           layouts[edge] != nil {
            lastAppliedEdge = edge
        }
    }

    public mutating func save(_ spec: AlignmentSpec) throws {
        guard Self.slots.contains(spec.macPosition) else { return }
        var updated = layouts
        updated[spec.macPosition] = spec
        defaults.set(try JSONEncoder().encode(Array(updated.values)), forKey: key)
        layouts = updated
        markApplied(spec.macPosition)
    }

    public mutating func remove(_ edge: RelativeEdge) throws {
        guard layouts[edge] != nil else { return }
        var updated = layouts
        updated.removeValue(forKey: edge)
        defaults.set(try JSONEncoder().encode(Array(updated.values)), forKey: key)
        layouts = updated
        if lastAppliedEdge == edge {
            lastAppliedEdge = nil
            defaults.removeObject(forKey: lastAppliedKey)
        }
    }

    public mutating func markApplied(_ edge: RelativeEdge) {
        guard layouts[edge] != nil else { return }
        lastAppliedEdge = edge
        defaults.set(edge.rawValue, forKey: lastAppliedKey)
    }

    public static func isAutoApplyEnabled(defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: autoApplyKey)
    }

    public static func setAutoApplyEnabled(_ enabled: Bool, defaults: UserDefaults = .standard) {
        defaults.set(enabled, forKey: autoApplyKey)
    }
}
