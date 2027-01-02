import PhotosUI
import SwiftData
import SwiftUI
import UserNotifications

struct BillEditor: View {
    enum Mode: Identifiable {
        case new, edit(Bill)
        var id: String { if case .edit(let bill) = self { bill.id.uuidString } else { "new" } }
    }

    let mode: Mode
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \SpendCategory.sortOrder) private var categories: [SpendCategory]
    @State private var selectedCompanyID: String?
    @State private var name = ""
    @State private var amount = ""
    @State private var isEstimate = false
    @State private var frequency = Frequency.monthly
    @State private var nextDue = Date.now.calendarDay
    @State private var category: SpendCategory?
    @State private var remind: Int? = 2
    @State private var customIconSymbol = "doc.text.fill"
    @State private var customIconColorHex = "D49B27"
    @State private var customLogoData: Data?
    @State private var photoItem: PhotosPickerItem?
    @State private var showCompanyPicker = false
    @State private var notificationsDenied = false
    @FocusState private var nameFocused: Bool

    private var existing: Bill? { if case .edit(let bill) = mode { bill } else { nil } }
    private var selectedCompany: BillCompany? { CompanyCatalog.company(for: selectedCompanyID) }
    private var trimmedName: String { name.trimmingCharacters(in: .whitespaces) }
    private var parsed: Decimal? { Decimal(typed: amount).flatMap { $0 > 0 ? $0 : nil } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button { showCompanyPicker = true } label: {
                        HStack(spacing: 12) {
                            logoPreview(size: 32)
                            Text("Company").foregroundStyle(Color.primary)
                            Spacer()
                            Text(selectedCompany?.name ?? "Other")
                                .foregroundStyle(.secondary)
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    TextField(selectedCompany == nil ? "Company or bill name" : "Bill name", text: $name)
                        .focused($nameFocused)
                        .accessibilityLabel("Name")
                    AmountField(label: "Amount", text: $amount)
                    Toggle("Amount varies", isOn: $isEstimate)
                    CategoryPicker(selection: $category, categories: categories, allowsNone: false)
                }

                if selectedCompany == nil {
                    Section("Logo") {
                        HStack(spacing: 12) {
                            logoPreview(size: 44)
                            PhotosPicker(selection: $photoItem, matching: .images) {
                                Text(customLogoData == nil ? "Upload Custom Image" : "Change Image")
                            }
                            if customLogoData != nil {
                                Spacer()
                                Button("Remove", role: .destructive) {
                                    customLogoData = nil
                                    photoItem = nil
                                }
                                .font(.subheadline)
                            }
                        }

                        if customLogoData == nil {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 38))], spacing: 8) {
                                ForEach(CompanyCatalog.genericColors, id: \.self) { hex in
                                    Button { customIconColorHex = hex } label: {
                                        Circle().fill(Color(hex: hex)).frame(width: 28, height: 28)
                                            .overlay {
                                                if hex == customIconColorHex {
                                                    Image(systemName: "checkmark").font(.caption2.bold()).foregroundStyle(.white)
                                                }
                                            }
                                            .frame(width: 36, height: 36)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 40))], spacing: 8) {
                                ForEach(CompanyCatalog.genericSymbols, id: \.self) { symbol in
                                    Button { customIconSymbol = symbol } label: {
                                        Image(systemName: symbol)
                                            .frame(width: 38, height: 38)
                                            .foregroundStyle(symbol == customIconSymbol ? .white : .primary)
                                            .background(symbol == customIconSymbol ? Color(hex: customIconColorHex) : .clear, in: .circle)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }

                Section {
                    DatePicker("Next due", selection: $nextDue, displayedComponents: .date)
                    Picker("Repeats", selection: $frequency) { ForEach(Frequency.allCases) { Text($0.label).tag($0) } }
                }
                Section {
                    Picker("Remind me", selection: $remind) {
                        Text("Never").tag(Int?.none)
                        Text("On the due date").tag(Int?(0))
                        Text("1 day before").tag(Int?(1))
                        ForEach([2, 3, 5, 7], id: \.self) { Text("\($0) days before").tag(Int?($0)) }
                    }
                    if notificationsDenied, remind != nil {
                        Button("Turn On Notifications in Settings") {
                            if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
                        }
                    }
                } footer: {
                    if notificationsDenied, remind != nil {
                        Text("Notifications are off for SpendWise, so this reminder won't appear.")
                    } else if let remind, remind > 0 {
                        Text("You'll also get a reminder on the due date if the bill is still unpaid.")
                    }
                }
            }
            .navigationTitle(existing == nil ? "New Bill" : "Edit Bill")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(trimmedName.isEmpty || parsed == nil)
                }
            }
            .sheet(isPresented: $showCompanyPicker) {
                CompanyPickerView(selectedID: $selectedCompanyID) { picked in
                    let previousName = CompanyCatalog.company(for: selectedCompanyID)?.name
                    selectedCompanyID = picked?.id
                    if let picked {
                        if trimmedName.isEmpty || name == previousName { name = picked.name }
                    } else if name == previousName {
                        name = ""
                    }
                }
            }
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let resized = Self.downscaleLogo(data) {
                        customLogoData = resized
                    }
                }
            }
        }
        .onAppear(perform: load)
        .task {
            notificationsDenied = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
        }
    }

    @ViewBuilder
    private func logoPreview(size: CGFloat) -> some View {
        if let company = selectedCompany {
            Image(company.assetName)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(.circle)
        } else if let customLogoData, let uiImage = UIImage(data: customLogoData) {
            Image(uiImage: uiImage)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(.circle)
        } else {
            Image(systemName: customIconSymbol)
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(Color(hex: customIconColorHex), in: .circle)
        }
    }

    private func load() {
        guard let existing else {
            nameFocused = true
            category = categories.first(where: \.isBills)
            return
        }
        selectedCompanyID = existing.companyID
        name = existing.name
        amount = existing.amount.editable
        isEstimate = existing.isEstimate
        frequency = existing.frequency
        nextDue = existing.nextUnpaid
        category = existing.category ?? categories.first(where: \.isBills)
        remind = existing.remindDaysBefore
        customIconSymbol = existing.customIconSymbol ?? "doc.text.fill"
        customIconColorHex = existing.customIconColorHex ?? "D49B27"
        customLogoData = existing.customLogoData
    }

    private func save() {
        guard let parsed else { return }
        if let existing {
            existing.reschedule(nextDue: nextDue, frequency: frequency)
            apply(to: existing, amount: parsed)
        } else {
            let bill = Bill(name: trimmedName, amount: parsed, frequency: frequency, anchorDate: nextDue)
            context.insert(bill)
            apply(to: bill, amount: parsed)
        }
        guard context.commit() else { return }
        dismiss()
        if remind != nil {
            Task {
                if await Reminders.requestPermission() { Reminders.sync(context) }
            }
        }
    }

    private func apply(to bill: Bill, amount: Decimal) {
        bill.name = trimmedName
        bill.amount = amount
        bill.isEstimate = isEstimate
        bill.category = category
        bill.remindDaysBefore = remind
        bill.companyID = selectedCompanyID
        if selectedCompanyID == nil {
            bill.customLogoData = customLogoData
            bill.customIconSymbol = customLogoData == nil ? customIconSymbol : nil
            bill.customIconColorHex = customLogoData == nil ? customIconColorHex : nil
        } else {
            bill.customLogoData = nil
            bill.customIconSymbol = nil
            bill.customIconColorHex = nil
        }
    }

    private static func downscaleLogo(_ data: Data) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let side: CGFloat = 180
        let scale = max(side / image.size.width, side / image.size.height)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side))
        let cropped = renderer.image { _ in
            image.draw(in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height))
        }
        return cropped.pngData() ?? cropped.jpegData(compressionQuality: 0.85)
    }
}

