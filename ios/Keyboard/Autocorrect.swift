import Foundation

/// On-device autocorrect (same model as tools/autocorrect.py, measured there on a real typing test: 46% → 86% words right).
/// A typed word is the intended word plus touch noise: each letter costs by the distance between the typed key and the
/// intended letter's key (a hidden letter lives on its parent key, so typing the parent costs almost nothing), each missing
/// or extra letter costs INDEL, and common words cost less. Nothing is stored or sent; the dictionary is bundled.
final class Autocorrect {
    static let sigma: Float = 0.6, indel: Float = 4, parentCost: Float = 0.4, margin: Float = 2

    private var index: [Character: Int] = [:]   // letter → 0..<n
    private var sub: [Float] = []               // sub[typed * n + intended]
    private var n = 0
    private var byLen: [Int: [(w: [Int], cost: Float, text: String)]] = [:]
    private var known: [String: Float] = [:]

    /// `letters`: the layout's letter rows (base key + its long-press letters).
    init?(letters: [[(k: String, long: [String])]], wordsURL: URL?) {
        guard let url = wordsURL, let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        var pos: [Character: (Float, Float)] = [:], parent: [Character: Character] = [:]
        for (r, row) in letters.enumerated() {
            let off = Float(10 - row.count) / 2
            for (i, key) in row.enumerated() {
                guard let c = key.k.first else { continue }
                pos[c] = (off + Float(i) + 0.5, Float(r))
                for l in key.long { if let h = l.first, parent[h] == nil { parent[h] = c } }
            }
        }
        let all = Array(Set(pos.keys).union(parent.keys))
        n = all.count
        for (i, c) in all.enumerated() { index[c] = i }
        func key(_ c: Character) -> (Float, Float)? { pos[c] ?? parent[c].flatMap { pos[$0] } }
        sub = Array(repeating: 0, count: n * n)
        for x in all { for y in all {
            var cost: Float = 0
            if x != y {
                if parent[y] == x { cost = Self.parentCost }
                else if let a = key(x), let b = key(y) {
                    let d2 = (a.0 - b.0) * (a.0 - b.0) + (a.1 - b.1) * (a.1 - b.1) * 1.21
                    cost = min(Self.indel + 2, 1 + d2 / (2 * Self.sigma * Self.sigma))
                } else { cost = Self.indel + 2 }
            }
            sub[index[x]! * n + index[y]!] = cost
        } }
        var rows: [(String, Double)] = []
        var total = 0.0
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: "\t")
            guard parts.count == 2, let c = Double(parts[1]) else { continue }
            rows.append((String(parts[0]), c)); total += c
        }
        for (w, c) in rows {
            let ids = w.compactMap { index[$0] }
            guard ids.count == w.count else { continue }
            let cost = Float(-log(c / total))
            known[w] = cost
            byLen[ids.count, default: []].append((ids, cost, w))
        }
    }

    private func dist(_ t: [Int], _ w: [Int], limit: Float) -> Float {
        var prev = (0...w.count).map { Float($0) * Self.indel }
        var cur = prev
        for i in 1...t.count {
            cur[0] = Float(i) * Self.indel
            var best = cur[0]
            for j in 1...w.count {
                let c = min(prev[j - 1] + sub[t[i - 1] * n + w[j - 1]], prev[j] + Self.indel, cur[j - 1] + Self.indel)
                cur[j] = c
                if c < best { best = c }
            }
            if best > limit { return limit + 1 }
            swap(&prev, &cur)
        }
        return prev[w.count]
    }

    /// The word to type instead of `typed`, or nil to leave it as it is.
    func fix(_ typed: String) -> String? {
        let low = typed.lowercased()
        let t = low.compactMap { index[$0] }
        guard t.count == low.count, t.count >= 2 else { return nil }
        var best = (known[low] ?? 99) - Self.margin
        var found: String?
        for len in [t.count - 1, t.count, t.count + 1] {
            for (w, f, text) in byLen[len] ?? [] where f < best {
                let d = dist(t, w, limit: best - f)
                if d + f < best { best = d + f; found = text }
            }
        }
        guard let w = found, w != low else { return nil }
        if typed.count > 1 && typed == typed.uppercased() { return w.uppercased() }
        if typed.first?.isUppercase == true { return w.prefix(1).uppercased() + w.dropFirst() }
        return w
    }
}
