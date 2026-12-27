import Foundation

/// What is really going on, read from the engine's records and its live runs. The office draws this and nothing else.
public struct OfficeScene: Hashable, Sendable {
    /// What a run is doing, from its last event.
    public enum Activity: String, Sendable, Codable, CaseIterable { case reading, typing, thinking }

    /// A task of a goal under way.
    public struct Job: Hashable, Sendable {
        public enum State: String, Sendable, CaseIterable {
            case planned, working, waiting, stuck, asleep, paused, unknown
        }
        public var goal: String
        public var task: String
        public var title: String
        public var worker: String
        public var state: State
        public var since: Date

        public init(goal: String, task: String, title: String, worker: String, state: State, since: Date) {
            self.goal = goal
            self.task = task
            self.title = title
            self.worker = worker
            self.state = state
            self.since = since
        }
    }

    /// One agent process that is alive now.
    public struct Run: Hashable, Sendable, Identifiable {
        public enum Status: String, Sendable, CaseIterable { case running, waiting, failed }
        public var id: String
        public var goal: String
        public var task: String
        public var worker: String
        public var activity: Activity
        /// When it last sent something.
        public var heard: Date
        /// A tool that is running may be silent for as long as it takes.
        public var toolRunning: Bool
        public var status: Status
        /// The demo's runs are recorded: they move the figures, but light nothing in the server room.
        public var recorded: Bool

        public init(
            id: String, goal: String, task: String, worker: String, activity: Activity, heard: Date,
            toolRunning: Bool = false, status: Status = .running, recorded: Bool = false
        ) {
            self.id = id
            self.goal = goal
            self.task = task
            self.worker = worker
            self.activity = activity
            self.heard = heard
            self.toolRunning = toolRunning
            self.status = status
            self.recorded = recorded
        }
    }

    /// Something that waits for the owner: a parcel in the outbox, a line in the Inbox, one in the menu bar's count.
    public struct Parcel: Hashable, Sendable, Identifiable {
        public enum Kind: String, Sendable, CaseIterable { case heldCall, question, plan, report }
        public var id: String
        public var kind: Kind
        public var goal: String
        public var task: String?
        public var worker: String
        public var title: String

        public init(id: String, kind: Kind, goal: String, task: String? = nil, worker: String, title: String) {
            self.id = id
            self.kind = kind
            self.goal = goal
            self.task = task
            self.worker = worker
            self.title = title
        }
    }

    /// A goal whose work was merged: one framed card on the wall.
    public struct Shipped: Hashable, Sendable, Identifiable {
        public var id: String
        public var title: String
        public var date: Date
        public var workers: [String]

        public init(id: String, title: String, date: Date, workers: [String]) {
            self.id = id
            self.title = title
            self.date = date
            self.workers = workers
        }
    }

    public struct Meeting: Hashable, Sendable, Identifiable {
        public var id: String
        public var workers: [String]
        public init(id: String, workers: [String]) {
            self.id = id
            self.workers = workers
        }
    }

    /// Finished work that the next task builds on.
    public struct Handover: Hashable, Sendable, Identifiable {
        public var id: String
        public var from: String
        public var next: String
        public init(id: String, from: String, next: String) {
            self.id = id
            self.from = from
            self.next = next
        }
    }

    /// A run that ended in an error.
    public struct Mishap: Hashable, Sendable, Identifiable {
        public var id: String
        public var worker: String
        public var date: Date
        public init(id: String, worker: String, date: Date) {
            self.id = id
            self.worker = worker
            self.date = date
        }
    }

    /// The last task someone finished: when, and how long it took. It decides their break, and nothing else.
    public struct Finish: Hashable, Sendable {
        public var worker: String
        public var date: Date
        public var seconds: TimeInterval
        public init(worker: String, date: Date, seconds: TimeInterval) {
            (self.worker, self.date, self.seconds) = (worker, date, seconds)
        }
    }

    public var jobs: [Job] = []
    public var finishes: [Finish] = []
    public var runs: [Run] = []
    public var parcels: [Parcel] = []
    public var shipped: [Shipped] = []
    public var meetings: [Meeting] = []
    /// The open decision card, on the meeting room's screen.
    public var decision: String?
    public var handovers: [Handover] = []
    public var mishaps: [Mishap] = []
    /// Who is in training (M6 sends this).
    public var training: Set<String> = []
    /// Whose question the CEO is thinking about: they are at the CEO's desk (owner change 13).
    public var asking: Set<String> = []
    /// HR has opened a role: the spare bay's tape lights up (M6 sends this).
    public var hiring = false
    /// New work can't start.
    public var paused = false

    public init() {}

    /// The server room's lights: one for each real run, in a steady order.
    public var lights: [Run.Status] { runs.filter { !$0.recorded }.sorted { $0.id < $1.id }.map(\.status) }

    /// The outbox shelf has room for twelve; the last place then says how many more there are.
    public var shelf: (parcels: [Parcel], more: Int) {
        parcels.count <= 12 ? (parcels, 0) : (Array(parcels.prefix(11)), parcels.count - 11)
    }

    /// The Shipped wall: the newest 24, newest first.
    public var wall: [Shipped] { Array(shipped.sorted { ($0.date, $0.id) > ($1.date, $1.id) }.prefix(24)) }
}

/// When the owner's evening begins and ends, in minutes after midnight. Settings → Office.
public struct OfficeHours: Hashable, Codable, Sendable {
    public var evening: Int
    public var morning: Int
    public init(evening: Int = 19 * 60, morning: Int = 8 * 60) {
        self.evening = evening
        self.morning = morning
    }

    public func isEvening(_ date: Date, _ calendar: Calendar) -> Bool {
        let now = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        return evening > morning ? now >= evening || now < morning : now >= evening && now < morning
    }
}

/// Where the sun is, by the owner's clock alone. No weather and no location.
public struct Daylight: Hashable, Sendable {
    /// Hours since midnight, 0 to 24.
    public let hour: Double

    public init(_ date: Date, _ calendar: Calendar) {
        let parts = calendar.dateComponents([.hour, .minute, .second], from: date)
        let minutes = Double(parts.minute ?? 0) + Double(parts.second ?? 0) / 60
        hour = Double(parts.hour ?? 12) + minutes / 60
    }
    public init(hour: Double) { self.hour = hour }

    public struct Way: Hashable, Sendable {
        public let east: Double
        public let far: Double
        public let above: Double
    }

    static let sunrise = 6.5, sunset = 19.0
    /// 0 at sunrise, 1 at sunset.
    var passed: Double { (hour - Self.sunrise) / (Self.sunset - Self.sunrise) }
    /// How much of it is day: 0 at night, 1 by day, easing for most of an hour at both ends.
    public var day: Double {
        let ease = { (from: Double, length: Double) in max(0, min(1, (self.hour - from) / length)) }
        return min(ease(Self.sunrise - 0.4, 0.8), 1 - ease(Self.sunset - 0.4, 0.8))
    }
    /// 1 when the sun is low, 0 around noon.
    public var golden: Double { max(0, min(1, 1.7 - 2.4 * height)) }
    /// 0 on the horizon, 1 at its highest.
    public var height: Double { max(0, sin(max(0, min(1, passed)) * .pi)) }
    /// The way to the sun in the hall's own directions: x is east before noon and west after. It keeps to the far
    /// wall's side, so that the roof's glass lets it in.
    public var toSun: Way {
        Way(east: cos(max(0, min(1, passed)) * .pi), far: 0.75, above: 0.3 + height)
    }
}
