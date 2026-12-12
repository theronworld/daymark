import AppKit
import SwiftUI

enum BrandAssets {
    // Official Monochrome Brand Kit
    static let obsidian = Color(red: 20.0 / 255.0, green: 20.0 / 255.0, blue: 20.0 / 255.0)       // #141414
    static let ivory = Color(red: 245.0 / 255.0, green: 243.0 / 255.0, blue: 239.0 / 255.0)         // #F5F3EF
    static let graphite = Color(red: 48.0 / 255.0, green: 48.0 / 255.0, blue: 48.0 / 255.0)         // #303030
    static let silver = Color(red: 163.0 / 255.0, green: 163.0 / 255.0, blue: 163.0 / 255.0)        // #A3A3A3

    static func ink(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? ivory : obsidian
    }

    static func contrastInk(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? obsidian : ivory
    }

    @MainActor
    static func appIconImage() -> NSImage? {
        bundledImage(named: "Daymark-Obsidian-Textured")
            ?? bundledImage(named: "Daymark-Obsidian-Flat")
            ?? menuBarTemplateImage()
    }

    @MainActor
    static func menuBarTemplateImage() -> NSImage? {
        let image = NSImage(size: NSSize(width: 18, height: 18))
        let names = ["MenuBar-template-18px", "MenuBar-template-36px", "MenuBar-template-54px"]
        for name in names {
            if let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "Brand"),
               let data = try? Data(contentsOf: url),
               let rep = NSBitmapImageRep(data: data) {
                image.addRepresentation(rep)
            }
        }
        guard !image.representations.isEmpty else {
            let fallback = NSImage(systemSymbolName: "circle.grid.3x3.fill", accessibilityDescription: "Daymark")
            fallback?.isTemplate = true
            return fallback
        }
        image.isTemplate = true
        image.accessibilityDescription = "Daymark"
        return image
    }

    static func bundledImage(named name: String) -> NSImage? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "Brand") else {
            return nil
        }
        return NSImage(contentsOf: url)
    }
}
