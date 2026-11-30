extension PreferenceKey where Value == EmojiSkinTone {
    /// The skin tone the emoji picker shows and pastes, for every emoji that has tones. The
    /// yellow of Unicode's own emoji is the default.
    public static var emojiSkinTone: PreferenceKey {
        PreferenceKey(name: "emoji.skinTone", defaultValue: .standard)
    }
}

extension Preferences {
    public var emojiSkinTone: EmojiSkinTone {
        get { self[.emojiSkinTone] }
        set { self[.emojiSkinTone] = newValue }
    }
}
