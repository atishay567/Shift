// Views/SettingsView.swift
// Shift
// Settings window (Cmd+,) with output location, quality, and metadata preferences.

import SwiftUI

struct SettingsView: View {

    @ObservedObject private var folderManager = OutputFolderManager.shared
    @AppStorage("defaultImageQuality")  private var defaultQuality: Double = 0.85
    @AppStorage("stripMetadataDefault") private var stripMetadata: Bool    = false

    var body: some View {
        Form {
            // Output location
            Section {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Output Folder")
                            .font(.body)
                        Text(folderManager.savedFolderPath ?? "Not selected (will ask on first conversion)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                    Button("Change output folder") {
                        folderManager.promptForOutputFolder()
                    }
                    .buttonStyle(.bordered)
                }
            } header: {
                Label("Files", systemImage: "folder")
            }

            // Image defaults
            Section {
                HStack {
                    Text("Default Quality")
                    Spacer()
                    Text("\(Int(defaultQuality * 100))%")
                        .foregroundStyle(.secondary)
                        .frame(width: 36, alignment: .trailing)
                }
                Slider(value: $defaultQuality, in: 0.1...1.0, step: 0.05)
                    .tint(.accentColor)

                Toggle("Strip Metadata by Default", isOn: $stripMetadata)
            } header: {
                Label("Images", systemImage: "photo")
            }

            Section {
                HStack {
                    Image(systemName: "lock.shield")
                        .foregroundStyle(.tint)
                    Text("All conversions are 100% offline. No data ever leaves your Mac.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 360)
        .navigationTitle("Settings")
    }
}

#Preview {
    SettingsView()
}
