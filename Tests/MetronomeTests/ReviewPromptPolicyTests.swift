import XCTest
@testable import Metronome

final class ReviewPromptPolicyTests: XCTestCase {

    private func freshDefaults() -> UserDefaults {
        let name = "ReviewPromptPolicyTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    func testShortSessionsNeverPrompt() {
        let policy = ReviewPromptPolicy(defaults: freshDefaults(), currentVersion: "1.0")
        for _ in 0..<10 { XCTAssertFalse(policy.recordSession(duration: 30)) }
    }

    func testPromptsOnThirdQualifyingSessionThenNotAgainThisVersion() {
        let defaults = freshDefaults()
        let policy = ReviewPromptPolicy(defaults: defaults, currentVersion: "1.0")
        XCTAssertFalse(policy.recordSession(duration: 90))
        XCTAssertFalse(policy.recordSession(duration: 90))
        XCTAssertTrue(policy.recordSession(duration: 90))
        for _ in 0..<5 { XCTAssertFalse(policy.recordSession(duration: 90)) }

        let nextVersion = ReviewPromptPolicy(defaults: defaults, currentVersion: "1.1")
        XCTAssertFalse(nextVersion.recordSession(duration: 90))
        XCTAssertFalse(nextVersion.recordSession(duration: 90))
        XCTAssertTrue(nextVersion.recordSession(duration: 90))
    }

    func testShareMessageCarriesStoreLink() {
        let message = AppLinks.shareMessage(songName: "Hymn 1")
        XCTAssertTrue(message.contains("Hymn 1"))
        XCTAssertTrue(message.contains("apps.apple.com"))
    }
}
