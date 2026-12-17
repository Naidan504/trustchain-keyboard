import UIKit

/// The keyboard extension. RequestsOpenAccess = NO: it has no network access and stores nothing typed.
final class KeyboardViewController: UIInputViewController, KeyboardViewDelegate {

    private var kb: KeyboardView!
    private var heightConstraint: NSLayoutConstraint?
    private var lastShiftTap = Date.distantPast
    private var lastSpaceAt = Date.distantPast
    private var lastKeyboardType: UIKeyboardType?
    private var numericField = false // number pads open on symbols and stay there
    // Autocorrect on space; backspace right after a correction puts the typed word back (and that word is then kept).
    private var ac: Autocorrect?
    private var lastFix: (typed: String, fixed: String)?
    private var keepWord: String?

    override func viewDidLoad() {
        super.viewDidLoad()
        kb = KeyboardView(layout: Layout.load(withGlobe: needsInputModeSwitchKey))
        kb.delegate = self
        kb.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(kb)
        let rows = kb.layout.letters.prefix(3).map { $0.filter { $0.kind == .char }.map { (k: $0.text, long: $0.long) } }
        let url = Bundle(for: KeyboardViewController.self).url(forResource: "words", withExtension: "tsv")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let ac = Autocorrect(letters: Array(rows), wordsURL: url)
            DispatchQueue.main.async { self?.ac = ac }
        }
        NSLayoutConstraint.activate([
            kb.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            kb.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            kb.topAnchor.constraint(equalTo: view.topAnchor),
            kb.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        lastSpaceAt = .distantPast
        lastShiftTap = .distantPast
        // The globe key is only needed when the system doesn't show its own.
        kb.layout = Layout.load(withGlobe: needsInputModeSwitchKey)
        if heightConstraint == nil {
            let width = view.window?.screen.bounds.width ?? UIScreen.main.bounds.width
            let h = view.heightAnchor.constraint(equalToConstant: KeyboardView.preferredHeight(
                width: min(width, UIScreen.main.bounds.height), rows: kb.rows.count, iphone: kb.layout.iphone))
            h.priority = UILayoutPriority(999)
            h.isActive = true
            heightConstraint = h
        }
        updateAppearance()
        updateAutoShift()
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        updateAppearance()
        updateAutoShift()
    }

    override func selectionDidChange(_ textInput: UITextInput?) {
        super.selectionDidChange(textInput)
        updateAutoShift()
    }

    private func updateAppearance() {
        let proxyDark = textDocumentProxy.keyboardAppearance == .dark
        kb.dark = proxyDark || traitCollection.userInterfaceStyle == .dark
        let keyboardType = textDocumentProxy.keyboardType
        if keyboardType != lastKeyboardType {
            numericField = keyboardType.map { [.numberPad, .decimalPad, .phonePad, .numbersAndPunctuation].contains($0) } ?? false
            kb.symbolsMode = numericField
            lastKeyboardType = keyboardType
        }
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        updateAppearance()
    }

    /// Capitalise at the start of a sentence, as the text field asks.
    private func updateAutoShift() {
        guard kb.shift != .lock else { return }
        let type = textDocumentProxy.autocapitalizationType ?? .sentences
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        var caps = false
        switch type {
        case .allCharacters: caps = true
        case .words: caps = before.isEmpty || before.last == " " || before.last == "\n"
        case .sentences:
            let t = before.replacingOccurrences(of: "[ \\t]+$", with: "", options: .regularExpression)
            caps = t.isEmpty || t.hasSuffix(".") || t.hasSuffix("!") || t.hasSuffix("?") || before.hasSuffix("\n")
            if !t.isEmpty && !(before.last == " " || before.last == "\n") { caps = false }
        default: caps = false
        }
        kb.shift = caps ? .once : .off
    }

    // MARK: KeyboardViewDelegate

    func kbText(_ text: String) {
        let proxy = textDocumentProxy
        if text == " " {
            let before = proxy.documentContextBeforeInput ?? ""
            // Double space → ". " after a letter or digit, like the system keyboard.
            if Date().timeIntervalSince(lastSpaceAt) < 0.6, before.hasSuffix(" "),
               let prev = before.dropLast().last, prev.isLetter || prev.isNumber {
                proxy.deleteBackward()
                proxy.insertText(". ")
                lastSpaceAt = .distantPast
            } else {
                autocorrect(before)
                proxy.insertText(" ")
                lastSpaceAt = Date()
            }
            if kb.symbolsMode && !numericField { kb.symbolsMode = false } // as on iPhone: space returns to letters
        } else {
            proxy.insertText(text)
            lastSpaceAt = .distantPast
            lastFix = nil
            if kb.shift == .once { kb.shift = .off }
        }
        updateAutoShift()
    }

    private var autocorrectOn: Bool {
        let p = textDocumentProxy
        if p.autocorrectionType == .no || p.isSecureTextEntry == true { return false }
        if let t = p.keyboardType, [.emailAddress, .URL, .webSearch, .asciiCapable, .numberPad, .decimalPad, .phonePad].contains(t) { return false }
        return true
    }

    /// Replace the word just before the cursor with the dictionary's best guess (called before the space is typed).
    private func autocorrect(_ before: String) {
        lastFix = nil
        guard let ac = ac, autocorrectOn else { return }
        let word = String(before.reversed().prefix { $0.isLetter }.reversed())
        if word.isEmpty { return }
        if word.lowercased() == keepWord { keepWord = nil; return }
        guard let fixed = ac.fix(word) else { return }
        for _ in 0..<word.count { textDocumentProxy.deleteBackward() }
        textDocumentProxy.insertText(fixed)
        lastFix = (word, fixed)
    }

    func kbBackspace() {
        if let f = lastFix, (textDocumentProxy.documentContextBeforeInput ?? "").hasSuffix(f.fixed + " ") {
            for _ in 0..<(f.fixed.count + 1) { textDocumentProxy.deleteBackward() }
            textDocumentProxy.insertText(f.typed)
            keepWord = f.typed.lowercased()
            lastFix = nil
            lastSpaceAt = .distantPast
            updateAutoShift()
            return
        }
        lastFix = nil
        textDocumentProxy.deleteBackward()
        lastSpaceAt = .distantPast
        updateAutoShift()
    }

    func kbShiftTap() {
        let now = Date()
        switch kb.shift {
        case .off: kb.shift = .once
        case .once: kb.shift = now.timeIntervalSince(lastShiftTap) < 0.35 ? .lock : .off
        case .lock: kb.shift = .off
        }
        lastShiftTap = now
    }

    func kbSymbols(_ on: Bool) {
        kb.symbolsMode = on
        if !on { updateAutoShift() }
    }

    func kbGlobe(from view: UIView, with event: UIEvent?) {
        // Tap = next keyboard, long-press = list (the system decides from the touch events).
        if let event = event { handleInputModeList(from: view, with: event) } else { advanceToNextInputMode() }
    }

    func kbCursor(_ offset: Int) {
        textDocumentProxy.adjustTextPosition(byCharacterOffset: offset)
        lastFix = nil
        lastSpaceAt = .distantPast
    }

    func kbPage(_ second: Bool) {
        kb.page2 = second
    }

    func kbEnter() {
        textDocumentProxy.insertText("\n") // the system turns this into Send / Search / Go where the field asks for it
        updateAutoShift()
    }
}
