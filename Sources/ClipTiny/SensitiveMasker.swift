import Foundation

enum SensitiveMasker {
    private struct Rule {
        let pattern: NSRegularExpression
        let handler: (NSString, NSTextCheckingResult) -> (NSRange, String)
    }

    private static let rules: [Rule] = {
        func tok(_ p: String, _ pre: Int) -> Rule? {
            (try? NSRegularExpression(pattern: p)).map { r in
                Rule(pattern: r) { s, m in (m.range, maskMiddle(s.substring(with: m.range), pre, 4)) }
            }
        }
        var list = [
            tok("(gh[pousr]_[A-Za-z0-9_]{36,}|github_pat_[A-Za-z0-9_]{50,})", 4),
            tok("sk-[A-Za-z0-9_\\-]{20,}", 3),
            tok("\\b(AKIA|ABIA|ACCA|ASIA)[0-9A-Z]{16}\\b", 4),
            tok("\\bxox[baprs]-[0-9a-zA-Z-]{12,}\\b", 5)
        ].compactMap { $0 }
        if let r = try? NSRegularExpression(pattern: "-----[A-Z ]*BEGIN [A-Z0-9 ]*PRIVATE KEY-----([\\s\\S]*?)-----[A-Z ]*END [A-Z0-9 ]*PRIVATE KEY-----") {
            list.append(Rule(pattern: r) { _, m in
                (m.range, "-----BEGIN PRIVATE KEY-----\n[•••••••• 敏感私钥内容已遮蔽 ••••••••]\n-----END PRIVATE KEY-----")
            })
        }
        if let r = try? NSRegularExpression(pattern: "(?i)\\b(bearer\\s+)([A-Za-z0-9_\\-\\.]{25,})\\b") {
            list.append(Rule(pattern: r) { s, m in
                (m.range, s.substring(with: m.range(at: 1)) + maskMiddle(s.substring(with: m.range(at: 2)), 4, 4))
            })
        }
        return list
    }()

    private static func maskMiddle(_ s: String, _ pre: Int, _ suf: Int) -> String {
        s.count > pre + suf + 4 ? "\(s.prefix(pre))••••••••\(s.suffix(suf))" : String(repeating: "•", count: s.count)
    }

    /// 零分配 UTF-8 预检，在 99.9% 非敏感文本上跳过全部 6 条正则引擎扫描。
    private static func mightContainSecret(_ text: String) -> Bool {
        guard text.utf8.count >= 20 else { return false }
        let check: (UnsafeBufferPointer<UInt8>) -> Bool = { b in
            let n = b.count
            var i = 0
            while i < n - 2 {
                let c = b[i]
                if c == 103 && ((b[i + 1] == 104 && i + 3 < n && b[i + 3] == 95) || (i + 6 < n && b[i + 1] == 105 && b[i + 2] == 116 && b[i + 6] == 95)) { return true } // gh?_ / github_
                if c == 115 && b[i + 1] == 107 && b[i + 2] == 45 { return true } // sk-
                if c == 65 && i + 3 < n && b[i + 2] == 73 && b[i + 3] == 65 { return true } // A?IA
                if c == 120 && b[i + 1] == 111 && b[i + 2] == 120 { return true } // xox
                if c == 80 && i + 6 < n && b[i + 1] == 82 && b[i + 2] == 73 && b[i + 3] == 86 { return true } // PRIV
                if (c == 98 || c == 66) && i + 5 < n && (b[i + 1] | 32) == 101 && (b[i + 2] | 32) == 97 && (b[i + 3] | 32) == 114 && (b[i + 4] | 32) == 101 && (b[i + 5] | 32) == 114 { return true } // bearer
                i += 1
            }
            return false
        }
        return text.utf8.withContiguousStorageIfAvailable(check) ?? Array(text.utf8).withUnsafeBufferPointer(check)
    }

    static func isSensitive(_ text: String) -> Bool {
        guard mightContainSecret(text) else { return false }
        let range = NSRange(location: 0, length: (text as NSString).length)
        return rules.contains { $0.pattern.firstMatch(in: text, range: range) != nil }
    }

    static func mask(_ text: String) -> String {
        guard mightContainSecret(text) else { return text }
        var result = text as NSString
        let range = NSRange(location: 0, length: result.length)
        var matches: [(NSRange, String)] = []
        for rule in rules {
            for m in rule.pattern.matches(in: text, range: range) {
                matches.append(rule.handler(result, m))
            }
        }
        guard !matches.isEmpty else { return text }
        for (r, rep) in matches.sorted(by: { $0.0.location > $1.0.location }) where r.location + r.length <= result.length {
            result = result.replacingCharacters(in: r, with: rep) as NSString
        }
        return result as String
    }
}
