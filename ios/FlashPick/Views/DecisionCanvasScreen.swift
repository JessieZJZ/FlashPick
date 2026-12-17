import SwiftUI

struct DecisionCanvasScreen: View {
    @Bindable var viewModel: DecisionViewModel
    @State private var renamingCandidate: CandidateOption? = nil
    @State private var renameDraft: String = ""

    var body: some View {
        GeometryReader { geo in
            // Same breakpoint as Android `maxWidth >= 720.dp`: side panel on wide screens (iPad / landscape).
            if geo.size.width >= 720 {
                expandedLayout
            } else {
                compactLayout
            }
        }
        .background(FlashPickColors.obsidianBlack.ignoresSafeArea())
        .alert(
            renamingCandidate.map { "#\($0.indexNumber) 编辑候选项名称" } ?? "编辑候选项名称",
            isPresented: Binding(
                get: { renamingCandidate != nil },
                set: { if !$0 { renamingCandidate = nil } }
            )
        ) {
            TextField("输入选项名称", text: $renameDraft)
            Button("取消", role: .cancel) { renamingCandidate = nil }
            Button("保存") {
                if let target = renamingCandidate {
                    viewModel.renameCandidate(id: target.id, newLabel: renameDraft)
                }
                renamingCandidate = nil
            }
            .disabled(renameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    // MARK: - Layouts

    private var compactLayout: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                topActionBar
                    .padding(.horizontal, 12)

                // Always laid out (disabled while busy) so the canvas below keeps its height.
                ScenarioRibbonView(
                    selectedScenario: viewModel.selectedScenario,
                    enabled: !isBusyPhase
                ) { preset in
                    viewModel.selectScenario(preset)
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 10)
            .background(FlashPickColors.obsidianSurface.opacity(0.94).ignoresSafeArea(edges: .top))

            canvas
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            controlDeck
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .background(
                    UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26)
                        .fill(FlashPickColors.obsidianSurface)
                        .overlay(
                            UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26)
                                .stroke(FlashPickColors.obsidianBorder.opacity(0.8), lineWidth: 1)
                        )
                        .ignoresSafeArea(edges: .bottom)
                )
        }
    }

    private var expandedLayout: some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                canvas
                    .padding(16)
                    .frame(width: geo.size.width * 1.4 / 2.4)

                VStack(spacing: 0) {
                    topActionBar
                    ScenarioRibbonView(
                        selectedScenario: viewModel.selectedScenario,
                        enabled: !isBusyPhase
                    ) { preset in
                        viewModel.selectScenario(preset)
                    }
                    .padding(.top, 12)
                    Spacer(minLength: 12)
                    controlDeck
                }
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    UnevenRoundedRectangle(topLeadingRadius: 28, bottomLeadingRadius: 28)
                        .fill(FlashPickColors.obsidianSurface)
                        .overlay(
                            UnevenRoundedRectangle(topLeadingRadius: 28, bottomLeadingRadius: 28)
                                .stroke(FlashPickColors.obsidianBorder, lineWidth: 1)
                        )
                        .ignoresSafeArea(edges: [.trailing, .vertical])
                )
            }
        }
    }

    private var isBusyPhase: Bool {
        switch viewModel.phase {
        case .scanning, .drawing: return true
        default: return false
        }
    }

    // MARK: - Pieces

    @ViewBuilder
    private var canvas: some View {
        if let image = viewModel.capturedImage {
            InteractiveDecisionCanvasView(
                image: image,
                candidates: viewModel.candidates,
                focusedCandidateId: viewModel.focusedCandidateId,
                phase: viewModel.phase,
                onFocusCandidate: { viewModel.focusCandidate($0) },
                onClearFocus: { viewModel.clearFocus() },
                onAddManualCandidate: { nx, ny in viewModel.addManualCandidate(centerX: nx, centerY: ny) },
                onMoveCandidate: { id, dx, dy in viewModel.moveCandidate(id: id, deltaNx: dx, deltaNy: dy) },
                onResizeCandidate: { id, handle, dx, dy in viewModel.resizeCandidate(id: id, handle: handle, deltaNx: dx, deltaNy: dy) },
                onRequestRename: { option in
                    renameDraft = option.label
                    renamingCandidate = option
                },
                onRemoveCandidate: { viewModel.removeCandidate(id: $0) },
                onReturnToEditFromLocked: { viewModel.returnToEditFromLocked(focusId: $0) }
            )
            // Overlaid on the canvas so the canvas and the panel keep their size when the
            // message comes and goes (Android parity).
            .overlay(alignment: .top) { aiErrorBanner.padding(10) }
        }
    }

    @ViewBuilder
    private var aiErrorBanner: some View {
        if let err = viewModel.aiErrorMessage, !err.isEmpty, viewModel.phase == .readyToDraw {
            HStack(spacing: 4) {
                Text(err)
                    .font(FlashPickFont.grotesk(13))
                    .foregroundStyle(FlashPickColors.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("重试 AI 识别") {
                    viewModel.retryAiDetection()
                }
                .font(FlashPickFont.grotesk(14, weight: .bold))
                .foregroundStyle(FlashPickColors.neonVolt)
                .padding(.horizontal, 6)
                .frame(minHeight: 40)
                Button {
                    viewModel.dismissError()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(FlashPickColors.textPrimary)
                        .frame(width: 32, height: 32)
                }
                .accessibilityLabel("关闭提示")
            }
            .padding(.leading, 12)
            .padding(.trailing, 4)
            .padding(.vertical, 4)
            .background(FlashPickColors.errorContainerDark.opacity(0.95), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(FlashPickColors.errorNeonRed.opacity(0.7), lineWidth: 1))
            .shadow(color: .black.opacity(0.35), radius: 6, y: 2)
            .frame(maxWidth: 560)
            .transition(.opacity)
        }
    }

    private var topActionBar: some View {
        HStack {
            Button {
                viewModel.returnToViewfinder()
            } label: {
                Image(systemName: "arrow.left")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(FlashPickColors.textPrimary)
                    .frame(width: 48, height: 48)
                    .background(FlashPickColors.obsidianSurfaceContainer, in: Circle())
                    .overlay(Circle().stroke(FlashPickColors.obsidianBorder, lineWidth: 1))
            }
            .accessibilityLabel("重拍")

            Spacer()

            Text(statusBadgeText)
                .font(FlashPickFont.mono(12))
                .foregroundStyle(statusBadgeColor)
                .lineLimit(1)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(FlashPickColors.obsidianSurfaceContainer, in: Capsule())
                .overlay(Capsule().stroke(FlashPickColors.obsidianBorder, lineWidth: 1))

            Spacer()

            HStack(spacing: 6) {
                if viewModel.phase == .readyToDraw {
                    Button {
                        viewModel.retryAiDetection()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(FlashPickColors.electricCyan)
                            .frame(width: 48, height: 48)
                    }
                    .accessibilityLabel("重新 AI 识别")
                    if !viewModel.candidates.isEmpty {
                        Button {
                            viewModel.clearCandidates()
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 17))
                                .foregroundStyle(FlashPickColors.textSecondary)
                                .frame(width: 48, height: 48)
                        }
                        .accessibilityLabel("清空标点")
                    }
                } else {
                    Color.clear.frame(width: 48, height: 48)
                }
            }
        }
    }

    private var controlDeck: some View {
        VStack(spacing: 12) {
            phaseDeck
                .animation(.easeInOut(duration: 0.2), value: phaseKind)
        }
    }

    private var phaseKind: Int {
        switch viewModel.phase {
        case .viewfinder: return 0
        case .scanning: return 1
        case .readyToDraw: return 2
        case .drawing: return 3
        case .lockedResult: return 4
        }
    }

    @ViewBuilder
    private var phaseDeck: some View {
        switch viewModel.phase {
        case .scanning:
            HStack(spacing: 12) {
                ProgressView()
                    .tint(FlashPickColors.electricCyan)
                    .controlSize(.regular)
                VStack(alignment: .leading, spacing: 2) {
                    Text("AI 视觉扫描中…")
                        .font(FlashPickFont.grotesk(16, weight: .semibold))
                        .foregroundStyle(FlashPickColors.textPrimary)
                    Text("正在定位画面中的每一个候选项")
                        .font(FlashPickFont.grotesk(13))
                        .foregroundStyle(FlashPickColors.textSecondary)
                }
                Spacer(minLength: 8)
                Button {
                    viewModel.skipScanningToManual()
                } label: {
                    Text("改用手动标点")
                        .font(FlashPickFont.grotesk(14, weight: .bold))
                        .foregroundStyle(FlashPickColors.textPrimary)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(FlashPickColors.obsidianBorder, lineWidth: 1))
                }
            }

        case .readyToDraw:
            let count = viewModel.candidates.count
            let canDraw = count >= 2
            let hasFocus = viewModel.focusedCandidateId != nil
            VStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: hasFocus ? "arrow.up.and.down.and.arrow.left.and.right" : "hand.tap.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(hasFocus ? FlashPickColors.neonVolt : FlashPickColors.electricCyan)
                    Text(
                        hasFocus
                        ? "拖动框移动 · 拖拽边角自由缩放 · 点框外取消聚焦"
                        : (canDraw ? "点框拖动/缩放 · 点标签改名或×删除 · 点空白新增" : "请点击图片空白处添加至少 \(max(1, 2 - count)) 个候选项")
                    )
                    .font(FlashPickFont.grotesk(13))
                    .foregroundStyle(FlashPickColors.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    Spacer(minLength: 0)
                }

                Button {
                    viewModel.startRandomDraw()
                } label: {
                    Label("开始随机抽选", systemImage: "die.face.5.fill")
                        .font(FlashPickFont.grotesk(16, weight: .bold))
                        .foregroundStyle(canDraw ? FlashPickColors.onNeonVolt : FlashPickColors.textSecondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 56)
                        .background(
                            canDraw ? FlashPickColors.neonVolt : FlashPickColors.obsidianSurfaceElevated,
                            in: RoundedRectangle(cornerRadius: 18)
                        )
                }
                .disabled(!canDraw)
            }

        case let .drawing(activeIndex, _):
            HStack {
                Label("命运锁定中…", systemImage: "sparkles")
                    .font(FlashPickFont.grotesk(16, weight: .bold))
                    .foregroundStyle(FlashPickColors.neonVolt)
                Spacer()
                if activeIndex < viewModel.candidates.count {
                    let active = viewModel.candidates[activeIndex]
                    Text("#\(active.indexNumber) \(active.label)")
                        .font(FlashPickFont.grotesk(14, weight: .bold))
                        .foregroundStyle(FlashPickColors.textPrimary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 18)
            .frame(height: 60)
            .background(FlashPickColors.obsidianSurfaceElevated, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(FlashPickColors.neonVolt, lineWidth: 1.5))

        case .lockedResult:
            VStack(spacing: 12) {
                if let winner = viewModel.winnerCandidate {
                    HStack(spacing: 12) {
                        Text("#\(winner.indexNumber)")
                            .font(FlashPickFont.grotesk(16, weight: .bold))
                            .foregroundStyle(FlashPickColors.onNeonVolt)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(FlashPickColors.neonVolt, in: RoundedRectangle(cornerRadius: 10))

                        VStack(alignment: .leading, spacing: 2) {
                            Text("就选这个!")
                                .font(FlashPickFont.mono(12))
                                .foregroundStyle(FlashPickColors.neonVolt)
                            Text(winner.label)
                                .font(FlashPickFont.grotesk(19, weight: .bold))
                                .foregroundStyle(FlashPickColors.textPrimary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(FlashPickColors.neonVolt.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(FlashPickColors.neonVolt, lineWidth: 1.5))
                }

                // Streamlined result bar: Redraw + Next Photo only
                HStack(spacing: 12) {
                    Button {
                        viewModel.startRandomDraw()
                    } label: {
                        Label("再抽一次", systemImage: "die.face.5.fill")
                            .font(FlashPickFont.grotesk(16, weight: .bold))
                            .foregroundStyle(FlashPickColors.onNeonVolt)
                            .frame(maxWidth: .infinity)
                            .frame(height: 54)
                            .background(FlashPickColors.neonVolt, in: RoundedRectangle(cornerRadius: 16))
                    }

                    Button {
                        viewModel.returnToViewfinder()
                    } label: {
                        Label("拍下一张", systemImage: "camera.fill")
                            .font(FlashPickFont.grotesk(14, weight: .semibold))
                            .foregroundStyle(FlashPickColors.textPrimary)
                            .padding(.horizontal, 18)
                            .frame(height: 54)
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(FlashPickColors.obsidianBorder, lineWidth: 1))
                    }
                }
            }

        case .viewfinder:
            EmptyView()
        }
    }

    private var statusBadgeText: String {
        switch viewModel.phase {
        case .scanning: return "SCANNING // \(viewModel.selectedScenario.hudCode)"
        case .drawing: return "LOCKING // \(viewModel.candidates.count) ITEMS"
        case .lockedResult: return "TARGET LOCKED"
        default: return "已就绪 \(viewModel.candidates.count) 个候选项"
        }
    }

    private var statusBadgeColor: Color {
        switch viewModel.phase {
        case .drawing, .lockedResult: return FlashPickColors.neonVolt
        default: return FlashPickColors.electricCyan
        }
    }
}
