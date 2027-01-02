import SwiftUI

struct SplashView: View {
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer()

                VStack(spacing: 16) {
                    Image("SpendWiseLogo")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 148, height: 148)
                        .accessibilityHidden(true)

                    Text("SpendWise")
                        .font(.largeTitle.weight(.bold))
                        .foregroundStyle(.white)
                }

                Spacer()

                VStack(spacing: 10) {
                    Text("Created by GS101 Enterprise")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white.opacity(0.75))

                    Image("GS101Logo")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 56, height: 56)
                        .accessibilityHidden(true)
                }
                .padding(.bottom, 36)
            }
            .padding(.horizontal, 24)
        }
        .statusBarHidden(false)
    }
}
