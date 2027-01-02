import SwiftUI

/// One-time Shortcuts setup for logging in-person Apple Pay taps into Unclassified, all on-device.
struct WalletAutomationView: View {
    private let steps = [
        "Open the Shortcuts app, tap Automation, then + to create a new automation.",
        "Choose Transaction. On iOS 26 and newer, this trigger may be listed as Wallet.",
        "Select your DCU card, choose Run Immediately, then tap Next.",
        "Tap New Blank Automation, then Add Action and search for SpendWise.",
        "Add “Log Apple Pay Purchase”.",
        "Tap Amount, choose Select Variable, then Transaction → Amount.",
        "Set Merchant the same way to Transaction → Merchant, and Card to Transaction → Card or Pass.",
        "Save the automation, then make a small test tap purchase and check Budget → Unclassified.",
    ]

    var body: some View {
        List { Group {
            Section {
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .top, spacing: 12) {
                        Text("\(index + 1)")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(Color.onAccent)
                            .frame(width: 26, height: 26)
                            .background(Color.accentColor, in: .circle)
                            .accessibilityHidden(true)
                        Text(step)
                    }
                    .padding(.vertical, 2)
                }
            } header: {
                Text("One-time setup in Shortcuts")
            } footer: {
                Text("Open SpendWise once after updating, so Shortcuts can find the SpendWise action.")
            }

            Section("What gets logged") {
                Text("Every tap with the selected card is added to Budget → Unclassified right away, with the merchant, amount and date.")
                Text("Classify each payment with a category chip, just like imported statement payments.")
                Text("If the automation fires twice for one tap, the second copy is ignored.")
            }

            Section {
                Text("• Physical card swipes or chip inserts")
                Text("• Online and in-app Apple Pay purchases")
                Text("• Subscriptions and other recurring charges")
            } header: {
                Text("Not captured by Wallet taps")
            } footer: {
                Text("Import a DCU statement (CSV/QFX) for those. SpendWise skips purchases it already logged from a tap, so nothing is counted twice.")
            }
        }.listRowBackground(Color.card) }
        .scrollContentBackground(.hidden)
        .background(Color.canvas)
        .navigationTitle("Apple Pay Taps")
    }
}
