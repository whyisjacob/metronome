import Foundation

/// Public links used for sharing and word of mouth. UI-only; nothing here touches the timing engine.
enum AppLinks {
    static let appStore = URL(string: "https://apps.apple.com/us/app/metronome-maelzel/id6808669191")!

    /// Text that travels with a shared `.maelzelsong` file, so a recipient without the app can get it.
    static func shareMessage(songName: String) -> String {
        "Practice “\(songName)” in Maelzel, the metronome that counts out loud: \(appStore.absoluteString)"
    }
}

/// Decides when to ask for an App Store rating. Asks only after a few real practice sessions (playback of
/// at least `minimumSessionSeconds`), and at most once per app version. iOS still decides whether to show
/// the prompt and limits it to a few times a year.
struct ReviewPromptPolicy {
    static let minimumSessionSeconds: TimeInterval = 60
    static let sessionsBeforePrompt = 3

    private static let sessionsKey = "reviewPrompt.qualifyingSessions"
    private static let versionKey = "reviewPrompt.lastPromptedVersion"

    let defaults: UserDefaults
    let currentVersion: String

    init(defaults: UserDefaults = .standard,
         currentVersion: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString")
             as? String ?? "0") {
        self.defaults = defaults
        self.currentVersion = currentVersion
    }

    /// Records a finished playback session. Returns `true` when this is the moment to ask for a review.
    func recordSession(duration: TimeInterval) -> Bool {
        guard duration >= Self.minimumSessionSeconds else { return false }
        guard defaults.string(forKey: Self.versionKey) != currentVersion else { return false }
        let count = defaults.integer(forKey: Self.sessionsKey) + 1
        defaults.set(count, forKey: Self.sessionsKey)
        guard count >= Self.sessionsBeforePrompt else { return false }
        defaults.set(currentVersion, forKey: Self.versionKey)
        defaults.set(0, forKey: Self.sessionsKey)
        return true
    }
}
