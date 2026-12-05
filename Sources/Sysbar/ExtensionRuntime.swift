import AppKit
import JavaScriptCore
import SysbarCore
import UserNotifications

/// A command an extension adds to the Command Bar.
struct ExtensionCommand: Equatable, Sendable {
    let id: String
    let title: String
    let subtitle: String
    let symbol: String?
    let keywords: [String]
}

/// A row an extension shows in the Command Bar or on the Extensions tab, and what choosing it does.
struct ExtensionRow: Identifiable, Equatable, Sendable {
    enum Action: Equatable, Sendable {
        case open(URL)
        case copy(String)
        /// Calls back into the extension; the id names the function it gave.
        case run(String)
        case none
    }

    let id: String
    let title: String
    let subtitle: String
    let symbol: String?
    let action: Action
    /// Shown at the row's end on the tab: a number, a state.
    var value: String?
    /// 0 to 1, drawn as a bar under the row on the tab.
    var progress: Double?
}

/// What an extension shows beside the notch: an icon and a few characters.
struct ExtensionIslandValue: Equatable, Sendable {
    let symbol: String?
    let text: String
}

/// A titled group of rows on an extension's part of the Extensions tab.
struct ExtensionPanelSection: Identifiable, Equatable, Sendable {
    let id: String
    let title: String?
    let rows: [ExtensionRow]
}

struct ExtensionPanelError: Error, Equatable, Sendable {
    let message: String
}

/// What running a command, or choosing a row, came to.
enum ExtensionResult: Sendable {
    case done
    case rows([ExtensionRow])
    case failed(String)
}

struct ExtensionLogLine: Identifiable, Sendable {
    let id = UUID()
    let date: Date
    let isError: Bool
    let text: String
}

/// One extension's JavaScript, in a context of its own on a queue of its own. The script sees only
/// `sysbar`, `console` and timers, and `sysbar` does only what the extension was allowed to.
final class ExtensionRuntime: @unchecked Sendable {
    let manifest: ExtensionManifest
    private let script: String
    private let granted: Set<ExtensionPermission>
    private let storage: ExtensionStorage
    private let queue: DispatchQueue
    private let session: URLSession
    private let onLog: @MainActor @Sendable (ExtensionLogLine) -> Void
    private let onRegister: @MainActor @Sendable ([ExtensionCommand], Bool) -> Void
    private let onIsland: @MainActor @Sendable (ExtensionIslandValue?) -> Void

    // Touched only on `queue`.
    private var context: JSContext?
    private var isFunction: JSValue?
    private var commands: [String: JSValue] = [:]
    private var panel: JSValue?
    private var rowFunctions: [String: JSValue] = [:]
    private var timers: [Int: DispatchWorkItem] = [:]
    private var nextTimer = 1
    private var nextRow = 1
    private var stopped = false
    private var registered = false
    private var lastIsland = Date.distantPast
    /// A value set too soon after the last, shown when the interval is up; nil when none waits.
    private var pendingIsland: ExtensionIslandValue??

    private static let maxCommands = 50
    private static let maxRows = 500
    private static let maxSections = 20
    private static let maxTimers = 100
    private static let maxResponseBytes = 5 * 1024 * 1024
    private static let requestTimeout: TimeInterval = 20
    /// The island is redrawn at most once a second for an extension; faster updates are merged.
    private static let islandInterval: TimeInterval = 1
    private static let maxIslandText = 16
    /// One JavaScript engine for every extension: each has a context of its own in it, with its own
    /// globals, and the engine's memory is paid for once. The engine runs one script at a time.
    private static let machine = JSVirtualMachine()!
    private static let commandRowPrefix = "r"
    private static let panelRowPrefix = "p"

