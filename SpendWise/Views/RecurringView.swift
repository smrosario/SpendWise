import SwiftData
import SwiftUI

struct RecurringView: View {
    let today: Date
    @Environment(\.modelContext) private var context
    @Query(sort: \Bill.name) private var bills: [Bill]
    @State private var showAll = false
    @State private var expanded = false
    @State private var editor: BillEditor.Mode?
    @State private var paying: BillOccurrence?
    @State private var deleting: Bill?

    var body: some View {
        let upcoming = bills.unpaidOccurrences(through: today.adding(.day, 60))
        let overdue = upcoming.filter { $0.dueDate.days(since: today) < 0 }
        let soon = upcoming.filter { (0...7).contains($0.dueDate.days(since: today)) }
        let later = upcoming.filter { $0.dueDate.days(since: today) > 7 }

        Screen(title: "Recurring", gradientDepth: 110) {
            Button("Add bill", systemImage: "plus.circle") { editor = .new }
        } header: {
            UnderlineTabs(options: [(false, "Upcoming"), (true, "All")], selection: $showAll)
        } content: {
            if bills.isEmpty {
                ContentUnavailableView {
                    Label("No bills yet", systemImage: "calendar.badge.plus")
                } description: {
                    Text("Add rent, utilities and subscriptions to get a reminder before each one is due.")
                } actions: {
                    Button("Add Bill") { editor = .new }.buttonStyle(.borderedProminent)
                }
                .card()
            } else if showAll {
                ForEach(bills) { allRow($0) }
            } else {
                comingUpCard(soon: soon, upcoming: upcoming)
                section("Overdue", overdue)
                section("Coming up", soon)
                section("Coming later", later)
            }
        }
        .sheet(item: $editor) { BillEditor(mode: $0) }
        .sheet(item: $paying) { PayBillSheet(occurrence: $0) }
        .confirmationDialog("Delete \(deleting?.name ?? "bill")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { bill in
            Button("Delete Bill", role: .destructive) {
                context.delete(bill)
                context.commit()
            }
        } message: { _ in
            Text("Past payments stay in your spending history.")
        }
    }

    private func comingUpCard(soon: [BillOccurrence], upcoming: [BillOccurrence]) -> some View {
        let total = soon.reduce(Decimal(0)) { $0 + $1.bill.amount }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Coming up").font(.title2.weight(.semibold))
                Spacer()
                Button(expanded ? "Show two weeks" : "Show full month",
                       systemImage: expanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") {
                    withAnimation(.snappy) { expanded.toggle() }
                }
                .labelStyle(.iconOnly).foregroundStyle(.primary).frame(minWidth: 44, minHeight: 44, alignment: .trailing)
            }
            Group {
                if soon.isEmpty {
                    Text("Nothing is due in the next 7 days.")
                } else {
                    Text("You have \(soon.count) \(soon.count == 1 ? "bill" : "bills") ").foregroundStyle(.secondary)
                        + Text("coming up within the next 7 days for \(total.money).").fontWeight(.semibold)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            BillCalendar(today: today, showMonth: expanded, dueDates: upcoming.map(\.dueDate))
        }
        .card()
    }

    @ViewBuilder
    private func section(_ title: String, _ items: [BillOccurrence]) -> some View {
        if !items.isEmpty {
            SectionLabel(text: title)
            ForEach(items) { item in
                row(item.bill, subtitle: item.dueDate.relativeDue(to: today), overdue: item.dueDate.days(since: today) < 0) {
                    paying = item
                } menu: {
                    Button("Mark as Paid", systemImage: "checkmark.circle") { paying = item }
                    Button("Skip This One", systemImage: "forward") {
                        item.bill.skippedDates.append(item.dueDate)
                        context.commit()
                    }
                    commonActions(item.bill)
                }
            }
        }
    }

    private func allRow(_ bill: Bill) -> some View {
        let next = bill.nextUnpaid
        return row(bill, subtitle: "\(bill.frequency.label) · next \(next.formatted(.dateTime.month(.abbreviated).day()))", overdue: false) {
            editor = .edit(bill)
        } menu: {
            commonActions(bill)
        }
    }

    @ViewBuilder
    private func commonActions(_ bill: Bill) -> some View {
        Button("Edit Bill", systemImage: "pencil") { editor = .edit(bill) }
        Button("Delete Bill", systemImage: "trash", role: .destructive) { deleting = bill }
    }

