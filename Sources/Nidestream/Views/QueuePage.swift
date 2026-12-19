import CoreTransferable
import NidestreamCore
import SwiftUI

/// What downloads next, and when: the queue, its schedule, and what happens once it's empty.
struct QueuePage: View {
    @Bindable private var settings = SettingsStore.shared
    private var manager: DownloadManager { .shared }

    var body: some View {
        HStack(spacing: 0) {
            PlainPage(title: "Queue", column: PageColumn(trailing: 9, titleShift: 192)) { QueueCard() }
            PlainPage(column: PageColumn(leading: 9)) { options }.frame(width: 384)
        }
    }

    @ViewBuilder private var options: some View {
        CardSection {
            StepperRow(title: "Downloads at a time", value: $settings.prefs.maxSimultaneous, range: 1...10)
        }
        CardSection(title: "Schedule", footer: settings.prefs.schedule.startEnabled || settings.prefs.schedule.stopEnabled
                    ? "Nidestream has to be open at that time." : nil) {
            SwitchRow(title: "Start at a set time", symbol: "play.fill", colour: .green, isOn: $settings.prefs.schedule.startEnabled)
            if settings.prefs.schedule.startEnabled { timeRow("Start", \.startMinutes) }
            RowSeparator(leading: 56)
            SwitchRow(title: "Stop at a set time", symbol: "stop.fill", colour: .orange, isOn: $settings.prefs.schedule.stopEnabled)
            if settings.prefs.schedule.stopEnabled { timeRow("Stop", \.stopMinutes) }
            if settings.prefs.schedule.startEnabled || settings.prefs.schedule.stopEnabled {
                RowSeparator()
                WeekdayRow(days: $settings.prefs.schedule.days)
            }
        }
        CardSection(title: "When the queue finishes",
                    footer: settings.prefs.schedule.whenDone == .shutDown ? "macOS asks once for permission to control System Events." : nil) {
            ForEach(PostQueueAction.allCases) { action in
                ChoiceRow(title: action.title, isSelected: settings.prefs.schedule.whenDone == action) {
                    settings.prefs.schedule.whenDone = action
                }
                if action != PostQueueAction.allCases.last { RowSeparator() }
            }
        }
    }

    @ViewBuilder private func timeRow(_ title: String, _ keyPath: WritableKeyPath<Schedule, Int>) -> some View {
        RowSeparator(leading: 56)
        ValueLine(title: title) {
            DatePicker(title, selection: time(keyPath), displayedComponents: .hourAndMinute).labelsHidden()
        }
        .padding(.leading, 40)
    }

    private func time(_ keyPath: WritableKeyPath<Schedule, Int>) -> Binding<Date> {
        Binding(get: {
            let minutes = settings.prefs.schedule[keyPath: keyPath]
            return Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
        }, set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            settings.prefs.schedule[keyPath: keyPath] = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        })
    }
}

private struct QueueCard: View {
    @State private var limit = 100
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var manager: DownloadManager { .shared }

    var body: some View {
        let queue = manager.queuedItems
        let shown = Array(queue.prefix(limit))
        let running = manager.items.filter { $0.record.status.isRunning && !$0.record.startWhenPossible }
        if !running.isEmpty {
            CardSection(title: "Downloading now") {
                ForEach(running) { item in
                    DownloadRow(item: item) { UIState.shared.show(item) }
                    if item.id != running.last?.id { RowSeparator(leading: 58) }
                }
            }
        }
        CardSection(title: "Up next", footer: queue.count > 1 ? "Drag a download to move it." : nil) {
            if queue.isEmpty {
                NoteRow(text: running.isEmpty ? "Choose Download Later when you add a link, and it waits here." : "Nothing else is waiting.")
            }
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, item in
                ItemRow(icon: IconCache.icon(for: item.record.fileName), title: item.record.fileName, detail: item.sizeText, status: .waiting,
                        actionTitle: "Remove from Queue", actionSymbol: "minus.circle.fill") { manager.pause([item]) }
                    .overlay(alignment: .bottom) { if index < shown.count - 1 || queue.count > limit { RowSeparator(leading: 58) } }
                    .background { Mercury.card }   // so the row has a body while it is dragged
                    .contentShape(.rect)
                    .onTapGesture(count: 2) { UIState.shared.show(item) }
                    .draggable(QueuedDownload(id: item.id))
                    .dropDestination(for: QueuedDownload.self) { dropped, _ in move(dropped.first?.id, to: item.id) }
                    .contextMenu {
                        Button("Move Up") { move(item.id) { $0 - 1 } }.disabled(index == 0)
                        Button("Move Down") { move(item.id) { $0 + 1 } }.disabled(index == queue.count - 1)
                        Button("Move to Top") { move(item.id) { _ in 0 } }.disabled(index == 0)
                        Divider()
                        ItemMenu(ids: [item.id])
                    }
                    .transition(ItemRow.transition(index: index, reduceMotion: reduceMotion))
            }
            if queue.count > limit {
                ActionRow(title: "Show \(min(100, queue.count - limit)) More", symbol: "ellipsis.circle") { limit += 100 }
            }
        }
        .animation(Mercury.Motion.structure(reduceMotion: reduceMotion), value: shown.map(\.id))
    }

    /// Puts a dragged download in the place of the one it's dropped on.
    private func move(_ dropped: UUID?, to target: UUID) -> Bool {
        guard let dropped, dropped != target, let place = manager.queuedItems.firstIndex(where: { $0.id == target }) else { return false }
        return move(dropped) { _ in place }
    }

    /// Moves a download to another place. The queue may have got shorter since the menu opened or the drag began, so
    /// places are looked up now.
    @discardableResult private func move(_ id: UUID, to place: (Int) -> Int) -> Bool {
        let queue = manager.queuedItems
        guard let from = queue.firstIndex(where: { $0.id == id }) else { return false }
        let to = min(max(place(from), 0), queue.count - 1)
        guard to != from else { return false }
        manager.moveQueue(from: [from], to: to > from ? to + 1 : to)
        return true
    }
}

/// What is dragged to reorder the queue. Not text or a link, which the window would offer to download.
private struct QueuedDownload: Codable, Transferable {
    let id: UUID

    static var transferRepresentation: some TransferRepresentation { CodableRepresentation(contentType: .json) }
}

private struct WeekdayRow: View {
    @Binding var days: Set<Int>

    var body: some View {
        let calendar = Calendar.current
        let order = (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 }
        HStack {
            ForEach(order, id: \.self) { day in
                let isOn = days.contains(day)
                Button { if isOn { days.remove(day) } else { days.insert(day) } } label: {
                    Text(calendar.veryShortWeekdaySymbols[day - 1])
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(Mercury.caption))
                        .frame(width: 34, height: 34)
                        .background { Circle().fill(isOn ? Mercury.bubble : .clear) }
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(calendar.weekdaySymbols[day - 1]).accessibilityAddTraits(isOn ? .isSelected : [])
                if day != order.last { Spacer(minLength: 0) }
            }
        }
        .padding(.vertical, 7).padding(.horizontal, 12)
    }
}
