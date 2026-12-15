import KeyboardKit
import UIKit

/// KeyboardKit's standard action handler plus what makes this keyboard
/// Control-V's: the V key (tap translates, long press shows language and
/// tone), corrections on a space, and swipe typing.
///
/// Corrections are worked out at the moment a space or punctuation is typed,
/// from the word then in the field, not from what the bar last showed: the
/// bar refreshes a beat after each key, and a fast typist would get the
/// correction of the word minus its last letter.
final class ControlVActionHandler: KeyboardAction.StandardActionHandler {
    private let flow: TranslateFlow
    private let brain: TypingBrain
    private let trail: SwipeTrail
    private let calloutContext: CalloutContext
    /// The letter keys as laid out (`KeyFramesKey`), reported by the view.
    var keyFrames: [String: CGRect] = [:]

    private var swipe: SwipeSession?
    /// The word a swipe just wrote, while the cursor still sits right after it.
    private var swipedWord: String?
    /// The correction a space just applied, until the next key: a backspace
    /// right after it puts the word back as typed.
    private var appliedCorrection: (typed: String, applied: String)?
    /// The V key was held long enough to open its options: lifting the
    /// finger afterwards is the end of that hold, not a tap.
    private var heldTranslateKey = false

    init(controller: KeyboardInputViewController, flow: TranslateFlow, brain: TypingBrain, trail: SwipeTrail) {
        self.flow = flow
        self.brain = brain
        self.trail = trail
        calloutContext = controller.state.calloutContext
        super.init(
            controller: controller,
            keyboardContext: controller.state.keyboardContext,
            keyboardBehavior: controller.services.keyboardBehavior,
            autocompleteContext: controller.state.autocompleteContext,
            autocompleteService: controller.services.autocompleteService,
            emojiContext: controller.state.emojiContext,
            feedbackContext: controller.state.feedbackContext,
            feedbackService: controller.services.feedbackService,
            spaceDragGestureHandler: controller.services.spaceDragGestureHandler
        )
    }

    private var proxy: UITextDocumentProxy { keyboardContext.textDocumentProxy }

    /// Suggestions, corrections and swipes are off where the field asks for
    /// none (usernames, emails, addresses) and off the letter layout.
    var assistsTyping: Bool {
        keyboardContext.prefersAutocomplete && proxy.autocorrectionType != .no
    }

    // MARK: - Gestures

    override func action(for gesture: Keyboard.Gesture, on action: KeyboardAction) -> KeyboardAction.GestureAction? {
        guard action == ControlVLayoutService.translateAction else {
            return super.action(for: gesture, on: action)
        }
        switch gesture {
        case .release: return { [flow] _ in Task { @MainActor in flow.translate() } }
        case .longPress: return { [flow] _ in Task { @MainActor in flow.toggleOptions() } }
        default: return nil
        }
    }

    override func handle(_ gesture: Keyboard.Gesture, on action: KeyboardAction) {
        if handleSwipe(gesture, on: action) { return }
        if action == ControlVLayoutService.translateAction {
            switch gesture {
            case .press: heldTranslateKey = false
            case .longPress: heldTranslateKey = true
            case .release where heldTranslateKey:
                heldTranslateKey = false
                return
            default: break
            }
        }
        switch gesture {
        case .press where action == .backspace:
            if undoBeforeBackspace() { return }
        case .release:
            appliedCorrection = nil
            spaceAfterSwipe(before: action)
        default:
            break
        }
        super.handle(gesture, on: action)
    }

    override func handle(_ suggestion: Autocomplete.Suggestion) {
        // Picking the word as typed over a correction is how a word is taught.
        if suggestion.isUnknown { brain.learn(suggestion.text) }
        swipedWord = nil
        super.handle(suggestion)
    }

    override func handleDrag(on action: KeyboardAction, from startLocation: CGPoint, to currentLocation: CGPoint) {
        if trackSwipe(on: action, from: startLocation, to: currentLocation) { return }
        super.handleDrag(on: action, from: startLocation, to: currentLocation)
    }

    // MARK: - Corrections

    override func tryApplyAutocorrectSuggestion(before gesture: Keyboard.Gesture, on action: KeyboardAction) {
        guard assistsTyping, autocompleteContext.settings.isAutocorrectEnabled,
              shouldApplyAutocorrectSuggestion(before: gesture, on: action),
              let typed = proxy.currentWordPreCursorPart, !typed.isEmpty,
              (proxy.currentWordPostCursorPart ?? "").isEmpty else { return }
        let result = brain.suggestions(for: typed, context: proxy.documentContextBeforeInput ?? typed)
        guard let correction = result.autocorrection, correction != typed else { return }
        proxy.replaceCurrentWordPreCursorPart(with: correction)
        appliedCorrection = (typed, correction)
    }

