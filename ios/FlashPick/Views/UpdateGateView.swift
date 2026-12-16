import SwiftUI

/// Forced / suggested update dialog shown over the whole app when Remote Config asks for one.
/// A forced update covers the app and cannot be dismissed; tapping update opens the App Store
/// and the dialog stays until the app is updated.
struct UpdateGateView: View {
    let prompt: UpdatePrompt
    let texts: UpdateTexts
    let onUpdate: () -> Void
    let onLater: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(prompt.forced ? 0.78 : 0.6)
                .ignoresSafeArea()
                // Swallow taps so nothing behind a forced dialog can be used.
                .contentShape(Rectangle())
                .onTapGesture { if !prompt.forced { onLater() } }
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 12) {
                Text("UPDATE · v\(prompt.targetVersion)")
                    .font(FlashPickFont.mono(12))
                    .foregroundStyle(prompt.forced ? FlashPickColors.neonVolt : FlashPickColors.electricCyan)

                Text(prompt.forced ? texts.forceTitle : texts.optionalTitle)
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(FlashPickColors.textPrimary)

                Text(prompt.forced ? texts.forceMessage : texts.optionalMessage)
                    .font(.system(size: 15))
                    .foregroundStyle(FlashPickColors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)

                VStack(spacing: 6) {
                    if !prompt.storeURL.isEmpty {
                        Button(action: onUpdate) {
                            Text(texts.updateButton)
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(FlashPickColors.onNeonVolt)
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .background(FlashPickColors.neonVolt, in: RoundedRectangle(cornerRadius: 14))
                        }
                        .accessibilityIdentifier("update_primary_button")
                    }
                    if !prompt.forced {
                        Button(action: onLater) {
                            Text(texts.laterButton)
                                .font(.system(size: 15))
                                .foregroundStyle(FlashPickColors.textSecondary)
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .accessibilityIdentifier("update_later_button")
                    }
                }
                .padding(.top, 2)
            }
            .padding(22)
            .background(FlashPickColors.obsidianSurfaceContainer, in: RoundedRectangle(cornerRadius: 24))
            .overlay(
                RoundedRectangle(cornerRadius: 24)
                    .stroke(prompt.forced ? FlashPickColors.neonVolt.opacity(0.6) : FlashPickColors.obsidianBorder, lineWidth: 1)
            )
            .frame(maxWidth: 420)
            .padding(.horizontal, 28)
            .accessibilityIdentifier("update_dialog")
        }
        // VoiceOver stays inside the dialog instead of reaching the controls behind it.
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .transition(.opacity)
    }
}
