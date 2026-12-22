import SwiftUI

struct ReglagesView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(DevoirsStore.self) private var store
    @Environment(PronoteStore.self) private var pronote
    @AppStorage(StylePolice.cle) private var stylePoliceRaw = StylePolice.systeme.rawValue
    @AppStorage(CouleurAccent.cle) private var couleurAccentRaw = CouleurAccent.indigo.rawValue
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
    @AppStorage("notifRappelCours") private var notifRappelCours = true
    @AppStorage("delaiRappelCours") private var delaiRappelCours = 10
    @AppStorage("autoLiveActivityCours") private var autoLiveActivityCours = true
    @State private var code = ""
    @State private var autorise = Liaison.autorise
    @State private var enCours = false
    @State private var syncCalEnCours = false
    @State private var calendriersDisponibles: [OptionCalendrier] = []
    @State private var erreur: String?

    private var stylePolice: StylePolice { StylePolice(rawValue: stylePoliceRaw) ?? .systeme }
    private var couleurAccent: CouleurAccent { CouleurAccent(rawValue: couleurAccentRaw) ?? .indigo }

    var body: some View {
        NavigationStack {
            Form {
                apparenceSection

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
                    Toggle("Rappel de salle avant un cours", isOn: $notifRappelCours)
                        .onChange(of: notifRappelCours) { replanifierRappelsCours() }
                    if notifRappelCours {
                        Picker("Prévenir avant le cours", selection: $delaiRappelCours) {
                            Text("5 minutes avant").tag(5)
                            Text("10 minutes avant").tag(10)
                            Text("15 minutes avant").tag(15)
                        }
                        .onChange(of: delaiRappelCours) { replanifierRappelsCours() }
                    }
                    Toggle("Cours en direct sur l'écran verrouillé", isOn: $autoLiveActivityCours)
                        .onChange(of: autoLiveActivityCours) { _, actif in
                            Task {
                                if actif {
                                    await pronote.verifierCoursLiveAutomatique()
                                } else {
                                    await pronote.desepinglerCours()
                                }
                            }
                        }
                } header: {
                    Text("Notifications & Écran verrouillé")
                } footer: {
                    Text("Notifications locales pour les nouveaux devoirs, nouvelles notes, professeurs absents, changements de salle et rappel avant tes cours. L'Activité en direct affiche le cours en cours et la salle sur l'écran verrouillé.")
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
        .fontDesign(stylePolice.design)
        .tint(couleurAccent.couleur)
    }

    private var apparenceSection: some View {
        Section {
            // Aperçu typographique en direct
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("APERÇU EN DIRECT")
                            .font(.caption2.weight(.semibold))
                            .tracking(0.8)
                            .foregroundStyle(couleurAccent.couleur)
                        Text("Mathématiques · Salle B204")
                            .font(Typo.titreCarte)
                            .foregroundStyle(.primary)
                    }
                    Spacer()
                    Text("16,5/20")
                        .font(.callout.weight(.semibold).monospacedDigit())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(couleurAccent.couleur.opacity(0.14), in: .capsule)
                        .foregroundStyle(couleurAccent.couleur)
                }
                Text("Exercices sur les fonctions affines et révision des formules avant le contrôle de jeudi.")
                    .font(.subheadline)
                    .lineSpacing(3)
                    .foregroundStyle(.secondary)
                HStack(spacing: 12) {
                    Label("09:00 – 10:00", systemImage: "clock")
                        .monospacedDigit()
                    Label(stylePolice.nom, systemImage: "textformat")
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            }
            .padding(.vertical, 6)

            Picker("Typographie", selection: $stylePoliceRaw) {
                ForEach(StylePolice.allCases) { style in
                    VStack(alignment: .leading) {
                        Text(style.nom).fontDesign(style.design)
                        Text(style.detail).font(.caption).foregroundStyle(.secondary)
                    }
                    .tag(style.rawValue)
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("Couleur d'accent")
                    .font(.subheadline)
                HStack(spacing: 12) {
                    ForEach(CouleurAccent.allCases) { item in
                        let actif = item == couleurAccent
                        Button {
                            withAnimation(.snappy) { couleurAccentRaw = item.rawValue }
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(item.couleur)
                                    .frame(width: 30, height: 30)
                                if actif {
                                    Circle()
                                        .strokeBorder(Color.primary, lineWidth: 2.5)
                                        .frame(width: 38, height: 38)
                                }
                            }
                            .frame(width: 40, height: 40)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(item.nom)
                        .accessibilityAddTraits(actif ? .isSelected : [])
                    }
                }
            }
            .padding(.vertical, 4)
        } header: {
            Text("Apparence & Typographie")
        } footer: {
            Text("S'applique instantanément à toute l'application Scolar.")
        }
    }

    private func replanifierRappelsCours() {
        Task {
            if let cours = pronote.donnees?.cours {
                await Notifs.planifierRappelsCours(cours)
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
