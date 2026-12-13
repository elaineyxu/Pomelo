import Foundation

/// Language changes apply on the next launch so AppKit and SwiftUI agree.
enum L10n {
  static let launchLanguage = UserDefaults.standard.string(forKey: "pomelo.interfaceLanguage") ?? "system"

  private static let interfaceBundle: Bundle = {
    let language = launchLanguage
    guard ["en", "zh-Hans", "zh-Hant"].contains(language),
      let path = Bundle.main.path(forResource: language, ofType: "lproj"), let bundle = Bundle(path: path)
    else { return .main }
    return bundle
  }()

  static func text(_ key: String, bundle: Bundle = .main) -> String {
    String(localized: String.LocalizationValue(key), bundle: bundle == .main ? interfaceBundle : bundle)
  }

  static func format(_ key: String, _ values: String..., bundle: Bundle = .main) -> String {
    String(format: text(key, bundle: bundle), locale: Locale.current, arguments: values)
  }
}
