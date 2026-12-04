import Foundation

final class PinyinData {
    let initials: String, full: String
    let initialsUTF8: [UInt8], fullUTF8: [UInt8]
    init(initials: String, full: String) {
        self.initials = initials; self.full = full
        self.initialsUTF8 = Array(initials.utf8); self.fullUTF8 = Array(full.utf8)
    }
}

enum PinyinHelper {
    private static var cache: [String: PinyinData] = [:], charCache: [UInt32: String] = [:]
    private static var lastQueryStr = "", lastPrepared = PreparedQuery("")

    static func hasChineseCharacters(_ text: String) -> Bool {
        var hasCJKLead = false
        for b in text.utf8 where b >= 0xE4 && b <= 0xE9 { hasCJKLead = true; break }
        return hasCJKLead && text.unicodeScalars.contains { $0.value >= 0x4E00 && $0.value <= 0x9FFF }
    }

    private static func hanPinyin(_ scalar: Unicode.Scalar) -> String {
        if let cached = charCache[scalar.value] { return cached }
        let s = NSMutableString(string: String(scalar))
        CFStringTransform(s, nil, kCFStringTransformToLatin, false)
        CFStringTransform(s, nil, kCFStringTransformStripDiacritics, false)
        let py = (s as String).lowercased().filter { $0.isASCII && $0.isLetter }
        if charCache.count >= 4096 { charCache.removeAll(keepingCapacity: true) }
        charCache[scalar.value] = py
        return py
    }

    static func pinyinData(for text: String) -> PinyinData? {
        guard !text.isEmpty else { return nil }
        let truncated = text.utf8.count > 400 ? String(text.prefix(200)) : text
        if let cached = cache[truncated] { return cached }
        guard hasChineseCharacters(truncated) else { return nil }
        var initials = "", full = "", inASCII = false
        initials.reserveCapacity(64); full.reserveCapacity(256)
        for sc in truncated.unicodeScalars {
            let v = sc.value
            if v >= 0x4E00 && v <= 0x9FFF {
                inASCII = false
                let py = hanPinyin(sc)
                if let f = py.first { initials.append(f); full.append(py) }
            } else if (v >= 48 && v <= 57) || (v >= 65 && v <= 90) || (v >= 97 && v <= 122) {
                let c = Character(Unicode.Scalar(v >= 65 && v <= 90 ? v + 32 : v)!)
                if !inASCII { initials.append(c); inASCII = true }
                full.append(c)
            } else { inASCII = false }
        }
        let data = PinyinData(initials: initials, full: full)
        if cache.count >= 1000 { cache.removeAll(keepingCapacity: true) }
        cache[truncated] = data
        return data
    }

    private static func bytesContain(_ h: UnsafeBufferPointer<UInt8>, _ n: [UInt8], foldASCII: Bool) -> Bool {
        let nLen = n.count, limit = h.count - nLen
        guard nLen > 0, limit >= 0 else { return nLen == 0 }
        let first = n[0]
        var i = 0
        while i <= limit {
            var b = h[i]; if foldASCII && b >= 65 && b <= 90 { b &+= 32 }
            if b == first {
                var j = 1
                while j < nLen {
                    var hb = h[i + j]; if foldASCII && hb >= 65 && hb <= 90 { hb &+= 32 }
                    if hb != n[j] { break }
                    j += 1
                }
                if j == nLen { return true }
            }
            i += 1
        }
        return false
    }

    struct PreparedQuery {
        struct Token { let lowerUTF8: [UInt8], isASCII: Bool }
        let tokens: [Token]
        init(_ query: String) {
            tokens = query.split(whereSeparator: \.isWhitespace).map { sub in
                let bytes = Array(String(sub).lowercased().utf8)
                return Token(lowerUTF8: bytes, isASCII: bytes.allSatisfy { $0 < 0x80 })
            }
        }
    }

    static func queryMatches(_ query: String, text: String) -> Bool {
        if query != lastQueryStr { lastQueryStr = query; lastPrepared = PreparedQuery(query) }
        return queryMatches(lastPrepared, text: text)
    }

    static func queryMatches(_ prepared: PreparedQuery, text: String) -> Bool {
        guard !prepared.tokens.isEmpty else { return true }
        var unhit: [PreparedQuery.Token] = []
        let check: (UnsafeBufferPointer<UInt8>) -> Bool = { buf in
            for token in prepared.tokens where !bytesContain(buf, token.lowerUTF8, foldASCII: true) {
                if !token.isASCII { return false }
                unhit.append(token)
            }
            return true
        }
        let ok = text.utf8.withContiguousStorageIfAvailable(check) ?? Array(text.utf8).withUnsafeBufferPointer(check)
        guard ok else { return false }
        if unhit.isEmpty { return true }
        guard let py = pinyinData(for: text) else { return false }
        return unhit.allSatisfy { tok in
            py.initialsUTF8.withUnsafeBufferPointer { bytesContain($0, tok.lowerUTF8, foldASCII: false) }
                || py.fullUTF8.withUnsafeBufferPointer { bytesContain($0, tok.lowerUTF8, foldASCII: false) }
        }
    }
}
