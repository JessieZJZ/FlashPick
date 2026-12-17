import SwiftUI

struct ScenarioRibbonView: View {
    let selectedScenario: ScenarioPreset
    var enabled: Bool = true
    let onSelect: (ScenarioPreset) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(ScenarioPreset.allCases) { preset in
                    let isSelected = preset == selectedScenario
                    Button {
                        if enabled {
                            onSelect(preset)
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: preset.sfSymbol)
                                .font(.system(size: 15, weight: .semibold))
                                .frame(width: 18, height: 18)
                            Text(preset.title)
                                .font(FlashPickFont.grotesk(14, weight: isSelected ? .bold : .medium))
                        }
                        .foregroundStyle(isSelected ? FlashPickColors.electricCyan : FlashPickColors.textSecondary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .frame(minHeight: 48)
                        .background(
                            Capsule()
                                .fill(
                                    isSelected
                                    ? FlashPickColors.electricCyan.opacity(0.16)
                                    : FlashPickColors.obsidianSurfaceContainer.opacity(0.86)
                                )
                        )
                        .overlay(
                            Capsule()
                                .stroke(
                                    isSelected ? FlashPickColors.electricCyan : FlashPickColors.obsidianBorder,
                                    lineWidth: isSelected ? 1.5 : 1
                                )
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(!enabled)
                    .opacity(enabled ? 1 : 0.5)
                    .animation(.easeInOut(duration: 0.2), value: isSelected)
                }
            }
            .padding(.horizontal, 16)
        }
    }
}
