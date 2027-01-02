import SwiftData
import SwiftUI

struct UnclassifiedView: View {
    let month: Date
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Query(sort: \SpendCategory.sortOrder) private var categories: [SpendCategory]
    @Query(sort: [SortDescriptor(\Txn.date, order: .reverse), SortDescriptor(\Txn.title)]) private var txns: [Txn]
    @State private var editing: Txn?

    private var unclassified: [Txn] {
        let period = Period(kind: .month, start: PeriodKind.month.start(containing: month))
        return txns.filter { !$0.isIncome && $0.category == nil && !$0.isBillPayment && period.contains($0.date) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if unclassified.isEmpty {
                    ContentUnavailableView(
                        "All caught up",
                        systemImage: "checkmark.circle",
                        description: Text("Every payment in \(month.formatted(.dateTime.month(.wide).year())) has a category.")
                    )
                } else {
                    List {
                        Section {
                            ForEach(unclassified) { txn in
                                VStack(alignment: .leading, spacing: 10) {
                                    Button { editing = txn } label: {
                                        HStack {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(txn.title).font(.body.weight(.medium)).foregroundStyle(.primary).lineLimit(1)
                                                Text(txn.date.formatted(.dateTime.month(.abbreviated).day()))
                                                    .font(.footnote).foregroundStyle(.secondary)
                                            }
                                            Spacer()
                                            Text(txn.amount.money).font(.body.weight(.semibold)).foregroundStyle(.primary)
                                        }
                                        .contentShape(.rect)
                                    }
                                    .buttonStyle(.plain)

                                    ScrollView(.horizontal, showsIndicators: false) {
                                        HStack(spacing: 8) {
                                            ForEach(categories) { category in
                                                let tint = Color(hex: category.colorHex).mix(with: colorScheme == .dark ? .white : .black, by: 0.35)
                                                Button { assign(txn, to: category) } label: {
                                                    Label(category.name, systemImage: category.symbol)
                                                        .font(.caption.weight(.semibold))
                                                        .padding(.horizontal, 10).padding(.vertical, 6)
                                                        .foregroundStyle(tint)
                                                        .background(tint.opacity(0.15), in: .capsule)
                                                        .overlay { Capsule().strokeBorder(tint.opacity(0.35)) }
                                                }
                                                .buttonStyle(.plain)
                                                .accessibilityLabel("Assign \(txn.title) to \(category.name)")
                                            }
                                        }
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                        } header: {
                            Text("Tap a category to classify each payment")
                        }
                    }
                }
            }
            .navigationTitle("Unclassified")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(item: $editing) { TxnEditor(mode: .edit($0)) }
        }
    }

    private func assign(_ txn: Txn, to category: SpendCategory) {
        withAnimation(.snappy) {
            txn.category = category
            context.commit()
        }
    }
}
