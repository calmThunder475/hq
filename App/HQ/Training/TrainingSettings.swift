import Charts
import HQCompany
import HQModel
import HQRuntime
import SwiftUI

/// Settings → Night shift: the hours, and how often everyone trains.
struct TrainingSettings: View {
    let model: AppModel
    @State private var shift = NightShift()
    @State private var days = Rota.standardDays

    var body: some View {
        Form {
            Section {
                Toggle("Night shift", isOn: $shift.isOn).accessibilityIdentifier("night-on")
                DatePicker("From", selection: time(\.start), displayedComponents: .hourAndMinute).disabled(!shift.isOn)
                DatePicker("Until", selection: time(\.end), displayedComponents: .hourAndMinute).disabled(!shift.isOn)
            } footer: {
                note(
                    "Employees train in these hours, while this Mac is awake and no goal has work ready. Nobody is "
                        + "there to ask, so anything that needs your yes is refused.")
            }
            Section {
                Stepper(
                    "Everyone trains every \(days) \(days == 1 ? "day" : "days")", value: $days, in: Rota.allowedDays
                )
                .accessibilityIdentifier("training-days")
                LabeledContent(
                    "Most it may use", value: "\(TrainingBudget.share.formatted(.percent)) of the week's usage")
            } header: {
                Text("Training")
            } footer: {
                note(
                    "When that isn't enough, the rest train on the next nights and nobody is skipped. The report comes "
                        + "on Monday morning.")
            }
        }
        .formStyle(.grouped)
        .frame(width: 560)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { (shift, days) = (model.nightShift, model.trainingDays) }
        .onChange(of: shift) { if shift != model.nightShift { model.nightShift = shift } }
        .onChange(of: days) { if days != model.trainingDays { model.trainingDays = days } }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(Theme.label).foregroundStyle(Theme.textMuted)
    }

    private func time(_ part: WritableKeyPath<NightShift, Int>) -> Binding<Date> {
        let day = Calendar.current.startOfDay(for: Date())
        return Binding {
            let minutes = shift[keyPath: part]
            return Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day) ?? day
        } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            shift[keyPath: part] = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        }
    }
}

/// An employee's level and the small line of their scores, oldest first.
struct LevelLine: View {
    let person: StaffPage.Person

    var body: some View {
        HStack(spacing: 8) {
            Text(person.level.rawValue).font(Theme.label)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Theme.surfaceRaised, in: .rect(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.separator))
                .help("From the average of the last 5 exercises: Senior from 8, Mid from 6. New until there are 3.")
            if person.scores.count > 1 {
                let scores = Array(person.scores.suffix(30).enumerated())
                Chart(scores, id: \.offset) { point in
                    LineMark(x: .value("Exercise", point.offset), y: .value("Score", point.element))
                        .foregroundStyle(Theme.textMuted).lineStyle(.init(lineWidth: 2, lineCap: .round))
                    if point.offset == scores.count - 1 {
                        PointMark(x: .value("Exercise", point.offset), y: .value("Score", point.element))
                            .foregroundStyle(Theme.ink).symbolSize(50)
                    }
                }
                .chartYScale(domain: 0...10).chartXAxis(.hidden).chartYAxis(.hidden)
                .frame(width: 140, height: 28)
                .accessibilityLabel("Exercise scores, oldest first")
                .accessibilityValue(person.scores.suffix(30).map { $0.formatted() }.formatted())
                .help(person.scores.suffix(30).map { $0.formatted() }.joined(separator: ", "))
            }
            if let last = person.scores.last {
                Text("Last exercise: \(last.formatted()) of 10").font(Theme.label).foregroundStyle(Theme.textMuted)
            }
        }
    }
}
