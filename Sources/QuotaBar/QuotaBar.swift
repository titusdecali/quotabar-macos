import AppKit
import Observation
import SwiftUI

struct ProviderState {
    var snapshot: Snapshot?
    var error: String?
    var loading = true
}

@MainActor @Observable
final class UsageStore {
    static let interval = Duration.seconds(60)

    private(set) var states: [Provider: ProviderState] = [:]
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?

    func start() {
        guard refreshTask == nil else { return }
        refreshTask = Task {
            let clock = ContinuousClock()
            while !Task.isCancelled {
                let next = clock.now.advanced(by: Self.interval)
                await refresh()
                try? await clock.sleep(until: next)
            }
        }
    }

    private func refresh() async {
        await withTaskGroup(of: (Provider, Result<Snapshot, Error>).self) { group in
            for provider in Provider.allCases {
                group.addTask(priority: .utility) {
                    (provider, Result { try Command.read(provider) })
                }
            }
            for await (provider, result) in group {
                var state = states[provider, default: ProviderState()]
                state.loading = false
                switch result {
                case .success(let snapshot):
                    state.snapshot = snapshot
                    state.error = nil
                case .failure(let error):
                    state.error = error.localizedDescription
                    if case ReadError.login = error { state.snapshot = nil }
                }
                states[provider] = state
                onChange?()
            }
        }
    }
}

@MainActor
final class MenuBarDelegate: NSObject, NSApplicationDelegate {
    private let store = UsageStore()
    private var items: [Provider: NSStatusItem] = [:]
    private var popover: NSPopover?
    private var shownProvider: Provider?

    func applicationDidFinishLaunching(_ notification: Notification) {
        for provider in Provider.allCases.reversed() {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item.autosaveName = "QuotaBar.\(provider.rawValue)"
            if let button = item.button {
                button.target = self
                button.action = #selector(togglePopover(_:))
                button.imagePosition = .imageOnly
                addProviderMark(provider, to: button)
            }
            items[provider] = item
        }
        store.onChange = { [weak self] in self?.render() }
        render()
        store.start()
    }

    private func addProviderMark(_ provider: Provider, to button: NSStatusBarButton) {
        let mark = StatusMarkView()
        mark.image = ProviderMark.image(for: provider)
        mark.imageScaling = .scaleProportionallyUpOrDown
        mark.setAccessibilityElement(false)
        mark.translatesAutoresizingMaskIntoConstraints = false
        button.addSubview(mark)

        NSLayoutConstraint.activate([
            mark.leadingAnchor.constraint(equalTo: button.leadingAnchor, constant: StatusGlyph.horizontalInset),
            mark.centerYAnchor.constraint(equalTo: button.centerYAnchor),
            mark.widthAnchor.constraint(equalToConstant: StatusGlyph.markSize),
            mark.heightAnchor.constraint(equalToConstant: StatusGlyph.markSize),
        ])
    }

    private func render() {
        for (provider, item) in items {
            let state = store.states[provider, default: ProviderState()]
            let quotas = state.snapshot?.compact ?? []
            let image = StatusGlyph.make(quotas: quotas, loading: state.loading, stale: state.error != nil)
            item.button?.image = image
            item.length = image.size.width + StatusGlyph.horizontalInset * 2

            let summary = quotas.map { "\($0.window.label) \($0.percentLabel) left" }.joined(separator: ", ")
            let stateText = state.error != nil ? "Usage unavailable" : (state.loading ? "Checking usage" : "No limits reported")
            let detail = summary.isEmpty ? stateText : (state.error == nil ? summary : "Last reading, \(summary)")
            item.button?.setAccessibilityLabel("\(provider.title), \(detail)")
            item.button?.toolTip = "\(provider.title) · \(detail)"
        }
    }

    @objc private func togglePopover(_ sender: NSStatusBarButton) {
        guard let provider = items.first(where: { $0.value.button === sender })?.key else { return }
        if let shown = popover, shown.isShown {
            shown.close()
            if shownProvider == provider { return }
        }

        let panel = NSPopover()
        panel.behavior = .transient
        panel.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let view = UsagePopover(provider: provider, store: store)
        panel.contentViewController = NSHostingController(rootView: view)
        popover = panel
        shownProvider = provider
        panel.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
    }
}

private final class StatusMarkView: NSImageView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

enum ProviderMark {
    static func image(for provider: Provider) -> NSImage? {
        Bundle.main.image(forResource: NSImage.Name("provider-\(provider.rawValue)"))
            ?? NSImage(systemSymbolName: provider.symbol, accessibilityDescription: nil)
    }
}

enum StatusGlyph {
    static let markSize: CGFloat = 20
    static let horizontalInset: CGFloat = 3

    static func make(quotas: [Quota], loading: Bool, stale: Bool) -> NSImage {
        let oneLine = quotas.count < 2
        let mainFont = NSFont.monospacedDigitSystemFont(ofSize: oneLine ? 10 : 9, weight: .semibold)
        let labelFont = NSFont.monospacedDigitSystemFont(ofSize: 8, weight: .medium)
        let placeholder = loading ? "…" : "—"
        let maxValue = quotas.map { ($0.percentLabel as NSString).size(withAttributes: [.font: mainFont]).width }.max()
        let valueWidth = ceil(maxValue ?? (placeholder as NSString).size(withAttributes: [.font: mainFont]).width)
        let labelWidth: CGFloat = quotas.isEmpty ? 0 : 13
        let textStart = markSize + 3
        let width = ceil(textStart + labelWidth + valueWidth + (stale ? 7 : 0))
        let glyph = NSImage(size: NSSize(width: width, height: 22), flipped: true) { _ in
            let main: [NSAttributedString.Key: Any] = [.font: mainFont, .foregroundColor: NSColor.black]
            let label: [NSAttributedString.Key: Any] = [.font: labelFont, .foregroundColor: NSColor.black.withAlphaComponent(0.70)]
            if quotas.isEmpty {
                (placeholder as NSString).draw(at: NSPoint(x: textStart, y: 4.5), withAttributes: main)
            }
            for (index, quota) in quotas.enumerated() {
                let y: CGFloat = oneLine ? 4.5 : CGFloat(index * 10) - 0.5
                (quota.window.shortLabel as NSString).draw(at: NSPoint(x: textStart, y: y + 1), withAttributes: label)
                let value = quota.percentLabel as NSString
                let textWidth = value.size(withAttributes: main).width
                value.draw(at: NSPoint(x: textStart + labelWidth + valueWidth - textWidth, y: y), withAttributes: main)
            }
            if stale && !quotas.isEmpty {
                NSColor.black.setFill()
                NSBezierPath(ovalIn: NSRect(x: width - 4, y: 9.5, width: 3, height: 3)).fill()
            }
            return true
        }
        glyph.isTemplate = true
        return glyph
    }
}

@main
struct QuotaBar {
    @MainActor static func main() {
        if CommandLine.arguments.contains("--check") {
            for provider in Provider.allCases {
                do {
                    let snapshot = try Command.read(provider)
                    for group in snapshot.groups {
                        let heading = [provider.title, group.title].compactMap { $0 }.joined(separator: " / ")
                        let values = group.quotas.map { "\($0.window.label) \($0.percentLabel) left" }.joined(separator: ", ")
                        print("\(heading) — \(values)")
                    }
                    if snapshot.groups.isEmpty { print("\(provider.title) — no limits reported") }
                } catch {
                    print("\(provider.title) — \(error.localizedDescription)")
                }
            }
            return
        }

        let app = NSApplication.shared
        let delegate = MenuBarDelegate()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
