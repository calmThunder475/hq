import HQBuilding
import SwiftUI

/// Settings → Office.
struct OfficeSettings: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            Section {
                DatePicker("Evening starts", selection: time(\.evening), displayedComponents: .hourAndMinute)
                DatePicker("Morning starts", selection: time(\.morning), displayedComponents: .hourAndMinute)
            } header: {
                Text("Your hours")
            } footer: {
                Text("In the evening, people without a task go home. Work goes on.")
            }
            Section("In the office") {
                Toggle("Show robot lanes", isOn: $model.preferences.robotLanes).accessibilityIdentifier("office-lanes")
                Toggle("Show place names", isOn: $model.preferences.showsPlaceNames)
                    .accessibilityIdentifier("office-place-names")
                Toggle("Show me in the office", isOn: $model.preferences.ownerFigure)
                    .accessibilityIdentifier("office-owner")
                    .help("Your figure is there only while you use HQ. Nothing about you is recorded for it.")
                Toggle("Open on the balcony", isOn: $model.preferences.opensOnBalcony)
            }
            Section("When a goal is merged") {
                Toggle("Chime", isOn: $model.preferences.sound).accessibilityIdentifier("office-sound")
                Toggle("Celebration", isOn: $model.preferences.celebration)
                    .accessibilityIdentifier("office-celebration")
            }
            Section("Moving about") {
                Slider(value: $model.preferences.pace, in: 0.5...2, step: 0.25) {
                    Text("Speed")
                } minimumValueLabel: {
                    Image(systemName: "tortoise").accessibilityLabel("Slow")
                } maximumValueLabel: {
                    Image(systemName: "hare").accessibilityLabel("Fast")
                }
                .help(Self.speeds(model.preferences))
                .accessibilityIdentifier("office-pace")
                Toggle("Comfort", isOn: $model.preferences.comfort).accessibilityIdentifier("office-comfort")
                    .help("Walking, flying and turning are slower.")
                Toggle("Look round with the mouse", isOn: $model.preferences.looksByMouse)
                    .accessibilityIdentifier("office-mouse-look")
                    .help("While walking or flying, a click on an empty place captures the pointer. Esc lets go.")
                Toggle("Invert look", isOn: $model.preferences.invertsLook).accessibilityIdentifier("office-invert")
                    .help("Moving right looks left, and down looks up.")
            }
            if let rules = model.building?.rules { GrowthSection(rules: rules) { model.setGrowth($0) } }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// "Walking 2.5 m/s, flying 8 m/s. Twice as fast or more with Shift."
    static func speeds(_ preferences: OfficePreferences) -> String {
        let part = preferences.pace * (preferences.comfort ? 0.55 : 1)
        func speed(_ metres: Double) -> String { (metres * part).formatted(.number.precision(.fractionLength(0...1))) }
        return "Walking \(speed(2.5)) m/s, \(speed(5)) with Shift. Flying \(speed(8)) m/s, \(speed(20)) with Shift."
    }

    private func time(_ part: WritableKeyPath<OfficePreferences, Int>) -> Binding<Date> {
        let day = Calendar.current.startOfDay(for: Date())
        return Binding {
            let minutes = model.preferences[keyPath: part]
            return Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day) ?? day
        } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            model.preferences[keyPath: part] = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        }
    }
}

/// How the building makes room for more people.
struct GrowthSection: View {
    let rules: GrowthRules
    let change: (GrowthRules) -> Void
    static let lengths = [1.0, 1.5, 2]
    static let days = [1, 7, 30]

    var body: some View {
        Section {
            Picker("When a department is full", selection: binding(\.first)) {
                Text("Make the hall longer first").tag(GrowthRules.First.area)
                Text("Add a floor first").tag(GrowthRules.First.levels)
            }
            .accessibilityIdentifier("growth-first")
            Picker("Longest hall", selection: binding(\.maximumLength)) {
                Text("As long as it was at the start").tag(1.0)
                Text("Half as long again").tag(1.5)
                Text("Twice as long").tag(2.0)
            }
            Picker("Take empty floors away after", selection: binding(\.daysBeforeRemoval)) {
                ForEach(Self.days, id: \.self) { Text($0 == 1 ? "1 day" : "\($0) days").tag($0) }
            }
        } header: {
            Text("Building")
        } footer: {
            Text("Floors with people on them always stay.")
        }
    }

    private func binding<Value>(_ part: WritableKeyPath<GrowthRules, Value>) -> Binding<Value> {
        Binding {
            rules[keyPath: part]
        } set: {
            var next = rules
            next[keyPath: part] = $0
            change(next)
        }
    }
}