    init(
        manifest: ExtensionManifest, script: String, granted: Set<ExtensionPermission>, storage: ExtensionStorage,
        onLog: @escaping @MainActor @Sendable (ExtensionLogLine) -> Void,
        onRegister: @escaping @MainActor @Sendable ([ExtensionCommand], Bool) -> Void,
        onIsland: @escaping @MainActor @Sendable (ExtensionIslandValue?) -> Void
    ) {
        self.manifest = manifest
        self.script = script
        self.granted = granted
        self.storage = storage
        self.onLog = onLog
        self.onRegister = onRegister
        self.onIsland = onIsland
        queue = DispatchQueue(label: "com.atanur.sysbar.extension.\(manifest.id)", qos: .userInitiated)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = Self.requestTimeout
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        session = URLSession(configuration: configuration, delegate: RedirectGuard(manifest: manifest), delegateQueue: nil)
    }

    func start() {
        queue.async { self.load() }
    }

    func stop() {
        session.invalidateAndCancel()
        queue.async {
            self.stopped = true
            self.timers.values.forEach { $0.cancel() }
            self.timers = [:]
            self.commands = [:]
            self.panel = nil
            self.rowFunctions = [:]
            self.isFunction = nil
            self.context = nil
        }
    }

    /// Runs one of its commands, and says what came of it on the main thread.
    func run(command id: String, completion: @escaping @MainActor @Sendable (ExtensionResult) -> Void) {
        queue.async {
            self.forgetRows(Self.commandRowPrefix)
            guard let function = self.commands[id] else {
                return self.finish(.failed("The command is gone; the extension may have reloaded."), completion)
            }
            self.invoke(function, rowPrefix: Self.commandRowPrefix, completion)
        }
    }

    /// Runs the function a row it showed gave for choosing it.
    func run(row id: String, completion: @escaping @MainActor @Sendable (ExtensionResult) -> Void) {
        queue.async {
            guard let function = self.rowFunctions[id] else {
                return self.finish(.failed("The row is gone; the extension may have reloaded."), completion)
            }
            self.invoke(function, rowPrefix: Self.commandRowPrefix, completion)
        }
    }

    /// Asks its panel function for what its part of the Extensions tab shows now.
    func renderPanel(completion: @escaping @MainActor @Sendable (Result<[ExtensionPanelSection], ExtensionPanelError>) -> Void) {
        queue.async {
            guard let panel = self.panel else { return }
            self.forgetRows(Self.panelRowPrefix)
            self.call(panel, onValue: { value in
                let sections = self.sections(of: value)
                DispatchQueue.main.async { completion(.success(sections)) }
            }, onError: { message in
                DispatchQueue.main.async { completion(.failure(ExtensionPanelError(message: message))) }
            })
        }
    }

    // MARK: Loading

    private func load() {
        guard !stopped, let context = JSContext(virtualMachine: Self.machine) else { return }
        context.name = manifest.name
        context.exceptionHandler = { [weak self] _, exception in
            self?.log(error: true, Self.describe(exception))
        }
        context.setObject(makeNative(in: context), forKeyedSubscript: "__sysbarNative" as NSString)
        context.evaluateScript(Self.prelude)
        isFunction = context.evaluateScript("(function (value) { return typeof value === 'function'; })")
        self.context = context
        context.evaluateScript(script, withSourceURL: URL(fileURLWithPath: manifest.main))
        if !registered {
            // So what waits for it to register runs, and finds it has nothing.
            log(error: false, "Loaded. It hasn't called sysbar.register().")
            let onRegister = onRegister
            DispatchQueue.main.async { onRegister([], false) }
        }
    }

