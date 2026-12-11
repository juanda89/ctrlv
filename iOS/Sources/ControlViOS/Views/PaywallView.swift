import ControlVCore
import StoreKit
import SwiftUI

/// The subscription screen. Price and trial come from StoreKit. Dismissable
/// while the trial runs; mandatory once it ends (RootTabView shows it as an
/// overlay; `onClose` hides it). People who already pay on the Mac sign in
/// from here: an account with Pro closes it, one without says so and stays.
/// Nothing here points to buying outside the App Store (guideline 3.1.1).
struct PaywallView: View {
    var onClose: () -> Void = {}

    /// Fixed state for snapshots (App Review screenshot, design review). The
    /// StoreKit product is only available when the app runs from a scheme with
    /// a StoreKit configuration or against the real store, so screenshots taken
    /// any other way would show the "pricing unavailable" state.
    struct Preview {
        var priceText: String
        var trialDays: Int?
        /// Shows the "signed in, no plan" notice without a real session.
        var signedInEmail: String?
    }
    let preview: Preview?

    @Environment(StoreKitSubscriptionManager.self) private var subscriptions
    @Environment(LicenseService.self) private var license
    @State private var isWorking = false
    @State private var hasLoaded = false
    @State private var trialDays: Int?
    @State private var message: String?
    @State private var showSignIn = false

