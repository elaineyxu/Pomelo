import Foundation

/// Resolves the launch language through the app bundle, including macOS per-app language settings.
/// No mutable language override or Settings interface is installed here.
enum L10n {
  static func text(_ key: String, bundle: Bundle = .main) -> String {
    String(localized: String.LocalizationValue(key), bundle: bundle)
  }

  static func format(_ key: String, _ values: String..., bundle: Bundle = .main) -> String {
    String(format: text(key, bundle: bundle), locale: Locale.current, arguments: values)
  }
}
