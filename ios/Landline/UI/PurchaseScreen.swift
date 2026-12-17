import SwiftUI

extension AccessStatus {
    /// The host list's banner: what is left, so the end is never a surprise.
    func bannerLabel(now: Date, freeLeft: Int) -> String {
        switch self {
        case .unlocked: "UNLOCKED"
        case .trial(let end): "TRIAL · \(TrialCountdown.remaining(until: end, now: now))"
        case .checking, .notPurchased, .expired:
            switch freeLeft {
            case 0: "FREE SESSIONS USED"
            case 1: "1 FREE SESSION LEFT"
            default: "\(freeLeft) FREE SESSIONS LEFT"
            }
        }
    }
}

struct PurchaseScreen: View {
    var leading: HeaderLeading = .back
    var indexColumn: Binding<NavigationSplitViewVisibility>?
    /// The computer the user was opening when this appeared, if there was one.
    var hostName: String?
    @Environment(Purchases.self) private var purchases

    var body: some View {
        ScrollView {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                offer(status: purchases.access.status(at: context.date), now: context.date)
                    .frame(maxWidth: 560, alignment: .leading)
                    .padding(Theme.Metric.gutter)
                    .frame(maxWidth: .infinity)
            }
        }
        .background(Theme.panel.ignoresSafeArea())
        .safeAreaInset(edge: .top, spacing: 0) { header }
        .toolbar(.hidden, for: .navigationBar)
        .task {
            await purchases.loadProducts()
            // Someone already mid-trial (a restore, or a trial started before
            // reminders existed) is asked here, next to the switch that
            // explains what the notifications are for.
            if case .trial = purchases.access.status(), purchases.remindersEnabled {
                await purchases.askForReminderPermission()
            }
        }
    }

    @ViewBuilder private var header: some View {
        if let indexColumn {
            HStack(spacing: 0) {
                HeaderLeadingCell(kind: .index(showing: indexColumn.wrappedValue != .detailOnly)) {
                    withAnimation(Theme.Motion.state) {
                        indexColumn.wrappedValue = indexColumn.wrappedValue == .detailOnly ? .all : .detailOnly
                    }
                }
                Text("LANDLINE").llTitle().padding(Theme.Metric.gutter)
                Spacer(minLength: 0)
            }
            .fixedSize(horizontal: false, vertical: true)
            .background(Theme.panel)
            .overlay(alignment: .bottom) { Hairline() }
        } else {
            SettingHeader(title: "LANDLINE", annotation: "PURCHASE", leading: leading)
        }
    }

    private var freeLeft: Int { purchases.free.remaining }

    private func offer(status: AccessStatus, now: Date) -> some View {
        VStack(alignment: .leading, spacing: Theme.Metric.grid * 5) {
            MicroLabel(status.bannerLabel(now: now, freeLeft: freeLeft),
                       color: status == .unlocked ? Theme.ok
                           : !status.hasFullAccess && freeLeft == 0 ? Theme.warn : Theme.accent)
            Text(title(status, now: now)).llTitle().fixedSize(horizontal: false, vertical: true)
            Text(disclosure(status)).llProse().fixedSize(horizontal: false, vertical: true)

            if status != .unlocked {
                if let product = purchases.unlockProduct {
                    actions(status: status, product: product)
                } else {
                    Text(purchases.isLoadingProducts
                         ? "Connecting to the App Store…"
                         : "Can't reach the App Store. Check your connection and try again.")
                        .llProse().fixedSize(horizontal: false, vertical: true)
                }
                // Every state that cannot buy has a way forward: products that
                // did not load, a check still pending, a receipt Apple could
                // not read.
                if !purchases.canUnlock {
                    Button("TRY AGAIN") { Task { await purchases.reload() } }
                        .buttonStyle(InstrumentButtonStyle(emphasis: .secondary))
                        .disabled(purchases.isBusy || purchases.isLoadingProducts)
                }
                Hairline()
                benefits
                Hairline()
            }

            Button("RESTORE PURCHASES") { Task { await purchases.restore() } }
                .buttonStyle(InstrumentButtonStyle(emphasis: .secondary))
                .disabled(purchases.isBusy)
            if purchases.isBusy { MicroLabel("WAITING FOR THE APP STORE") }
            if let message = purchases.message {
                Text(message).llProse().fixedSize(horizontal: false, vertical: true)
            }
            if status != .unlocked, hostName == nil {
                Text("Needs Tailscale on both devices and the free Landline helper on your computer.")
                    .llProse(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: Theme.Metric.gutter) {
                // The frame goes on the label: around a Link it widens the
                // layout but not what a finger can hit.
                Link(destination: URL(string: "https://github.com/mhrsntrk/landline/blob/main/docs/PRIVACY.md")!) {
                    Text("PRIVACY").frame(minHeight: Theme.Metric.hitTarget).contentShape(Rectangle())
                }
                Link(destination: URL(string: "https://github.com/mhrsntrk/landline/issues")!) {
                    Text("SUPPORT").frame(minHeight: Theme.Metric.hitTarget).contentShape(Rectangle())
                }
            }
            .llValue(Theme.accent)
        }
        .padding(.vertical, Theme.Metric.grid * 4)
    }

    /// What the money buys, in the words of someone using it.
    private var benefits: some View {
        VStack(alignment: .leading, spacing: Theme.Metric.grid * 3) {
            benefit("STAYS", "Lock your phone or lose signal. Your session is still there when you come back.")
            benefit("KEYS", "Esc, Tab, Ctrl, arrows and tmux keys above the keyboard.")
            benefit("FILES", "Send a photo or file to your computer from the terminal.")
            benefit("ALL", "Every computer you own, for one price.")
        }
    }

    private func benefit(_ label: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Metric.grid * 3) {
            MicroLabel(label, color: Theme.accent)
                .frame(width: 48, alignment: .leading)
                .llMeasuredColumn()
            Text(text).llProse().fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func actions(status: AccessStatus, product: PurchaseProduct) -> some View {
        @Bindable var purchases = purchases
        if purchases.canUnlock {
            Button("UNLOCK LANDLINE · \(product.displayPrice)") { Task { await purchases.unlock() } }
                .buttonStyle(InstrumentButtonStyle(emphasis: .primary))
                .disabled(purchases.isBusy)
        }
        // Only someone who started the old trial still has one to be reminded of.
        if case .trial = status {
            InstrumentToggle(
                title: "REMIND ME BEFORE IT ENDS",
                isOn: $purchases.remindersEnabled,
                note: !purchases.remindersEnabled
                    ? "No reminders. The main screen still shows the days left."
                    : purchases.remindersAllowedBySystem
                        ? "Two days and one day before."
                        : "Notifications are off for Landline in iOS Settings, so these cannot arrive.")
        }
    }

    private func title(_ status: AccessStatus, now: Date) -> String {
        switch status {
        case .trial(let end): "Trial: \(TrialCountdown.remaining(until: end, now: now).lowercased())."
        case .unlocked: "Landline is yours."
        case .checking, .notPurchased, .expired:
            freeLeft > 1 ? "Your computer's terminal, anywhere."
                : freeLeft == 1 ? "One free session left." : "Keep \(hostName ?? "your computer") in your pocket."
        }
    }

    private func disclosure(_ status: AccessStatus) -> String {
        let once = purchases.unlockProduct.map { "\($0.displayPrice) once" } ?? "one payment"
        switch status {
        case .unlocked:
            return "Everything is unlocked. Thank you."
        case .trial(let end):
            return "Free until \(end.formatted(date: .abbreviated, time: .shortened)). After that, connecting needs the unlock: \(once). No subscription, no automatic charge."
        case .checking, .notPurchased, .expired:
            guard freeLeft > 0 else {
                return "You have used your free sessions. Pay \(once) to keep connecting. No subscription. Everything you saved is still here, and nothing on your computer was closed."
            }
            return "When your free sessions run out, connecting needs the unlock: \(once). No subscription. A session counts after a minute connected, and coming back within 30 minutes is the same session."
        }
    }
}
