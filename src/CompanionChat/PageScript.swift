import AppKit
import WebKit

struct PageScript {
    let id: String
    let title: String
    let description: String
    private let file: URL
    let isBuiltIn: Bool

    static let preferencesChanged = Notification.Name("CompanionChatPageScriptPreferencesChanged")

    @MainActor
    static let contentWorld = WKContentWorld.world(name: "CompanionChatPageScripts")

    static var customDirectory: URL {
        URL.applicationSupportDirectory
            .appendingPathComponent("Companion Chat", isDirectory: true)
            .appendingPathComponent("Page Scripts", isDirectory: true)
    }

    static var available: [PageScript] {
        builtIn + custom
    }

    private static var builtIn: [PageScript] {
        [
            builtIn("jumpToResponseStart", "К началу ответа", "Добавляет кнопку рядом с меню действий ответа."),
            builtIn("compactComposer", "Компактное поле ввода", "Поле ввода растёт от одной до трёх строк."),
            builtIn("bottomSheetComposer", "Поле ввода у края окна", "Убирает внешние отступы и нижнее скругление поля ввода."),
            builtIn("compactChat", "Компактный чат", "Уменьшает отступ и скрывает опрос о полезности разговора."),
            builtIn("hideSidebar", "Скрывать боковую панель", "Скрывает боковую панель ChatGPT и кнопку её открытия.")
        ].compactMap { $0 }
    }

    private static func builtIn(_ id: String, _ title: String, _ description: String) -> PageScript? {
        guard let file = Bundle.module.url(forResource: id, withExtension: "js", subdirectory: "PageScripts") else {
            return nil
        }
        return PageScript(id: id, title: L10n.text(title), description: L10n.text(description), file: file, isBuiltIn: true)
    }

    private static var custom: [PageScript] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey]
        let files = (try? FileManager.default.contentsOfDirectory(
            at: customDirectory, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles
        )) ?? []
        return files.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            .compactMap { file in
                guard file.pathExtension.lowercased() == "js",
                      let values = try? file.resourceValues(forKeys: keys),
                      values.isRegularFile == true, values.isSymbolicLink == false else { return nil }
                return PageScript(
                    id: "custom." + file.lastPathComponent, title: file.deletingPathExtension().lastPathComponent,
                    description: file.lastPathComponent, file: file, isBuiltIn: false
                )
            }
    }

    private var preferenceKey: String { "pageScript.\(id).enabled" }

    func isEnabled(in defaults: UserDefaults) -> Bool {
        if defaults.object(forKey: preferenceKey) == nil {
            return isBuiltIn && id != "hideSidebar"
        }
        return defaults.bool(forKey: preferenceKey)
    }

    func setEnabled(_ enabled: Bool, in defaults: UserDefaults) {
        defaults.set(enabled, forKey: preferenceKey)
        Self.refresh()
    }

    static func refresh() {
        NotificationCenter.default.post(name: preferencesChanged, object: nil)
    }

    @MainActor
    static func openCustomDirectory() throws {
        try FileManager.default.createDirectory(at: customDirectory, withIntermediateDirectories: true)
        guard NSWorkspace.shared.open(customDirectory) else { throw CocoaError(.fileReadUnknown) }
    }

    static func importCustomScript(from source: URL) throws {
        let name = source.lastPathComponent
        let values = try source.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard source.isFileURL, source.pathExtension.lowercased() == "js", !name.hasPrefix("."),
              values.isRegularFile == true, values.isSymbolicLink == false else {
            throw CocoaError(.fileReadUnsupportedScheme)
        }
        // Validate the encoding before the copy appears in the scripts list.
        _ = try String(contentsOf: source, encoding: .utf8)
        try FileManager.default.createDirectory(at: customDirectory, withIntermediateDirectories: true)
        let destination = customDirectory.appendingPathComponent(name, isDirectory: false)
        guard source.standardizedFileURL != destination.standardizedFileURL else { return }
        try FileManager.default.copyItem(at: source, to: destination)
        UserDefaults.standard.removeObject(forKey: "pageScript.custom.\(name).enabled")
        refresh()
    }

    func activationSource() throws -> String {
        let source = try String(contentsOf: file, encoding: .utf8)
        let run = isBuiltIn ? "(\(source))(label)" : "(function (api) {\n\(source)\n})(api)"
        return """
        if (!['https://chatgpt.com', 'https://www.chatgpt.com'].includes(location.origin)) return;
        const scripts = globalThis.companionPageScripts ??= new Map();
        if (scripts.has(id)) return;
        const cleanup = [];
        const api = Object.freeze({
            onCleanup(callback) {
                if (typeof callback !== 'function') throw new TypeError('Cleanup must be a function');
                cleanup.push(callback);
            }
        });
        scripts.set(id, cleanup);
        try {
            const result = \(run);
            if (typeof result === 'function') cleanup.push(result);
        } catch (error) {
            scripts.delete(id);
            for (const dispose of cleanup.reverse()) {
                try { dispose(); } catch (error) { console.error(error); }
            }
            throw error;
        }
        """
    }

    static let deactivateSource = """
    if (!['https://chatgpt.com', 'https://www.chatgpt.com'].includes(location.origin)) return;
    const scripts = globalThis.companionPageScripts;
    if (!scripts) return;
    const active = new Set(enabledIDs);
    for (const [id, cleanup] of scripts) {
        // A bare script has no way to undo its effects and runs once per document.
        if (active.has(id) || !cleanup.length) continue;
        scripts.delete(id);
        for (const dispose of cleanup.reverse()) {
            try { dispose(); } catch (error) { console.error(error); }
        }
    }
    """
}
