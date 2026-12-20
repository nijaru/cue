import Testing
@testable import Cue

private func actions(_ events: [(Shortcut.Input, Double)], mode: Activation = .tap,
                     double: Bool = true) -> [Shortcut.Action] {
    var shortcut = Shortcut(activation: mode, doubleTap: double)
    return events.compactMap { shortcut.receive($0.0, at: $0.1) }
}

@Test func handsFree() {
    let start: [(Shortcut.Input, Double)] = [(.down, 0), (.up, 0.1), (.down, 0.2), (.up, 0.3)]
    #expect(actions(start + [(.down, 1), (.chord, 1.1), (.up, 1.2), (.down, 2), (.up, 2.1)]) == [.start, .stop])
    #expect(actions(start + [(.down, 1), (.cancel, 1.1), (.up, 1.2)]) == [.start, .discard])
    #expect(actions(start, double: false) == [.start, .stop])
    #expect(actions(start, mode: .hold).isEmpty)
    #expect(actions(start, mode: .both) == [.start])
}

@Test func invalidSequences() {
    for interruption: Shortcut.Input in [.chord, .cancel, .down, .up] {
        #expect(actions([(.down, 0), (.up, 0.1), (interruption, 0.15), (.down, 0.2), (.up, 0.3)]).isEmpty)
    }
    #expect(actions([(.down, 0), (.up, 0.1), (.down, 1), (.up, 1.1)]).isEmpty)
    #expect(actions([(.down, 0), (.tick, 1), (.up, 2)], double: false).isEmpty)
    #expect(actions([(.down, 0), (.chord, 0.1), (.tick, 1), (.up, 2)], mode: .both, double: false).isEmpty)
}

@Test func holdOnlyFiresOnce() {
    for mode: Activation in [.hold, .both] {
        let press: [(Shortcut.Input, Double)] = [(.down, 0), (.tick, 0.24), (.tick, 0.25), (.tick, 1)]
        #expect(actions(press + [(.up, 2)], mode: mode) == [.start, .stop])
        for interruption: Shortcut.Input in [.cancel, .chord, .down] {
            #expect(actions(press + [(interruption, 2), (.up, 3)], mode: mode) == [.start, .discard])
        }
    }
}
