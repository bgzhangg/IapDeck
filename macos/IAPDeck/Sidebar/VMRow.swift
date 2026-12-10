import IAPDeckCore
import SwiftUI

struct VMRow: View {
    let instance: Instance
    let busy: Bool

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(dotColor)
                .frame(width: 8, height: 8)
                .help(instance.status)
            Image(systemName: instance.isWindows ? "pc" : "apple.terminal")
                .foregroundStyle(.secondary)
                .frame(width: 16)
                .help(instance.isWindows ? "Windows" : "Linux")
            VStack(alignment: .leading, spacing: 1) {
                Text(instance.name).lineLimit(1)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if busy {
                ProgressView().controlSize(.small)
            }
        }
        .padding(.vertical, 1)
    }

    private var detail: String {
        [instance.zone, instance.internalIP].compactMap { $0 }.joined(separator: " · ")
    }

    private var dotColor: Color {
        switch instance.stateKind {
        case .running: return .green
        case .transition: return .orange
        case .stopped: return .gray.opacity(0.6)
        }
    }
}
