import SwiftUI
import DisplayAlignCore

struct ContentView: View {
    @ObservedObject var model: AppViewModel
    @Environment(\.colorScheme) private var scheme

    private var positionHint: String {
        guard let position = model.current?.macPosition else { return "Connect at least two displays in extended mode." }
        return position.referencePositionLabel(referenceName: model.referenceShortName)
    }

    private var unmirroredDisplays: [DisplayInfo] {
        model.displays.filter { CGDisplayIsInMirrorSet($0.id) == 0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Align Displays").font(.title.bold())
                Text(model.memory == nil ? "Connect at least two displays in extended mode." :
                     "\(model.referenceShortName)  ·  \(model.targetDisplay?.name ?? "External Display")")
                    .lineLimit(1).foregroundStyle(.secondary)
            }

            if unmirroredDisplays.count > 2 {
                HStack(spacing: 10) {
                    Picker("Reference", selection: Binding(
                        get: { model.referenceDisplay?.id ?? 0 },
                        set: { model.selectReference($0) }
                    )) {
                        ForEach(unmirroredDisplays) { display in
                            Text(display.isBuiltIn ? "Mac" : display.name).tag(display.id)
                        }
                    }
                    Picker("Target", selection: Binding(
                        get: { model.targetDisplay?.id ?? 0 },
                        set: { model.selectTarget($0) }
                    )) {
                        ForEach(unmirroredDisplays) { display in
                            Text(display.isBuiltIn ? "Mac" : display.name).tag(display.id)
                        }
                    }
                }
                .controlSize(.small)
            }

            Button(action: model.start) {
                Label("Align", systemImage: "scope")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .foregroundStyle(scheme == .dark ? Color.black : .white)
                    .background(Color.primary, in: RoundedRectangle(cornerRadius: 10))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(model.memory == nil)
            .opacity(model.memory == nil ? 0.4 : 1)

            Divider()

            HStack {
                Text("\(model.referenceShortName) Position").font(.headline).lineLimit(1)
                Spacer()
                if let current = model.current,
                   let stored = model.memory?.layouts[current.macPosition], stored != current {
                    Button("Update \(current.macPosition.shortLabel)", action: model.save)
                        .controlSize(.small)
                }
            }.frame(height: 22)

            HStack(spacing: 8) {
                ForEach(LayoutMemory.slots) { edge in
                    let saved = model.memory?.layouts[edge]
                    let active = model.current?.macPosition == edge
                    let canSave = active && saved == nil
                    let inUse = saved != nil && model.current == saved
                    ZStack(alignment: .topTrailing) {
                        Button {
                            if canSave { model.save() } else { model.restore(edge) }
                        } label: {
                            VStack(spacing: 6) {
                                Image(systemName: edge.arrow).font(.title3.weight(.medium))
                                Text(edge.shortLabel).fontWeight(.medium)
                                Text(canSave ? "Save" : inUse ? "In use" : saved == nil ? "Empty" : "Apply")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, minHeight: 84)
                            .background(.primary.opacity(active ? 0.10 : 0.04), in: RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(.primary.opacity(active ? 0.62 : 0.12)))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(saved == nil && !canSave)
                        .contextMenu {
                            if saved != nil {
                                Button("Remove \(edge.shortLabel) Layout", role: .destructive) {
                                    model.removePreset(edge)
                                }
                            }
                        }

                        if saved != nil {
                            Button {
                                model.removePreset(edge)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .padding(5)
                            }
                            .buttonStyle(.plain)
                            .help("Remove saved layout")
                        }
                    }
                }
            }

            HStack(spacing: 16) {
                Toggle("Auto-apply on reconnect", isOn: $model.autoApplyOnReconnect)
                Spacer()
                Toggle("Launch at login", isOn: Binding(
                    get: { model.launchAtLogin },
                    set: { model.setLaunchAtLogin($0) }
                ))
            }
            .toggleStyle(.checkbox)
            .controlSize(.small)
            .foregroundStyle(.secondary)

            HStack {
                Text(model.errorMessage ?? (model.statusMessage.isEmpty ?
                     positionHint : model.statusMessage))
                    .font(.callout).foregroundStyle(model.errorMessage == nil ? Color.secondary : .primary)
                    .lineLimit(2)
                Spacer()
                Button("Undo", action: model.undo)
                    .disabled(!model.canUndo || model.memory == nil)
                    .keyboardShortcut("z")
            }.frame(height: 32)
        }
        .padding(.horizontal, 24).padding(.top, 10).padding(.bottom, 18)
        .frame(width: 440)
        .background(Color(nsColor: .windowBackgroundColor))
        .disabled(model.edgeCalibration != nil)
    }
}