    private func makeNative(in context: JSContext) -> JSValue {
        let native = JSValue(newObjectIn: context)!
        let log: @convention(block) (Bool, String) -> Void = { [weak self] isError, text in
            self?.log(error: isError, text)
        }
        let register: @convention(block) (JSValue) -> Void = { [weak self] definition in
            self?.register(definition)
        }
        let setIsland: @convention(block) (JSValue) -> Void = { [weak self] value in
            self?.setIsland(value)
        }
        let fetch: @convention(block) (String, JSValue, JSValue) -> Void = { [weak self] url, options, callback in
            self?.fetch(url, options: options, callback: callback)
        }
        let storageGet: @convention(block) (String) -> JSValue? = { [weak self] key in
            guard let context = JSContext.current() else { return nil }
            guard let value = self?.storage.value(for: key) else { return JSValue(nullIn: context) }
            return JSValue(object: value, in: context)
        }
        let storageSet: @convention(block) (String, JSValue) -> Void = { [weak self] key, value in
            guard let self else { return }
            let text = value.isNull || value.isUndefined ? nil : value.toString()
            if !storage.set(text, for: key) {
                Self.throwError("Storage is full: an extension can keep up to 1 MB.")
            }
        }
        let notify: @convention(block) (String, String) -> Void = { [weak self] title, body in
            guard let self else { return }
            guard granted.contains(.notifications) else { return Self.denied(.notifications) }
            Self.post(title: title, body: body, from: manifest.name)
        }
        let open: @convention(block) (String) -> Bool = { url in
            guard let url = Self.openableURL(url) else {
                Self.throwError("sysbar.open() takes an http, https or mailto address.")
                return false
            }
            DispatchQueue.main.async { NSWorkspace.shared.open(url) }
            return true
        }
        let clipboardWrite: @convention(block) (String) -> Void = { [weak self] text in
            guard let self else { return }
            guard granted.contains(.clipboardWrite) else { return Self.denied(.clipboardWrite) }
            DispatchQueue.main.async { Self.copy(text) }
        }
        let clipboardRead: @convention(block) () -> String? = { [weak self] in
            guard let self else { return nil }
            guard granted.contains(.clipboardRead) else {
                Self.denied(.clipboardRead)
                return nil
            }
            return DispatchQueue.main.sync { NSPasteboard.general.string(forType: .string) }
        }
        let setTimeout: @convention(block) (JSValue, Double) -> Int = { [weak self] function, milliseconds in
            self?.schedule(function, after: milliseconds) ?? 0
        }
        let clearTimeout: @convention(block) (Int) -> Void = { [weak self] id in
            self?.timers.removeValue(forKey: id)?.cancel()
        }
        let functions: [(String, Any)] = [
            ("log", log), ("register", register), ("setIsland", setIsland), ("fetch", fetch),
            ("storageGet", storageGet), ("storageSet", storageSet), ("notify", notify), ("open", open),
            ("clipboardWrite", clipboardWrite), ("clipboardRead", clipboardRead),
            ("setTimeout", setTimeout), ("clearTimeout", clearTimeout),
        ]
        for (name, function) in functions {
            native.setObject(function, forKeyedSubscript: name as NSString)
        }
        return native
    }

    // MARK: Commands and the panel

    private func register(_ definition: JSValue) {
        registered = true
        var found: [ExtensionCommand] = []
        var functions: [String: JSValue] = [:]
        let list = definition.forProperty("commands")
        let hasList = list?.isArray == true
        let count = hasList ? Int(list?.forProperty("length").toInt32() ?? 0) : 0
        if let list, !hasList, !list.isUndefined {
            log(error: true, "\"commands\" must be an array.")
        }
        for index in 0..<min(count, Self.maxCommands) {
            guard let item = list?.atIndex(index), item.isObject else { continue }
            guard let title = Self.string(item.forProperty("title")), !title.isEmpty else {
                log(error: true, "Command \(index + 1) has no title.")
                continue
            }
            guard let run = item.forProperty("run"), isCallable(run) else {
                log(error: true, "\"\(title)\" has no run function.")
                continue
            }
            let id = Self.string(item.forProperty("id")) ?? "command-\(index)"
            guard functions[id] == nil else {
                log(error: true, "Two commands use the id \"\(id)\".")
                continue
            }
            let keywords = item.forProperty("keywords").flatMap { $0.isArray ? $0.toArray() as? [String] : nil } ?? []
            functions[id] = run
            found.append(ExtensionCommand(
                id: id, title: title, subtitle: Self.string(item.forProperty("subtitle")) ?? "",
                symbol: Self.string(item.forProperty("symbol")), keywords: keywords
            ))
        }
        if count > Self.maxCommands { log(error: true, "Only the first \(Self.maxCommands) commands are used.") }
        commands = functions

        let panelValue = definition.forProperty("panel")
        panel = panelValue.flatMap { isCallable($0) ? $0 : nil }
        if let panelValue, !panelValue.isUndefined, !panelValue.isNull, panel == nil {
            log(error: true, "\"panel\" must be a function that returns { sections: [...] }.")
        }
        let hasPanel = panel != nil
        log(error: false, "Registered \(found.count) command\(found.count == 1 ? "" : "s")\(hasPanel ? " and a panel" : "").")
        let onRegister = onRegister
        DispatchQueue.main.async { onRegister(found, hasPanel) }
    }

