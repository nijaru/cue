import Foundation
import Testing
@testable import Cue

struct UpdateCheckTests {
    private func release(_ tag: String, asset: String = "Cue-0.0.10-macos-arm64.zip") -> Data {
        Data(#"{"tag_name":"\#(tag)","assets":[{"name":"\#(asset)"}]}"#.utf8)
    }

    @Test func comparesNumericVersionsWithoutOfferingDowngrades() throws {
        let data = release("v0.0.10")
        #expect(try UpdateCheck.result(installed: "0.0.9", status: 200, data: data) == .available("0.0.10"))
        for installed in ["0.0.10", "0.1.0", "1.0.0"] {
            #expect(try UpdateCheck.result(installed: installed, status: 200, data: data) == .current)
        }
    }

    @Test func distinguishesUnpublishedFromRequestFailure() throws {
        #expect(try UpdateCheck.result(installed: "0.0.1", status: 404, data: Data()) == .unpublished)
        #expect(throws: URLError.self) {
            try UpdateCheck.result(installed: "0.0.1", status: 403, data: Data())
        }
    }

    @Test func requiresStableTagAndMatchingMacArchive() {
        for tag in ["v0.0.10-beta", "v0.0.10/other", "v0.0.11", "v0.0", "nightly"] {
            #expect(throws: URLError.self) {
                try UpdateCheck.result(installed: "0.0.1", status: 200, data: release(tag))
            }
        }
    }
}
