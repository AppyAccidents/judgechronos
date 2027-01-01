import SwiftUI

enum AppTheme {
    enum Colors {
        static let background: Color = themed("#0D0D0F", fallback: .black)
        static let primary: Color = themed("#00F5FF", fallback: .cyan)
        static let secondary: Color = themed("#FE8C10", fallback: .orange)

        static let accent = primary
        static let warning = secondary
        static let statusReady = primary
        static let statusWarning = secondary
        static let statusError = secondary
        static let subtleSurface = primary.opacity(0.12)
    }

    /// Spacing tokens — use these instead of magic number padding so the whole
    /// app scales together. Based on a 4-point grid.
    enum Spacing {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
    }

    /// Corner-radius tokens.
    enum Radius {
        static let s: CGFloat = 4
        static let m: CGFloat = 8
        static let l: CGFloat = 12
    }

    /// Opacity tokens — previously hand-coded at 0.1 / 0.2 / 0.7 / 0.8 across
    /// many views. Naming them makes intent clear and lets us tune together.
    enum Opacity {
        static let faint: Double = 0.1
        static let subtle: Double = 0.2
        static let muted: Double = 0.5
        static let prominent: Double = 0.7
        static let strong: Double = 0.85
    }
}

private extension AppTheme.Colors {
    static func themed(_ hex: String, fallback: Color) -> Color {
        Color(hex: hex) ?? fallback
    }
}

extension View {
    func appThemeRoot() -> some View {
        self
            .preferredColorScheme(.dark)
            .tint(AppTheme.Colors.accent)
            .fontDesign(.monospaced)
            .background(AppTheme.Colors.background)
    }
}

// MARK: - Toast System
/// Lightweight transient notification. Added here (not a new file) so the
/// xcodeproj didn't need to be edited. Use via `ToastCenter.shared.show(...)`
/// from anywhere, and `.toastOverlay()` on the root view to render them.

enum ToastKind {
    case success
    case info
    case warning
    case error

    var icon: String {
        switch self {
        case .success: return "checkmark.circle.fill"
        case .info:    return "info.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .error:   return "xmark.octagon.fill"
        }
    }

    var tint: Color {
        switch self {
        case .success: return .green
        case .info:    return .blue
        case .warning: return .orange
        case .error:   return .red
        }
    }
}

struct Toast: Identifiable, Equatable {
    let id = UUID()
    let kind: ToastKind
    let message: String
    let createdAt: Date = Date()

    static func == (lhs: Toast, rhs: Toast) -> Bool { lhs.id == rhs.id }
}

@MainActor
final class ToastCenter: ObservableObject {
    static let shared = ToastCenter()

    @Published private(set) var toasts: [Toast] = []

    /// Auto-dismiss delay for each toast. Short enough to not get in the way,
    /// long enough to register.
    private let dismissAfter: TimeInterval = 2.5

    private init() {}

    func show(_ kind: ToastKind, _ message: String) {
        let toast = Toast(kind: kind, message: message)
        toasts.append(toast)
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(self?.dismissAfter ?? 2.5) * 1_000_000_000)
            await MainActor.run { self?.dismiss(toast.id) }
        }
    }

    func success(_ message: String) { show(.success, message) }
    func info(_ message: String)    { show(.info, message) }
    func warning(_ message: String) { show(.warning, message) }
    func error(_ message: String)   { show(.error, message) }

    func dismiss(_ id: UUID) {
        toasts.removeAll { $0.id == id }
    }
}

struct ToastOverlay: View {
    @ObservedObject var center: ToastCenter = .shared

