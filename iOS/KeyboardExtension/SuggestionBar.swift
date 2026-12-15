import KeyboardKit
import SwiftUI

/// The words offered above the keys, laid out like the system's bar: three
/// equal slots, the word a space will apply on a soft pill, the word as typed
/// in quotes.
struct SuggestionBar: View {
    let suggestions: [Autocomplete.Suggestion]
    let onPick: (Autocomplete.Suggestion) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(suggestions.prefix(3).enumerated()), id: \.offset) { index, suggestion in
                if index > 0 { Divider().frame(height: 18).opacity(0.5) }
                Button { onPick(suggestion) } label: { label(for: suggestion) }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("suggestion.\(index)")
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: ControlVKeyboardView.bandHeight)
    }

    private func label(for suggestion: Autocomplete.Suggestion) -> some View {
        Text(suggestion.isUnknown ? "“\(suggestion.title)”" : suggestion.title)
            .font(.system(size: 16))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity)
            .frame(height: 30)
            .background {
                if suggestion.isAutocorrect {
                    RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.10))
                }
            }
            .padding(.horizontal, 3)
            .contentShape(Rectangle())
    }
}
