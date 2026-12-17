import AppKit
import Carbon.HIToolbox

enum SheetCopy {
    static func supports(bundleID: String?, title: String) -> Bool {
        switch bundleID?.lowercased() {
        case "com.microsoft.excel", "com.larksuite.larkapp", "com.electron.lark", "com.electron.larkglobal",
             "com.bytedance.lark", "com.bytedance.feishu",
             // Sheet tabs can have just the document name, or no AX title at all.
             "com.google.chrome", "com.apple.safari", "com.microsoft.edgemac",
             "org.mozilla.firefox", "com.brave.browser", "company.thebrowser.browser":
            return true
        default:
            // Lark Sheets can also run in a browser.
            return ["Lark Sheets", "Feishu Sheets", "飞书表格", "飞书电子表格", " - Lark", " - 飞书"]
                .contains { title.localizedCaseInsensitiveContains($0) }
        }
    }

    static func singleLine(_ text: String?) -> String? {
        guard let text, text.utf8.count <= 4096, !text.contains("\t") else { return nil }
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.count <= 256, !value.contains(where: \.isNewline) else { return nil }
        return value
    }

    @MainActor
    static func read(pid: pid_t, board: NSPasteboard = .general, canCopy: () -> Bool) async -> String? {
        // Some web editors check physical modifiers in addition to event flags.
        // Don't let the shortcut's Option key turn Copy into another command.
        for _ in 0..<50 {
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return nil }
            if !NSEvent.modifierFlags.contains(.option) { break }
            try? await Task.sleep(for: .milliseconds(20))
        }
        guard !NSEvent.modifierFlags.contains(.option) else { return nil }
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_C), keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_C), keyDown: false)
        else { return nil }

        return await readFreshText(from: board, canCopy: canCopy, isFrontmost: {
            NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
        }) {
            down.flags = .maskCommand
            up.flags = .maskCommand
            down.postToPid(pid)
            up.postToPid(pid)
        }
    }

    @MainActor
    static func readFreshText(
        from board: NSPasteboard, canCopy: () -> Bool = { true }, isFrontmost: () -> Bool, copy: () -> Void
    ) async -> String? {
        // Preserve every representation, including rich text. Don't clear the
        // board before Copy: a disabled Copy should leave it untouched.
        let previous = board.changeCount
        var saved: [NSPasteboardItem] = []
        let items = board.pasteboardItems ?? []
        if items.isEmpty, board.types?.isEmpty == false { return nil }
        for item in items {
            let clone = NSPasteboardItem()
            for type in item.types {
                guard let data = item.data(forType: type), clone.setData(data, forType: type) else { return nil }
            }
            saved.append(clone)
        }
        guard canCopy(), board.changeCount == previous, isFrontmost() else { return nil }
        copy()

        for _ in 0..<40 {
            try? await Task.sleep(for: .milliseconds(20))
            guard isFrontmost() else { return nil }
            let copied = board.changeCount
            guard copied != previous else { continue }
            // A sheet may clear the board before publishing its formats.
            guard board.types?.isEmpty == false else { continue }
            try? await Task.sleep(for: .milliseconds(40))
            guard isFrontmost(), board.changeCount == copied else { return nil }
            let text = board.string(forType: .string)
            guard board.changeCount == copied else { return nil }
            board.clearContents()
            if !saved.isEmpty { board.writeObjects(saved) }
            return singleLine(text)
        }
        return nil
    }
}
