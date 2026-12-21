import Foundation

/// Lecture des devoirs sur le réseau de la maison (widgets, montre), et copie locale.
enum DevoirsAPI {
    static let serveurParDefaut = "http://192.168.10.100:8790"

    static var serveur: String {
        let s = UserDefaults.standard.string(forKey: "serverURL")?.trimmingCharacters(in: .whitespaces) ?? ""
        return s.isEmpty ? serveurParDefaut : s
    }

    static var fichierCache: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appending(path: "devoirs.json")
    }

    static func telecharger() async throws -> DevoirsResponse {
        guard let base = URL(string: serveur) else { throw URLError(.badURL) }
        let requete = URLRequest(url: base.appending(path: "api/devoirs.json"),
                                 cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        let (data, reponse) = try await URLSession.shared.data(for: requete)
        guard (reponse as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try enregistrer(data)
    }

    static func enregistrer(_ data: Data) throws -> DevoirsResponse {
        let decode = try JSONDecoder().decode(DevoirsResponse.self, from: data)
        try? data.write(to: fichierCache, options: .atomic)
        return decode
    }

    static func enCache() -> DevoirsResponse? {
        guard let data = try? Data(contentsOf: fichierCache) else { return nil }
        return try? JSONDecoder().decode(DevoirsResponse.self, from: data)
    }
}
