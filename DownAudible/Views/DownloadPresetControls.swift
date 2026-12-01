import SwiftUI

struct DownloadPresetControls: View {
    @Bindable var model: WorkspaceModel
    @Binding var options: DownloadOptions
    @Binding var conversion: ConversionPreferences
    let requiresAudio: Bool

    @State private var saving = false
    @State private var name = ""
    @State private var removing: DownloadPreset?

    private var validName: String? {
        DownloadPreset.validName(name, saved: model.downloadPresets)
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
                    name = ""
                    saving = true
                }
                .disabled(options.makesConversion && conversion.hasIncompatibleBitrate)
                if !model.downloadPresets.isEmpty {
                    Menu("Remove Preset") {
                        ForEach(model.downloadPresets) { preset in
                            Button(preset.name) { removing = preset }
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $saving) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Save Download Preset")
                    .font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Text("Enter a unique name for these audio and companion file options.")
                    .foregroundStyle(.secondary)
                TextField("Preset name", text: $name)
                HStack {
                    Spacer()
                    Button("Cancel") { saving = false }
                        .keyboardShortcut(.cancelAction)
                    Button("Save") {
                        guard let validName else { return }
                        model.downloadPresets.append(DownloadPreset(name: validName, options: options, conversion: conversion))
                        saving = false
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(validName == nil)
                }
            }
            .padding(24)
            .frame(width: 400)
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
}
