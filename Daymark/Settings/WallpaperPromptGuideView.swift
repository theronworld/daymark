import AppKit
import SwiftUI

enum DaymarkWallpaperPromptLink {
    static let purchaseURLString = "https://superprofile.bio/vp/daymarkprompt"

    static var purchaseURL: URL? {
        URL(string: purchaseURLString)
    }

    @MainActor
    static func openPurchasePage() {
        guard let url = purchaseURL else { return }
        NSWorkspace.shared.open(url)
    }
}

struct WallpaperPromptGuideView: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Turn any photo, artwork, car, anime frame, or scene you love into a Daymark-ready wallpaper using an AI image generator (like ChatGPT or Gemini) so the upper 70–80% stays calm for your habits.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 6) {
                guideStep(
                    number: "1",
                    title: "Get the Daymark AI Wallpaper Prompt",
                    detail: "Includes exact layout, contrast, and 16:10 composition rules."
                )
                guideStep(
                    number: "2",
                    title: "Attach any reference image in ChatGPT or another AI tool",
                    detail: "Upload your favorite image and paste the prompt to generate a matching wallpaper."
                )
                guideStep(
                    number: "3",
                    title: "Save and apply it",
                    detail: "Download the generated image and click Add Wallpaper... above."
                )
            }
            .padding(.vertical, 2)

            Button {
                DaymarkWallpaperPromptLink.openPurchasePage()
            } label: {
                Label("Get Wallpaper Prompt...", systemImage: "arrow.up.right.square")
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(.vertical, 2)
    }

    private func guideStep(number: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(number)
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(BrandAssets.contrastInk(for: colorScheme))
                .frame(width: 18, height: 18)
                .background {
                    Circle()
                        .fill(BrandAssets.ink(for: colorScheme))
                }
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
