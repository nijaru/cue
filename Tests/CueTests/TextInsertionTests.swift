import ApplicationServices
import Testing
@testable import Cue

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct TextInsertionTests {
    @MainActor
    private final class Fixture {
        var version = 1
        var copies: [String] = []
        var writes: [String] = []
        var pastes: [String] = []
        var field: String? = "editor"
        var selection: CFRange?
        var secure = false
        var result = TextInsertion.Write.unsupported

        var insertion: TextInsertion {
            TextInsertion(clipboard: .init(generation: { self.version }, copy: { text, version in
                guard self.version == version else { return nil }
                self.version += 1
                self.copies.append(text)
                return self.version
            }), inspect: {
                let editor = self.field.map { name in
                    TextInsertion.Editor(pid: 22, identity: name, replaceSelection: { text in
                        self.writes.append(text)
                        return self.result
                    }, paste: { version in
                        #expect(self.version == version)
                        self.pastes.append(self.copies.last ?? "")
                        return .inserted
                    }, selection: self.selection)
                }
                return TextInsertion.Focus(editor: editor, secure: self.secure)
            })
        }
    }

    @Test func consecutivePastesJoinOnlyUninterruptedTakes() {
        let f = Fixture()
        let insertion = f.insertion
        let live = LiveDictation(insertion: insertion)
        let monitor = ShortcutMonitor(dictation: live, runLoop: nil)
        func send(_ text: String) {
            #expect(insertion.insert(text, into: insertion.target()) == nil)
        }
        send("One.")
        send("Two?")
        send("Three")
        send(", four.")
        monitor.receive(.keyDown, code: 36, flags: [], at: 1) // Return
        send("New prompt")
        monitor.receive(.leftMouseDown, code: 0, flags: [], at: 2)
        send("Clicked")
        f.version += 1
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
        }
        #expect(f.pastes == parts)
    }

    @Test func directContinuationChecksUTF16CaretAndSelection() {
        let f = Fixture()
        f.result = .inserted
        let insertion = f.insertion
        func send(_ text: String, at offset: Int, length: Int = 0) {
            f.selection = CFRange(location: offset, length: length)
            #expect(insertion.insert(text, into: insertion.target()) == nil)
        }
        send("😀", at: 0)
        send("Next.", at: 2)
        send("Moved", at: 0)
        send("Replace", at: 5, length: 2)
        send("Again", at: 12)
        #expect(f.writes == ["😀", " Next.", "Moved", "Replace", " Again"])
    }

    @Test func copyOnlyAndUncertainDeliveryBreakContinuation() {
        let f = Fixture()
        let insertion = f.insertion
        _ = insertion.insert("First", into: insertion.target())
        #expect(insertion.insert("Manual", into: insertion.target(automatic: false)) == nil)
        f.result = .uncertain
        _ = insertion.insert("Check", into: insertion.target())
        f.result = .unsupported
        _ = insertion.insert("Next", into: insertion.target())
        #expect(f.copies == ["First", "Manual", "Check", "Next"])
    }

    @Test func changedSelectionNeverReplacesNewlySelectedText() {
        let f = Fixture()
        let insertion = f.insertion
        f.selection = CFRange(location: 4, length: 0)
        let target = insertion.target()
        f.selection = CFRange(location: 4, length: 8)
        #expect(insertion.insert("hello", into: target) == "Focus changed. Copied to clipboard.")
        #expect(f.writes.isEmpty && f.pastes.isEmpty)
        #expect(f.copies == ["hello"])
    }

    @Test func directWriteLeavesClipboardAlone() {
        let f = Fixture()
        f.result = .inserted
        #expect(f.insertion.insert("hello", into: f.insertion.target()) == nil)
        #expect(f.writes == ["hello"])
        #expect(f.copies.isEmpty && f.pastes.isEmpty)
    }

    @Test func localizedPasteRequiresOneExactMenuMatch() {
        #expect(TextInsertion.pasteIndex(menu: "Édition", items: [nil, "Coller", "Coller et adapter le style"]) == 1)
        #expect(TextInsertion.pasteIndex(menu: "編集", items: ["ペースト"]) == 0)
        #expect(TextInsertion.pasteIndex(menu: "Edit", items: ["Paste", "Paste"]) == nil)
        #expect(TextInsertion.pasteIndex(menu: "Edit", items: ["Paste and Run"]) == nil)
        #expect(TextInsertion.pasteIndex(menu: "Tools", items: ["Paste"]) == nil)
    }

    @Test func unsupportedDirectWriteUsesPasteOnce() {
        let f = Fixture()
        #expect(f.insertion.insert("hello", into: f.insertion.target()) == nil)
        #expect(f.copies == ["hello"])
        #expect(f.pastes == ["hello"])
    }

    @Test func clipboardChangeDuringPasteLookupDoesNotClaimTheTranscriptWasCopied() {
        let f = Fixture()
        let insertion = TextInsertion(clipboard: .init(generation: { f.version }, copy: { _, _ in
            f.version += 1
            return f.version
        })) {
            TextInsertion.Editor(pid: 22, identity: "terminal", replaceSelection: { _ in .unsupported },
                                 paste: { _ in
                                     f.version += 1
                                     return .unsupported
                                 })
        }
        #expect(insertion.insert("hello", into: insertion.target()) == "Clipboard changed. Choose Copy Last in Cue.")
    }

    @Test func copyOnlyAndLostFocusNeverPaste() {
        let f = Fixture()
        let original = f.insertion.target()
        f.field = "other"
        #expect(f.insertion.insert("moved", into: original) == "Focus changed. Copied to clipboard.")
        _ = f.insertion.insert("manual", into: f.insertion.target(automatic: false))
        f.field = nil
        _ = f.insertion.insert("missing", into: f.insertion.target())
        #expect(f.copies == ["moved", "manual", "missing"])
        #expect(f.pastes.isEmpty && f.writes.isEmpty)
    }

    @Test func newerCopyAndSecureFieldsBlockFallback() {
        let f = Fixture()
        let original = f.insertion.target()
        f.version += 1
        #expect(f.insertion.insert("stale", into: original) == "Clipboard changed. Choose Copy Last in Cue.")
        let ordinary = f.insertion.target()
        f.secure = true
        _ = f.insertion.insert("secure", into: ordinary)
        let secret = f.insertion.target()
        f.secure = false
        _ = f.insertion.insert("secret", into: secret)
        #expect(f.copies.isEmpty && f.pastes.isEmpty)
    }

    @Test func rejectedFocusAndMultilineInputAreCopyOnly() {
        let f = Fixture()
        f.result = .rejected
        _ = f.insertion.insert("first", into: f.insertion.target())
        f.result = .inserted
        _ = f.insertion.insert("second\nline", into: f.insertion.target())
        #expect(f.writes == ["first"])
        #expect(f.pastes.isEmpty)
        #expect(f.copies == ["first", "second\nline"])
    }

    @Test func uncertainWriteCopiesWithoutSecondEdit() {
        let f = Fixture()
        f.result = .uncertain
        #expect(f.insertion.insert("hello", into: f.insertion.target()) != nil)
        #expect(f.copies == ["hello"] && f.writes == ["hello"])
        #expect(f.pastes.isEmpty)
    }

    @Test func braveAndUnknownSelectionsAvoidDirectWrites() {
        #expect(TextInsertion.usePaste(bundle: "com.brave.Browser", hasSelectionRange: true) { nil })
        #expect(TextInsertion.usePaste(bundle: nil, hasSelectionRange: false) { nil })
        #expect(!TextInsertion.usePaste(bundle: "com.apple.Notes", hasSelectionRange: true) { kAXWindowRole })
    }

    @Test func webContentUsesPasteRegardlessOfHostApplication() {
        var roles = [kAXGroupRole, kAXScrollAreaRole, "AXWebArea", kAXWindowRole].makeIterator()
        #expect(TextInsertion.usePaste(bundle: nil, hasSelectionRange: true) { roles.next() })
        var visits = 0
        #expect(!TextInsertion.usePaste(bundle: nil, hasSelectionRange: true) {
            visits += 1
            return kAXGroupRole
        })
        #expect(visits == 24)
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

    @Test func missingOrChangedTargetNeverReceivesText() {
        func editor(_ pid: pid_t, _ name: String) -> TextInsertion.Editor {
            TextInsertion.Editor(pid: pid, identity: name) { _ in
                Issue.record("Edited an unverified destination")
                return .inserted
            }
        }
        let original = TextInsertion { editor(1, "first") }.target()
        for current in [nil, editor(2, "first"), editor(1, "second")] {
            let insertion = TextInsertion { current }
            #expect(insertion.insert("hello", into: original) != nil)
            #expect(insertion.insert("hello", into: insertion.target(automatic: false)) != nil)
        }
    }

    @Test func ambiguousWriteIsNotRetried() {
        var writes: [String] = []
        let insertion = TextInsertion {
            TextInsertion.Editor(pid: 1, identity: "first") { text in
                writes.append(text)
                return .uncertain
            }
        }
        #expect(insertion.insert("hello", into: insertion.target()) != nil)
        #expect(writes == ["hello"])
    }

    @Test func changedFocusRetainsTextForExplicitPaste() async {
        @MainActor final class Focus { var name = "first" }
        let focused = Focus()
        var writes: [String] = []
        let insertion = TextInsertion {
            let name = focused.name
            return TextInsertion.Editor(pid: 1, identity: name) { text in
                writes.append("\(name): \(text)")
                return .inserted
            }
        }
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
        focused.name = "second"
        live.send(.toggle)
        await live.work?.value
        #expect(writes.isEmpty)
        #expect(live.last == "hello")
        #expect(live.message != nil)
        live.pasteLast()
        #expect(writes == ["second: hello"])
        #expect(live.message == nil)
    }
}
