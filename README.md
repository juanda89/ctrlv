# ctrl+v

Select text anywhere, press a shortcut, and the text is replaced by its translation. With a custom profile it can also correct the text in the same language. It lives in the macOS menu bar, and users never bring their own API keys.

**Website:** https://control-v.info

## How it works

1. A global hotkey fires for a profile. There are up to 3 profiles, each with its own shortcut, language and tone.
2. The app captures the selected text through the Accessibility API, with a clipboard fallback for apps that do not expose it.
3. The text goes to a `translate` Edge Function, which checks access and calls the model through OpenRouter with a fallback chain.
4. The translation lands in the clipboard and, if auto-paste is on, replaces the original text in place.

## Stack

| Layer | Tech |
|---|---|
| macOS client | Swift 5.9+, SwiftUI, macOS 14+, Swift Package Manager, MVVM |
| Backend | Supabase Edge Functions (Deno / TypeScript) and Postgres |
| LLM | OpenRouter with a model fallback chain and latency-based provider routing |
| Auth and billing | Email magic code, session tokens, Stripe subscriptions |
| Updates and signing | Sparkle, Developer ID signing and notarization in CI |
| Other clients | iOS app with keyboard and share extensions (`iOS/`), Windows client in .NET 8 (`windows/`) |

## Repository layout

| Path | What it is |
|---|---|
| `Sources/ControlVCore/` | Platform-agnostic logic: licensing, auth client, prompt builder, translation service |
| `Sources/InstantTranslator/` | macOS shell: menu bar UI, hotkeys, accessibility and clipboard services |
| `supabase/functions/` | Edge Functions: translate, magic-code auth, subscription status, Stripe checkout and webhook, feedback |
| `supabase/migrations/` | Database schema history |
| `docs/` | Static landing site |
| `iOS/`, `windows/` | iOS and Windows clients |
| `.github/workflows/` | Release pipeline: build, sign, notarize, DMG, GitHub Release, appcast |

## Engineering notes

- The server starts the model call speculatively while a single Postgres round trip decides access, and aborts it on rejection.
- A fidelity guard retries once with a stricter prompt if the output drops lines, and returns an error instead of pasting text that looks like a reply to the input.
- Abuse controls live server-side and fail closed: rate limits, magic codes that burn after failed attempts, and row-level security as a second barrier.
- Tests never touch real stores; they use temporary directories and separate defaults suites.

## Build

```bash
swift build
swift test
```

Release builds are produced by CI when a `vX.Y.Z` tag is pushed. See `RELEASE.md`.
