import SwiftUI

struct NotebooksView: View {
    @EnvironmentObject private var model: AppModel
    @State private var adding = false
    @State private var name = ""

    var body: some View {
        Page(title: L.t("notebooks.title"), subtitle: L.t("notebooks.intro")) {
            VStack(spacing: 8) {
                ForEach(model.notebooks) { book in
                    Button {
                        Task { await model.switchNotebook(book) }
                    } label: {
                        IconRow(icon: "book.closed.fill", tone: .sage) {
                            Text(book.title).font(.subheadline.bold())
                            Spacer()
                            if book == model.notebook {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.mean)
                            }
                        }.contentShape(Rectangle())
                    }
                    .buttonStyle(DesignButtonStyle())
                    .accessibilityAddTraits(book == model.notebook ? .isSelected : [])
                }
            }.card(12)
            ActionButton("notebooks.add", id: "notebooks.add", kind: .primary,
                         icon: model.hasPro ? "plus" : "lock.fill") {
                if model.hasPro { name = ""; adding = true }
                else { model.showPaywall = true }
            }
        }
        .disabled(model.busy || model.healthBusy)
        .alert(L.t("notebooks.add"), isPresented: $adding) {
            TextField(L.t("notebooks.name"), text: $name)
            Button(L.t("save")) { Task { await model.createNotebook(named: name) } }
            Button(L.t("cancel"), role: .cancel) {}
        }
    }
}
