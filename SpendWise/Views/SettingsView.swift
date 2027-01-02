import SwiftData
import SwiftUI

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(SettingsKey.appearance) private var appearance = Appearance.system
    @AppStorage(SettingsKey.reminderMinutes) private var reminderMinutes = SettingsKey.defaultReminderMinutes
    @AppStorage(SettingsKey.showAmounts) private var showAmounts = true
    @AppStorage(SettingsKey.appLock) private var lockEnabled = false
    @State private var exportFile: BackupFile?
    @State private var exporting = false
    @State private var importing = false
    @State private var importingStatement = false
    @State private var pendingRestore: Backup?
    @State private var confirmErase = false
    @State private var message: String?

    private var reminderTime: Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: reminderMinutes / 60, minute: reminderMinutes % 60, second: 0, of: .now) ?? .now
        } set: {
            let parts = Calendar.current.dateComponents([.hour, .minute], from: $0)
            reminderMinutes = (parts.hour ?? 9) * 60 + (parts.minute ?? 0)
            Reminders.sync(context)
        }
    }

    private var isDark: Binding<Bool> {
        Binding { appearance == .system ? colorScheme == .dark : appearance == .dark } set: { appearance = $0 ? .dark : .light }
    }

    private var matchesSystem: Binding<Bool> {
        Binding { appearance == .system } set: { appearance = $0 ? .system : colorScheme == .dark ? .dark : .light }
    }

    private var lockBinding: Binding<Bool> {
        Binding { lockEnabled } set: { newValue in
            Task {
                if await AppLock.authenticate(reason: newValue ? "Turn on app lock" : "Turn off app lock") { lockEnabled = newValue }
            }
        }
    }

    var body: some View {
        NavigationStack {
            Form { Group {
                Section("Appearance") {
                    Toggle("Dark mode", isOn: isDark)
                    Toggle("Match iPhone setting", isOn: matchesSystem)
                }
                Section("Budget") {
                    NavigationLink("Categories") { CategoriesView() }
                }
                Section("Bill reminders") {
                    DatePicker("Time of day", selection: reminderTime, displayedComponents: .hourAndMinute)
                    Toggle("Show amounts", isOn: $showAmounts)
                        .onChange(of: showAmounts) { Reminders.sync(context) }
                }
                Section {
                    NavigationLink { WalletAutomationView() } label: {
                        Label("Log Apple Pay Taps (Shortcuts)", systemImage: "wallet.pass")
                    }
                } header: {
                    Text("Apple Pay")
                } footer: {
                    Text("Automatically log in-person Apple Pay taps with your DCU card into Unclassified. Works on-device through Shortcuts — no bank login.")
                }
                Section {
                    Toggle("Require Face ID", isOn: lockBinding)
                } header: {
                    Text("Privacy")
                } footer: {
                    Text("Your data is stored only on this iPhone. SpendWise has no account and never connects to the internet.")
                }
                Section {
                    Button("Import DCU Statement (CSV / QFX)") { importingStatement = true }
                        .fileImporter(isPresented: $importingStatement, allowedContentTypes: StatementImport.allowedTypes) { importStatement($0) }
                    Button("Export Backup") { export() }
                    Button("Restore from Backup") { importing = true }
                        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { readBackup($0) }
                    Button("Erase All Data", role: .destructive) { confirmErase = true }
                } header: {
                    Text("Your data")
                } footer: {
                    Text("Deleting the app deletes your data, so export a backup first. The backup file isn't encrypted.")
                }
            }.listRowBackground(Color.card) }
            .scrollContentBackground(.hidden)
            .background(Color.canvas)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .fileExporter(isPresented: $exporting, document: exportFile, contentType: .json, defaultFilename: backupName) { result in
                if case .failure(let error) = result { message = error.localizedDescription }
            }
            .alert("Replace all data?", isPresented: Binding(get: { pendingRestore != nil }, set: { if !$0 { pendingRestore = nil } }), presenting: pendingRestore) { backup in
                Button("Replace", role: .destructive) { restore(backup) }
                Button("Cancel", role: .cancel) {}
            } message: { backup in
                Text("This backup has \(backup.transactions.count) transactions and \(backup.bills.count) bills. It replaces everything in the app now.")
            }
            .alert("Erase all data?", isPresented: $confirmErase) {
                Button("Erase", role: .destructive, action: erase)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This deletes every transaction, bill and category, and your monthly income. It can't be undone.")
            }
            .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) { Button("OK") {} }
        }
    }

    private var backupName: String {
        "SpendWise-Backup-" + Date.now.formatted(.iso8601.year().month().day())
    }

    private func export() {
        do {
            exportFile = BackupFile(data: try Backup(context).encoded())
            exporting = true
        } catch {
            message = error.localizedDescription
        }
    }

    private func readBackup(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            pendingRestore = try Backup(data: Data(contentsOf: url))
        } catch {
            message = error.localizedDescription
        }
    }

    private func importStatement(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let entries = try StatementImport.parse(data: Data(contentsOf: url), filename: url.lastPathComponent)
            let outcome = try StatementImport.importEntries(entries, into: context)
            message = outcome.summary
        } catch {
            message = error.localizedDescription
        }
    }

    private func restore(_ backup: Backup) {
        do {
            try backup.restore(into: context)
            Reminders.sync(context)
            message = "Backup restored."
        } catch {
            message = error.localizedDescription
        }
    }

    private func erase() {
        do {
            try context.deleteEverything()
            try context.save()
            try Seed.prepareCategories(context)
            try context.save()
            Reminders.sync(context)
        } catch {
            context.rollback()
            message = error.localizedDescription
        }
    }
}

