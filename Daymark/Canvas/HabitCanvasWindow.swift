import AppKit
import CoreGraphics
import Foundation
import WebKit

private final class WeakScriptMessageProxy: NSObject, WKScriptMessageHandler {
    weak var target: HabitCanvasWindow?

    init(target: HabitCanvasWindow) {
        self.target = target
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        let body = message.body as? [String: Any]
        let type = body?["type"] as? String
        Task { @MainActor [weak target] in
            if type == "ready" {
                target?.handleRendererReady()
            }
        }
    }
}

struct SafeInsetsPayload: Codable, Sendable, Equatable {
    let top: Double
    let bottom: Double
    let left: Double
    let right: Double
    let desktopRightReserve: Double

    static func from(
        screenFrame: NSRect,
        visibleFrame: NSRect,
        desktopRightReserve: Double = 0
    ) -> SafeInsetsPayload {
        let top = max(0, Double(screenFrame.maxY - visibleFrame.maxY))
        let bottom = max(0, Double(visibleFrame.minY - screenFrame.minY))
        let left = max(0, Double(visibleFrame.minX - screenFrame.minX))
        let right = max(0, Double(screenFrame.maxX - visibleFrame.maxX))
        return SafeInsetsPayload(
            top: top,
            bottom: bottom,
            left: left,
            right: right,
            desktopRightReserve: max(0, desktopRightReserve)
        )
    }
}

@MainActor
final class HabitCanvasWindow: NSWindow {
    private static let bridgeHandlerName = "daymarkBridge"

    private let webView: WKWebView
    private var isRendererReady = false

    private var pendingSnapshot: (snapshot: CanvasSnapshotPayload, insets: SafeInsetsPayload)?
    private var pendingSettings: CanvasSettingsPayload?
    private var pendingPowerState: DisplayPowerState?

    init(screenFrame: NSRect) {
        let config = WKWebViewConfiguration()
        config.suppressesIncrementalRendering = true

        let contentController = WKUserContentController()
        config.userContentController = contentController

        let webView = WKWebView(frame: NSRect(origin: .zero, size: screenFrame.size), configuration: config)
        webView.autoresizingMask = [.width, .height]
        webView.setValue(false, forKey: "drawsBackground")
        self.webView = webView

        super.init(
            contentRect: screenFrame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )

        let proxy = WeakScriptMessageProxy(target: self)
        contentController.add(proxy, name: Self.bridgeHandlerName)

        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        ignoresMouseEvents = true
        hasShadow = false
        isOpaque = false
        backgroundColor = .clear
        isReleasedWhenClosed = false
        animationBehavior = .none

        contentView = webView
        setFrame(screenFrame, display: true)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func loadRenderer() {
        guard let indexURL = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "Renderer") else {
            return
        }
        let directoryURL = indexURL.deletingLastPathComponent()
        webView.loadFileURL(indexURL, allowingReadAccessTo: directoryURL)
    }

    func updateSnapshot(_ snapshot: CanvasSnapshotPayload, insets: SafeInsetsPayload) {
        pendingSnapshot = (snapshot, insets)
        guard isRendererReady else { return }
        pushSnapshot(snapshot, insets: insets)
    }

    func triggerCompletionBurst(habitID: UUID, dateString: String) {
        guard isRendererReady else { return }
        let js = "window.dmTriggerCompletionBurst(\"\(habitID.uuidString)\", \"\(dateString)\");"
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    func updateSettings(_ payload: CanvasSettingsPayload) {
        pendingSettings = payload
        guard isRendererReady else { return }
        pushSettings(payload)
    }

    func updatePowerState(_ powerState: DisplayPowerState) {
        pendingPowerState = powerState
        guard isRendererReady else { return }
        pushPowerState(powerState)
    }

    func teardown() {
        webView.stopLoading()
        webView.configuration.userContentController.removeScriptMessageHandler(forName: Self.bridgeHandlerName)
        orderOut(nil)
        close()
    }

    fileprivate func handleRendererReady() {
        isRendererReady = true
        if let settings = pendingSettings {
            pushSettings(settings)
        }
        if let powerState = pendingPowerState {
            pushPowerState(powerState)
        }
        if let (snapshot, insets) = pendingSnapshot {
            pushSnapshot(snapshot, insets: insets)
        }
    }

    private func pushSnapshot(_ snapshot: CanvasSnapshotPayload, insets: SafeInsetsPayload) {
        struct Envelope: Encodable {
            let snapshot: CanvasSnapshotPayload
            let insets: SafeInsetsPayload
        }
        guard let data = try? JSONEncoder().encode(Envelope(snapshot: snapshot, insets: insets)),
              let json = String(data: data, encoding: .utf8) else {
            return
        }
        webView.evaluateJavaScript("window.dmSetSnapshot(\(json));", completionHandler: nil)
    }

    private func pushSettings(_ payload: CanvasSettingsPayload) {
        guard let data = try? JSONEncoder().encode(payload),
              let json = String(data: data, encoding: .utf8) else {
            return
        }
        webView.evaluateJavaScript("window.dmUpdateSettings(\(json));", completionHandler: nil)
    }

    private func pushPowerState(_ state: DisplayPowerState) {
        let js = "window.dmSetPowerState(\(state.paused ? "true" : "false"), \(state.targetFps), \(state.reduceMotion ? "true" : "false"));"
        webView.evaluateJavaScript(js, completionHandler: nil)
    }
}
