import CryptoKit
import Foundation
// swift scripts/signer.swift creer            crée la clé des mises à jour (une seule fois) et affiche sa partie publique
// swift scripts/signer.swift <fichier.zip>    écrit <fichier.zip>.sig
let cle = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/orboros/cle-mises-a-jour")
let a = CommandLine.arguments
guard a.count == 2 else { print("signer creer|<fichier.zip>"); exit(2) }
if a[1] == "creer" {
    guard !FileManager.default.fileExists(atPath: cle.path) else { print("La clé existe déjà : elle n'est jamais remplacée."); exit(1) }
    try FileManager.default.createDirectory(at: cle.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let k = Curve25519.Signing.PrivateKey()
    guard FileManager.default.createFile(atPath: cle.path, contents: Data(k.rawRepresentation.base64EncodedString().utf8), attributes: [.posixPermissions: 0o600]) else { print("Impossible d'écrire la clé."); exit(1) }
    print(k.publicKey.rawRepresentation.base64EncodedString())
} else {
    guard let s = try? String(contentsOf: cle, encoding: .utf8), let d = Data(base64Encoded: s), let k = try? Curve25519.Signing.PrivateKey(rawRepresentation: d) else { print("Clé absente ou illisible : \(cle.path)"); exit(1) }
    // Signer avec une autre clé donnerait une version que personne ne pourrait installer.
    let publique = k.publicKey.rawRepresentation.base64EncodedString()
    guard try String(contentsOfFile: "Sources/OrborosCore/MiseAJour.swift", encoding: .utf8).contains(publique) else { print("La clé ne correspond pas à celle de l'app."); exit(1) }
    try Data(k.signature(for: Data(contentsOf: URL(fileURLWithPath: a[1]))).base64EncodedString().utf8).write(to: URL(fileURLWithPath: a[1] + ".sig"))
    print("signé")
}