    var body: some View {
        VStack(spacing: 8) {
            Spacer()
            ForEach(center.toasts) { toast in
                HStack(spacing: 8) {
                    Image(systemName: toast.kind.icon)
                        .foregroundColor(toast.kind.tint)
                    Text(toast.message)
                        .font(.callout)
                        .foregroundColor(.primary)
                    Spacer(minLength: 8)
                    Button(action: { center.dismiss(toast.id) }) {
                        Image(systemName: "xmark")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Dismiss notification")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color(NSColor.controlBackgroundColor))
                        .shadow(color: .black.opacity(0.25), radius: 8, x: 0, y: 2)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(toast.kind.tint.opacity(0.4), lineWidth: 1)
                )
                .frame(maxWidth: 420)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(toast.message)")
            }
        }
        .padding(.bottom, 24)
        .padding(.horizontal, 24)
        .animation(.easeInOut(duration: 0.2), value: center.toasts)
        .allowsHitTesting(!center.toasts.isEmpty)
    }
}

extension View {
    /// Overlays transient toasts on top of the receiver. Apply once, on the
    /// root window view — usually right before/after `.appThemeRoot()`.
    func toastOverlay() -> some View {
        self.overlay(alignment: .bottom) { ToastOverlay() }
    }
}

// MARK: - Navigation Center
/// Singleton pub/sub for navigation intents. Menu bar commands can't reach
/// per-window `@State`, so they publish requests here and the `ContentView`
/// listens. Also used by the command palette (⌘K) so any future entry point
/// can route navigation through one place.
@MainActor
final class NavigationCenter: ObservableObject {
    static let shared = NavigationCenter()

    /// Bumped whenever a navigation request is published. Listeners observe
    /// this and react via `.onChange`. Using a counter + `pendingItem` lets
    /// the same item be requested multiple times in a row (e.g. ⌘K from the
    /// same screen) and still fire a change event.
    @Published private(set) var navigationTick: Int = 0
    private(set) var pendingItemRaw: String?

    @Published var showCommandPalette: Bool = false

    private init() {}

    func request(_ itemRaw: String) {
        pendingItemRaw = itemRaw
        navigationTick += 1
    }

    func openPalette() {
        showCommandPalette = true
    }
}

// MARK: - Permission Monitor
/// Polls `LocalDataStore.activityCapabilities` on a cadence so the UI can
/// react to Full Disk Access being revoked *after* launch. Without this,
/// users would silently stop getting new imports with no explanation.
/// Fires a toast exactly once per transition to avoid spamming.
@MainActor
final class PermissionMonitor: ObservableObject {
    static let shared = PermissionMonitor()

    @Published private(set) var fullDiskAccessLost: Bool = false

    private var timer: Timer?
    private weak var store: AnyObject?
    private var getRequiresFullDiskAccess: (() -> Bool)?

    private init() {}

    /// Starts monitoring. Store is held weakly so we don't create retain
    /// cycles if the caller goes away. The accessor closure is cheap; it
    /// reads a computed property on the ingestion provider.
    func start(store: AnyObject, requiresFullDiskAccess: @escaping () -> Bool) {
        self.store = store
        self.getRequiresFullDiskAccess = requiresFullDiskAccess
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.check() }
        }
        check()
    }

    func check() {
        guard let getter = getRequiresFullDiskAccess else { return }
        let newState = getter()
        guard newState != fullDiskAccessLost else { return }
        fullDiskAccessLost = newState
        if newState {
            ToastCenter.shared.error("Full Disk Access was revoked. New activity is not being imported — reopen System Settings to restore.")
        } else {
            ToastCenter.shared.success("Full Disk Access restored. Activity import resumed.")
        }
    }
}

// MARK: - Screen Header
/// Standard page header for detail views. Each screen (Calendar, Browser,
/// Reports, Favorites, Invoices…) previously reinvented an icon + title + action
/// layout; this consolidates the pattern so spacing and typography stay in
/// sync, and so VoiceOver consistently announces screen changes.
struct ScreenHeader<Trailing: View>: View {
    let title: String
    let systemImage: String
    let subtitle: String?
    @ViewBuilder let trailing: () -> Trailing

    init(
        title: String,
        systemImage: String,
        subtitle: String? = nil,
        @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }
    ) {
        self.title = title
        self.systemImage = systemImage
        self.subtitle = subtitle
        self.trailing = trailing
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: AppTheme.Spacing.m) {
            Image(systemName: systemImage)
                .font(.title2)
                .foregroundColor(.accentColor)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.title2)
                    .fontWeight(.semibold)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            Spacer()
            trailing()
        }
        .padding(.bottom, AppTheme.Spacing.s)
    }
}
