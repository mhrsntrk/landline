import SwiftUI

// First run, one step at a time.
//
// Each step asks for one thing and says how to tell that it worked. The app
// checks what it can by itself: whether Tailscale is on here, and whether the
// computer answers. The step and the address are stored, because the user
// leaves for minutes at a time and iOS may end the app while they are away.

enum SetupStep: Int, CaseIterable {
    case welcome, phone, computer, install, connect

    static let key = "setup.step"
    static let addressKey = "setup.address"
    /// The welcome is not a step anyone has to do.
    static var count: Int { allCases.count - 1 }
}

struct SetupGuideView: View {
    /// Called once, with a host the daemon has answered for.
    let onFound: (Host) -> Void
    /// The manual path, for anything the guide does not cover.
    var addManually: (() -> Void)?

    private enum Method: String { case agent, terminal }

    @Environment(\.scenePhase) private var scenePhase
    @Environment(Purchases.self) private var purchases
    @AppStorage(SetupStep.key) private var stepIndex = 0
    @AppStorage(SetupStep.addressKey) private var hostname = ""
    @AppStorage("setup.method") private var method: Method = .agent
    @State private var state: SetupProbe.State = .idle
    @State private var finished = false
    @State private var tailscaleOn = false
    @State private var scanning = false
    @State private var reminderAt = UserDefaults.standard.object(forKey: SetupReminder.atKey) as? Date
    @State private var reminderRefused = false

