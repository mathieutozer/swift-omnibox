// OmniboxKeyRouting.swift — Omnibox
// Whether the omnibox or the input method owns a key press. SwiftUI's `onKeyPress` sees a key
// before the input method does, so while Japanese (or Chinese, Korean…) text is composing the
// omnibox must leave Return, Escape and the arrows to it: Return confirms the conversion,
// Escape cancels it, and the arrows walk the candidate list and the marked text.

#if os(macOS)
import AppKit

/// Decides who handles a key the omnibox listens for.
enum OmniboxKeyRouting {
  /// Who gets a key press.
  enum Owner: Equatable {
    /// The omnibox acts on it (move the selection, confirm, dismiss).
    case omnibox
    /// The input method keeps it: the field has uncommitted marked text.
    case inputMethod
  }

  /// Who owns Return, Escape and the arrow keys given whether the input method is composing.
  static func owner(isComposing: Bool) -> Owner {
    isComposing ? .inputMethod : .omnibox
  }

  /// Whether the focused text input has uncommitted input-method (marked) text. The omnibox
  /// field's first responder is the window's field editor, an `NSTextView`, which is the
  /// `NSTextInputClient` that holds the marked range.
  @MainActor static var isComposing: Bool {
    (NSApp.keyWindow?.firstResponder as? NSTextInputClient)?.hasMarkedText() ?? false
  }

  /// The owner right now, read from the key window's first responder.
  @MainActor static var currentOwner: Owner { owner(isComposing: isComposing) }
}
#endif