    init(preview: Preview? = nil, onClose: @escaping () -> Void = {}) {
        self.preview = preview
        self.onClose = onClose
        _trialDays = State(initialValue: preview?.trialDays)
        _hasLoaded = State(initialValue: preview != nil)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                hero
                benefits
                if let notice = accountNotice { noticeCard(notice) }
                planCard
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 20)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Color(.systemBackground).ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) { actionBar }
        .overlay(alignment: .topTrailing) { closeButton }
        .task { if preview == nil { await load() } }
        .sheet(isPresented: $showSignIn) {
            SignInScreen(hint: "Use the email of your Control-V account on your Mac. We'll send you a 6-digit code.")
                .presentationDetents([.large]).presentationDragIndicator(.visible)
        }
        // A sign-in or a purchase that made the plan active ends the paywall.
        .onChange(of: isActive) { _, active in if active, preview == nil { onClose() } }
    }

    // MARK: - Sections

    private var hero: some View {
        VStack(alignment: .leading, spacing: 18) {
            BrandMark(size: 36, shadow: false)
            Text("Write in any language,\nlike a native.")
                .font(.system(size: 28, weight: .bold))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var benefits: some View {
        VStack(alignment: .leading, spacing: 12) {
            benefit("text.cursor", "Replaces text in any app")
            benefit("person.wave.2", "Keeps your tone and formatting")
            benefit("laptopcomputer.and.iphone", "One plan for Mac and iPhone")
            benefit("lock.shield", "Only the text you choose is sent")
        }
    }

    private func benefit(_ symbol: String, _ title: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.callout.weight(.medium)).foregroundStyle(Brand.blue)
                .frame(width: 24)
            Text(title).font(.callout)
        }
    }

    /// Name, length and price stated before the buy button (guideline 3.1.2),
    /// the billed amount the largest of them; with a trial, when it ends.
    @ViewBuilder
    private var planCard: some View {
        if let price = priceText {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Control-V Pro · Monthly").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(price).font(.title2.weight(.bold))
                            Text("/ month").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                    if let trialDays {
                        Text("\(trialDays) days free")
                            .font(.caption.weight(.semibold)).foregroundStyle(Brand.blue)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Brand.blue.opacity(0.12), in: Capsule())
                    }
                }
                if let trialDays {
                    Divider()
                    VStack(alignment: .leading, spacing: 0) {
                        timelineRow("Today", "Full access, free for \(trialDays) days.", highlighted: true, continues: true)
                        timelineRow(chargeDate(afterDays: trialDays), "\(price) a month after that. Cancel before and you pay nothing.",
                                    highlighted: false, continues: false)
                    }
                }
            }
            .padding(18)
            .background(cardBackground)
        } else if hasLoaded {
            VStack(spacing: 12) {
                Text(subscriptions.loadError ?? "Pricing couldn't be loaded. Check your connection and try again.")
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button { Task { await load() } } label: { Label("Try again", systemImage: "arrow.clockwise") }
                    .buttonStyle(GlassButtonStyle())
            }
            .frame(maxWidth: .infinity)
            .padding(18)
            .background(cardBackground)
        } else {
            ProgressView().frame(maxWidth: .infinity).padding(.vertical, 40)
        }
    }

    private func timelineRow(_ title: String, _ detail: String, highlighted: Bool, continues: Bool) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                Circle()
                    .fill(highlighted ? Brand.blue : Color(.tertiaryLabel))
                    .frame(width: 10, height: 10)
                    .padding(.top, 5)
                if continues {
                    Rectangle().fill(Color(.separator)).frame(width: 2).frame(maxHeight: .infinity)
                }
            }
            .frame(width: 10)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.bottom, continues ? 14 : 0)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Signed in with an account that has no plan (or one past due): says so,
    /// and offers another email. Nothing points to buying elsewhere.
    private func noticeCard(_ notice: AccountNotice) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "person.crop.circle.badge.exclamationmark")
                .font(.title3).foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 3) {
                Text(notice.title).font(.subheadline.weight(.semibold)).lineLimit(1).truncationMode(.middle)
                Text(notice.detail).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button("Use another email") { switchAccount() }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Brand.blue)
                    .padding(.top, 6)
                    .accessibilityIdentifier("paywall.switchAccount")
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    /// Pinned at the bottom, like a checkout: the buy button is always in reach.
    private var actionBar: some View {
        VStack(spacing: 12) {
            if priceText != nil {
                Button { Task { await buy() } } label: {
                    if isWorking { ProgressView().tint(.white) } else { Text(trialDays == nil ? "Subscribe" : "Start free trial") }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(isWorking)
                Text(trialDays == nil ? "Renews monthly. Cancel anytime in Settings."
                                      : "No charge today. Renews monthly, cancel anytime.")
                    .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            if let message {
                Text(message).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // People who pay on the Mac sign in instead of buying again.
            if accountEmail == nil {
                HStack(spacing: 4) {
                    Text("Subscribed on your Mac?").foregroundStyle(.secondary)
                    Button("Sign in") { showSignIn = true }
                        .fontWeight(.semibold).foregroundStyle(Brand.blue)
                        .accessibilityIdentifier("paywall.signIn")
                }
                .font(.subheadline)
            }
            HStack(spacing: 6) {
                Button("Restore purchase") { Task { await restore() } }.disabled(isWorking)
                Text("·")
                Link("Terms", destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
                Text("·")
                Link("Privacy", destination: URL(string: "https://control-v.info/privacy")!)
            }
            .font(.footnote).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 24)
        .padding(.top, 14)
        .padding(.bottom, 6)
        .frame(maxWidth: .infinity)
        .background(Color(.systemBackground).ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Divider() }
    }

    @ViewBuilder
    private var closeButton: some View {
        if canDismiss {
            Button { onClose() } label: {
                Image(systemName: "xmark")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.primary)
                    .frame(width: 34, height: 34)
                    .background(Color(.secondarySystemBackground), in: Circle())
            }
            .buttonStyle(.plain)
            .padding(.trailing, 20)
            .padding(.top, 10)
            .accessibilityLabel("Not now")
        }
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill(Color(.secondarySystemGroupedBackground))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color(.separator).opacity(0.5)))
            .shadow(color: .black.opacity(0.06), radius: 14, y: 6)
    }

    // MARK: - State

    /// The price as StoreKit gives it, without decimals when it has none
    /// ("$ 24.900" rather than "$ 24.900,00").
    private var priceText: String? {
        if let preview { return preview.priceText }
        guard let product = subscriptions.product else { return nil }
        var value = product.price
        var whole = Decimal()
        NSDecimalRound(&whole, &value, 0, .plain)
        return whole == product.price
            ? product.price.formatted(product.priceFormatStyle.precision(.fractionLength(0)))
            : product.displayPrice
    }

    private var accountEmail: String? {
        if let email = preview?.signedInEmail { return email }
        return license.isSignedIn ? license.storedEmail : nil
    }

    struct AccountNotice { let title: String; let detail: String }

    private var accountNotice: AccountNotice? {
        if preview == nil, case .invalid(let reason) = license.state {
            return AccountNotice(title: "Payment issue", detail: reason)
        }
        guard let email = accountEmail, !isActive else { return nil }
        return AccountNotice(title: "Signed in as \(email)", detail: "This account has no Pro plan.")
    }

    private var isActive: Bool {
        if case .active = license.state { return true }
        return false
    }

    private var canDismiss: Bool {
        if preview != nil { return true }
        switch license.state {
        case .trial, .active: return true
        case .checking, .expired, .invalid: return false
        }
    }

    private func chargeDate(afterDays days: Int) -> String {
        let date = Calendar.current.date(byAdding: .day, value: days, to: .now) ?? .now
        return date.formatted(.dateTime.month(.abbreviated).day())
    }

    // MARK: - Actions

    private func load() async {
        hasLoaded = false
        await subscriptions.loadProducts()
        trialDays = await Self.freeTrialDays(for: subscriptions.product)
        hasLoaded = true
    }

    /// Days of free trial this Apple ID is actually eligible for (nil = none,
    /// so the button says "Subscribe" instead of promising a trial it won't get).
    private static func freeTrialDays(for product: Product?) async -> Int? {
        guard let subscription = product?.subscription,
              let offer = subscription.introductoryOffer,
              offer.paymentMode == .freeTrial,
              await subscription.isEligibleForIntroOffer else { return nil }
        switch offer.period.unit {
        case .day: return offer.period.value
        case .week: return offer.period.value * 7
        case .month: return offer.period.value * 30
        case .year: return offer.period.value * 365
        @unknown default: return nil
        }
    }

    private func buy() async {
        guard let product = subscriptions.product else { return }
        message = nil; isWorking = true; defer { isWorking = false }
        do {
            try await subscriptions.purchase(product)
            if subscriptions.isSubscribed { onClose() }
        } catch { message = error.localizedDescription }
    }

    private func restore() async {
        message = nil; isWorking = true; defer { isWorking = false }
        do {
            try await subscriptions.restore()
            if subscriptions.isSubscribed {
                onClose()
            } else {
                message = accountEmail == nil
                    ? "No App Store purchase found for this Apple Account. Subscribed on your Mac? Sign in below."
                    : "No App Store purchase found for this Apple Account."
            }
        } catch { message = error.localizedDescription }
    }

    private func switchAccount() {
        license.signOut()
        AppGroupBridge.syncSessionToken(from: license)
        message = nil
        showSignIn = true
    }
}
