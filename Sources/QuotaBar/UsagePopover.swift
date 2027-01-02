import AppKit
import SwiftUI

struct UsagePopover: View {
    var provider: Provider
    var store: UsageStore
    var showServices: () -> Void

    private var state: ProviderState { store.states[provider, default: ProviderState()] }
    private var accent: Color {
        switch provider {
        case .codex: .indigo
        case .antigravity: .blue
        case .claude: .orange
        case .grok: .primary
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 18)
                .padding(.vertical, 15)
            Divider()
            if let snapshot = state.snapshot, !snapshot.groups.isEmpty {
                if snapshot.groups.flatMap(\.quotas).count > 6 {
                    ScrollView { sections(snapshot) }.frame(height: 370)
                } else {
                    sections(snapshot)
                }
            } else {
                emptyState
                    .padding(18)
            }
            Divider()
            footer
                .padding(.horizontal, 18)
                .padding(.vertical, 9)
        }
        .frame(width: 310)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var header: some View {
        HStack(spacing: 11) {
            if let mark = ProviderMark.image(for: provider) {
                Image(nsImage: mark)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 38, height: 38)
                    .accessibilityHidden(true)
            }

            Text(provider.title)
                .font(.system(size: 19, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            Spacer()
        }
    }

    private func sections(_ snapshot: Snapshot) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if let error = state.error {
                Label("Last reading. \(error)", systemImage: "clock.arrow.circlepath")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(Array(snapshot.groups.enumerated()), id: \.offset) { index, group in
                if index > 0 { Divider() }
                VStack(alignment: .leading, spacing: 11) {
                    if let title = group.title {
                        Text(title)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .accessibilityAddTraits(.isHeader)
                    }
                    ForEach(Array(group.quotas.enumerated()), id: \.offset) { _, quota in
                        QuotaRow(quota: quota, accent: accent)
                    }
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 15)
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 8) {
            if state.loading {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Checking usage…")
                }
            } else if let error = state.error {
                Text(error)
                    .fixedSize(horizontal: false, vertical: true)
                Link("Setup guide", destination: provider.setupURL)
            } else {
                Text("No 5-hour or weekly limit reported for this account.")
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if let snapshot = state.snapshot {
                let caption = state.error == nil ? "Updated " : "Last read "
                Text(caption + snapshot.updatedAt.formatted(.dateTime.hour().minute()))
                    .help("Checks every minute")
            } else {
                Text("Checks every minute")
            }
            Spacer()
            Button(action: showServices) {
                Image(systemName: "gearshape").frame(width: 19, height: 19)
            }
            .buttonStyle(.borderless)
            .help("Choose services")
            .accessibilityLabel("Choose services")

            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                Image(systemName: "power").frame(width: 19, height: 19)
            }
            .buttonStyle(.borderless)
            .help("Quit QuotaBar")
            .accessibilityLabel("Quit QuotaBar")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

private struct QuotaRow: View {
    var quota: Quota
    var accent: Color

    private var resetText: String? {
        if let label = quota.resetLabel, !label.isEmpty { return "Resets \(label)" }
        if let date = quota.resetsAt {
            return "Resets " + date.formatted(.dateTime.month(.abbreviated).day().hour().minute())
        }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(quota.window.label)
                    .font(.system(size: 13, weight: .medium))
                Spacer()
                Text(quota.percentLabel)
                    .font(.system(size: 15, weight: .semibold, design: .monospaced))
                    + Text(" left").font(.system(size: 11)).foregroundColor(.secondary)
            }
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(.primary.opacity(0.09))
                    Capsule().fill(accent).frame(width: geometry.size.width * quota.remaining / 100)
                }
            }
            .frame(height: 4)
            .accessibilityHidden(true)

            if let resetText {
                Text(resetText)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
