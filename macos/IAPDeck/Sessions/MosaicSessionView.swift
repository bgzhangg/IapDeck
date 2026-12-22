import SwiftUI

struct MosaicSessionView: View {
    @Bindable var session: MosaicSession

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("\(session.panes.count) terminales").foregroundStyle(.secondary)
                Spacer()
                Toggle(session.isBroadcasting ? "Escribiendo en todas" : "Escribir en todas", isOn: $session.isBroadcasting)
                    .toggleStyle(.button)
                    .tint(.red)
                    .help("Lo que escribas en una terminal se envía a todas")
            }
            .font(.callout)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            grid
                .padding(4)
                .background(session.isBroadcasting ? AnyShapeStyle(.red.opacity(0.35)) : AnyShapeStyle(.clear))
        }
    }

    private var grid: some View {
        let columns = session.columns
        let rows = stride(from: 0, to: session.panes.count, by: columns).map {
            Array(session.panes[$0..<min($0 + columns, session.panes.count)])
        }
        return Grid(horizontalSpacing: 4, verticalSpacing: 4) {
            ForEach(rows, id: \.first?.id) { row in
                GridRow {
                    ForEach(row) { pane in
                        VStack(spacing: 0) {
                            Text("\(pane.instance.name) · \(pane.instance.project)")
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(.bar)
                            SshSessionView(session: pane.ssh, isOnlyTerminal: false,
                                           takesFocus: pane.id == session.panes.first?.id)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                    }
                }
            }
        }
    }
}
