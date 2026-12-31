import Foundation
// swift scripts/echanger.swift <neuve> <en place> : remplace une app par une autre d'un seul coup.
let a = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0) }
guard a.count == 2 else { print("echanger <neuve> <en place>"); exit(2) }
if FileManager.default.fileExists(atPath: a[1].path) { _ = try FileManager.default.replaceItemAt(a[1], withItemAt: a[0], options: .usingNewMetadataOnly) }
else { try FileManager.default.moveItem(at: a[0], to: a[1]) }
