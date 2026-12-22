import AppKit
import ApplicationServices
import Carbon.HIToolbox
import Testing
@testable import Cue

/// Tests exercise real promised-data callbacks without using the user's clipboard or posting events.
@MainActor
private final class TestBoard {
    let board = NSPasteboard.withUniqueName()
    isolated deinit { board.releaseGlobally() }
}

extension TextInsertion {
    static func testing(_ receive: @escaping @MainActor (String) -> Void = { _ in }) -> TextInsertion {
        let test = TestBoard()
        return TextInsertion(clipboard: PasteClipboard(test.board), inspect: {
            Focus(editor: Editor(pid: 1, identity: "editor"))
        }, post: { _ in
            guard let text = test.board.string(forType: .string) else { return false }
            receive(text)
            return true
        })
    }
}

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct TextInsertionTests {
    @MainActor
    private final class Fixture {
        private let test = TestBoard()
        var board: NSPasteboard { test.board }
        lazy var clipboard = PasteClipboard(board)
        var pastes: [String] = []
        var field: String? = "editor"
        var selection: CFRange?
        var secure = false
        var reads = true
        var posted = true
        var attempts = 0
        var checks = 0
        var beforeCheck: ((Int) -> Void)?
        lazy var insertion = TextInsertion(clipboard: clipboard, inspect: { [unowned self] in
            checks += 1
            beforeCheck?(checks)
            let editor = field.map { TextInsertion.Editor(pid: 22, identity: $0, selection: selection) }
            return TextInsertion.Focus(editor: editor, secure: secure)
        }, post: { [unowned self] pid in
            #expect(pid == 22)
            attempts += 1
            if posted, reads, let text = board.string(forType: .string) { pastes.append(text) }
            return posted
        })

        func copy(_ text: String) {
            board.clearContents()
            #expect(board.setString(text, forType: .string))
        }
    }

    @Test func consecutivePastesJoinOnlyUninterruptedTakes() {
        let f = Fixture()
        let insertion = f.insertion
        let live = LiveDictation(insertion: insertion)
        let monitor = ShortcutMonitor(dictation: live, runLoop: nil)
        func send(_ text: String) {
            #expect(insertion.insert(text, into: insertion.target()) == nil)
            insertion.finish()
        }
        send("One.")
        send("Two?")
        send("Three")
        send(", four.")
        monitor.receive(.keyDown, code: 36, flags: [], at: 1) // Return
        send("New prompt")
        monitor.receive(.leftMouseDown, code: 0, flags: [], at: 2)
        send("Clicked")
        f.copy("other")
        send("Copied")
        f.field = "other"
        send("Moved")
        #expect(f.pastes == ["One.", " Two?", " Three", ", four.", "New prompt", "Clicked", "Copied", "Moved"])
    }

    @Test func consecutiveChineseAndJapaneseTakesDoNotGainSpaces() {
        let f = Fixture()
        let insertion = f.insertion
        let parts = ["检查", "日志", "。", "こんにちは", "世界"]
        for part in parts {
            #expect(insertion.insert(part, into: insertion.target()) == nil)
            insertion.finish()
        }
        #expect(f.pastes == parts)
    }

    @Test func pasteContinuationChecksUTF16CaretAndSelection() {
        let f = Fixture()
        let insertion = f.insertion
        func send(_ text: String, at offset: Int, length: Int = 0) {
            f.selection = CFRange(location: offset, length: length)
            #expect(insertion.insert(text, into: insertion.target()) == nil)
            insertion.finish()
        }
        send("😀", at: 0)
        send("Next.", at: 2)
        send("Moved", at: 0)
        send("Replace", at: 5, length: 2)
        send("Again", at: 12)
        #expect(f.pastes == ["😀", " Next.", "Moved", "Replace", " Again"])
    }

    @Test func restoresAllItemsAndFormatsWithoutBreakingNextTake() throws {
        let f = Fixture()
        let first = NSPasteboardItem(), second = NSPasteboardItem()
        let type = NSPasteboard.PasteboardType("org.example.bytes")
        first.setString("old", forType: .string)
        first.setData(Data([1, 2, 3]), forType: type)
        second.setString("another", forType: .string)
        f.board.clearContents()
        try #require(f.board.writeObjects([first, second]))
        let insertion = f.insertion
        #expect(insertion.insert("One", into: insertion.target()) == nil)
        let next = insertion.target()
        insertion.finish()
        let items = try #require(f.board.pasteboardItems)
        try #require(items.count == 2)
        #expect(items[0].string(forType: .string) == "old")
        #expect(items[0].data(forType: type) == Data([1, 2, 3]))
        #expect(items[1].string(forType: .string) == "another")
        #expect(insertion.insert("Two", into: next) == nil)
        #expect(f.pastes == ["One", " Two"])
    }

    @Test func unreadPasteSurvivesAsPlainTextWithoutRetry() {
        let f = Fixture()
        f.copy("old")
        f.reads = false
        let insertion = f.insertion
        #expect(insertion.insert("One", into: insertion.target()) == nil)
        #expect(insertion.insert("Two", into: insertion.target()) != nil)
        insertion.finish()
        #expect(f.board.string(forType: .string) == "One")
        #expect(f.attempts == 1)
        f.reads = true
        #expect(insertion.insert("Three", into: insertion.target()) == nil)
        #expect(f.pastes == ["Three"])
    }

    @Test func timerRestoresReadPasteAndReportsOnlyUnreadPaste() async throws {
        let f = Fixture()
        let insertion = f.insertion
        f.copy("before")
        #expect(insertion.insert("read", into: insertion.target()) { Issue.record("False timeout") } == nil)
        #expect(insertion.insert("too soon", into: insertion.target()) != nil)
        let owner = f.board.changeCount
        let deadline = ContinuousClock.now + .seconds(5)
        while f.board.changeCount == owner, .now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        try #require(f.board.changeCount != owner, "Clipboard was not restored")
        #expect(f.board.string(forType: .string) == "before")
        f.reads = false
        var unread = false
        try #require(insertion.insert("missed", into: insertion.target()) { unread = true } == nil)
        let unreadDeadline = ContinuousClock.now + .seconds(5)
        while !unread, .now < unreadDeadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        try #require(unread, "Unread paste was not reported")
        #expect(f.board.string(forType: .string) == "missed")
        #expect(f.attempts == 2)
    }

    @Test func pasteRestoresLatestCopyUnlessReplacedAfterPosting() {
        let f = Fixture()
        let insertion = f.insertion
        let target = insertion.target()
        f.copy("newer")
        #expect(insertion.insert("One", into: target) == nil)
        #expect(f.pastes == ["One"])
        insertion.finish()
        #expect(f.board.string(forType: .string) == "newer")
        #expect(insertion.insert("Two", into: insertion.target()) == nil)
        f.copy("newest")
        insertion.finish()
        #expect(f.board.string(forType: .string) == "newest")
    }

    @Test func noPostRestoresEvenWithoutRead() {
        let f = Fixture()
        f.copy("old")
        f.posted = false
        #expect(f.insertion.insert("One", into: f.insertion.target()) != nil)
        #expect(f.board.string(forType: .string) == "old")
        #expect(f.attempts == 1)
    }

    @Test func lastMomentFocusChangeAbortsWithoutExposingText() {
        let f = Fixture()
        f.copy("old")
        f.beforeCheck = { [weak f] count in if count == 3 { f?.secure = true } }
        #expect(f.insertion.insert("One", into: f.insertion.target()) != nil)
        #expect(f.board.string(forType: .string) == "old")
        #expect(f.attempts == 0)
    }

    @Test func copyOnlyControlsAndChangedSelectionNeverPost() {
        let f = Fixture()
        let insertion = f.insertion
        #expect(insertion.insert("manual", into: insertion.target(automatic: false)) == nil)
        #expect(f.board.string(forType: .string) == "manual")
        #expect(insertion.insert("one\ntwo", into: insertion.target()) != nil)
        #expect(f.board.string(forType: .string) == "one\ntwo")
        f.selection = CFRange(location: 4, length: 0)
        let target = insertion.target()
        f.selection = CFRange(location: 4, length: 8)
        #expect(insertion.insert("hello", into: target) == "Focus changed. Copied to clipboard.")
        #expect(f.board.string(forType: .string) == "hello")
        #expect(f.attempts == 0)
    }

    @Test func concealedClipboardIsNeverRepublished() throws {
        let f = Fixture()
        let item = NSPasteboardItem()
        item.setString("private", forType: .string)
        item.setData(Data(), forType: .init("org.nspasteboard.ConcealedType"))
        f.board.clearContents()
        try #require(f.board.writeObjects([item]))
        let generation = f.board.changeCount
        #expect(f.insertion.insert("hello", into: f.insertion.target()) != nil)
        #expect(f.board.changeCount == generation)
        #expect(f.attempts == 0)
    }

    @Test func secureAtEitherEndBlocksCopyAndPaste() {
        let f = Fixture()
        f.copy("old")
        let ordinary = f.insertion.target()
        f.secure = true
        #expect(f.insertion.insert("sensitive", into: ordinary) != nil)
        let secret = f.insertion.target()
        f.secure = false
        #expect(f.insertion.insert("secret", into: secret) != nil)
        #expect(f.board.string(forType: .string) == "old")
        #expect(f.attempts == 0)
    }

    @Test func shortcutIsOneTaggedCommandVWithoutReturn() throws {
        let key = try #require(PasteShortcut.keyCode())
        let events = try #require(PasteShortcut.events(for: key))
        #expect(events.map { Int($0.getIntegerValueField(.keyboardEventKeycode)) } == [kVK_Command, Int(key), Int(key), kVK_Command])
        #expect(events.map(\.flags) == [.maskCommand, .maskCommand, .maskCommand, []])
        #expect(events.allSatisfy { $0.getIntegerValueField(.eventSourceUserData) == PasteShortcut.tag })
    }

    @Test func terminalFallbackIsNarrowAndNeverSubmits() {
        #expect(TextInsertion.terminalSurface(bundle: "com.superlogical.rex", role: kAXGroupRole))
        #expect(!TextInsertion.terminalSurface(bundle: "com.apple.finder", role: kAXGroupRole))
        #expect(!TextInsertion.terminalSurface(bundle: "com.apple.Terminal", role: kAXButtonRole))
        #expect(TextInsertion.safeForTerminal("please review this"))
        for separator in ["\n", "\r", "\t", "\u{1b}", "\u{2028}"] {
            #expect(!TextInsertion.safeForTerminal("first" + separator + "second"))
        }
    }

    @Test func secureAndNonEditorRolesAreExcluded() {
        #expect(TextInsertion.supports(role: kAXTextAreaRole, subrole: nil, secureInput: false))
        #expect(!TextInsertion.supports(role: kAXTextFieldRole, subrole: kAXSecureTextFieldSubrole, secureInput: false))
        #expect(!TextInsertion.supports(role: kAXTextFieldRole, subrole: nil, secureInput: true))
        #expect(!TextInsertion.supports(role: kAXButtonRole, subrole: nil, secureInput: false))
    }

    @Test func changedFocusRetainsTextForExplicitPaste() async {
        let f = Fixture()
        let insertion = f.insertion
        let started = AsyncStream<Void>.makeStream()
        let live = LiveDictation(insertion: insertion, record: { take in
            await take.ready()
            started.continuation.yield()
            for try await _ in take.end.stream {}
            return [0.2]
        }, recognize: { _ in "hello" })
        live.send(.toggle)
        var events = started.stream.makeAsyncIterator()
        _ = await events.next()
        f.copy("during dictation")
        f.field = "second"
        live.send(.toggle)
        await live.work?.value
        #expect(f.pastes.isEmpty)
        #expect(live.last == "hello")
        #expect(f.board.string(forType: .string) == "hello")
        #expect(live.message != nil)
        live.pasteLast()
        #expect(f.pastes == ["hello"])
        #expect(live.message == nil)
    }
}