    private var step: SetupStep { DemoSeed.setupStep ?? SetupStep(rawValue: stepIndex) ?? .welcome }
    private var normalized: String { SetupProbe.normalize(hostname) }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Metric.grid * 5) {
            if step != .welcome { progress }
            switch step {
            case .welcome: welcome
            case .phone: phone
            case .computer: computer
            case .install: install
            case .connect: connect
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(Theme.Motion.state, value: stepIndex)
        // Re-asked on every keystroke (debounced by the loop's first sleep)
        // and whenever the app comes back to the front, which is the moment
        // the user returns from the computer.
        .task(id: "\(step)|\(normalized)|\(scenePhase != .background)") {
            if step == .connect { await watch() }
        }
        .task(id: scenePhase) {
            while !Task.isCancelled, scenePhase != .background {
                tailscaleOn = DemoSeed.tailscaleOn ?? TailscaleStatus.isOn()
                try? await Task.sleep(for: .seconds(2))
            }
        }
        .onAppear { if let seeded = DemoSeed.setupHostname { hostname = seeded } }
        .sheet(isPresented: $scanning) { CodeScannerSheet { hostname = $0 } }
    }

    // MARK: Steps

    @ViewBuilder private var welcome: some View {
        title("Your computer's terminal, right here.")
        prose("Use the terminal on your Mac, Linux or Windows computer from this device. Setup is four short steps, and you only do it once.")
        prose("You need your computer, switched on and in front of you.")
        prose(freeOffer)
        Button("SET UP MY COMPUTER") { go(.phone) }
            .buttonStyle(InstrumentButtonStyle(emphasis: .primary))
        remindLater
        if let addManually {
            Button("ADD BY HAND", action: addManually)
                .buttonStyle(InstrumentButtonStyle(emphasis: .secondary))
        }
    }

    private var freeOffer: String {
        let count = purchases.free.remaining
        let price = purchases.unlockProduct.map { "\($0.displayPrice) once" } ?? "one payment"
        if purchases.access.status() == .unlocked { return "Landline is unlocked on this Apple Account." }
        let offer = switch count {
        case 0: "Your free sessions are used. Connecting"
        case 1: "Your next session is free. After that, connecting"
        default: "Your \(count == FreeSessions.allowance ? "first" : "next") \(count) sessions are free. After that, connecting"
        }
        return "\(offer) needs the unlock: \(price). No subscription. A session is one sitting: open your computer's terminal, use it, leave. Coming back within 30 minutes is the same one."
    }

    @ViewBuilder private var phone: some View {
        title("Turn on Tailscale here.")
        prose("Tailscale is a free app that connects your own devices privately. Landline uses it to reach your computer.")
        if tailscaleOn {
            mark(.connected, "TAILSCALE IS ON", Theme.ok)
        } else {
            mark(.offline, "TAILSCALE IS OFF ON THIS DEVICE", Theme.inkMuted)
            Link(destination: HostSetup.tailscaleURL) { Text("GET TAILSCALE") }
                .buttonStyle(InstrumentButtonStyle(emphasis: .primary))
            prose("Have it already? Open it, sign in and switch it on. Then come back. This screen notices by itself.")
        }
        // Never a wall: a check that is wrong must not stop anyone.
        navigation(next: tailscaleOn ? "NEXT" : "SKIP THIS CHECK", ready: tailscaleOn) { go(.computer) }
    }

    @ViewBuilder private var computer: some View {
        title("Turn it on, on your computer too.")
        prose("On your computer, open this page and install Tailscale:")
        Text("tailscale.com/download").llValueStrong().textSelection(.enabled)
            .accessibilityLabel(Text("tailscale dot com slash download"))
        prose("Sign in with the same account you use on this device.")
        ShareLink(item: URL(string: "https://tailscale.com/download")!) { Text("SEND THE LINK") }
            .buttonStyle(InstrumentButtonStyle(emphasis: .secondary))
        navigation(next: "DONE, IT'S ON", ready: true) { go(.install) }
    }

    @ViewBuilder private var install: some View {
        title("Install Landline on your computer.")
        prose("Pick one. Both end with a code to scan or an address to type.")
        HStack(spacing: Theme.Metric.grid * 2) {
            choice("MY AI AGENT", .agent)
            choice("I'LL DO IT", .terminal)
        }
        switch method {
        case .agent:
            prose("Give this prompt to Claude Code, Codex or another coding agent on your computer. It installs Landline, checks it, and asks before anything that needs your password.")
            handOver(HostSetup.agentPrompt, copy: "COPY THE PROMPT", subject: "Landline setup prompt")
        case .terminal:
            prose("Open a terminal on your Mac or Linux computer, paste this line and press return:")
            Text(HostSetup.installScript)
                .llValue(Theme.inkBright)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            handOver(HostSetup.shareText, copy: "COPY THE LINE", copied: HostSetup.installScript, subject: "Landline setup")
            prose("On Windows? Send it. Those steps are included.", Theme.inkMuted)
        }
        prose("On a Mac with the same Apple Account, copy here and paste there.", Theme.inkMuted)
        navigation(next: "IT FINISHED", ready: true) { go(.connect) }
    }

    @ViewBuilder private var connect: some View {
        title("Scan the code.")
        prose("Your computer now shows its address, and a square code for it.")
        Button("SCAN THE CODE") { scanning = true }
            .buttonStyle(InstrumentButtonStyle(emphasis: .primary))
        prose("Or type the address:")
        TextField("", text: $hostname,
                  prompt: Text(Host.tailnetExample).foregroundColor(Theme.inkMuted))
            .llValue(Theme.inkBright)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .keyboardType(.URL)
            .submitLabel(.done)
            .padding(.vertical, Theme.Metric.grid * 2)
            .overlay(alignment: .bottom) { Hairline() }
            .accessibilityLabel(Text("computer address"))
        status
        if needsHelp {
            Hairline()
            prose("No code or address? Run this on your computer. It shows them, or the one thing to fix:")
            command("landlined doctor")
        }
        navigation(next: nil, ready: false) {}
    }

    /// Shown while nothing has answered, which is exactly when someone is stuck.
    private var needsHelp: Bool {
        switch state {
        case .idle, .waiting: true
        case .notAllowed, .found: false
        }
    }

    @ViewBuilder
    private var status: some View {
        switch state {
        case .idle:
            EmptyView()
        case .waiting(let note):
            VStack(alignment: .leading, spacing: Theme.Metric.grid * 2) {
                // A filled `warn` square is this world's "checking": no rings.
                mark(.connecting, "LOOKING FOR YOUR COMPUTER", Theme.accent)
                prose(tailscaleOn ? note : "Tailscale looks off on this device. Open it and switch it on.")
            }
        case .notAllowed:
            VStack(alignment: .leading, spacing: Theme.Metric.grid * 2) {
                mark(.failed, "FOUND. ONE STEP LEFT", Theme.warn)
                prose("Your computer does not know this Tailscale account yet. Run this on it:")
                command("landlined allow")
            }
        case .found:
            mark(.connected, "FOUND. OPENING IT", Theme.ok)
        }
    }

    // MARK: Pieces

    private func go(_ next: SetupStep) { stepIndex = next.rawValue }

    private var progress: some View {
        VStack(alignment: .leading, spacing: Theme.Metric.grid * 2) {
            MicroLabel("STEP \(step.rawValue) OF \(SetupStep.count)", color: Theme.accent)
            HStack(spacing: Theme.Metric.grid) {
                ForEach(1...SetupStep.count, id: \.self) { index in
                    Rectangle()
                        .fill(index <= step.rawValue ? Theme.accent : Theme.rule)
                        .frame(height: 2)
                }
            }
            .accessibilityHidden(true)
        }
    }

    private func title(_ text: String) -> some View {
        Text(text).llTitle().fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    private func prose(_ text: String, _ color: Color = Theme.ink) -> some View {
        proseText(text).llProse(color).fixedSize(horizontal: false, vertical: true)
    }

    private func mark(_ level: StatusSquare.Level, _ text: String, _ color: Color) -> some View {
        HStack(spacing: Theme.Metric.grid * 2) {
            StatusSquare(level: level)
            MicroLabel(text, color: color)
        }
    }

    private func choice(_ label: String, _ value: Method) -> some View {
        Button(label) { method = value }
            .buttonStyle(InstrumentButtonStyle(emphasis: method == value ? .primary : .secondary))
            .accessibilityAddTraits(method == value ? .isSelected : [])
    }

    private func handOver(_ text: String, copy: String, copied: String? = nil, subject: String) -> some View {
        HStack(spacing: Theme.Metric.grid * 2) {
            CopyButton(text: copied ?? text, label: copy, emphasis: .primary)
            ShareLink(item: text, subject: Text(subject)) { Text("SEND IT") }
                .buttonStyle(InstrumentButtonStyle(emphasis: .secondary))
        }
    }

    private func command(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Metric.grid * 2) {
            Text(text).llValue(Theme.inkBright).textSelection(.enabled)
            Spacer(minLength: Theme.Metric.grid)
            CopyButton(text: text)
        }
    }

    /// For someone who is not at their computer: come back to this step later.
    @ViewBuilder private var remindLater: some View {
        if let booked = reminderAt, booked > .now {
            MicroLabel("REMINDER SET FOR \(booked.formatted(date: .omitted, time: .shortened))"
                       + (Calendar.current.isDateInToday(booked) ? "" : " TOMORROW"), color: Theme.accent)
        } else if reminderRefused {
            prose("Notifications are off for Landline in iOS Settings, so a reminder cannot arrive.", Theme.inkMuted)
        } else {
            Menu {
                ForEach(SetupReminder.options(now: .now), id: \.label) { option in
                    Button(option.label) {
                        Task {
                            reminderRefused = !(await SetupReminder.book(at: option.date, step: step.rawValue))
                            reminderAt = UserDefaults.standard.object(forKey: SetupReminder.atKey) as? Date
                        }
                    }
                }
            } label: {
                Text("NOT AT YOUR COMPUTER? REMIND ME")
            }
            .buttonStyle(InstrumentButtonStyle(emphasis: .secondary))
        }
    }

    private func navigation(next: String?, ready: Bool, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: Theme.Metric.grid * 4) {
            Hairline()
            HStack {
                Button("PREVIOUS STEP") { go(SetupStep(rawValue: step.rawValue - 1) ?? .welcome) }
                    .buttonStyle(InstrumentButtonStyle(emphasis: .secondary))
                Spacer()
                if let next {
                    Button(next, action: action)
                        .buttonStyle(InstrumentButtonStyle(emphasis: ready ? .primary : .secondary))
                }
            }
            remindLater
        }
        .padding(.top, Theme.Metric.grid * 2)
    }

    private func watch() async {
        let name = normalized
        guard !finished, scenePhase != .background else { return }
        guard SetupProbe.isPlausible(name) else {
            state = name.isEmpty ? .idle
                : .waiting("Only the address, with no spaces and no port.")
            return
        }
        // Debounce: a name being typed is not worth a request per letter.
        try? await Task.sleep(for: .milliseconds(600))
        while !Task.isCancelled, !finished {
            let result = await SetupProbe.check(hostname: name)
            guard !Task.isCancelled else { return }
            state = result
            if result == .found {
                finished = true
                var host = Host()
                host.hostname = name
                // The short name. The full address is already on the line
                // below it, and it truncates everywhere a name is printed.
                host.name = SetupProbe.shortName(name)
                // A beat on FOUND, so the jump to the terminal reads as the
                // guide finishing rather than the screen glitching.
                try? await Task.sleep(for: .milliseconds(700))
                // Ready for the next first run, if every host is ever deleted.
                stepIndex = 0
                hostname = ""
                onFound(host)
                return
            }
            try? await Task.sleep(for: .seconds(3))
        }
    }
}

