import Foundation

struct SettingsViewModel {
    let downloadVideoQuality: String
    let streamVideoQuality: String
    let applicationTheme: String
    let contentLanguage: String
    let stepFontSize: String
    let shouldUseCellularDataForDownloads: Bool
    let isAutoplayEnabled: Bool
    let isAdaptiveModeEnabled: Bool
    let isApplicationThemeSettingAvailable: Bool
    let isAuthorized: Bool
    let isSubscribedForMarketing: Bool?
}
