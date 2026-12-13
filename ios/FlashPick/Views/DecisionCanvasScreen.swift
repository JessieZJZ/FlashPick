import SwiftUI

struct DecisionCanvasScreen: View {
    @Bindable var viewModel: DecisionViewModel
    @State private var renamingCandidate: CandidateOption? = nil
    @State private var renameDraft: String = ""

    var body: some View {
        VStack(spacing: 0) {
            // Top HUD bar
            VStack(spacing: 10) {
                HStack {
                    Button {
                        viewModel.returnToViewfinder()
                    } label: {
                        Image(systemName: "arrow.left")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(FlashPickColors.textPrimary)
                            .frame(width: 46, height: 46)
                            .background(FlashPickColors.obsidianSurfaceContainer, in: Circle())
                            .overlay(Circle().stroke(FlashPickColors.obsidianBorder, lineWidth: 1))
                    }

                    Spacer()

                    Text(statusBadgeText)
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .foregroundStyle(statusBadgeColor)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(FlashPickColors.obsidianSurfaceContainer, in: Capsule())
                        .overlay(Capsule().stroke(FlashPickColors.obsidianBorder, lineWidth: 1))

                    Spacer()

                    if viewModel.phase == .readyToDraw {
                        HStack(spacing: 4) {
                            Button {
                                viewModel.retryAiDetection()
                            } label: {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(FlashPickColors.electricCyan)
                                    .frame(width: 44, height: 44)
                            }
                            if !viewModel.candidates.isEmpty {
                                Button {
                                    viewModel.clearCandidates()
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 16))
                                        .foregroundStyle(FlashPickColors.textSecondary)
                                        .frame(width: 44, height: 44)
                                }
                            }
                        }
                    } else {
                        Color.clear.frame(width: 46, height: 46)
                    }
                }
                .padding(.horizontal, 14)

                if viewModel.phase == .readyToDraw {
                    ScenarioRibbonView(selectedScenario: viewModel.selectedScenario) { preset in
                        viewModel.selectScenario(preset)
                    }
                }
            }
            .padding(.top, 6)
            .padding(.bottom, 10)
            .background(FlashPickColors.obsidianSurface)

            // Interactive Photo Canvas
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
                        renamingCandidate = option
                        renameDraft = option.label
                    },
                    onRemoveCandidate: { viewModel.removeCandidate(id: $0) },
                    onReturnToEditFromLocked: { viewModel.returnToEditFromLocked(focusId: $0) }
                )
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            // Bottom Control Dock
            VStack(spacing: 12) {
                if let err = viewModel.aiErrorMessage, viewModel.phase == .readyToDraw {
                    HStack {
                        Text(err)
                            .font(.system(size: 13))
                            .foregroundStyle(FlashPickColors.textPrimary)
                        Spacer()
                        Button("重试") {
                            viewModel.retryAiDetection()
                        }
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(FlashPickColors.neonVolt)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(FlashPickColors.errorContainerDark, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(FlashPickColors.errorNeonRed.opacity(0.7), lineWidth: 1))
                }

                bottomDeckContent
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 16)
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
        .background(FlashPickColors.obsidianBlack.ignoresSafeArea())
        .alert("编辑候选项名称", isPresented: Binding(
            get: { renamingCandidate != nil },
            set: { if !$0 { renamingCandidate = nil } }
        )) {
            TextField("输入选项名称", text: $renameDraft)
            Button("取消", role: .cancel) { renamingCandidate = nil }
            Button("保存") {
                if let target = renamingCandidate {
                    viewModel.renameCandidate(id: target.id, newLabel: renameDraft)
                }
                renamingCandidate = nil
            }
        }
    }

    @ViewBuilder
    private var bottomDeckContent: some View {
        switch viewModel.phase {
        case .scanning:
            HStack {
                ProgressView()
                    .tint(FlashPickColors.electricCyan)
                VStack(alignment: .leading, spacing: 2) {
                    Text("AI 视觉扫描中…")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(FlashPickColors.textPrimary)
                    Text("正在定位画面中的每一个候选项")
                        .font(.system(size: 12))
                        .foregroundStyle(FlashPickColors.textSecondary)
                }
                Spacer()
                Button("改用手动标点") {
                    viewModel.skipScanningToManual()
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(FlashPickColors.textPrimary)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(FlashPickColors.obsidianBorder, lineWidth: 1))
            }

        case .readyToDraw:
            let canDraw = viewModel.candidates.count >= 2
            VStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: viewModel.focusedCandidateId != nil ? "arrow.up.and.down.and.arrow.left.and.right" : "hand.tap.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(viewModel.focusedCandidateId != nil ? FlashPickColors.neonVolt : FlashPickColors.electricCyan)
                    Text(
                        viewModel.focusedCandidateId != nil
                        ? "拖动框移动 · 拖拽边角自由缩放 · 点框外取消聚焦"
                        : (canDraw ? "点框拖动/缩放 · 点标签改名或×删除 · 点空白新增" : "请点击图片空白处添加至少 \(max(1, 2 - viewModel.candidates.count)) 个候选项")
                    )
                    .font(.system(size: 12))
                    .foregroundStyle(FlashPickColors.textSecondary)
                    .lineLimit(1)
                    Spacer()
                }

                Button {
                    viewModel.startRandomDraw()
                } label: {
                    Label("开始随机抽选", systemImage: "die.face.5.fill")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(canDraw ? FlashPickColors.onNeonVolt : FlashPickColors.textSecondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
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
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(FlashPickColors.neonVolt)
                Spacer()
                if activeIndex < viewModel.candidates.count {
                    let active = viewModel.candidates[activeIndex]
                    Text("#\(active.indexNumber) \(active.label)")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(FlashPickColors.textPrimary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 18)
            .frame(height: 56)
            .background(FlashPickColors.obsidianSurfaceElevated, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(FlashPickColors.neonVolt, lineWidth: 1.5))

        case .lockedResult:
            VStack(spacing: 12) {
                if let winner = viewModel.winnerCandidate {
                    HStack(spacing: 12) {
                        Text("#\(winner.indexNumber)")
                            .font(.system(size: 15, weight: .bold, design: .monospaced))
                            .foregroundStyle(FlashPickColors.onNeonVolt)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(FlashPickColors.neonVolt, in: RoundedRectangle(cornerRadius: 10))

                        VStack(alignment: .leading, spacing: 2) {
                            Text("就选这个!")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(FlashPickColors.neonVolt)
                            Text(winner.label)
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(FlashPickColors.textPrimary)
                                .lineLimit(1)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(FlashPickColors.neonVolt.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(FlashPickColors.neonVolt, lineWidth: 1.5))
                }

                // Streamlined result bar: Redraw + Next Photo only
                HStack(spacing: 12) {
                    Button {
                        viewModel.startRandomDraw()
                    } label: {
                        Label("再抽一次", systemImage: "die.face.5.fill")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(FlashPickColors.onNeonVolt)
                            .frame(maxWidth: .infinity)
                            .frame(height: 54)
                            .background(FlashPickColors.neonVolt, in: RoundedRectangle(cornerRadius: 16))
                    }

                    Button {
                        viewModel.returnToViewfinder()
                    } label: {
                        Label("拍下一张", systemImage: "camera.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(FlashPickColors.textPrimary)
                            .padding(.horizontal, 16)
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