/// Asks one machine whether a Landline daemon answers there.
enum SetupProbe {
    enum State: Equatable {
        case idle
        case waiting(String)
        case notAllowed
        case found
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 4
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    /// What people actually paste: the whole `wss://name/v1/shell` line from
    /// `landlined doctor`, a trailing dot from `tailscale status`, a space.
    static func normalize(_ raw: String) -> String {
        if let scanned = SetupLink.hostname(from: raw) { return scanned }
        var name = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let scheme = name.range(of: "://") { name = String(name[scheme.upperBound...]) }
        if let slash = name.firstIndex(of: "/") { name = String(name[..<slash]) }
        if name.hasSuffix(":443") { name.removeLast(4) }
        while name.hasSuffix(".") { name.removeLast() }
        return name
    }

    /// `macbook` from `macbook.tail1234.ts.net`.
    static func shortName(_ hostname: String) -> String {
        hostname.split(separator: ".").first.map(String.init) ?? hostname
    }

    static func isPlausible(_ name: String) -> Bool {
        !name.isEmpty && !name.contains(" ") && !name.contains(":")
    }

    static func check(hostname: String) async -> State {
        var host = Host()
        host.hostname = hostname
        var request = URLRequest(url: host.apiURL(path: "/v1/sessions"))
        request.timeoutInterval = 4
        do {
            let (_, response) = try await session.data(for: request)
            return classify(status: (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch let error as URLError {
            return classify(error: error.code, hostname: hostname)
        } catch {
            return .waiting(stillInstalling)
        }
    }

    private static let stillInstalling =
        "Keep this open. It connects by itself when the command finishes."

    /// Only the daemon's own answer counts as found. `GET /v1/sessions`
    /// checks the tailnet login before anything else: a login the daemon does
    /// not allow gets 403, an allowed one without a bearer token gets 401.
    /// (`/v1/shell` is no use here: its WebSocket extractor refuses a plain
    /// GET with 400 before the login is ever looked at.)
    static func classify(status: Int) -> State {
        switch status {
        case 401: .found
        case 403: .notAllowed
        case 502, 503, 504:
            .waiting("Almost there. If this lasts, run `landlined doctor` on the computer. It says what to fix.")
        default:
            .waiting("That address is not running Landline. Check it against what the command printed.")
        }
    }

    static func classify(error: URLError.Code, hostname: String) -> State {
        switch error {
        case .cannotFindHost, .dnsLookupFailed:
            hostname.hasSuffix(".ts.net")
                ? .waiting("Can't find it yet. Check the spelling, and that Tailscale is on, on this device.")
                : .waiting("Use the full address, ending in .ts.net.")
        case .secureConnectionFailed, .serverCertificateUntrusted,
             .serverCertificateHasBadDate, .serverCertificateNotYetValid,
             .serverCertificateHasUnknownRoot:
            .waiting("Almost there. The secure connection can take a minute the first time. Use the full address, ending in .ts.net.")
        case .notConnectedToInternet:
            .waiting("This device is offline.")
        default:
            .waiting(stillInstalling)
        }
    }
}
