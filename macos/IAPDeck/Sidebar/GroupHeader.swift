import SwiftUI

/// Cabecera de un grupo de la barra lateral (Favoritos, una organización…) que se pliega con un clic.
struct GroupHeader<Accessory: View>: View {
    let title: String
    var systemImage: String?
    let count: Int
    let collapsed: Bool
    let toggle: () -> Void
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack(spacing: 6) {
            button
            accessory
        }
    }

    private var button: some View {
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

extension GroupHeader where Accessory == EmptyView {
    init(title: String, systemImage: String? = nil, count: Int, collapsed: Bool, toggle: @escaping () -> Void) {
        self.init(title: title, systemImage: systemImage, count: count, collapsed: collapsed, toggle: toggle) { EmptyView() }
    }
}
