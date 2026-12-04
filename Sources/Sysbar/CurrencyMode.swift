import AppKit
import os
import SwiftUI
import SysbarCore

/// The European Central Bank's rates, fetched at most twice a day and kept between launches.
@MainActor
final class CurrencyRatesStore {
    static let shared = CurrencyRatesStore()
    private static let key = "commandBarCurrencyRates"
    private static let fetchedKey = "commandBarCurrencyFetched"
    private static let staleAfter: TimeInterval = 12 * 3_600
    private static let log = Logger(subsystem: "com.atanur.sysbar", category: "command-bar")

    private(set) var rates: CurrencyRates?
    private var fetchedAt: Date?
    private var loading: Task<CurrencyRates?, Never>?

    private init() {
        let defaults = UserDefaults.standard
        rates = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(CurrencyRates.self, from: $0) }
        fetchedAt = defaults.object(forKey: Self.fetchedKey) as? Date
    }

    /// The rates, fetched first when they are missing or old; the old ones when the network fails.
    func current() async -> CurrencyRates? {
        if let rates, let fetchedAt, Date().timeIntervalSince(fetchedAt) < Self.staleAfter { return rates }
        if let loading { return await loading.value }
        let task = Task { await Self.fetch() }
        loading = task
        let fresh = await task.value
        loading = nil
        guard let fresh else { return rates }
        rates = fresh
        fetchedAt = Date()
        UserDefaults.standard.set(try? JSONEncoder().encode(fresh), forKey: Self.key)
        UserDefaults.standard.set(fetchedAt, forKey: Self.fetchedKey)
        return fresh
    }

    private nonisolated static func fetch() async -> CurrencyRates? {
        do {
            let (data, _) = try await URLSession.shared.data(for: URLRequest(url: CurrencyRates.url, timeoutInterval: 10))
            return try JSONDecoder().decode(CurrencyRates.self, from: data)
        } catch {
            log.error("Currency rates failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// The user's own currency, when the bank has a rate for it; else US dollars.
    static var home: String {
        let code = Locale.current.currency?.identifier ?? "USD"
        return CommandCurrency.codes.contains(code) ? code : "USD"
    }

    static func format(_ amount: Double, _ code: String) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = code
        formatter.locale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
        formatter.maximumFractionDigits = amount < 1 ? 4 : 2
        return formatter.string(from: NSNumber(value: amount)) ?? "\(amount) \(code)"
    }
}

/// Currency in the command bar: an amount and two currencies, converted at the bank's latest rates.
@MainActor
final class CurrencyMode: CommandMode {
    @Published var amount: String { didSet { convert() } }
    @Published var from: String { didSet { convert() } }
    @Published var to: String { didSet { convert() } }
    @Published private(set) var result: Double?
    @Published private(set) var rates: CurrencyRates?
    @Published private(set) var failed = false

    init(request: CommandCurrency.Request?) {
        amount = request.map { Self.plain($0.amount) } ?? "1"
        from = request?.from ?? (CurrencyRatesStore.home == "USD" ? "EUR" : "USD")
        to = request?.to ?? CurrencyRatesStore.home
        super.init(title: L("Currency"), symbol: "dollarsign.arrow.circlepath")
    }

    override var height: CGFloat { 172 }
    override var keyHint: String { L("Return copies the result.") }

    override func start() {
        Task { [weak self] in
            let rates = await CurrencyRatesStore.shared.current()
            guard let self else { return }
            self.rates = rates
            self.failed = rates == nil
            self.convert()
        }
    }

    override func handle(_ event: NSEvent) -> Bool {
        guard Self.isReturn(event) else { return false }
        guard let result else {
            NSSound.beep()
            return true
        }
        close()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(Self.plain(result), forType: .string)
        return true
    }

    func swap() {
        let old = from
        from = to
        to = old
    }

    private func convert() {
        let value = Double(amount.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces))
        result = value.flatMap { rates?.convert($0, from: from, to: to) }
    }

    /// The number to read: grouped, two decimals.
    static func display(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = value < 1 ? 4 : 2
        formatter.locale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    /// The number as typed back: no grouping, a dot or comma as the app's language writes it, two decimals.
    static func plain(_ value: Double, digits: Int = 2) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.minimumFractionDigits = value == value.rounded() && digits == 2 ? 0 : digits
        formatter.maximumFractionDigits = digits
        formatter.locale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    override func makeView() -> AnyView { AnyView(CurrencyModeView(mode: self)) }
}

private struct CurrencyModeView: View {
    @ObservedObject var mode: CurrencyMode
    @FocusState private var focused: Bool

    /// Currencies people pick most, first in the menus.
    private static let common = ["USD", "EUR", "GBP", "TRY", "CHF", "JPY", "CNY"]

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                VStack(spacing: 6) {
                    card(code: $mode.from) {
                        TextField("0", text: $mode.amount)
                            .textFieldStyle(.plain)
                            .multilineTextAlignment(.trailing)
                            .font(.system(size: 26, weight: .semibold).monospacedDigit())
                            .focused($focused)
                    }
                    card(code: $mode.to) {
                        Text(resultText)
                            .font(.system(size: 26, weight: .semibold).monospacedDigit())
                            .foregroundStyle(mode.result == nil ? .secondary : .primary)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                            .textSelection(.enabled)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                }
                Button { mode.swap() } label: {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 12, weight: .bold))
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(Color(white: 0.22)))
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.12)))
                }
                .buttonStyle(.plain)
                .help(L("Swap currencies"))
            }
            HStack {
                Text(rateLine).monospacedDigit()
                Spacer()
                Text(sourceLine)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .onAppear { focused = true }
    }

    /// One side: its currency to pick, and its amount.
    private func card<Content: View>(code: Binding<String>, @ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 12) {
            Menu {
                ForEach(Self.common, id: \.self) { item in Button(Self.title(item)) { code.wrappedValue = item } }
                Divider()
                ForEach(CommandCurrency.codes.filter { !Self.common.contains($0) }, id: \.self) { item in
                    Button(Self.title(item)) { code.wrappedValue = item }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(Self.flag(code.wrappedValue)).font(.system(size: 20))
                    VStack(alignment: .leading, spacing: 0) {
                        Text(code.wrappedValue).font(.system(size: 14, weight: .semibold))
                        Text(Self.name(code.wrappedValue)).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
                }
                .frame(width: 170, alignment: .leading)
                .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            content()
        }
        .padding(.horizontal, 14)
        .frame(height: 56)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.08)))
    }

    private var resultText: String {
        if let result = mode.result { return CurrencyMode.display(result) }
        if mode.failed { return L("Rates could not be loaded.") }
        return mode.rates == nil ? L("Loading rates…") : "–"
    }

    /// "1 USD = 51.00 TRY".
    private var rateLine: String {
        guard let rate = mode.rates?.convert(1, from: mode.from, to: mode.to) else { return "" }
        return "1 \(mode.from) = \(CurrencyMode.plain(rate, digits: rate < 1 ? 4 : 2)) \(mode.to)"
    }

    private var sourceLine: String {
        guard let rates = mode.rates else { return L("European Central Bank") }
        return L("European Central Bank · %@", rates.date)
    }

    /// The flag of the currency's country, from its code's first two letters; EUR gives the EU's.
    static func flag(_ code: String) -> String {
        code.prefix(2).unicodeScalars.compactMap { Unicode.Scalar(127_397 + $0.value) }.map(String.init).joined()
    }

    static func name(_ code: String) -> String {
        Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en").localizedString(forCurrencyCode: code) ?? code
    }

    static func title(_ code: String) -> String { "\(flag(code))  \(code) · \(name(code))" }
}
