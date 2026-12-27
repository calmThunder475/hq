import Foundation
import HQCompany
import HQModel
import HQStore
import HQTestSupport
import Testing

@testable import HQOrchestrator
@testable import HQRuntime

/// Three projects at once on a clock that moves by hand: HR hires up to the limits, and everyone extra leaves again.
@Suite("Workload, end to end")
struct WorkloadTests {
    let clock = TestClock()
    let company: Company
    let store: HQStore

    init() throws {
        store = try HQStore.open(paths: try HQPaths.temporary(label: "hq-workload"), clock: clock)
        company = Company(store: store)
        try company.seed([
            (role: "backend-developer", name: "Backend developer"), (role: "content-writer", name: "Content writer"),
        ])
    }

    @Test func threeProjectsHireCopiesAndGoBackToOnePerRole() async throws {
        let slots = WorkSlots(cap: 3, clock: clock, staff: try company.byRole())
        let check = WorkloadCheck(company: company, slots: slots, opened: clock.now(), farewell: { _ in true })
        for project in ["a", "b", "c"] {
            await slots.ask(
                (0..<4).map {
                    .init(goal: project, task: "t\($0)", role: "backend-developer", project: project, order: 3)
                })
        }
        var most = 0
        var served: Set<String> = []
        // Each task takes 24 minutes; HR looks every 3.
        for _ in 0..<80 {
            clock.advance(by: .seconds(180))
            for seat in await slots.queue().seated where clock.now().timeIntervalSince(seat.since) >= 24 * 60 {
                served.insert("\(seat.goal)/\(seat.task)")
                await slots.give(back: seat)
            }
            try await check.run()
            let queue = await slots.queue()
            #expect(queue.seated.count <= 3 && queue.cap == 3)
            #expect(Set(queue.seated.compactMap(\.employee)).count == queue.seated.count, "one task per person")
            most = max(most, try company.staff().filter { $0.role == "backend-developer" }.count)
        }
        #expect(served.count == 12)
        #expect(most == 3, "up to the limit per role")
        #expect(try company.staff().map(\.id) == ["backend-developer", "content-writer"], "back to one per role")
        #expect(try company.history().map(\.kind) == [.released, .released, .hired, .hired])
    }

    @Test func aCopyThatCannotSayGoodbyeStays() async throws {
        let copy = try company.hire("content-writer", why: "")
        let slots = WorkSlots(cap: 3, clock: clock, staff: try company.byRole())
        let busy = WorkloadCheck(company: company, slots: slots, opened: clock.now(), farewell: { _ in false })
        clock.advance(by: .seconds(31 * 60))
        #expect(try await busy.run().isEmpty)
        #expect(try company.staff().contains(copy))
        let free = WorkloadCheck(company: company, slots: slots, opened: busy.opened, farewell: { _ in true })
        #expect(try await free.run() == [.release(id: copy.id)])
    }

    @Test func theOfficeShowsACopyAndTheCapCard() async throws {
        let repo = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let rig = try OfficeRig(staff: repo)
        let office = rig.office
        let copy = try await office.hire("intern")
        #expect(try await office.building().workers["intern_2"]?.temporary == true)
        #expect(try await office.building().workers.count == 33)
        try await office.release(copy.id)
        #expect(try await office.building().workers.count == 32)
        await #expect(throws: StaffError.lastPermanent("Intern")) { try await office.release("intern") }

        let now = office.store.now()
        let since = now.addingTimeInterval(-3600)
        try office.company.tellAboutCap(
            WorkQueue(
                waiting: [
                    .init(goal: "g", task: "t", role: "intern", project: "p", since: since, onlyForSlot: true)
                ],
                seated: (1...3).map {
                    Seat(id: $0, goal: "g", task: "s\($0)", role: "ceo", project: "p", employee: nil, since: since)
                }))
        let card = try #require(try await office.questions().first)
        #expect(card.about == "The office" && card.options == ["Keep 3", "Remind me later"])
        #expect(try await office.scene().parcels.map(\.worker) == ["chief_of_staff"])
        try await office.answer(question: card.id, "Keep 3")
        #expect(try await office.questions().isEmpty)
        #expect(await office.orchestrator.slots.queue().cap == 3)
        await rig.tearDown()
    }
}
