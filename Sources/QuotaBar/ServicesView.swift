import AppKit
import SwiftUI

struct ServicesView: View {
    var store: UsageStore

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Menu bar services")
                    .font(.title3.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Text("Choose which usage meters appear.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 0) {
                ForEach(Provider.allCases, id: \.self) { provider in
                    if provider != Provider.allCases.first { Divider() }
                    serviceRow(provider)
                }
            }
            .padding(.horizontal, 12)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))

            HStack {
                Spacer()
                Button("Done") { NSApplication.shared.keyWindow?.close() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(19)
        .frame(width: 330)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func serviceRow(_ provider: Provider) -> some View {
        Toggle(isOn: Binding(
            get: { store.enabled.contains(provider) },
            set: { store.setEnabled($0, for: provider) }
        )) {
            HStack(spacing: 9) {
                if let mark = ProviderMark.image(for: provider) {
                    Image(nsImage: mark)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 22, height: 22)
                        .accessibilityHidden(true)
                }
                Text(provider.title)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch)
        .accessibilityLabel(provider.title)
        .padding(.vertical, 11)
    }
}