private struct CompanyPickerView: View {
    @Binding var selectedID: String?
    let onPick: (BillCompany?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    private var filtered: [BillCompany] {
        let query = search.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return CompanyCatalog.all }
        return CompanyCatalog.all.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        onPick(nil)
                        dismiss()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "square.grid.2x2.fill")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Color.onAccent)
                                .frame(width: 34, height: 34)
                                .background(Color.accentColor, in: .circle)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Other").foregroundStyle(Color.primary)
                                Text("Type any company name & pick or upload a logo")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if selectedID == nil {
                                Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                            }
                        }
                    }
                }

                ForEach(BillCompany.Group.allCases) { group in
                    let items = filtered.filter { $0.group == group }
                    if !items.isEmpty {
                        Section(group.rawValue) {
                            ForEach(items) { company in
                                Button {
                                    onPick(company)
                                    dismiss()
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(company.assetName)
                                            .resizable()
                                            .scaledToFill()
                                            .frame(width: 34, height: 34)
                                            .clipShape(.circle)
                                        Text(company.name).foregroundStyle(Color.primary)
                                        Spacer()
                                        if selectedID == company.id {
                                            Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .searchable(text: $search, prompt: "Search companies")
            .navigationTitle("Select Company")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }
}

extension Bill {
    /// Moves the anchor only when the schedule really changed. Re-anchoring a bill due on the 31st
    /// while its next date is February 28 would otherwise move it to the 28th for good.
    func reschedule(nextDue: Date, frequency newFrequency: Frequency) {
        guard newFrequency != frequency || !nextDue.isSameDay(as: nextUnpaid) else { return }
        frequency = newFrequency
        anchorDate = nextDue.calendarDay
    }
}
