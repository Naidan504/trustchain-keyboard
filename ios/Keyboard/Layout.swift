import UIKit

/// One key on screen. `text` is what a tap types; `long` is what the long-press popup offers.
/// `page` keys switch the symbol pages (text "1" = 123 page, "2" = #+= page).
struct KeyDef {
    enum Kind { case char, shift, backspace, symbols, letters, page, globe, space, enter }
    let kind: Kind
    var text: String = ""
    var label: String = ""
    var long: [String] = []
    var weight: CGFloat = 1
    var longMs: Int? = nil
}

/// Parsed spec/layout.json (bundled as layout.json, the same file Android and the web use).
struct Layout {
    let letters: [[KeyDef]]
    let symbols: [[KeyDef]]   // 123 page
    let symbols2: [[KeyDef]]  // #+= page
    let longPressMs: Int
    let fillRows: Bool
    let iphone: Bool
    let brand: String

    private struct Spec: Decodable {
        struct Key: Decodable { let k: String; let long: [String]?; let ms: Int? }
        struct Bottom: Decodable { let type: String; let label: String?; let w: Double? }
        struct TopBar: Decodable { let brand: String? }
        let longPressMs: Int?
        let fillRows: Bool?
        let iphone: Bool?
        struct Row3: Decodable { let w: Double? }
        let row3: Row3?
        let letters: [[Key]]
        let bottom: [Bottom]
        let symbols: [[String]]
        let symbols2: [[String]]?
        let symbolsLong: [String: [String]]?
        let topBar: TopBar?
    }

    static func load(withGlobe: Bool) -> Layout {
        guard let url = Bundle(for: KeyboardViewController.self).url(forResource: "layout", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let spec = try? JSONDecoder().decode(Spec.self, from: data) else {
            fatalError("layout.json missing or invalid")
        }

        // Apple's bottom row: 123 / (🌐) / space / return. Space takes what the other keys leave of 10 key widths.
        func bottomRow(symbolsMode: Bool) -> [KeyDef] {
            var row: [KeyDef] = []
            var spaceAt: Int?
            for b in spec.bottom {
                let w = CGFloat(b.w ?? 1)
                switch b.type {
                case "symbols": row.append(symbolsMode ? KeyDef(kind: .letters, label: "АБВ", weight: w) : KeyDef(kind: .symbols, label: b.label ?? "123", weight: w))
                case "switch": if withGlobe { row.append(KeyDef(kind: .globe, label: "🌐", weight: w)) }
                case "space": spaceAt = row.count; row.append(KeyDef(kind: .space, text: " ", label: b.label ?? ""))
                case "enter": row.append(KeyDef(kind: .enter, label: "⏎", weight: w))
                default: break
                }
            }
            if let i = spaceAt { row[i].weight = max(2, 10 - row.enumerated().filter { $0.offset != i }.reduce(0) { $0 + $1.element.weight }) }
            return row
        }

        var letters = spec.letters.map { row in row.map { KeyDef(kind: .char, text: $0.k, label: $0.k, long: $0.long ?? [], longMs: $0.ms) } }
        let edge = CGFloat(spec.row3?.w ?? 1.4) // shift / backspace width in keys (iPhone: 1.5)
        letters[letters.count - 1].insert(KeyDef(kind: .shift, label: "⇧", weight: edge), at: 0)
        letters[letters.count - 1].append(KeyDef(kind: .backspace, label: "⌫", weight: edge))

        // A symbol page: rows of characters; the last row gets the page key on the left and backspace on the right,
        // its 5 punctuation keys widened to fill the row (as on Apple's keyboard).
        func page(_ rows: [[String]], key: KeyDef) -> [[KeyDef]] {
            var out = rows.map { row in row.map { KeyDef(kind: .char, text: $0, label: $0, long: spec.symbolsLong?[$0] ?? []) } }
            let n = out[out.count - 1].count
            let side: CGFloat = 1.5, each = n > 0 ? (10 - 2 * side) / CGFloat(n) : 1
            for i in out[out.count - 1].indices { out[out.count - 1][i].weight = max(1, each) }
            var pk = key; pk.weight = side
            out[out.count - 1].insert(pk, at: 0)
            out[out.count - 1].append(KeyDef(kind: .backspace, label: "⌫", weight: side))
            return out
        }
        let sym2 = spec.symbols2 ?? spec.symbols
        return Layout(
            letters: letters + [bottomRow(symbolsMode: false)],
            symbols: page(spec.symbols, key: KeyDef(kind: .page, text: "2", label: "#+=")) + [bottomRow(symbolsMode: true)],
            symbols2: page(sym2, key: KeyDef(kind: .page, text: "1", label: "123")) + [bottomRow(symbolsMode: true)],
            longPressMs: spec.longPressMs ?? 300,
            fillRows: spec.fillRows ?? false,
            iphone: spec.iphone ?? false,
            brand: spec.topBar?.brand ?? "TrustChain"
        )
    }
}
