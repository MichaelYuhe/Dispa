import AppKit
import ServiceManagement
import DisplayAlignCore

@MainActor
final class AppViewModel: ObservableObject {
    private let displayManager = DisplayManager()
    @Published private(set) var displays: [DisplayInfo] = []
    @Published private(set) var memory: LayoutMemory?
    @Published var selectedReferenceID: UInt32?
    @Published var selectedTargetID: UInt32?
    @Published var edgeCalibration: EdgeCalibration?
    @Published var errorMessage: String?
    @Published var statusMessage = ""
    @Published var autoApplyOnReconnect: Bool = LayoutMemory.isAutoApplyEnabled() {
        didSet { LayoutMemory.setAutoApplyEnabled(autoApplyOnReconnect) }
    }
    @Published private(set) var launchAtLogin: Bool = false
    @Published private var calibratedSpec: AlignmentSpec?
    private lazy var controller = CrossScreenOverlayController(viewModel: self)
    private var pairKey: String?
    private var autoApplyTask: Task<Void, Never>?

    init() {
        refreshLaunchAtLoginStatus()
    }

    var referenceDisplay: DisplayInfo? {
        if let id = selectedReferenceID, let match = displays.first(where: { $0.id == id }) {
            return match
        }
        return displays.first(where: { $0.isBuiltIn }) ?? displays.first(where: { $0.isMain }) ?? displays.first
    }

    var targetDisplay: DisplayInfo? {
        let refID = referenceDisplay?.id
        if let id = selectedTargetID, id != refID, let match = displays.first(where: { $0.id == id }) {
            return match
        }
        return displays.first(where: { $0.id != refID })
    }

    var referenceShortName: String {
        guard let ref = referenceDisplay else { return "Mac" }
        return ref.isBuiltIn ? "Mac" : ref.name
    }

    var canUndo: Bool { !displayManager.undoStack.isEmpty }

    var current: AlignmentSpec? {
        guard memory != nil, let a = referenceDisplay, let b = targetDisplay else { return nil }
        return calibratedSpec ?? AlignmentGeometry.inferSpec(reference: a, target: b)
    }

