import ApplicationServices
import Testing
@testable import Cue

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct TextInsertionTests {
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
                return true
            }
        }
        let original = editor(1, "first")
        for current in [nil, editor(2, "first"), editor(1, "second")] {
            let insertion = TextInsertion { current }
            #expect(insertion.insert("hello", into: original) != nil)
            #expect(insertion.insert("hello", into: nil) != nil)
        }
    }

    @Test func ambiguousWriteIsNotRetried() {
        var writes: [String] = []
        let insertion = TextInsertion {
            TextInsertion.Editor(pid: 1, identity: "first") { text in
                writes.append(text)
                return false
            }
        }
        #expect(insertion.insert("hello", into: insertion.focused()) != nil)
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
                return true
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
