import SwiftUI
import UIKit

/// Let the system manage marked text and send it to the Mac only after composition commits.
struct SystemKeyboard: UIViewRepresentable {
    var send: (InputAction) -> Void
    var didDismiss: () -> Void

    func makeUIView(context: Context) -> Input {
        let input = Input()
        input.delegate = input
        input.autocorrectionType = .no
        input.autocapitalizationType = .none
        input.smartDashesType = .no
        input.smartQuotesType = .no
        input.spellCheckingType = .no
        input.backgroundColor = .clear
        input.textColor = .clear
        input.tintColor = .clear
        input.accessibilityLabel = "Type on the Mac"
        input.isScrollEnabled = false
        return input
    }

    func updateUIView(_ input: Input, context: Context) {
        input.send = send
        input.didDismiss = didDismiss
    }

    static func dismantleUIView(_ input: Input, coordinator: ()) {
        input.didDismiss = nil
        input.send = nil
        input.resignFirstResponder()
    }

    final class Input: UITextView, UITextViewDelegate {
        var send: ((InputAction) -> Void)?
        var didDismiss: (() -> Void)?
        private var composing = false

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil {
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.window != nil else { return }
                    self.becomeFirstResponder()
                }
            }
        }

        override func setMarkedText(_ markedText: String?, selectedRange: NSRange) {
            composing = true
            super.setMarkedText(markedText, selectedRange: selectedRange)
            composing = markedTextRange != nil
        }

        override func unmarkText() {
            super.unmarkText()
            composing = false
            forwardCommittedText()
        }

        override func insertText(_ text: String) {
            // IMEs can commit using insertText instead of unmarkText.
            composing = false
            super.insertText(text)
            forwardCommittedText()
        }

        override func deleteBackward() {
            if !hasText && markedTextRange == nil {
                send?(.key(code: 51, modifiers: []))
            } else {
                super.deleteBackward()
            }
        }

        func textViewDidChange(_ textView: UITextView) { forwardCommittedText() }
        func textViewDidEndEditing(_ textView: UITextView) { didDismiss?() }

        private func forwardCommittedText() {
            guard !composing, markedTextRange == nil, let committed = text, !committed.isEmpty else { return }
            text = ""
            // Terminals and default buttons need an actual Return key event.
            if ["\n", "\r", "\r\n"].contains(committed) {
                send?(.key(code: 36, modifiers: []))
            } else {
                send?(.text(committed))
            }
        }
    }
}
