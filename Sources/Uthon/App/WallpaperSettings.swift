import SwiftUI
import AppKit

/// Settings → Wallpaper: the changing desktop picture.
/// (Live wallpapers were removed in 0.9.0 to keep Nook light.)
struct WallpaperSettings: View {
    var body: some View {
        Form {
            SettingsPageHeader(tab: .wallpaper)
            DesktopPictureSection()
        }
        .formStyle(.grouped)
    }
}

/// The desktop picture that changes every day (moved here from General).
struct DesktopPictureSection: View {
    @ObservedObject private var library = UserLibrary.shared

    var body: some View {
        Section {
            Picker(L("Change wallpaper"), selection: $library.wallpaperSource) {
                ForEach(WallpaperSource.allCases) { Text(L($0.title)).tag($0) }
            }
            if library.wallpaperSource == .folder {
                HStack {
                    Text(library.wallpaperFolder.isEmpty ? L("No folder chosen") : library.wallpaperFolder)
                        .lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                    Spacer()
                    Button(L("Choose…")) {
                        let panel = NSOpenPanel()
                        panel.canChooseDirectories = true
                        panel.canChooseFiles = false
                        if panel.runModal() == .OK, let url = panel.url { library.wallpaperFolder = url.path }
                    }
                }
            }
            if library.wallpaperSource != .off {
                Toggle(L("A new wallpaper every day"), isOn: $library.wallpaperDaily)
                Button(L("Change wallpaper now")) { WallpaperChanger.shared.next() }
            }
        } header: {
            Text(L("Desktop picture"))
        } footer: {
            Text(L("Nook can change your desktop picture for you, from its own collection or a folder of yours."))
        }
    }
}
