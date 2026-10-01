import Foundation

/// Minimal fixture support copied from AppSettings.swift; Localization.swift uses only this enum.
enum AppLanguage: String, Codable, CaseIterable {
    case system, zh, en, ja
}