    func refreshLaunchAtLoginStatus() {
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            refreshLaunchAtLoginStatus()
            errorMessage = nil
            statusMessage = launchAtLogin ? "Launch at login enabled." : "Launch at login disabled."
        } catch {
            refreshLaunchAtLoginStatus()
            errorMessage = "Move Dispa.app to /Applications to enable Launch at Login."
        }
    }

    func selectReference(_ id: UInt32) {
        guard displays.contains(where: { $0.id == id }) else { return }
        if selectedTargetID == id {
            selectedTargetID = selectedReferenceID
        }
        selectedReferenceID = id
        refresh(autoApplyIfReconnected: false)
    }

    func selectTarget(_ id: UInt32) {
        guard displays.contains(where: { $0.id == id }) else { return }
        if selectedReferenceID == id {
            selectedReferenceID = selectedTargetID
        }
        selectedTargetID = id
        refresh(autoApplyIfReconnected: false)
    }

    func refresh(autoApplyIfReconnected: Bool = false) {
        let live = displayManager.fetchPhysicalDisplays()
        let unmirrored = live.filter { CGDisplayIsInMirrorSet($0.id) == 0 }

        var nextRefID = selectedReferenceID
        if nextRefID == nil || !unmirrored.contains(where: { $0.id == nextRefID }) {
            nextRefID = unmirrored.first(where: { $0.isBuiltIn })?.id
                ?? unmirrored.first(where: { $0.isMain })?.id
                ?? unmirrored.first?.id
        }
        var nextTargetID = selectedTargetID
        if nextTargetID == nil || nextTargetID == nextRefID || !unmirrored.contains(where: { $0.id == nextTargetID }) {
            nextTargetID = unmirrored.first(where: { $0.id != nextRefID })?.id
        }

        let key: String? = {
            guard unmirrored.count >= 2,
                  let refID = nextRefID, let targetID = nextTargetID,
                  let a = unmirrored.first(where: { $0.id == refID }),
                  let b = unmirrored.first(where: { $0.id == targetID }),
                  !(a.isMain && b.isMain) else { return nil }
            return [a, b].map(displayFingerprint).joined(separator: ".")
        }()

        let pairChanged = key != pairKey
        guard live != displays || pairChanged || nextRefID != selectedReferenceID || nextTargetID != selectedTargetID else {
            return
        }

        let interrupted = edgeCalibration != nil
        if interrupted { cancelOverlayAndRestore() }
        calibratedSpec = nil
        statusMessage = ""
        errorMessage = interrupted ? "Displays changed. Start alignment again." : nil
        displays = live
        selectedReferenceID = nextRefID
        selectedTargetID = nextTargetID
        pairKey = key
        memory = key.map { LayoutMemory(pair: $0) }

        if autoApplyIfReconnected && pairChanged && autoApplyOnReconnect, let key {
            scheduleAutoApply(for: key)
        } else if pairChanged {
            autoApplyTask?.cancel()
        }
    }

    private func displayFingerprint(_ screen: DisplayInfo) -> String {
        let id = screen.id
        let serial = CGDisplaySerialNumber(id)
        let base = "\(CGDisplayVendorNumber(id))-\(CGDisplayModelNumber(id))-\(serial)-\(Int(CGDisplayRotation(id)))"
        if serial != 0 { return base }
        let mmW = Int(screen.physicalSizeMM.width.rounded())
        let mmH = Int(screen.physicalSizeMM.height.rounded())
        let nameHash = Self.fnv1a64(screen.name)
        return "\(base)-\(mmW)x\(mmH)-\(nameHash)"
    }

    private static func fnv1a64(_ string: String) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in string.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return String(hash, radix: 16)
    }

    private func scheduleAutoApply(for expectedKey: String) {
        autoApplyTask?.cancel()
        autoApplyTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled, let self, self.pairKey == expectedKey,
                  self.edgeCalibration == nil, self.autoApplyOnReconnect,
                  let edge = self.memory?.lastAppliedEdge,
                  let saved = self.memory?.layouts[edge],
                  let a = self.referenceDisplay, let b = self.targetDisplay else { return }
            if VisualAlignment(reference: a, target: b, spec: saved).matchesLayout { return }
            self.apply(saved, recordAsLastApplied: false, statusPrefix: "Auto-aligned")
        }
    }

    private func ready() -> Bool {
        let before = displays
        let key = pairKey
        refresh(autoApplyIfReconnected: false)
        return memory != nil && before == displays && key == pairKey
    }

    func save() {
        guard ready(), let spec = current, LayoutMemory.slots.contains(spec.macPosition),
              let a = referenceDisplay, let b = targetDisplay else { return }
        guard VisualAlignment(reference: a, target: b, spec: spec).matchesLayout else {
            errorMessage = "Align the displays with the crosshair first."
            return
        }
        do {
            try memory?.save(spec)
            errorMessage = nil
            statusMessage = "Saved · \(spec.macPosition.referencePositionLabel(referenceName: referenceShortName))"
        } catch { errorMessage = error.localizedDescription }
    }

    func removePreset(_ edge: RelativeEdge) {
        guard ready() else { return }
        do {
            try memory?.remove(edge)
            errorMessage = nil
            statusMessage = "Removed \(edge.shortLabel) layout."
        } catch { errorMessage = error.localizedDescription }
    }

    func restore(_ edge: RelativeEdge) {
        guard ready(), let saved = memory?.layouts[edge] else { return }
        apply(saved, recordAsLastApplied: true)
    }

    func start() {
        guard edgeCalibration == nil, ready(), let target = targetDisplay else { return }
        errorMessage = nil
        edgeCalibration = EdgeCalibration(size: target.bounds.size)
        if !controller.showOverlays() {
            cancelOverlayAndRestore()
            errorMessage = "Could not start alignment. Check the display connection."
        }
    }

    func cancelOverlayAndRestore() {
        guard edgeCalibration != nil else { return }
        controller.closeOverlays()
        edgeCalibration = nil
        errorMessage = nil
    }

    func confirmAndCloseOverlay() {
        guard case .edge(let spec) = edgeCalibration?.hit, ready() else { return }
        apply(spec, recordAsLastApplied: false)
    }

    private func apply(_ spec: AlignmentSpec, recordAsLastApplied: Bool, statusPrefix: String = "Aligned") {
        guard let a = referenceDisplay, let b = targetDisplay,
              EdgeCalibration.canApply(spec, reference: a, target: b) else {
            errorMessage = "Too little overlap. Move the guide and try again."
            return
        }
        let positions = VisualAlignment(reference: a, target: b, spec: spec).positions
        let moving = b.isMain ? a : b
        let origin = b.isMain ? positions.reference : positions.target
        do {
            if moving.bounds.origin != origin {
                displays = try displayManager.applyOrigin(origin, to: moving, allDisplays: displays)
            }
            if edgeCalibration != nil {
                controller.closeOverlays(restorePointer: false)
                edgeCalibration = nil
            }
            guard referenceDisplay?.bounds.origin == positions.reference,
                  targetDisplay?.bounds.origin == positions.target else {
                calibratedSpec = nil
                errorMessage = "macOS applied a different layout. Try again."
                return
            }
            calibratedSpec = spec
            if recordAsLastApplied {
                memory?.markApplied(spec.macPosition)
            }
            errorMessage = nil
            statusMessage = "\(statusPrefix) · \(spec.macPosition.referencePositionLabel(referenceName: referenceShortName))"
        } catch { errorMessage = error.localizedDescription }
    }

    func undo() {
        guard ready() else { return }
        do {
            if let restored = try displayManager.undoLastChange(includeSimulated: false) {
                calibratedSpec = nil
                displays = restored
                errorMessage = nil
                statusMessage = "Previous layout restored."
            }
        } catch { errorMessage = error.localizedDescription }
    }
}
