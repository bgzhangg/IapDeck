import IAPDeckCore
import SwiftUI

/// Contenido sin pestañas: sesiones de la última vez y favoritas, a un clic.
struct QuickConnectView: View {
    let model: AppModel

    var body: some View {
        let last = model.restorableSessions
        let favorites = model.favoriteInstances
        if last.isEmpty && favorites.isEmpty {
            ContentUnavailableView {
                Label("Sin sesiones", systemImage: "rectangle.stack")
            } description: {
                Text("Haz doble clic en una VM para conectar. Aquí aparecerán tus favoritas y las sesiones que tenías abiertas al salir.")
            }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    Text("Conexión rápida").font(.title2.weight(.semibold))
                    if !last.isEmpty {
                        section("Sesiones de la última vez", last.map { model.instance(forKey: $0.key) ?? $0 }) {
                            Button("Restaurar todas") { Task { await model.restoreSessions() } }
                                .disabled(model.gcloud == nil)
                        }
                    }
                    if !favorites.isEmpty {
                        section("Favoritas", favorites) { EmptyView() }
                    }
                }
                .frame(maxWidth: 820, alignment: .leading)
                .padding(28)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func section(_ title: String, _ instances: [Instance],
                         @ViewBuilder accessory: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                accessory()
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 10)], spacing: 10) {
                ForEach(instances) { inst in card(inst) }
            }
        }
    }

    private func card(_ inst: Instance) -> some View {
        Button { Task { await model.connect(inst) } } label: {
            // Sin cargar todavía no se sabe su estado: no se pinta como encendida.
            VMRow(instance: model.instance(forKey: inst.key) ?? inst.withStatus("UNKNOWN"),
                  busy: model.busyInstances.contains(inst.key), showProject: true)
                .padding(10)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 9))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Conectar a \(inst.name)")
    }
}
