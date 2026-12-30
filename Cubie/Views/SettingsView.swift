import SwiftUI

enum Appearance: String, CaseIterable {
    case system = "System", light = "Light", dark = "Dark"
    var style: UIUserInterfaceStyle {
        switch self {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
    }
}

// A sheet has its own SwiftUI presentation preferences. Apply the user's
// choice to this window so both the sheet and its presenter update together.
struct WindowAppearance: UIViewRepresentable {
    @AppStorage("appearance") private var appearance = Appearance.system

    final class Anchor: UIView {
        var style: UIUserInterfaceStyle = .unspecified {
            didSet { apply() }
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            apply()
        }

        private func apply() {
            if let window, window.overrideUserInterfaceStyle != style {
                window.overrideUserInterfaceStyle = style
            }
        }
    }

    func makeUIView(context: Context) -> Anchor { Anchor() }

    func updateUIView(_ view: Anchor, context: Context) {
        view.style = appearance.style
    }
}

struct SettingsView: View {
    @AppStorage("appearance") private var appearance = Appearance.system
    @AppStorage("autoCapture") private var automatic = true
    @Environment(\.dismiss) private var dismiss
    @State private var guide = false

    var body: some View {
        NavigationStack {
            List {
                Section("Appearance") {
                    HStack(spacing: 12) {
                        ForEach(Appearance.allCases, id: \.self) { choice in
                            Button { appearance = choice } label: {
                                VStack(spacing: 9) {
                                    sample(choice)
                                    Text(choice.rawValue).font(.subheadline.weight(.medium))
                                        .foregroundStyle(Color.ink)
                                    Image(systemName: appearance == choice ? "checkmark.circle.fill" : "circle")
                                        .font(.title3)
                                        .foregroundStyle(appearance == choice ? Color.link : Color.secondary)
                                }
                                .frame(maxWidth: .infinity)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(choice.rawValue)
                            .accessibilityAddTraits(appearance == choice ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 8)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                }
                Section {
                    Toggle(isOn: $automatic) {
                        Label("Auto capture", systemImage: "camera.viewfinder")
                    }.tint(Color.accent)
                } footer: {
                    Text(automatic ? "Hold each face steady to scan it." : "Tap the shutter to scan each face.")
                }
                Section {
                    Button { guide = true } label: {
                        HStack {
                            Label("Cubie guide", systemImage: "book")
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
                        }
                    }
                }
            }
            .pureBlackList()
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                }
            }
            .sheet(isPresented: $guide) { HelpView() }
        }
    }

    private func sample(_ choice: Appearance) -> some View {
        ZStack {
            HStack(spacing: 0) {
                if choice != .dark { Studio().environment(\.colorScheme, .light) }
                if choice != .light { Color.black }
            }
            VStack(spacing: 7) {
                CubeArt(cube: CubeRenderer.displayCube, yaw: -0.65, pitch: 0.56)
                    .frame(width: 54, height: 54)
                Capsule().fill(Color.accent).frame(width: 46, height: 6)
            }
        }
        .frame(maxWidth: 115).frame(height: 96)
        .clipShape(.rect(cornerRadius: 19))
        .overlay(RoundedRectangle(cornerRadius: 19).strokeBorder(
            appearance == choice ? Color.link : Color.secondary.opacity(0.25),
            lineWidth: appearance == choice ? 2 : 0.75))
        .accessibilityHidden(true)
    }
}

extension View {
    func pureBlackList() -> some View {
        scrollContentBackground(.hidden)
            .background(Color(uiColor: UIColor {
                $0.userInterfaceStyle == .dark ? UIColor.black : UIColor.systemGroupedBackground
            }).ignoresSafeArea())
    }
}
