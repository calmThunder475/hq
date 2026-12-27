import Foundation
import HQModel
import Testing

/// Owner change 13: whose call each thing is.
@Suite("Who decides what")
struct DecisionRightsTests {
    @Test func nothingMovesWhatIsAlwaysTheOwners() throws {
        var rights = DecisionRights()
        for topic in DecisionTopic.allCases { rights.hand(topic, toCEO: true) }
        for topic in DecisionTopic.all(.always) { #expect(!rights.ceoDecides(topic), "\(topic)") }
        for topic in DecisionTopic.all(.important) { #expect(rights.ceoDecides(topic), "\(topic)") }
        let forged = #"{"handedOver": ["money", "main-branch", "web", "nonsense"]}"#
        let read = try JSONDecoder().decode(DecisionRights.self, from: Data(forged.utf8))
        #expect(read.handedOver == [.web] && read.usageThreshold == DecisionRights.firstThreshold)
        #expect(try JSONDecoder().decode(DecisionRights.self, from: JSONEncoder().encode(rights)) == rights)
    }

    @Test func byDefaultTheImportantOnesAreTheOwnersAndTheRestTheCEOs() {
        let rights = DecisionRights()
        for topic in DecisionTopic.allCases { #expect(rights.ceoDecides(topic) == (topic.group == .ceo), "\(topic)") }
    }

    @Test func askMeNextTimeHoldsForQuestionsLikeItAndForWholeTopics() {
        var rights = DecisionRights()
        let rule = DecisionRights.AskMe(topic: .question, about: "Which colour should the landing page header have?")
        rights.ask(rule)
        #expect(!rights.ceoDecides(.question, about: "Should the header on the landing page be another colour?"))
        #expect(rights.ceoDecides(.question, about: "Should the parser use the existing helper?"))
        rights.ask(.init(topic: .replan, about: "anything"))
        #expect(!rights.ceoDecides(.replan) && rights.askMe.last?.about == nil)
        rights.stopAsking(rule)
        #expect(rights.ceoDecides(.question, about: "Which colour should the landing page header have?"))
        rights.hand(.web, toCEO: true)
        rights.ask(.init(topic: .web))
        #expect(!rights.ceoDecides(.web), "asking to be asked takes an important topic back")
    }

    static let owners: [(String, DecisionTopic)] = [
        ("Should I buy the pro plan of the font service?", .money), ("Sign up for the paid API?", .money),
        ("Shall I push this to GitHub?", .leavingOffice), ("Should I email the customers about it?", .leavingOffice),
        ("Deploy the page now?", .leavingOffice), ("Open a pull request?", .leavingOffice),
        ("Can I merge this into main?", .mainBranch), ("Delete the old branch and its history?", .irreversible),
        ("Is it fine to force-push?", .irreversible), ("Where is the API key?", .permissions),
        ("May I read files outside the workspace?", .outsideWorkspace),
        ("Install ripgrep with brew install?", .outsideWorkspace),
        ("The photo's licence is unclear. Use it?", .licences), ("May I change the handbook?", .rules),
    ]

    @Test(arguments: owners) func theOwnersTopicsAreFound(_ text: String, _ topic: DecisionTopic) {
        #expect(OwnerTopics.find(in: text) == topic)
    }

    @Test(arguments: [
        "Should the greeting use the existing Strings helper?", "One page or two for the comparison?",
        "Which of the three apps comes first?", "Should the price table show monthly prices?",
        "SQLite or a JSON file for the greetings?", "Keep the headline short, or explain more?",
    ]) func routineQuestionsAreNot(_ text: String) {
        #expect(OwnerTopics.find(in: text) == nil)
    }

    @Test func anInstructionThatForbidsSomethingIsNotAWishForIt() {
        #expect(OwnerTopics.find(inInstructions: "Write the page. Don't deploy it; never push to GitHub.") == nil)
        #expect(OwnerTopics.find(inInstructions: "Write the page. Then deploy it.") == .leavingOffice)
    }
}
