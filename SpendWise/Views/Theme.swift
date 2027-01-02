import SwiftUI

extension Color {
    init(hex: String) {
        let value = UInt32(hex, radix: 16) ?? 0x8A8F98
        self.init(.sRGB, red: Double(value >> 16 & 255) / 255, green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255)
    }

    private static func adaptive(light: UIColor, dark: String) -> Color {
        let dark = UIColor(Color(hex: dark))
        return Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }

    /// Dark mode uses warm near-blacks, to match the black and gold headers.
    static let canvas = adaptive(light: .systemGroupedBackground, dark: "0C0B0A")
    static let card = adaptive(light: .secondarySystemGroupedBackground, dark: "1E1B17")
    /// Text on the accent color, which is dark gold in light mode and bright gold in dark mode.
    static let onAccent = adaptive(light: .white, dark: "000000")
    static let track = Color(.systemFill)
    static let gold = Color(hex: "F2C14E")
    /// Income not yet spent.
    static let remaining = Color(hex: "3DAA5E")
    static let positive = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.45, green: 0.80, blue: 0.55, alpha: 1) : UIColor(red: 0.13, green: 0.45, blue: 0.25, alpha: 1) })
}

/// Horizontal only, so the fixed header and the scrolling area behind the first card join without a seam.
struct BrandGradient: View {
    var body: some View {
        LinearGradient(colors: [Color(hex: "0A0A0B"), Color(hex: "261C09")], startPoint: .leading, endPoint: .trailing)
    }
}

/// Screen layout with a fixed header. With `gradientDepth`, the gradient continues behind the top of the scrolling content.
struct Screen<Trailing: View, Header: View, Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    let title: String
    var gradientDepth: CGFloat?
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var header: Header
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                ZStack {
                    Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                    HStack {
                        Spacer()
                        trailing.frame(minWidth: 44, minHeight: 44)
                    }
                    .labelStyle(.iconOnly)
                    .font(.title3)
                }
                .padding(.horizontal, 10)
                header
            }
            .foregroundStyle(gradientDepth == nil ? Color.primary : .white)
            .tint(gradientDepth == nil ? Color.accentColor : Color.gold)
            .background {
                Group {
                    if gradientDepth == nil { Color.card } else { BrandGradient() }
                }
                .ignoresSafeArea(edges: .top)
            }
            .zIndex(1)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) { content }
                    .padding(.horizontal, 16)
                    .padding(.top, 14)
                    .padding(.bottom, 32)
                    .frame(maxWidth: .infinity)
                    .background(alignment: .top) {
                        if let gradientDepth {
                            BrandGradient()
                                .mask {
                                    // In light mode the edge sits behind a card. On the near-black canvas it would show as a hard line.
                                    VStack(spacing: 0) {
                                        Color.black
                                        LinearGradient(colors: [.black, colorScheme == .dark ? .clear : .black], startPoint: .top, endPoint: .bottom)
                                            .frame(height: gradientDepth)
                                    }
                                }
                                .frame(height: gradientDepth + 1000)
                                .offset(y: -1000)
                        }
                    }
            }
        }
        .background(Color.canvas)
    }
}

extension View {
    func card(padding: CGFloat = 16) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.card, in: .rect(cornerRadius: 20))
            .shadow(color: .black.opacity(0.05), radius: 8, y: 2)
    }
}

struct SectionLabel: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(.caption.weight(.semibold)).kerning(0.8)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6).padding(.top, 6)
            .accessibilityAddTraits(.isHeader)
    }
}

struct CategoryIcon: View {
    let category: SpendCategory?
    var fallback = "questionmark"
    var size: CGFloat = 40
    var body: some View {
        Image(systemName: category?.symbol ?? fallback)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Color(hex: category?.colorHex ?? "8A8F98"), in: .circle)
            .accessibilityHidden(true)
    }
}

struct BillIcon: View {
    let bill: Bill
    var size: CGFloat = 40
    var body: some View {
        if let company = CompanyCatalog.company(for: bill.companyID) {
            Image(company.assetName)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(.circle)
                .overlay { Circle().strokeBorder(.primary.opacity(0.08), lineWidth: 0.5) }
                .accessibilityHidden(true)
        } else if let data = bill.customLogoData, let uiImage = UIImage(data: data) {
            Image(uiImage: uiImage)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(.circle)
                .overlay { Circle().strokeBorder(.primary.opacity(0.08), lineWidth: 0.5) }
                .accessibilityHidden(true)
        } else if let symbol = bill.customIconSymbol {
            Image(systemName: symbol)
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(Color(hex: bill.customIconColorHex ?? "D49B27"), in: .circle)
                .accessibilityHidden(true)
        } else {
            CategoryIcon(category: bill.category, fallback: "doc.text.fill", size: size)
        }
    }
}

/// Two-option tab strip with an underline.
struct UnderlineTabs<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var selection: Value
    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.0) { value, label in
                Button { withAnimation(.snappy) { selection = value } } label: {
                    VStack(spacing: 10) {
                        Text(label).font(.subheadline.weight(.semibold))
                        Rectangle().frame(height: 3).opacity(selection == value ? 1 : 0.15)
                    }
                    .padding(.top, 10)
                    .frame(maxWidth: .infinity)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == value ? .isSelected : [])
            }
        }
    }
}

struct AmountField: View {
    let label: String
    @Binding var text: String
    @FocusState private var focused: Bool
    var body: some View {
        LabeledContent(label) {
            HStack(spacing: 4) {
                Text(Locale.current.currencySymbol ?? "$").foregroundStyle(.secondary)
                TextField("0", text: $text)
                    .keyboardType(.decimalPad)
                    .focused($focused)
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: text.isEmpty, vertical: false)
                    .frame(minWidth: 40)
                    .accessibilityLabel(label)
            }
        }
        .contentShape(.rect)
        .onTapGesture { focused = true }
    }
}

struct CategoryPicker: View {
    @Binding var selection: SpendCategory?
    let categories: [SpendCategory]
    var allowsNone = true
    var body: some View {
        Picker("Category", selection: $selection) {
            if allowsNone || selection == nil { Text("None").tag(SpendCategory?.none) }
            ForEach(categories) { Label($0.name, systemImage: $0.symbol).tag(Optional($0)) }
        }
    }
}
