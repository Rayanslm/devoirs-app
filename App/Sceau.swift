import CryptoKit
import Foundation

/// Chiffrement de bout en bout avec le mini-PC. Même format que serveur/passerelle.py :
/// version (1) | appareil (16) | sel (32) | nonce (12) | chiffré + étiquette.
enum Sceau {
    struct Invalide: Error {}

    /// En-tête chiffré d'une réponse du mini-PC.
    struct Tete: Decodable {
        let statut: Int
        let adresse: String
        let t: Double
    }

    private static let marque = Data("mon-pronote/1 ".utf8)

    private static func cle(_ secret: SharedSecret, sel: Data, usage: String) -> SymmetricKey {
        secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: sel, sharedInfo: marque + Data(usage.utf8), outputByteCount: 32)
    }

    static func fermer(route: String, corps: Data, heure: Date, secret: SharedSecret, publique: Data) throws -> (message: Data, entete: Data) {
        let sel = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        let entete = Data([1]) + Data(SHA256.hash(data: publique)).prefix(16) + sel
        let ligne = try JSONSerialization.data(withJSONObject: ["t": heure.timeIntervalSince1970, "route": route])
        let boite = try AES.GCM.seal(ligne + Data([10]) + corps, using: cle(secret, sel: sel, usage: "requete"), authenticating: entete)
        guard let chiffre = boite.combined else { throw Invalide() }
        return (entete + chiffre, entete)
    }

    /// La réponse n'est lisible que si elle vient du mini-PC et répond à cette demande précise.
    static func ouvrir(_ reponse: Data, entete: Data, secret: SharedSecret) throws -> (tete: Tete, corps: Data) {
        let sel = Data(entete.suffix(32))
        let clair = try AES.GCM.open(AES.GCM.SealedBox(combined: reponse), using: cle(secret, sel: sel, usage: "reponse"), authenticating: entete)
        guard let fin = clair.firstIndex(of: 10) else { throw Invalide() }
        let tete = try JSONDecoder().decode(Tete.self, from: Data(clair[clair.startIndex..<fin]))
        return (tete, Data(clair[clair.index(after: fin)...]))
    }

    // MARK: Autorisation : chacun prouve qu'il connaît le code, qui ne circule jamais

    private static func texte(_ role: String, _ morceaux: [Data]) -> Data {
        morceaux.reduce(marque + Data(role.utf8), +)
    }

    static func preuve(code: String, role: String, _ morceaux: Data...) -> Data {
        Data(HMAC<SHA256>.authenticationCode(for: texte(role, morceaux), using: SymmetricKey(data: Data(code.utf8))))
    }

    static func verifier(_ preuve: Data, code: String, role: String, _ morceaux: Data...) -> Bool {
        HMAC<SHA256>.isValidAuthenticationCode(preuve, authenticating: texte(role, morceaux), using: SymmetricKey(data: Data(code.utf8)))
    }
}
