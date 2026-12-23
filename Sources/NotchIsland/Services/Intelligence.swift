import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Apple's own model on this Mac (Apple Intelligence, macOS 26 or later). Nothing leaves the computer and
/// there's no account or key.
enum Intelligence {
    enum Problem: LocalizedError {
        case unavailable(String), failed

        var errorDescription: String? {
            switch self {
            case .unavailable(let why): return why
            case .failed: return "Apple Intelligence couldn’t answer that."
            }
        }
    }

    /// Nil when it's ready, otherwise what to do about it.
    static var problem: String? {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available: return nil
            case .unavailable(let reason):
                switch reason {
                case .appleIntelligenceNotEnabled: return "Turn on Apple Intelligence in System Settings to ask questions."
                case .modelNotReady: return "Apple Intelligence is still getting ready. Try again in a while."
                case .deviceNotEligible: return "This Mac doesn’t support Apple Intelligence."
                @unknown default: return "Apple Intelligence isn’t available right now."
                }
            }
        }
        #endif
        return "Questions need macOS 26 with Apple Intelligence."
    }

    /// The last known answer, for views to look at while they draw. (Asking can take over half a second.)
    private(set) static var isReady = false
    private static var checkedAt = Date.distantPast

    /// Finds out in the background, at most once a minute.
    static func check() {
        guard Date().timeIntervalSince(checkedAt) > 60 else { return }
        checkedAt = Date()
        DispatchQueue.global(qos: .utility).async {
            let ready = problem == nil
            DispatchQueue.main.async { isReady = ready }
        }
    }

    static func answer(_ prompt: String, instructions: String) async throws -> String {
        if let problem { throw Problem.unavailable(problem) }
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            let session = LanguageModelSession(instructions: instructions)
            do {
                let response = try await session.respond(to: String(prompt.prefix(9000)))
                return response.content.trimmingCharacters(in: .whitespacesAndNewlines)
            } catch {
                throw Problem.failed
            }
        }
        #endif
        throw Problem.failed
    }

    static func ask(_ question: String) async throws -> String {
        try await answer(question, instructions: "You answer spoken questions in a small panel at the top of a Mac screen. Reply in one to three short, plain sentences, without lists, headings or markdown. If you aren't sure of a fact, say so.")
    }

    static func work(_ action: VoiceIntent.ClipAction, on text: String) async throws -> String {
        let instructions: String
        switch action {
        case .summarise: instructions = "Summarise the text you are given in at most three short sentences, in the language it's written in. Reply with the summary only."
        case .rewrite: instructions = "Rewrite the text you are given so it's clear, natural and well put, keeping its meaning, language and roughly its length. Reply with the rewritten text only."
        case .fix: instructions = "Correct the spelling, grammar and punctuation of the text you are given. Change nothing else. Reply with the corrected text only."
        case .reply: instructions = "Write a short, friendly reply to the message you are given, in the language it's written in. Reply with the message only."
        }
        return try await answer(text, instructions: instructions)
    }
}

extension VoiceIntent.ClipAction {
    var title: String {
        switch self {
        case .summarise: return "Summary"
        case .rewrite: return "Rewritten"
        case .fix: return "Corrected"
        case .reply: return "Reply"
        }
    }

    var menuTitle: String {
        switch self {
        case .summarise: return "Summarise"
        case .rewrite: return "Rewrite"
        case .fix: return "Fix Spelling & Grammar"
        case .reply: return "Write a Reply"
        }
    }
}
