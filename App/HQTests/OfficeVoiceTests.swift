import Foundation
import HQBuilding
import SwiftUI
import Testing

@testable import HQ

@Suite("What the office says aloud")
@MainActor
struct OfficeVoiceTests {
    private static let names = ["dev": "Dev", "ada": "Ada"]

    private func doing(_ marks: [String: Doing.Mark?]) -> [String: Doing] {
        marks.mapValues { mark in
            var doing = Doing(.desk, .type)
            doing.mark = mark
            return doing
        }
    }

    @Test func onlyWaitingStuckAndDoneAndEachOnce() {
        var voice = OfficeVoice()
        func say(_ marks: [String: Doing.Mark?], _ done: [OfficeScene.Finish] = []) -> [String] {
            voice.news(doing(marks), done) { Self.names[$0] ?? $0 }
        }
        #expect(say(["dev": .waiting, "ada": nil]).isEmpty, "opening HQ reads nothing out")
        #expect(say(["dev": .waiting, "ada": nil]).isEmpty)
        #expect(say(["dev": .stuck, "ada": .waiting]) == ["Ada waits for you", "Dev is stuck"])
        #expect(say(["dev": .asleep, "ada": .unknown]).isEmpty)
        let done = OfficeScene.Finish(worker: "ada", date: Date(timeIntervalSince1970: 5), seconds: 60)
        #expect(say(["dev": nil, "ada": nil], [done]) == ["Ada is done"])
        #expect(say(["dev": nil, "ada": nil], [done]).isEmpty)
    }
}
