import AppKit
import IAPDeckCore
import SwiftUI

/// Avisos en la esquina inferior del contenido.
struct NoticesView: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .trailing, spacing: 8) {
            ForEach(model.notices) { notice in
                row(notice).transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(14)
        .animation(.easeOut(duration: 0.2), value: model.notices)
    }

    private func row(_ notice: Notice) -> some View {
        HStack(spacing: 10) {
            switch notice.kind {
            case .progress: ProgressView().controlSize(.small)
            case .error: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
            case .info: Image(systemName: "info.circle").foregroundStyle(.secondary)
            }
            Text(notice.text)
                .font(.callout)
                .lineLimit(5)
                .textSelection(.enabled)
            switch notice.action {
            case .connect(let inst)?:
                Button("Conectar") {
                    model.dismissNotice(notice.id)
                    Task { await model.connect(model.instance(forKey: inst.key) ?? inst) }
                }
            case .reveal(let url)?:
                Button("Mostrar en el Finder") {
                    NSWorkspace.shared.open(url)
                    model.dismissNotice(notice.id)
                }
            case .show(let sheet)?:
                Button("Ver contraseña") {
                    model.toolSheet = sheet
                    model.dismissNotice(notice.id)
                }
            case nil: EmptyView()
            }
            if notice.kind != .progress {
                Button { model.dismissNotice(notice.id) } label: {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Cerrar aviso")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.separator))
        .frame(maxWidth: 460, alignment: .trailing)
    }
}