    /// A backspace right after a correction or a swipe takes that back
    /// instead of deleting one character. True when it did.
    private func undoBeforeBackspace() -> Bool {
        let before = proxy.documentContextBeforeInput ?? ""
        if let correction = appliedCorrection {
            appliedCorrection = nil
            // "corrected" plus the space or punctuation that triggered it.
            if let trigger = before.last, before.dropLast().hasSuffix(correction.applied) {
                proxy.deleteBackward(times: (correction.applied as NSString).length + String(trigger).utf16.count)
                proxy.insertText(correction.typed + String(trigger))
                brain.keepAsTyped(correction.typed)
                keyboardController?.performAutocomplete()
                return true
            }
        }
        if let word = swipedWord {
            forgetSwipe()
            if before.hasSuffix(word) {
                proxy.deleteBackward(times: (word as NSString).length)
                keyboardController?.performAutocomplete()
                return true
            }
        }
        return false
    }

    // MARK: - Swipe typing

    /// Follows a drag that began on a letter key. True once it is a swipe,
    /// which then owns the gesture.
    private func trackSwipe(on action: KeyboardAction, from start: CGPoint, to current: CGPoint) -> Bool {
        guard case .character(let character) = action, let frame = keyFrames[character.lowercased()],
              assistsTyping, keyboardContext.keyboardType == .alphabetic,
              calloutContext.secondaryActions.isEmpty else { return false }
        var session = swipe?.action == action ? swipe : nil
        if session == nil {
            session = SwipeSession(action: action, origin: frame.origin, points: [CGPoint(x: frame.minX + start.x, y: frame.minY + start.y)])
        }
        guard var session else { return false }
        let point = CGPoint(x: session.origin.x + current.x, y: session.origin.y + current.y)
        if let last = session.points.last, hypot(point.x - last.x, point.y - last.y) >= 1.5 { session.points.append(point) }
        if session.isActive {
            trail.extend(to: point)
        } else if hypot(current.x - start.x, current.y - start.y) >= SwipeSession.threshold(keyWidth: frame.width) {
            session.isActive = true
            // The key's balloon belongs to a tap.
            calloutContext.resetInputAction()
            trail.begin(session.points)
        }
        swipe = session
        return session.isActive
    }

    /// While a swipe is on, its key's own gestures mean nothing: lifting the
    /// finger must not type the letter it started on. True when consumed.
    private func handleSwipe(_ gesture: Keyboard.Gesture, on action: KeyboardAction) -> Bool {
        guard let session = swipe, session.action == action else { return false }
        switch gesture {
        case .press:
            swipe = nil
            return false
        case .end:
            swipe = nil
            guard session.isActive else { return false }
            finishSwipe(session)
            return true
        default:
            return session.isActive
        }
    }

    private func finishSwipe(_ session: SwipeSession) {
        trail.end()
        let before = proxy.documentContextBeforeInput ?? ""
        let words = brain.swipeWords(for: session.points, context: before)
        guard let best = words.first else {
            // Too short to be a word: a tap that slid, so type the key.
            if session.length < (keyFrames.values.first?.width ?? 40) { super.handle(.release, on: session.action) }
            return
        }
        appliedCorrection = nil
        let needsSpace = Self.needsSpace(after: before)
        let text = cased(best, after: before)
        if needsSpace { proxy.insertText(" ") }
        proxy.insertText(text)
        swipedWord = text
        brain.setSwiped(text, alternatives: words.dropFirst().map { cased($0, after: before) })
        triggerFeedback(for: .press, on: .space)
        // As after any insertion: settle the shift state and refresh the bar.
        super.handle(.release, on: .character(""))
    }

    /// A swiped word brings no space of its own: the next letter or swipe
    /// adds it, punctuation does not ("hello." not "hello .").
    private func spaceAfterSwipe(before action: KeyboardAction) {
        guard let word = swipedWord else { return }
        forgetSwipe()
        guard case .character(let character) = action, let first = character.first, first.isLetter || first.isNumber,
              (proxy.documentContextBeforeInput ?? "").hasSuffix(word) else { return }
        proxy.insertText(" ")
    }

    private func forgetSwipe() {
        swipedWord = nil
        brain.setSwiped(nil)
    }

    static func needsSpace(after text: String) -> Bool {
        guard let last = text.last else { return false }
        return !last.isWhitespace && !"([{¿¡\"'“‘«-/@#".contains(last)
    }

    /// The capitals a typed word would have here: all of them under caps
    /// lock, the first at the start of a sentence or with shift on.
    private func cased(_ word: String, after text: String) -> String {
        switch keyboardContext.keyboardCase {
        case .capsLocked: return word.uppercased()
        case .uppercased: return Self.capitalised(word)
        default: break
        }
        // The shift state was set before the space this swipe adds.
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        let startsSentence = trimmed.isEmpty || ".!?¡¿\n".contains(trimmed.last ?? " ")
        let capitalises = keyboardContext.settings.isAutocapitalizationEnabled && proxy.autocapitalizationType == .sentences
        return startsSentence && capitalises ? Self.capitalised(word) : word
    }

    /// Words with capitals of their own (iPhone, WhatsApp) keep them.
    private static func capitalised(_ word: String) -> String {
        word == word.lowercased() ? word.prefix(1).uppercased() + word.dropFirst() : word
    }
}
