import CryptoKit
import Foundation
import Security
import UIKit

/// Liaison avec le mini-PC, à la maison comme à distance (serveur/passerelle.py).
/// La clé de l'iPhone est créée dans la Secure Enclave et n'en sort jamais.
enum Liaison {
    enum Erreur: Error { case nonAutorise, refuse, codeRefuse, horsLigne }

    struct Identite: Codable {
        /// Clé privée chiffrée par la Secure Enclave : inutilisable sur un autre appareil.
        let cle: Data
        let publique: Data
        let minipc: Data
        /// Adresse https du mini-PC, vide tant que l'accès à distance est fermé.
        var adresse: String
    }

    private static let session = URLSession(configuration: .ephemeral)

    static var autorise: Bool { identite != nil }
    static var aDistance: Bool { !(identite?.adresse ?? "").isEmpty }

    static func oublier() { identite = nil }

    // MARK: Autoriser cet iPhone (une seule fois, sur le Wi-Fi de la maison)

    static func autoriser(code saisi: String) async throws {
        let lettres = saisi.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        let code = stride(from: 0, to: lettres.count, by: 4).map { String(lettres.dropFirst($0).prefix(4)) }.joined(separator: "-")
        guard let acces = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly, .privateKeyUsage, nil),
              let url = maison?.appending(path: "autoriser") else { throw Erreur.horsLigne }
        let cle = try SecureEnclave.P256.KeyAgreement.PrivateKey(accessControl: acces)
        let publique = cle.publicKey.x963Representation
        let nom = String(await MainActor.run { UIDevice.current.name }.prefix(40))

        var requete = URLRequest(url: url, timeoutInterval: 8)
        requete.httpMethod = "POST"
        requete.httpBody = try JSONEncoder().encode([
            "cle": publique.base64EncodedString(),
            "nom": nom,
            "preuve": Sceau.preuve(code: code, role: "telephone", publique, Data(nom.utf8)).base64EncodedString(),
        ])
        guard let (data, reponse) = try? await session.data(for: requete) else { throw Erreur.horsLigne }
        guard (reponse as? HTTPURLResponse)?.statusCode == 200 else { throw Erreur.codeRefuse }
        let recu = try JSONDecoder().decode([String: String].self, from: data)
        guard let minipc = Data(base64Encoded: recu["cle"] ?? ""), let preuve = Data(base64Encoded: recu["preuve"] ?? ""),
              let adresse = recu["adresse"],
              Sceau.verifier(preuve, code: code, role: "minipc", minipc, publique, Data(adresse.utf8)) else { throw Erreur.codeRefuse }
        identite = Identite(cle: cle.dataRepresentation, publique: publique, minipc: minipc, adresse: adresse)
    }

    // MARK: Demandes

    /// Passe par l'accès à distance, sinon par le réseau de la maison.
    static func demander(_ route: String, corps: Data = Data(), delai: TimeInterval = 12) async throws -> (statut: Int, corps: Data) {
        guard let identite,
              let cle = try? SecureEnclave.P256.KeyAgreement.PrivateKey(dataRepresentation: identite.cle),
              let minipc = try? P256.KeyAgreement.PublicKey(x963Representation: identite.minipc),
              let secret = try? cle.sharedSecretFromKeyAgreement(with: minipc) else { throw Erreur.nonAutorise }

        func envoyer(_ route: String, _ corps: Data, a base: URL, delai: TimeInterval, decalage: TimeInterval = 0) async throws -> (statut: Int, corps: Data) {
            let (message, entete) = try Sceau.fermer(route: route, corps: corps, heure: .now + decalage, secret: secret, publique: identite.publique)
            var requete = URLRequest(url: base, timeoutInterval: delai)
            requete.httpMethod = "POST"
            requete.httpBody = message
            let (data, reponse) = try await session.data(for: requete)
            switch (reponse as? HTTPURLResponse)?.statusCode {
            case 200: break
            case 404: throw Erreur.refuse
            default: throw URLError(.cannotConnectToHost)
            }
            let (tete, contenu) = try Sceau.ouvrir(data, entete: entete, secret: secret)
            if tete.statut == 408, decalage == 0 {
                // L'iPhone n'est pas à l'heure : on recommence avec celle du mini-PC
                return try await envoyer(route, corps, a: base, delai: delai, decalage: tete.t - Date.now.timeIntervalSince1970)
            }
            if tete.adresse != identite.adresse, tete.adresse.isEmpty || tete.adresse.hasPrefix("https://") {
                Self.identite?.adresse = tete.adresse
            }
            return (tete.statut, contenu)
        }

        var refuse = false
        if let distante = URL(string: identite.adresse), distante.scheme == "https" {
            do {
                return try await envoyer(route, corps, a: distante, delai: delai)
            } catch Erreur.refuse {
                refuse = true
            } catch let erreur as URLError where !corps.isEmpty && [.timedOut, .networkConnectionLost].contains(erreur.code) {
                throw Erreur.horsLigne  // la question est peut-être déjà arrivée : ne pas la poser deux fois
            } catch {}
        }
        do {
            guard let maison else { throw Erreur.horsLigne }
            if delai > 12 { _ = try await envoyer("etat", Data(), a: maison, delai: 4) }
            return try await envoyer(route, corps, a: maison, delai: delai > 12 ? delai : 5)
        } catch Erreur.refuse {
            throw Erreur.refuse
        } catch {
            throw refuse ? Erreur.refuse : Erreur.horsLigne
        }
    }

    /// Devoirs par la liaison chiffrée ; tant que l'iPhone n'est pas autorisé, par la page de la maison.
    static func devoirs() async throws -> DevoirsResponse {
        guard autorise else { return try await DevoirsAPI.telecharger() }
        let (statut, data) = try await demander("devoirs")
        guard statut == 200 else { throw Erreur.horsLigne }
        return try DevoirsAPI.enregistrer(data)
    }

    private static var maison: URL? {
        guard let hote = URLComponents(string: DevoirsAPI.serveur)?.host else { return nil }
        var adresse = URLComponents()
        adresse.scheme = "http"
        adresse.host = hote
        adresse.port = 8791
        adresse.path = "/"
        return adresse.url
    }

    // MARK: Trousseau

    private static let element: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.rayanslm.devoirs.liaison",
        kSecAttrAccount as String: "minipc",
    ]

    private static var identite: Identite? {
        get {
            var r = element
            r[kSecReturnData as String] = true
            var resultat: CFTypeRef?
            guard SecItemCopyMatching(r as CFDictionary, &resultat) == errSecSuccess, let data = resultat as? Data else { return nil }
            return try? JSONDecoder().decode(Identite.self, from: data)
        }
        set {
            SecItemDelete(element as CFDictionary)
            guard let newValue, let data = try? JSONEncoder().encode(newValue) else { return }
            var r = element
            r[kSecValueData as String] = data
            r[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(r as CFDictionary, nil)
        }
    }
}
