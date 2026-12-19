import SwiftUI

struct ReglagesView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(DevoirsStore.self) private var store
    @AppStorage("serverURL") private var serveur = ""
    @AppStorage("remindersList") private var liste = "Devoirs"
    @AppStorage("autoSyncReminders") private var autoSync = true
    @AppStorage("notifNouveaux") private var notifNouveaux = true
    @AppStorage("notifVeille") private var notifVeille = true

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Synchroniser automatiquement", isOn: $autoSync)
                    TextField("Nom de la liste", text: $liste)
                    Button {
                        Task { await store.synchroniser(silencieux: false) }
                    } label: {
                        Label("Synchroniser maintenant", systemImage: "arrow.triangle.2.circlepath")
                    }
                    if let bilan = store.dernierBilanRappels {
                        Text(bilan).font(.footnote).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Rappels")
                } footer: {
                    Text("Chaque devoir devient un rappel avec le temps estimé, la date de rendu et le lien vers le brouillon. Un devoir marqué fait dans PRONOTE est coché automatiquement.")
                }

                Section {
                    Toggle("Nouveau devoir", isOn: $notifNouveaux)
                    Toggle("La veille à 18 h", isOn: $notifVeille)
                        .onChange(of: notifVeille) { Task { await Notifs.planifierVeille(store.devoirs) } }
                } header: {
                    Text("Notifications")
                } footer: {
                    Text("Une notification quand un nouveau devoir est analysé, avec « Brouillon prêt » ou « À faire toi-même » et le temps estimé. L'app vérifie en arrière-plan quand l'iPhone est sur le Wi-Fi de la maison.")
                }

                Section {
                    TextField(DevoirsAPI.serveurParDefaut, text: $serveur)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Mini-PC")
                } footer: {
                    Text("Laisse vide pour utiliser l'adresse de la maison. Les devoirs se mettent à jour quand l'iPhone est sur le Wi-Fi de la maison ; ailleurs, la dernière version est gardée.")
                }

                Section("À propos") {
                    LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?")
                    Text("Les brouillons sont préparés par Claude sur le mini-PC à partir de PRONOTE et des liens des consignes.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Réglages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK", systemImage: "checkmark") { dismiss() }
                }
            }
        }
    }
}
