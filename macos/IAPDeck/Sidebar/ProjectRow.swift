import IAPDeckCore
import SwiftUI

/// Fila de un proyecto: nombre, ID, carga y error.
struct ProjectRow: View {
    let project: CloudProject
    let state: ProjectState?

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "square.stack.3d.up")
                .foregroundStyle(.secondary)
            Text(project.name).lineLimit(1)
            if project.name != project.id {
                Text(project.id)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            if let error = state?.error {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.yellow)
                    .help(error)
            }
            Spacer(minLength: 0)
            if state?.isLoading == true {
                ProgressView().controlSize(.mini)
            }
        }
        .help(project.id)
    }
}
