//
//  SettingsView.swift
//  RawBrowse
//
//  Created by Thomas Evensen on 05/02/2026.
//

import SwiftUI

struct SettingsView: View {
    @Environment(SettingsModel.self) private var settings
    @Environment(BrowserPresentationState.self) private var presentation

    var body: some View {
        @Bindable var presentation = presentation

        TabView(selection: $presentation.settingsTab) {
            Tab("Memory", systemImage: "rectangle.compress.vertical", value: SettingsTab.memory) {
                MemoryTab()
            }

            Tab("Cache", systemImage: "internaldrive", value: SettingsTab.cache) {
                ImageCacheSettingsTab()
            }

            Tab("AI Models", systemImage: "sparkle.magnifyingglass", value: SettingsTab.aiModels) {
                AISettingsTab()
            }

            Tab("Images", systemImage: "photo", value: SettingsTab.images) {
                ImagePreviewSettingsTab()
            }

            Tab("Catalogs", systemImage: "folder", value: SettingsTab.catalogs) {
                SavedCatalogsSettingsTab()
            }

            Tab("CLIP Indexes", systemImage: "square.stack.3d.up", value: SettingsTab.clipIndexes) {
                CLIPIndexesSettingsTab()
            }
        }
        .disabled(!settings.isReady)
        .safeAreaInset(edge: .top) {
            if settings.loadState == .unread || settings.loadState == .loading {
                ProgressView("Loading settings…").padding()
            }
            if let error = settings.settingsError {
                VStack(alignment: .leading, spacing: 8) {
                    Text(error).foregroundStyle(.red)
                    Button("Retry Settings") { Task { await settings.retryPersistence() } }
                }
                .padding()
            }
        }
        .padding(20)
        .frame(width: 580, height: 600)
    }
}
