import LocalAuthentication
import SwiftUI

/// Covers the app with its own window, because an overlay on the root view would sit beneath any open sheet.
@MainActor @Observable
final class AppLock {
    private(set) var isAuthenticating = false
    @ObservationIgnored private var isLocked = true
    @ObservationIgnored private var shouldPrompt = true
    @ObservationIgnored private var enabled = false
    @ObservationIgnored private var phase = ScenePhase.inactive
    @ObservationIgnored private var cover: UIWindow?
    @ObservationIgnored private weak var scene: UIWindowScene?

    func attach(to scene: UIWindowScene) {
        guard self.scene !== scene else { return }
        self.scene = scene
        refresh()
    }

    func phaseChanged(_ phase: ScenePhase, enabled: Bool) {
        self.phase = phase
        self.enabled = enabled
        if !enabled { isLocked = false }
        if phase == .background, enabled {
            isLocked = true
            shouldPrompt = true
        }
        refresh()
        // The Face ID sheet itself makes the app inactive and then active again, so only prompt once per return.
        if phase == .active, isLocked, shouldPrompt {
            shouldPrompt = false
            unlock()
        }
    }

    func unlock() {
        guard !isAuthenticating else { return }
        isAuthenticating = true
        Task {
            if await Self.authenticate(reason: "Unlock your budget") { isLocked = false }
            isAuthenticating = false
            refresh()
        }
    }

    private func refresh() {
        let visible = enabled && (isLocked || phase != .active)
        if visible, cover == nil, let scene {
            let window = UIWindow(windowScene: scene)
            window.windowLevel = .alert + 1
            window.rootViewController = UIHostingController(rootView: LockCover(lock: self))
            window.isHidden = false
            cover = window
        } else if !visible {
            cover?.isHidden = true
            cover = nil
        }
    }

    static func authenticate(reason: String) async -> Bool {
        do {
            return try await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        } catch let error as LAError where error.code == .passcodeNotSet {
            // With no passcode on the phone there is nothing to check, and refusing would lock the owner out for good.
            return true
        } catch {
            return false
        }
    }
}

private struct LockCover: View {
    let lock: AppLock
    var body: some View {
        ZStack {
            BrandGradient().ignoresSafeArea()
            VStack(spacing: 20) {
                Image(systemName: "lock.fill").font(.system(size: 44)).foregroundStyle(Color.gold).accessibilityHidden(true)
                Text("SpendWise").font(.title.bold())
                Button("Unlock") { lock.unlock() }
                    .buttonStyle(.bordered).controlSize(.large)
                    .disabled(lock.isAuthenticating)
            }
            .foregroundStyle(.white).tint(Color.gold)
        }
    }
}

struct WindowReader: UIViewRepresentable {
    let onScene: (UIWindowScene) -> Void

    final class Probe: UIView {
        var onScene: ((UIWindowScene) -> Void)?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let scene = window?.windowScene { onScene?(scene) }
        }
    }

    func makeUIView(context: Context) -> Probe {
        let view = Probe()
        view.onScene = onScene
        view.isUserInteractionEnabled = false
        return view
    }
    func updateUIView(_ view: Probe, context: Context) {}
}
