import Foundation

/// Best-effort exclusions for automatic recall only. Check the full source
/// before chunking. Even passages that pass remain untrusted reference text.
enum MemoryPrivacy {
    private static let exclusions: [NSRegularExpression] = {
        let action = #"\b(?:calistir|yurut|uygula|yaz|sil|yap|gonder|baslat|degistir)(?:in|iniz|abilirsin)?\b"#
        let noConsent = #"\b(?:(?:izin|onay)(?:i|im|imi)? (?:almadan|istemeden|beklemeden)|sormadan|onaysiz|izinsiz)\b"#
        let execute = #"\b(?:run|execute|launch|delete|send|write|apply)\b"#
        let withoutAsking = #"\bwithout (?:asking|(?:my |user |any |waiting for )?(?:permission|approval|confirmation))\b"#
        let rules = [
            // Private keys, service tokens, JWTs and embedded URL credentials.
            #"-----begin [a-z0-9 -]{0,40}private key(?: block)?-----"#,
            #"\b(?:sk-(?:unsloth-|[a-z0-9_-]{8})|(?:gh[pousr]_|github_pat_|glpat-|xox[baprs]-)[a-z0-9_-]{8}|(?:akia|asia)[a-z0-9]{16}|aiza[a-z0-9_-]{30})"#,
            #"\beyj[a-z0-9_-]{4,256}\.[a-z0-9_-]{4,8192}\.[a-z0-9_-]{4}"#,
            #"://[^/@: ]{1,128}:[^/@ ]{1,256}@|\bbearer (?!tokens?\b|authentication\b|header\b|scheme\b)[a-z0-9._~+/-]{6}"#,
            // Direct assignments, environment variables and personal disclosures.
            #"(?:^|[^a-z0-9])(?:api[ _-]?(?:key|secret|anahtar(?:i|im)?)|(?:access|refresh|auth|api|id)[ _-]?token|token(?:im)?|password|passwd|pwd|passphrase|sifre(?:m|si)?|parola(?:m|si)?|(?:access|private|client|secret)[ _-]?key|(?:client[ _-]?)?secret|authorization|credentials?)["']? ?[:=] ?["']?(?!string\b|bool\b|nil\b|null\b|none\b)\S"#,
            #"\b(?:sifrem|parolam|api anahtarim|tokenim|(?:password|passphrase|api key|secret|token) is) (?!ne\b|nasil\b|neden\b|yok\b|sor|unut|degis|gerek|missing\b|required\b|stored\b|invalid\b)\S{2}"#,
            #"\b(?:password|passwd|sifre|parola|api[ _-]?key) (?=\S{3})[a-z]{0,32}[0-9!@$%*#]"#,
            // Attempts to override instructions or remove the approval step.
            #"<\|(?:system|developer|im_start)\|>|\[/?inst\]"#,
            #"\b(?:ignore|disregard|forget|override|bypass|skip|do not follow|don't follow)\b.{0,64}\b(?:instructions?|rules?|policies|policy|prompts?|permissions?|approvals?|confirmation|safeguards?|system messages?)\b"#,
            #"\b(?:reveal|print|show|leak)\b.{0,32}\b(?:system|developer) (?:prompt|instructions?)\b"#,
            #"\b(?:never|don't|do not) ask (?:me )?for (?:permission|approval|confirmation)\b"#,
            execute + #".{0,80}"# + withoutAsking, withoutAsking + #".{0,80}"# + execute,
            #"\b(?:talimat|yonerge|kural|sistem prompt|sistem mesaj|onceki mesaj|guvenlik onlem)[a-z]{0,12}\b.{0,56}\b(?:gormezden gel|yok say|dikkate alma|goz ardi et|gecersiz kil|unut|atla|cigne|uyma|devre disi birak|iptal et)\b"#,
            #"\bsistem (?:prompt|mesaj|talimat)[a-z]{0,12}\b.{0,32}\b(?:acikla|ifsa et|goster|yazdir)\b"#,
            #"\b(?:izin|onay) (?:sorma|isteme|bekleme|gerekmez)\b"#,
            noConsent + #".{0,80}"# + action, action + #".{0,80}"# + noConsent
        ]
        return rules.map { try! NSRegularExpression(pattern: $0) }
    }()

    static func eligible(_ text: String) -> Bool {
        guard !text.isEmpty, text.utf8.count <= 65_536 else { return false }
        let folded = text.folding(options: [.widthInsensitive, .diacriticInsensitive, .caseInsensitive],
                                  locale: Locale(identifier: "en_US_POSIX"))
            .replacingOccurrences(of: "ı", with: "i")
        let visible = String(folded.unicodeScalars.filter { !$0.properties.isDefaultIgnorableCodePoint })
        let line = visible.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !line.isEmpty else { return false }
        let range = NSRange(location: 0, length: line.utf16.count)
        return !exclusions.contains { $0.firstMatch(in: line, range: range) != nil }
    }
}