    private func row(_ bill: Bill, subtitle: String, overdue: Bool, action: @escaping () -> Void, @ViewBuilder menu: () -> some View) -> some View {
        HStack(spacing: 4) {
            Button(action: action) {
                HStack(spacing: 12) {
                    CategoryIcon(category: bill.category, fallback: "doc.text.fill")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(bill.name).font(.body.weight(.medium)).lineLimit(1)
                        Text(subtitle).font(.subheadline).foregroundStyle(overdue ? Color.red : .secondary)
                    }
                    Spacer()
                    Text((bill.isEstimate ? "~" : "") + bill.amount.money).font(.body.weight(.semibold))
                }
                .contentShape(.rect)
                .accessibilityElement(children: .combine)
            }
            .buttonStyle(.plain)
            Menu(content: menu) {
                Image(systemName: "ellipsis").rotationEffect(.degrees(90)).frame(width: 36, height: 44).contentShape(.rect)
            }
            .foregroundStyle(.primary)
            .accessibilityLabel("Options for \(bill.name)")
        }
        .padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 12)
        .card(padding: 0)
    }
}

private struct BillCalendar: View {
    let today: Date
    let showMonth: Bool
    let dueDates: [Date]

    private var days: [Date] {
        let cal = Calendar.current
        let first = showMonth ? today.monthStart : today
        let start = (cal.dateInterval(of: .weekOfYear, for: first)?.start ?? first).calendarDay
        guard showMonth else { return (0..<14).map { start.adding(.day, $0) } }
        let nextMonth = today.monthStart.adding(.month, 1)
        let count = (nextMonth.days(since: start) + 6) / 7 * 7
        return (0..<count).map { start.adding(.day, $0) }
    }

    var body: some View {
        let days = days
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 6) {
            // Keyed by weekday: reusing the dates as ids would collide with the first week below.
            ForEach(days.prefix(7).map { (weekday: Calendar.current.component(.weekday, from: $0), day: $0) }, id: \.weekday) { _, day in
                Text(day.formatted(.dateTime.weekday(.abbreviated))).font(.caption2).foregroundStyle(.secondary).accessibilityHidden(true)
            }
            ForEach(days, id: \.self) { day in
                let isToday = day.isSameDay(as: today)
                let isDue = dueDates.contains { $0.isSameDay(as: day) }
                Text(day.formatted(.dateTime.day()))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(isToday ? Color(.systemBackground) : day < today || (showMonth && !day.isSameMonth(as: today)) ? .secondary : .primary)
                    .frame(width: 32, height: 32)
                    .background(isToday ? Color.primary : isDue ? Color.accentColor.opacity(0.18) : .clear, in: .circle)
                    .overlay(alignment: .bottom) {
                        if isDue { Circle().fill(Color.accentColor).frame(width: 5, height: 5).offset(y: 2) }
                    }
                    .accessibilityLabel(day.formatted(date: .complete, time: .omitted) + (isDue ? ", bill due" : ""))
            }
        }
        .padding(.vertical, 10).padding(.horizontal, 4)
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Color.track) }
    }
}

private struct PayBillSheet: View {
    let occurrence: BillOccurrence
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var amount = ""
    @State private var date = Date.now

    private var parsed: Decimal? { Decimal(typed: amount).flatMap { $0 > 0 ? $0 : nil } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    AmountField(label: "Amount paid", text: $amount)
                    DatePicker("Paid on", selection: $date, displayedComponents: .date)
                } footer: {
                    Text("Records a payment for the bill due \(occurrence.dueDate.formatted(date: .long, time: .omitted)). SpendWise doesn't send any money.")
                }
            }
            .navigationTitle(occurrence.bill.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Mark as Paid", action: pay).disabled(parsed == nil) }
            }
        }
        .presentationDetents([.medium])
        .onAppear { amount = occurrence.bill.amount.editable }
    }

    private func pay() {
        guard let parsed else { return }
        let payment = Txn(title: occurrence.bill.name, amount: parsed, date: date, billDueDate: occurrence.dueDate)
        context.insert(payment)
        payment.category = occurrence.bill.category
        payment.bill = occurrence.bill
        if context.commit() { dismiss() }
    }
}