private struct CategoriesView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \SpendCategory.sortOrder) private var categories: [SpendCategory]
    @State private var editing: SpendCategory?
    @State private var adding = false
    @State private var deleting: SpendCategory?

    var body: some View {
        List {
            ForEach(categories) { category in
                Button { editing = category } label: {
                    HStack(spacing: 12) {
                        CategoryIcon(category: category, size: 32)
                        Text(category.name).foregroundStyle(Color.primary)
                    }
                }
                .swipeActions {
                    if !category.isBills {
                        Button("Delete", systemImage: "trash") { deleting = category }.tint(.red)
                    }
                }
            }
            .onMove { source, destination in
                var ordered = categories
                ordered.move(fromOffsets: source, toOffset: destination)
                for (index, category) in ordered.enumerated() { category.sortOrder = index }
                context.commit()
            }
            .listRowBackground(Color.card)
        }
        .scrollContentBackground(.hidden)
        .background(Color.canvas)
        .navigationTitle("Categories")
        .toolbar {
            EditButton()
            Button("Add category", systemImage: "plus") { adding = true }
        }
        .sheet(item: $editing) { CategoryEditor(existing: $0, nextOrder: 0) }
        .sheet(isPresented: $adding) { CategoryEditor(existing: nil, nextOrder: (categories.map(\.sortOrder).max() ?? -1) + 1) }
        .alert("Delete \(deleting?.name ?? "category")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { category in
            Button("Delete", role: .destructive) {
                context.delete(category)
                context.commit()
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Its transactions and bills stay and become uncategorized.")
        }
    }
}

struct CategoryEditor: View {
    let existing: SpendCategory?
    let nextOrder: Int
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var symbol = "tag.fill"
    @State private var colorHex = Self.colors[0]
    @Query private var categories: [SpendCategory]

    private static let symbols = [
        "tag.fill", "cart.fill", "fork.knife", "cup.and.saucer.fill", "car.fill", "fuelpump.fill", "tram.fill", "airplane",
        "bag.fill", "tshirt.fill", "gift.fill", "popcorn.fill", "gamecontroller.fill", "play.rectangle.fill", "music.note", "book.fill",
        "heart.fill", "cross.case.fill", "dumbbell.fill", "pawprint.fill", "house.fill", "bolt.fill", "drop.fill", "wifi",
        "phone.fill", "graduationcap.fill", "figure.and.child.holdinghands", "wrench.and.screwdriver.fill", "shield.fill", "creditcard.fill",
        "banknote.fill", "ellipsis.circle.fill",
    ]
    private static let colors = ["3F7FE0", "F2A93B", "8E5FD6", "E65FA8", "E5533D", "2CA6B8", "9A6B45", "2F4B8F", "B8326B", "5B6270"]

    private var trimmed: String { name.trimmingCharacters(in: .whitespaces) }

    private var customColor: Binding<Color> {
        Binding(
            get: { Color(hex: colorHex) },
            set: { newColor in
                let ui = UIColor(newColor)
                var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
                if ui.getRed(&r, green: &g, blue: &b, alpha: &a) {
                    colorHex = String(format: "%02X%02X%02X", Int(round(r * 255)), Int(round(g * 255)), Int(round(b * 255)))
                }
            }
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                    .accessibilityLabel("Name")
                Section("Color") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 44))], spacing: 8) {
                        ForEach(Array(Self.colors.enumerated()), id: \.element) { index, hex in
                            Button { colorHex = hex } label: {
                                Circle().fill(Color(hex: hex)).frame(width: 34, height: 34)
                                    .overlay { if hex == colorHex { Image(systemName: "checkmark").font(.footnote.bold()).foregroundStyle(.white) } }
                                    .frame(width: 44, height: 44)
                            }
                            .accessibilityLabel("Color \(index + 1)")
                            .accessibilityAddTraits(hex == colorHex ? .isSelected : [])
                        }
                    }
                    .buttonStyle(.plain)
                    ColorPicker("Custom color", selection: customColor, supportsOpacity: false)
                }
                Section("Icon") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 44))], spacing: 8) {
                        ForEach(Self.symbols, id: \.self) { item in
                            Button { symbol = item } label: {
                                Image(systemName: item)
                                    .frame(width: 44, height: 44)
                                    .foregroundStyle(item == symbol ? .white : .primary)
                                    .background(item == symbol ? Color(hex: colorHex) : .clear, in: .circle)
                            }
                            .accessibilityAddTraits(item == symbol ? .isSelected : [])
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .navigationTitle(existing == nil ? "New Category" : "Edit Category")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(trimmed.isEmpty) }
            }
        }
        .onAppear {
            guard let existing else {
                colorHex = Self.colors.first { hex in !categories.contains { $0.colorHex == hex } } ?? Self.colors[0]
                return
            }
            name = existing.name
            symbol = existing.symbol
            colorHex = existing.colorHex
        }
    }

    private func save() {
        if let existing {
            existing.name = trimmed
            existing.symbol = symbol
            existing.colorHex = colorHex
        } else {
            context.insert(SpendCategory(name: trimmed, symbol: symbol, colorHex: colorHex, sortOrder: nextOrder))
        }
        if context.commit() { dismiss() }
    }
}
