import XCTest

extension XCUIApplication {
    /// Call once after a launch, before the first shortcut. The first key a test presses there is often never sent to
    /// the app: in 24 of 25 measured launches ⌘3 reached it as a plain 3, with no ⌘ key in the event, so the app
    /// rightly did nothing, while every later shortcut arrived whole. ⌘9, which Nyx answers nowhere, is that first
    /// key: ⌘3 then arrived in 5 of 5 cold launches. Escape did as well there, but ⌘3 was still lost after it once.
    /// Only the first key is spent this way: never press the shortcut under test again until it works.
    @MainActor func connectKeyboard() { typeKey("9",modifierFlags:.command) }
}
