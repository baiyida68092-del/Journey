import SwiftUI

struct JourneyCalendarView: View {
    @Environment(JourneyLibrary.self) private var library
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var currentMonth: String = ""

    let onHome: () -> Void
    let onOpenJourney: (String, String?) -> Void
    private let dayRadius: CGFloat = 8
    private let dayLabelInset: CGFloat = 4
    private let dayLabelWidth: CGFloat = 24
    private var dayShape: RoundedRectangle { RoundedRectangle(cornerRadius: dayRadius) }

    private var activeMonths: [String] {
        let months = Set(library.journeys.lazy.flatMap(\.days)
            .map { String($0.date.prefix(7)) }
            .filter { monthComponents($0) != nil })
        return months.sorted(by: >)
    }

    private var todayKey: String {
        Date.now.formatted(Date.ISO8601FormatStyle(timeZone: .autoupdatingCurrent)
            .year().month().day().dateSeparator(.dash))
    }

    private var effectiveMonth: String {
        if !currentMonth.isEmpty { return currentMonth }
        return activeMonths.first ?? String(todayKey.prefix(7))
    }

    private var yearAndMonth: (year: Int, month: Int) {
        if let components = monthComponents(effectiveMonth) { return components }
        let today = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: .now)
        return (today.year ?? 1, today.month ?? 1)
    }

    private struct DayEntry {
        let journey: Journey
        let day: JourneyDay
    }

    private struct DayCellData: Identifiable {
        let id: String
        let dayNumber: Int?
        let entries: [DayEntry]
    }

    private func monthEntries(for key: String) -> [String: [DayEntry]] {
        var entries: [String: [DayEntry]] = [:]
        for journey in library.journeys {
            for day in journey.days where day.date.hasPrefix(key) && !day.photos.isEmpty {
                entries[day.date, default: []].append(DayEntry(journey: journey, day: day))
            }
        }
        return entries
    }

    private func calendarCells(year: Int, month: Int, entries: [String: [DayEntry]]) -> [DayCellData] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        guard let firstDate = calendar.date(from: DateComponents(year: year, month: month, day: 1)),
              let range = calendar.range(of: .day, in: .month, for: firstDate)
        else { return [] }

        let weekday = calendar.component(.weekday, from: firstDate)
        let leadingBlanks = (weekday + 5) % 7
        var cells = (0..<leadingBlanks).map {
            DayCellData(id: "lead-\($0)", dayNumber: nil, entries: [])
        }

        for dayNumber in range {
            let date = String(format: "%04d-%02d-%02d", year, month, dayNumber)
            cells.append(DayCellData(id: date, dayNumber: dayNumber, entries: entries[date, default: []]))
        }

        let trailingBlanks = (7 - (cells.count % 7)) % 7
        cells.append(contentsOf: (0..<trailingBlanks).map {
            DayCellData(id: "trail-\($0)", dayNumber: nil, entries: [])
        })
        return cells
    }

    var body: some View {
        if activeMonths.isEmpty {
            #if os(macOS)
            VStack(spacing: 16) {
                Image(systemName: "calendar").font(.system(size: 30, weight: .light))
                Text(library.journeys.isEmpty ? "旅途会出现在这里" : "有些瞬间，没留下日期")
                    .font(.system(size: 20, weight: .medium))
                if library.journeys.count == 1, let only = library.journeys.first {
                    Button { onOpenJourney(only.id, nil) } label: {
                        Text("翻阅《\(library.title(for: only))》").lineLimit(1).frame(maxWidth: 300)
                    }
                } else {
                    Button("回到主页", action: onHome)
                }
            }
            .buttonStyle(EditionButton(kind: .ink))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(EditionInk.paper.ignoresSafeArea())
            #else
            ContentUnavailableView {
                Label(library.journeys.isEmpty ? "旅程会出现在这里" : "回到「散落的时光」看看", systemImage: "calendar")
            } description: {
                Text("日历按拍摄日期排列。有些瞬间，只留在旅程里。")
            } actions: {
                Button("回到主页", action: onHome)
            }
            #endif
        } else {
            calendarContent
        }
    }

    private var calendarContent: some View {
        let (year, month) = yearAndMonth
        let entries = monthEntries(for: effectiveMonth)
        let cells = calendarCells(year: year, month: month, entries: entries)
        let photoCount = entries.values.joined().reduce(0) { $0 + $1.day.photos.count }

        return GeometryReader { geometry in
            let isWide = geometry.size.width >= 780
            let inset = Darkroom.LibraryPage.gutter(for: geometry.size.width)
            let spacing: CGFloat = isWide ? 6 : 4
            let gridWidth = max(0, min(Darkroom.LibraryPage.maximumWidth, geometry.size.width - 2 * inset))
            let cellWidth = (gridWidth - 6 * spacing) / 7
            let cellHeight = min(76, max(44, floor(cellWidth * 0.84)))
            let columns = Array(repeating: GridItem(.flexible(), spacing: spacing), count: 7)

            VStack(spacing: 16) {
                monthHeader(photoCount: photoCount)
                    .frame(maxWidth: Darkroom.LibraryPage.maximumWidth)
                    .padding(.horizontal, inset)

                ScrollView {
                    VStack(spacing: 12) {
                        weekdayHeader(columns: columns)
                        calendarGrid(cells: cells, columns: columns, cellHeight: cellHeight, spacing: spacing)
                    }
                    .frame(maxWidth: Darkroom.LibraryPage.maximumWidth)
                    .padding(.horizontal, inset)
                    .padding(.bottom, 16)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.never, axes: .vertical)
            }
            .padding(.top, Darkroom.LibraryPage.topInset)
        }
        .background {
            #if os(macOS)
            EditionInk.paper.ignoresSafeArea()
            #else
            JourneyAmbientBackdrop(
                accent: Radix.Mist.auraTeal,
                secondary: Radix.Mist.auraBlue,
                strength: 0.20
            )
            #endif
        }
    }

    private func monthHeader(photoCount: Int) -> some View {
        HStack(spacing: 16) {
            monthPicker
            Spacer(minLength: 8)
            monthNavButtons
        }
        .accessibilityElement(children: .contain)
        .accessibilityValue(photoCount > 0 ? "\(photoCount) 张照片" : "")
    }

    private var monthPicker: some View {
        let months = activeMonths.contains(effectiveMonth)
            ? activeMonths : ([effectiveMonth] + activeMonths).sorted(by: >)
        let selection = Binding(
            get: { effectiveMonth },
            set: { setMonth($0) }
        )

        return Menu {
            Picker("选择月份", selection: selection) {
                ForEach(months, id: \.self) { month in
                    Text(monthTitle(month)).tag(month)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: 10) {
                Text(monthTitle(effectiveMonth))
                    .font(Darkroom.pageTitleFont().monospacedDigit())
                    .foregroundStyle(.primary)
                    .frame(minHeight: 44)
                #if os(macOS)
                Image(systemName: "chevron.down").font(.system(size: 13, weight: .semibold))
                #endif
            }
        }
        .menuStyle(.button)
        #if os(macOS)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        #else
        .buttonStyle(.borderless)
        .menuIndicator(.visible)
        #endif
        .fixedSize()
        .accessibilityLabel("选择月份")
        .accessibilityValue(monthTitle(effectiveMonth))
        .accessibilityIdentifier("calendar-month-menu")
    }

    private var monthNavButtons: some View {
        #if os(macOS)
        HStack(spacing: 8) {
            Button("上个月", systemImage: "chevron.left") { shiftMonth(by: -1) }.help("上个月")
            Button("下个月", systemImage: "chevron.right") { shiftMonth(by: 1) }.help("下个月")
        }
        .labelStyle(.iconOnly).buttonStyle(EditionButton(kind: .tool))
        #else
        ControlGroup {
            Button("上个月", systemImage: "chevron.backward") { shiftMonth(by: -1) }
                .help("上个月")
            Button("下个月", systemImage: "chevron.forward") { shiftMonth(by: 1) }
                .help("下个月")
        }
        .controlGroupStyle(.navigation)
        .labelStyle(.iconOnly)
        .fixedSize()
        #endif
    }

    private func weekdayHeader(columns: [GridItem]) -> some View {
        let names = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]
        return LazyVGrid(columns: columns) {
            ForEach(names, id: \.self) { day in
                Text(day)
                    .font(Darkroom.font(Darkroom.Typo.caption, .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: dayLabelWidth)
                    .padding(.leading, dayLabelInset)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func calendarGrid(cells: [DayCellData], columns: [GridItem], cellHeight: CGFloat, spacing: CGFloat) -> some View {
        let today = todayKey
        return LazyVGrid(columns: columns, spacing: spacing) {
            ForEach(cells) { cell in
                calendarCell(cell, height: cellHeight, isToday: cell.id == today)
            }
        }
    }

    @ViewBuilder
    private func calendarCell(_ cell: DayCellData, height: CGFloat, isToday: Bool) -> some View {
        if let dayNumber = cell.dayNumber {
            if let entry = cell.entries.first {
                let photo = entry.day.photos.first { $0.id == entry.journey.cover }
                    ?? entry.day.photos.first { $0.isScreenshot != true }
                    ?? entry.day.photos.first

                let tile = ZStack(alignment: .topLeading) {
                    JourneyImage(source: photo?.imageSource(archiveFolder: library.archiveFolder), limit: 320,
                                 recipe: photo.map { library.recipe(for: $0.id) } ?? .default)
                    dateLabel(dayNumber, hasPhoto: true, isToday: isToday)
                    if cell.entries.count > 1 {
                        Label("\(cell.entries.count)", systemImage: "square.stack")
                            .font(.caption.weight(.medium)).foregroundStyle(.white)
                            .padding(.horizontal, 5).frame(height: 20)
                            .background(.black.opacity(0.7), in: Capsule()).padding(4)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    }
                }
                .frame(height: height)
                .clipShape(dayShape)
                .overlay { if isToday { todayOutline } }
                .contentShape(dayShape)
                let label = (isToday ? "今天，" : "") + EditorialDate.fullChinese(cell.id)
                if cell.entries.count > 1 {
                    Menu {
                        ForEach(cell.entries, id: \.journey.id) { visit in
                            Button(library.title(for: visit.journey)) {
                                onOpenJourney(visit.journey.id, visit.day.id)
                            }
                        }
                    } label: { tile }
                    .menuIndicator(.hidden)
                    .buttonStyle(.plain)
                    .accessibilityLabel(label)
                    .accessibilityValue("\(cell.entries.count) 趟旅程")
                    .help("选择这一天的旅程")
                } else {
                    Button { onOpenJourney(entry.journey.id, entry.day.id) } label: { tile }
                        .buttonStyle(.plain)
                        .accessibilityLabel(label)
                        .accessibilityValue(library.title(for: entry.journey))
                        .help(library.title(for: entry.journey))
                }
            } else {
                dateLabel(dayNumber, hasPhoto: false, isToday: isToday)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .frame(height: height, alignment: .topLeading)
                    .background(Color.primary.opacity(isToday ? 0.10 : 0.045), in: dayShape)
                    .overlay { if isToday { todayOutline } }
                    .accessibilityLabel(isToday ? "今天，\(EditorialDate.fullChinese(cell.id))" : EditorialDate.fullChinese(cell.id))
            }
        } else {
            Color.clear.frame(height: height).accessibilityHidden(true)
        }
    }

    private var todayOutline: some View {
        dayShape.strokeBorder(Darkroom.amberBorder, lineWidth: Darkroom.hairlineWidth)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func dateLabel(_ dayNumber: Int, hasPhoto: Bool, isToday: Bool) -> some View {
        let radius = Darkroom.Radius.concentric(outer: dayRadius, inset: dayLabelInset)
        let weight: Font.Weight = isToday ? .semibold : hasPhoto ? .medium : .regular

        return Text(String(dayNumber))
            .font(Darkroom.font(Darkroom.Typo.caption, weight, monospacedDigits: true))
            .foregroundStyle(isToday ? (hasPhoto ? Darkroom.amberBright : Color.orange) : (hasPhoto ? Radix.whiteA(12) : Color.secondary))
            .frame(width: dayLabelWidth, height: 20)
            .background(hasPhoto ? Radix.blackA(8) : .clear, in: .rect(cornerRadius: radius))
            .padding(dayLabelInset)
    }

    private func monthComponents(_ key: String) -> (year: Int, month: Int)? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 2, (1...12).contains(parts[1]) else { return nil }
        return (parts[0], parts[1])
    }

    private func monthTitle(_ key: String) -> String {
        guard let parts = monthComponents(key) else { return key }
        return EditorialDate.yearMonth(year: parts.year, month: parts.month)
    }

    private func setMonth(_ key: String) {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.20)) {
            currentMonth = key
        }
    }

    private func shiftMonth(by delta: Int) {
        let (year, month) = yearAndMonth
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        guard let base = calendar.date(from: DateComponents(year: year, month: month, day: 1)),
              let next = calendar.date(byAdding: .month, value: delta, to: base)
        else { return }

        setMonth(String(DayFormat.key(next).prefix(7)))
    }
}