    private func setIsland(_ value: JSValue) {
        var shown: ExtensionIslandValue?
        if value.isObject {
            let text = String((Self.string(value.forProperty("text")) ?? "").prefix(Self.maxIslandText))
            let symbol = Self.string(value.forProperty("symbol"))
            if !text.isEmpty || symbol != nil { shown = ExtensionIslandValue(symbol: symbol, text: text) }
        } else if !value.isNull, !value.isUndefined {
            return Self.throwError("sysbar.island.set() takes { symbol, text }, or null to hide it.")
        }
        let wait = Self.islandInterval - Date().timeIntervalSince(lastIsland)
        guard wait > 0 else { return deliverIsland(shown) }
        let isScheduled = pendingIsland != nil
        pendingIsland = .some(shown)
        guard !isScheduled else { return }
        queue.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self, !self.stopped, let pending = self.pendingIsland else { return }
            self.pendingIsland = nil
            self.deliverIsland(pending)
        }
    }

    private func deliverIsland(_ value: ExtensionIslandValue?) {
        lastIsland = Date()
        let onIsland = onIsland
        DispatchQueue.main.async { onIsland(value) }
    }

    private func invoke(
        _ function: JSValue, rowPrefix: String, _ completion: @escaping @MainActor @Sendable (ExtensionResult) -> Void
    ) {
        call(function, onValue: { value in
            self.finish(self.result(of: value, rowPrefix: rowPrefix), completion)
        }, onError: { message in
            self.finish(.failed(message), completion)
        })
    }

    /// Calls a function the script gave, waiting for it when it returns a promise. Both answers come
    /// on the queue.
    private func call(_ function: JSValue, onValue: @escaping (JSValue?) -> Void, onError: @escaping (String) -> Void) {
        guard let context, !stopped else { return onError("The extension isn't running.") }
        var thrown: String?
        let handler = context.exceptionHandler
        context.exceptionHandler = { _, exception in thrown = Self.describe(exception) }
        let value = function.call(withArguments: [])
        context.exceptionHandler = handler
        if let thrown {
            log(error: true, thrown)
            return onError(thrown)
        }
        guard let value, value.isObject, let then = value.forProperty("then"), isCallable(then) else {
            return onValue(value)
        }
        let fulfilled: @convention(block) (JSValue) -> Void = { value in onValue(value) }
        let rejected: @convention(block) (JSValue) -> Void = { [weak self] reason in
            let text = Self.describe(reason)
            self?.log(error: true, text)
            onError(text)
        }
        value.invokeMethod("then", withArguments: [
            JSValue(object: fulfilled, in: context) as Any, JSValue(object: rejected, in: context) as Any,
        ])
    }

    /// What a command's return value asks for: rows to show, an address to open, text to copy, or
    /// nothing more.
    private func result(of value: JSValue?, rowPrefix: String) -> ExtensionResult {
        guard let value, value.isObject else { return .done }
        if let url = Self.string(value.forProperty("open")) {
            guard let url = Self.openableURL(url) else { return .failed("Only http, https and mailto addresses open.") }
            DispatchQueue.main.async { NSWorkspace.shared.open(url) }
            return .done
        }
        if let text = Self.string(value.forProperty("copy")) {
            DispatchQueue.main.async { Self.copy(text) }
            return .done
        }
        guard let list = value.forProperty("rows"), list.isArray else { return .done }
        return .rows(rows(of: list, prefix: rowPrefix, section: 0))
    }

    /// The panel's sections: `{ sections: [{ title, rows }] }`, or `{ rows }` for one untitled section.
    private func sections(of value: JSValue?) -> [ExtensionPanelSection] {
        guard let value, value.isObject else { return [] }
        if let list = value.forProperty("sections"), list.isArray {
            let count = Int(list.forProperty("length").toInt32())
            return (0..<min(count, Self.maxSections)).compactMap { index in
                guard let section = list.atIndex(index), section.isObject else { return nil }
                let rows = section.forProperty("rows").map { $0.isArray ? self.rows(of: $0, prefix: Self.panelRowPrefix, section: index) : [] } ?? []
                return ExtensionPanelSection(id: "s\(index)", title: Self.string(section.forProperty("title")), rows: rows)
            }
        }
        if let list = value.forProperty("rows"), list.isArray {
            return [ExtensionPanelSection(id: "s0", title: nil, rows: rows(of: list, prefix: Self.panelRowPrefix, section: 0))]
        }
        return []
    }

    private func rows(of list: JSValue, prefix: String, section: Int) -> [ExtensionRow] {
        let count = Int(list.forProperty("length").toInt32())
        var rows: [ExtensionRow] = []
        for index in 0..<min(count, Self.maxRows) {
            guard let item = list.atIndex(index), item.isObject,
                  let title = Self.string(item.forProperty("title")) else { continue }
            let progress = item.forProperty("progress").flatMap { $0.isNumber ? min(max($0.toDouble(), 0), 1) : nil }
            let value = item.forProperty("value").flatMap { $0.isString || $0.isNumber ? $0.toString() : nil }
            rows.append(ExtensionRow(
                id: "\(prefix)\(section)-\(index)", title: title, subtitle: Self.string(item.forProperty("subtitle")) ?? "",
                symbol: Self.string(item.forProperty("symbol")), action: rowAction(item, prefix: prefix),
                value: value, progress: progress
            ))
        }
        return rows
    }

    private func rowAction(_ item: JSValue, prefix: String) -> ExtensionRow.Action {
        if let url = Self.string(item.forProperty("open")).flatMap(Self.openableURL) { return .open(url) }
        if let text = Self.string(item.forProperty("copy")) { return .copy(text) }
        if let run = item.forProperty("run"), isCallable(run) {
            let id = "\(prefix)\(nextRow)"
            nextRow += 1
            rowFunctions[id] = run
            return .run(id)
        }
        return .none
    }

    private func forgetRows(_ prefix: String) {
        rowFunctions = rowFunctions.filter { !$0.key.hasPrefix(prefix) }
    }

    private func finish(_ result: ExtensionResult, _ completion: @escaping @MainActor @Sendable (ExtensionResult) -> Void) {
        DispatchQueue.main.async { completion(result) }
    }

    // MARK: Network

    private func fetch(_ address: String, options: JSValue, callback: JSValue) {
        guard granted.contains(.network) else { return Self.denied(.network) }
        guard let url = URL(string: address), let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = url.host else {
            return Self.throwError("sysbar.fetch() takes an http or https address.")
        }
        guard manifest.allows(host: host) else {
            return Self.throwError("\(host) isn't in the manifest's network list.")
        }
        var request = URLRequest(url: url)
        if let method = Self.string(options.forProperty("method"))?.uppercased() {
            guard ["GET", "POST", "PUT", "PATCH", "DELETE", "HEAD"].contains(method) else {
                return Self.throwError("\(method) isn't a method fetch can use.")
            }
            request.httpMethod = method
        }
        if let headers = options.forProperty("headers"), headers.isObject,
           let pairs = headers.toDictionary() as? [String: Any] {
            for (name, value) in pairs { request.setValue("\(value)", forHTTPHeaderField: name) }
        }
        if let body = Self.string(options.forProperty("body")) { request.httpBody = Data(body.utf8) }
        let task = session.dataTask(with: request) { [weak self] data, response, error in
            guard let self else { return }
            queue.async {
                guard !self.stopped, let context = self.context else { return }
                if let error {
                    callback.call(withArguments: [error.localizedDescription])
                    return
                }
                let http = response as? HTTPURLResponse
                let bytes = (data ?? Data()).prefix(Self.maxResponseBytes)
                let headers = (http?.allHeaderFields ?? [:]).reduce(into: [String: String]()) { all, pair in
                    all["\(pair.key)".lowercased()] = "\(pair.value)"
                }
                let answer: [String: Any] = [
                    "status": http?.statusCode ?? 0, "headers": headers, "body": String(decoding: bytes, as: UTF8.self),
                ]
                callback.call(withArguments: [JSValue(nullIn: context) as Any, answer])
            }
        }
        task.resume()
    }

    // MARK: Timers

    private func schedule(_ function: JSValue, after milliseconds: Double) -> Int {
        guard timers.count < Self.maxTimers else {
            Self.throwError("Too many timers at once.")
            return 0
        }
        let id = nextTimer
        nextTimer += 1
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.stopped, self.timers.removeValue(forKey: id) != nil else { return }
            function.call(withArguments: [])
        }
        timers[id] = work
        queue.asyncAfter(deadline: .now() + max(milliseconds, 0) / 1000, execute: work)
        return id
    }

    // MARK: Helpers

    private func isCallable(_ value: JSValue) -> Bool {
        isFunction?.call(withArguments: [value])?.toBool() ?? false
    }

    private func log(error: Bool, _ text: String) {
        let line = ExtensionLogLine(date: Date(), isError: error, text: text)
        let onLog = onLog
        DispatchQueue.main.async { onLog(line) }
    }

    private static func string(_ value: JSValue?) -> String? {
        guard let value, value.isString else { return nil }
        return value.toString()
    }

    private static func describe(_ value: JSValue?) -> String {
        guard let value else { return "Unknown error" }
        let message = value.isObject ? value.forProperty("message").flatMap { $0.isString ? $0.toString() : nil } : nil
        let line = value.isObject ? value.forProperty("line").flatMap { $0.isNumber ? $0.toInt32() : nil } : nil
        let text = message ?? value.toString() ?? "Unknown error"
        return line.map { "line \($0): \(text)" } ?? text
    }

    static func openableURL(_ text: String) -> URL? {
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(),
              ["http", "https", "mailto"].contains(scheme) else { return nil }
        return url
    }

    @MainActor
    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private static func throwError(_ message: String) {
        guard let context = JSContext.current() else { return }
        context.exception = JSValue(newErrorFromMessage: message, in: context)
    }

    private static func denied(_ permission: ExtensionPermission) {
        throwError("This extension hasn't asked for \"\(permission.rawValue)\" in its manifest, or it wasn't allowed.")
    }

    private static func post(title: String, body: String, from name: String) {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { allowed, _ in
            guard allowed else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.subtitle = name
            content.body = body
            center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        }
    }

    /// The `sysbar` object and the console, written in JavaScript over the native functions, which
    /// are then taken out of the script's reach.
    private static let prelude = #"""
    (function (native) {
      "use strict";
      const text = (value) => {
        if (typeof value === "string") return value;
        if (value instanceof Error) return value.message;
        try { const json = JSON.stringify(value); return json === undefined ? String(value) : json; }
        catch (error) { return String(value); }
      };
      const line = (values) => Array.prototype.map.call(values, text).join(" ");
      globalThis.console = Object.freeze({
        log: function () { native.log(false, line(arguments)); },
        info: function () { native.log(false, line(arguments)); },
        warn: function () { native.log(true, line(arguments)); },
        error: function () { native.log(true, line(arguments)); },
      });
      globalThis.setTimeout = function (callback, milliseconds) {
        const rest = Array.prototype.slice.call(arguments, 2);
        return native.setTimeout(function () { callback.apply(null, rest); }, Number(milliseconds) || 0);
      };
      globalThis.clearTimeout = function (id) { native.clearTimeout(Number(id) || 0); };
      globalThis.setInterval = function (callback, milliseconds) {
        const every = Math.max(Number(milliseconds) || 0, 1000);
        const state = { id: 0, stopped: false };
        const tick = () => { if (state.stopped) return; state.id = native.setTimeout(tick, every); callback(); };
        state.id = native.setTimeout(tick, every);
        intervals.set(state.id, state);
        return state.id;
      };
      const intervals = new Map();
      globalThis.clearInterval = function (id) {
        const state = intervals.get(Number(id));
        if (!state) return;
        state.stopped = true;
        native.clearTimeout(state.id);
        intervals.delete(Number(id));
      };
      const response = (answer) => Object.freeze({
        status: answer.status,
        ok: answer.status >= 200 && answer.status < 300,
        headers: answer.headers,
        text: () => Promise.resolve(answer.body),
        json: () => new Promise((resolve) => resolve(JSON.parse(answer.body))),
      });
      globalThis.sysbar = Object.freeze({
        apiVersion: 1,
        register: (definition) => native.register(definition),
        island: Object.freeze({
          set: (value) => { native.setIsland(value == null ? null : value); },
          clear: () => { native.setIsland(null); },
        }),
        fetch: (url, options) => new Promise((resolve, reject) =>
          native.fetch(String(url), options || {}, (error, answer) => error ? reject(new Error(error)) : resolve(response(answer)))),
        storage: Object.freeze({
          get: (key) => { const value = native.storageGet(String(key)); return value == null ? undefined : JSON.parse(value); },
          set: (key, value) => { native.storageSet(String(key), value === undefined ? null : JSON.stringify(value)); },
          remove: (key) => { native.storageSet(String(key), null); },
        }),
        notify: (title, body) => { native.notify(String(title), body == null ? "" : String(body)); },
        open: (url) => { native.open(String(url)); },
        clipboard: Object.freeze({
          writeText: (value) => { native.clipboardWrite(String(value)); },
          readText: () => native.clipboardRead(),
        }),
      });
    })(__sysbarNative);
    delete globalThis.__sysbarNative;
    """#
}

/// Stops a request that is redirected to a host the manifest doesn't list.
private final class RedirectGuard: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    let manifest: ExtensionManifest

    init(manifest: ExtensionManifest) { self.manifest = manifest }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        guard let host = request.url?.host, manifest.allows(host: host) else { return completionHandler(nil) }
        completionHandler(request)
    }
}

/// An extension's own keys and values, kept as JSON in a file of its own.
final class ExtensionStorage: @unchecked Sendable {
    private let file: URL
    private let lock = NSLock()
    private var values: [String: String]

    static let limit = 1024 * 1024

    init(file: URL) {
        self.file = file
        let data = try? Data(contentsOf: file)
        values = data.flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
    }

    func value(for key: String) -> String? {
        lock.withLock { values[key] }
    }

    /// Stores the value, or removes the key for nil; false when it would go over the limit.
    func set(_ value: String?, for key: String) -> Bool {
        lock.withLock {
            var next = values
            next[key] = value
            let size = next.reduce(0) { $0 + $1.key.utf8.count + $1.value.utf8.count }
            guard size <= Self.limit else { return false }
            values = next
            do {
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try JSONEncoder().encode(next).write(to: file, options: .atomic)
            } catch {
                NSLog("Sysbar: could not save extension storage: \(error.localizedDescription)")
            }
            return true
        }
    }
}
