import SwiftUI

struct ReglagesView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(DevoirsStore.self) private var store
    @AppStorage("serverURL") private var serveur = ""
    @AppStorage("remindersList") private var liste = "Devoirs"
    @AppStorage("autoSyncReminders") private var autoSync = true
    @AppStorage("calendarName") private var nomCalendrier = "Cours"
    @AppStorage("calendarIdentifier") private var identifiantCalendrier = ""
    @AppStorage("autoSyncCalendar") private var autoSyncCalendrier = false
    @AppStorage("notifNouveaux") private var notifNouveaux = true
    @AppStorage("notifVeille") private var notifVeille = true
    @AppStorage("notifNotes") private var notifNotes = true
    @AppStorage("notifCours") private var notifCours = true
    @Environment(PronoteStore.self) private var pronote
    @State private var code = ""
    @State private var autorise = Liaison.autorise
    @State private var enCours = false
    @State private var syncCalEnCours = false
    @State private var calendriersDisponibles: [OptionCalendrier] = []
    @State private var erreur: String?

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
                    Toggle("Synchroniser automatiquement", isOn: $autoSyncCalendrier)
                        .onChange(of: autoSyncCalendrier) { _, active in
                            if active { synchroniserCalendrier() }
                        }
                    Picker("Calendrier", selection: $identifiantCalendrier) {
                        Text("Calendrier dédié « \(nomCalendrier.isEmpty ? "Cours" : nomCalendrier) » (auto)").tag("")
                        ForEach(calendriersDisponibles) { cal in
                            Text(cal.libelle).tag(cal.id)
                        }
                    }
                    if identifiantCalendrier.isEmpty {
                        TextField("Nom du calendrier", text: $nomCalendrier)
                    }
                    Button {
                        synchroniserCalendrier()
                    } label: {
                        Label("Synchroniser maintenant", systemImage: "calendar.badge.plus")
                    }
                    .disabled(syncCalEnCours)
                    if let bilan = pronote.dernierBilanCalendrier {
                        Text(bilan).font(.footnote).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Calendrier")
                } footer: {
                    Text("Tes cours PRONOTE (horaires, salle, professeur et cours annulés) sont ajoutés dans le calendrier choisi, sans jamais modifier tes événements personnels.")
                }

                Section {
                    Toggle("Nouveau devoir", isOn: $notifNouveaux)
                    Toggle("La veille à 18 h", isOn: $notifVeille)
                        .onChange(of: notifVeille) { Task { await Notifs.planifierVeille(store.devoirs) } }
                    Toggle("Nouvelles notes", isOn: $notifNotes)
                    Toggle("Profs absents & changements de cours", isOn: $notifCours)
                } header: {
                    Text("Notifications")
                } footer: {
                    Text("Notifications locales pour les nouveaux devoirs, nouvelles notes, professeurs absents et changements de salle ou d'horaire. L'app vérifie en arrière-plan quand iOS le permet.")
                }

                Section {
                    TextField(DevoirsAPI.serveurParDefaut, text: $serveur)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Adresse du mini-PC à la maison")
                } footer: {
                    Text("Laisse vide pour utiliser l'adresse habituelle. Les widgets se mettent à jour sur le Wi-Fi de la maison.")
                }

                acces

                Section("À propos") {
                    LabeledContent("Application", value: "Scolar")
                    LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?")
                    Text("Les brouillons sont préparés par Mentor (Gemini) sur le mini-PC à partir de PRONOTE et des liens des consignes.")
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
            .task {
                calendriersDisponibles = await CalendarSync.shared.calendriersModifiables(demanderAcces: false)
                if !identifiantCalendrier.isEmpty && !calendriersDisponibles.contains(where: { $0.id == identifiantCalendrier }) {
                    identifiantCalendrier = ""
                }
            }
        }
    }

    private func synchroniserCalendrier() {
        guard !syncCalEnCours else { return }
        syncCalEnCours = true
        Task {
            defer { syncCalEnCours = false }
            if let msg = await pronote.synchroniserCalendrier(silencieux: false) {
                store.afficher(msg)
            }
            calendriersDisponibles = await CalendarSync.shared.calendriersModifiables(demanderAcces: false)
        }
    }

    private var acces: some View {
        Section {
            if autorise {
                Label("Cet iPhone est autorisé", systemImage: "checkmark.shield.fill").foregroundStyle(.green)
                LabeledContent("À distance", value: Liaison.aDistance ? "Actif" : "Pas encore ouvert")
                Button("Retirer l'accès de cet iPhone", role: .destructive) {
                    pronote.oublier()
                    autorise = false
                }
            } else {
                SecureField("Code du mini-PC", text: $code)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .onSubmit(autoriser)
                Button("Autoriser cet iPhone", systemImage: "key.fill", action: autoriser)
                    .disabled(code.isEmpty || enCours)
                if let erreur {
                    Text(erreur).font(.footnote).foregroundStyle(.red)
                }
            }
        } header: {
            Text("Accès sécurisé")
        } footer: {
            Text(autorise
                ? "Notes, cours, devoirs et questions à Mentor sont chiffrés entre cet iPhone et le mini-PC. La clé reste dans la puce sécurisée de l'iPhone."
                : "À faire une seule fois, sur le Wi-Fi de la maison. Le code ne sert qu'une fois et n'est pas gardé.")
        }
    }

    private func autoriser() {
        guard !code.isEmpty, !enCours else { return }
        enCours = true
        erreur = nil
        Task {
            defer { enCours = false }
            do {
                try await Liaison.autoriser(code: code)
                code = ""
                autorise = true
                await pronote.actualiser()
                await store.actualiser(synchroniserRappels: false)
            } catch Liaison.Erreur.codeRefuse {
                erreur = "Code refusé. Demande le code actuel au mini-PC, puis réessaie."
            } catch {
                erreur = "Mini-PC injoignable. Vérifie que tu es sur le Wi-Fi de la maison."
            }
        }
    }
}
