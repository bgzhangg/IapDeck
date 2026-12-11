import SwiftUI

/// Cabecera de un grupo de la barra lateral (Favoritos, una organización…) que se pliega con un clic.
struct GroupHeader: View {
    let title: String
    var systemImage: String?
    let count: Int
    let collapsed: Bool
    let toggle: () -> Void

    var body: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.15)) { toggle() }
        } label: {
            HStack(spacing: 5) {
            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .bold))
                .rotationEffect(.degrees(collapsed ? 0 : 90))
                .foregroundStyle(.secondary)
                .frame(width: 10)
            if let systemImage {
                Image(systemName: systemImage)
            }
            Text(title)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 4)
            Text("\(count)")
                .monospacedDigit()
                .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(collapsed ? "Desplegar" : "Plegar")
        .accessibilityLabel("\(title), \(collapsed ? "plegado" : "desplegado")")
    }
}
