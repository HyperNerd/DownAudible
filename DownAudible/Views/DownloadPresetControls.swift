import AppKit
import SwiftUI

struct DownloadPresetControls: View {
    @Bindable var model: WorkspaceModel
    @Binding var options: DownloadOptions
    @Binding var conversion: ConversionPreferences
    let requiresAudio: Bool

    @State private var naming = false
    @State private var renaming: DownloadPreset?
    @State private var name = ""
    @State private var removing: DownloadPreset?
    @FocusState private var nameFocused: Bool

    private var validName: String? {
        DownloadPreset.validName(name, saved: model.downloadPresets, excluding: renaming?.id)
    }

    var body: some View {
        HStack {
            Menu("Apply Preset") {
                ForEach(BuiltInDownloadPreset.allCases) { preset in
                    Button(preset.name) {
                        (options, conversion) = preset.settings(keeping: options)
                    }
                }
                if !model.downloadPresets.isEmpty {
                    Divider()
                    ForEach(model.downloadPresets) { preset in
                        Button(preset.name) {
                            options = preset.options
                            if requiresAudio { options.downloadAudio = true }
                            conversion = preset.conversion
                        }
                    }
                }
            }
            .appHelp("Apply a preset to this batch.")

            Menu("Manage Presets") {
                Button("Save as Preset…") {
                    renaming = nil
                    name = ""
                    naming = true
                }
                .disabled(options.makesConversion && conversion.hasIncompatibleBitrate)
                if !model.downloadPresets.isEmpty {
                    Menu("Rename Preset…") {
                        ForEach(model.downloadPresets) { preset in
                            Button(preset.name) {
                                renaming = preset
                                name = preset.name
                                naming = true
                            }
                        }
                    }
                    Menu("Remove Preset") {
                        ForEach(model.downloadPresets) { preset in
                            Button(preset.name) { removing = preset }
                        }
                    }
                }
                Divider()
                Button("Restore Defaults…", action: restoreDefaults)
            }
        }
        .sheet(isPresented: $naming) {
            VStack(alignment: .leading, spacing: 14) {
                Text(renaming == nil ? "Save Download Preset" : "Rename Download Preset")
                    .font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Text("Enter a unique name for these audio and companion file options.")
                    .foregroundStyle(.secondary)
                TextField("Preset name", text: $name).focused($nameFocused)
                if !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, validName == nil {
                    Text("Use a unique name with up to 80 characters.").foregroundStyle(.secondary)
                }
                HStack {
                    Spacer()
                    Button("Cancel") { naming = false }.keyboardShortcut(.cancelAction)
                    Button(renaming == nil ? "Save" : "Rename", action: saveName)
                        .keyboardShortcut(.defaultAction)
                        .disabled(validName == nil)
                }
            }
            .padding(24)
            .frame(width: 400)
            .onAppear { nameFocused = true }
        }
        .alert("Remove Download Preset?", isPresented: Binding(
            get: { removing != nil },
            set: { if !$0 { removing = nil } }
        ), presenting: removing) { preset in
            Button("Cancel", role: .cancel) {}
            Button("Remove", role: .destructive) {
                model.downloadPresets.removeAll { $0.id == preset.id }
            }
        } message: { preset in
            Text(preset.name)
        }
    }

    private func saveName() {
        if let renaming {
            guard let index = model.downloadPresets.firstIndex(where: { $0.id == renaming.id }),
                  let updated = model.downloadPresets[index].renamed(to: name, saved: model.downloadPresets) else { return }
            model.downloadPresets[index] = updated
        } else {
            guard let validName else { return }
            model.downloadPresets.append(DownloadPreset(name: validName, options: options, conversion: conversion))
        }
        naming = false
    }

    @MainActor static func restoreDefaultsAlert() -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "Restore Download Defaults?"
        alert.informativeText = "Reset the audio, companion files, and conversion options for this batch and future downloads. Your saved presets, destination, and folder template will stay in place."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Restore Defaults").hasDestructiveAction = true
        return alert
    }

    private func restoreDefaults() {
        guard Self.restoreDefaultsAlert().runModal() == .alertSecondButtonReturn else { return }
        let download = DownloadOptions()
        let defaults = ConversionPreferences()
        model.downloadOptions = download
        model.conversionPreferences = defaults
        options = download
        conversion = defaults
    }
}
