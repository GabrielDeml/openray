import Foundation

import OpenRayCore

// Shared by the tests of the emoji picker's library and screen. None reads the bundled data:
// the catalog comes from the small file below.

/// An `emoji.tsv` for the tests: ten faces, which fill a row of the picker and two cells of
/// the next, two hands with skin tones, and two things to do with fire.
let pickerTestFile = """
    @source\tA file for the tests.
    @group\tSmileys & Emotion
    😀\tgrinning face\thappy|smile
    😃\tgrinning face with big eyes\thappy|smile
    😄\tgrinning face with smiling eyes\thappy|laugh
    😁\tbeaming face with smiling eyes\tgrin
    😆\tgrinning squinting face\tlaugh
    😅\tgrinning face with sweat\thot
    🤣\trolling on the floor laughing\tlaugh|lol
    😂\tface with tears of joy\tlaugh|lol
    🙂\tslightly smiling face\tsmile
    🙃\tupside-down face\tsilly
    @group\tPeople & Body
    👋\twaving hand\thello|wave\t👋🏻 👋🏼 👋🏽 👋🏾 👋🏿
    👍\tthumbs up\t+1|good\t👍🏻 👍🏼 👍🏽 👍🏾 👍🏿
    @group\tTravel & Places
    🔥\tfire\tflame|hot
    🚒\tfire engine\ttruck

    """

/// What a load of the catalog fails with in the tests.
struct EmojiLoadFailure: Error {}

/// A library whose catalog is read from `file`, loaded by the time it is returned.
@MainActor func makeLoadedLibrary(
    usage: any UsageStore = InMemoryUsageStore(), file: String = pickerTestFile
) async -> EmojiLibrary {
    let library = EmojiLibrary(usage: usage) {
        try EmojiCatalog(tsv: file)
    }
    _ = await library.catalogWhenLoaded()
    return library
}
