import OpenRayCore
import SwiftUI

extension SettingsPane {
    static let emojiID = "emoji"
}

/// Settings › Emoji: the skin tone the emoji picker shows and pastes (docs/DESIGN.md §4.12).
/// It is a plain preference.
struct EmojiSettingsView: View {
    let preferences: Preferences

    var body: some View {
        Form {
            skinToneSection
            notesSection
        }
        .formStyle(.grouped)
    }

    private var skinToneSection: some View {
        Section {
            Picker("Skin tone", selection: skinTone) {
                ForEach(EmojiSkinTone.allCases, id: \.self) { tone in
                    Text("\(Self.wavingHand(in: tone))  \(Self.name(of: tone))")
                        .tag(tone)
                }
            }
            .pickerStyle(.radioGroup)
        } footer: {
            Text(
                "Search Emoji shows and pastes every emoji that has skin tones in the tone chosen here. Families have no skin tones and stay yellow."
            )
            .font(.callout)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var notesSection: some View {
        Section {
            Text(
                "The emoji you pick most are at the top of Search Emoji, whatever their tone. Search Emoji can be given a global hotkey in Settings › Commands, which opens the emoji straight away."
            )
        }
        .font(.callout)
        .foregroundStyle(.secondary)
    }

    private var skinTone: Binding<EmojiSkinTone> {
        Binding(
            get: { preferences.emojiSkinTone },
            set: { tone in preferences.emojiSkinTone = tone })
    }

    private static func wavingHand(in tone: EmojiSkinTone) -> String {
        switch tone {
        case .standard: return "👋"
        case .light: return "👋🏻"
        case .mediumLight: return "👋🏼"
        case .medium: return "👋🏽"
        case .mediumDark: return "👋🏾"
        case .dark: return "👋🏿"
        }
    }

    private static func name(of tone: EmojiSkinTone) -> String {
        switch tone {
        case .standard: return String(localized: "Default")
        case .light: return String(localized: "Light")
        case .mediumLight: return String(localized: "Medium-Light")
        case .medium: return String(localized: "Medium")
        case .mediumDark: return String(localized: "Medium-Dark")
        case .dark: return String(localized: "Dark")
        }
    }
}
