import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct WallpaperGalleryView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var settings: DaymarkSettings
    let wallpaperManager: DesktopWallpaperManager
    var columns: Int = 4
    var tileHeight: CGFloat = 78
    var showUserHeaderWhenEmpty: Bool = true

    @State private var presets: [WallpaperPreset] = []

    var body: some View {
        let gridColumns = Array(repeating: GridItem(.flexible(), spacing: 12), count: columns)

        VStack(alignment: .leading, spacing: 10) {
            if !presets.isEmpty || showUserHeaderWhenEmpty {
                HStack {
                    Text("Wallpapers")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Open Folder") {
                        NSWorkspace.shared.open(wallpaperManager.userWallpapersFolderURL)
                    }
                    .buttonStyle(.link)
                    .font(.system(size: 11))
                }
            }

            if presets.isEmpty {
                Text("No wallpapers yet. Drop images in the Wallpapers folder or click Add Wallpaper below.")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .padding(.vertical, 6)
            } else {
                presetGrid(presets: presets, columns: gridColumns)
            }
        }
        .padding(.vertical, 4)
        .onAppear {
            reloadWallpapers()
        }
        .onChange(of: settings.selectedWallpaperID) { _, _ in
            reloadWallpapers()
        }
    }

    private func presetGrid(presets: [WallpaperPreset], columns: [GridItem]) -> some View {
        LazyVGrid(columns: columns, spacing: 12) {
            ForEach(presets) { preset in
                let isSelected = settings.selectedWallpaperID == preset.id
                Button {
                    wallpaperManager.applyPreset(preset, settings: settings)
                } label: {
                    ZStack(alignment: .topTrailing) {
                        Group {
                            if let thumb = wallpaperManager.thumbnail(for: preset) {
                                Image(nsImage: thumb)
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                            } else {
                                Rectangle()
                                    .fill(Color(hexString: preset.previewHex) ?? .secondary.opacity(0.25))
                            }
                        }
                        .frame(height: tileHeight)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(
                                    isSelected ? BrandAssets.ink(for: colorScheme) : Color.primary.opacity(0.14),
                                    lineWidth: isSelected ? 2.4 : 0.75
                                )
                        }

                        if isSelected {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 14))
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(BrandAssets.contrastInk(for: colorScheme), BrandAssets.ink(for: colorScheme))
                                .padding(5)
                        }
                    }
                }
                .buttonStyle(.plain)
                .help("Set \(preset.name) as your Mac wallpaper")
            }
        }
    }

    private func reloadWallpapers() {
        presets = wallpaperManager.availableWallpapers()
    }

    @MainActor
    static func pickCustomWallpaper(wallpaperManager: DesktopWallpaperManager, settings: DaymarkSettings) {
        let panel = NSOpenPanel()
        panel.title = "Add Wallpaper"
        panel.message = "Select an image to add to My Wallpapers and set as your Mac desktop wallpaper."
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false

        if panel.runModal() == .OK, let url = panel.url {
            wallpaperManager.applyCustomImage(at: url, settings: settings)
        }
    }
}

private extension Color {
    init?(hexString: String) {
        let cleaned = hexString.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard cleaned.count == 6, let value = UInt64(cleaned, radix: 16) else { return nil }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1.0)
    }
}
