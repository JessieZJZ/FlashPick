package com.example.model

import android.graphics.Bitmap
import androidx.annotation.StringRes
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.Checkroom
import androidx.compose.material.icons.rounded.ConfirmationNumber
import androidx.compose.material.icons.rounded.Restaurant
import androidx.compose.material.icons.rounded.ShoppingBag
import androidx.compose.ui.graphics.vector.ImageVector
import com.example.R

enum class ScenarioPreset(
    val id: String,
    val hudCode: String,
    @StringRes val labelRes: Int,
    @StringRes val hintRes: Int,
    val icon: ImageVector,
    val detectionInstruction: String
) {
    FREE(
        id = "free",
        hudCode = "AUTO",
        labelRes = R.string.scenario_free,
        hintRes = R.string.scenario_free_hint,
        icon = Icons.Rounded.AutoAwesome,
        detectionInstruction = "识别图片中所有用户可能正在纠结挑选的独立候选项（例如商品、食物、饮料、衣服、卡片、菜单项或桌上的多个物件）。"
    ),
    LOTTERY(
        id = "lottery",
        hudCode = "TICKET",
        labelRes = R.string.scenario_lottery,
        hintRes = R.string.scenario_lottery_hint,
        icon = Icons.Rounded.ConfirmationNumber,
        detectionInstruction = "重点识别图片中每一张独立的刮刮乐彩票、纸质彩票、盲盒或每一个单独的刮奖格子/摊位上的票叠。尽量把每一张可见的票分开框选，标签可写票面名称或如“第1张红票/左上票”。"
    ),
    LUNCH(
        id = "lunch",
        hudCode = "FOOD",
        labelRes = R.string.scenario_lunch,
        hintRes = R.string.scenario_lunch_hint,
        icon = Icons.Rounded.Restaurant,
        detectionInstruction = "重点识别图片中每一道独立的菜品、餐盒、饮品、小吃，或菜单/点餐屏幕上的每一个独立菜名选项。标签写具体菜名或食物名。"
    ),
    OUTFIT(
        id = "outfit",
        hudCode = "OOTD",
        labelRes = R.string.scenario_outfit,
        hintRes = R.string.scenario_outfit_hint,
        icon = Icons.Rounded.Checkroom,
        detectionInstruction = "重点识别图片中每一件独立的衣服、外套、T恤、裤子、裙子、帽子或鞋子。标签简洁描述颜色与款式（如“白色卫衣”、“黑色牛仔裤”）。"
    ),
    BAG(
        id = "bag",
        hudCode = "BAG",
        labelRes = R.string.scenario_bag,
        hintRes = R.string.scenario_bag_hint,
        icon = Icons.Rounded.ShoppingBag,
        detectionInstruction = "重点识别图片中每一个独立的包包、托特包、斜挎包、双肩包、手提包或配饰单品。标签简洁描述特征（如“棕色托特包”、“银色链条包”）。"
    )
}

enum class ResizeHandle {
    TOP_LEFT,
    TOP,
    TOP_RIGHT,
    RIGHT,
    BOTTOM_RIGHT,
    BOTTOM,
    BOTTOM_LEFT,
    LEFT
}

data class NormalizedBox(
    val left: Float,
    val top: Float,
    val right: Float,
    val bottom: Float
) {
    val width: Float get() = (right - left).coerceAtLeast(0f)
    val height: Float get() = (bottom - top).coerceAtLeast(0f)
    val centerX: Float get() = (left + right) * 0.5f
    val centerY: Float get() = (top + bottom) * 0.5f
    val area: Float get() = width * height

    fun contains(nx: Float, ny: Float, padding: Float = 0.015f): Boolean {
        return nx >= (left - padding) &&
            nx <= (right + padding) &&
            ny >= (top - padding) &&
            ny <= (bottom + padding)
    }
}

data class CandidateOption(
    val id: String,
    val indexNumber: Int,
    val label: String,
    val box: NormalizedBox,
    val isManual: Boolean = false
)

sealed interface DecisionPhase {
    data object Viewfinder : DecisionPhase
    data object Scanning : DecisionPhase
    data object ReadyToDraw : DecisionPhase
    data class Drawing(val activeIndex: Int, val stepTick: Int) : DecisionPhase
    data class LockedResult(val winnerId: String) : DecisionPhase
}

data class DecisionUiState(
    val selectedScenario: ScenarioPreset = ScenarioPreset.FREE,
    val capturedBitmap: Bitmap? = null,
    val candidates: List<CandidateOption> = emptyList(),
    val focusedCandidateId: String? = null,
    val phase: DecisionPhase = DecisionPhase.Viewfinder,
    val aiErrorMessage: String? = null,
    val isFlashEnabled: Boolean = false,
    val isFrontCamera: Boolean = false,
    val isCapturingPhoto: Boolean = false,
    /** Camera permission was auto-requested once this app session (not re-asked on return). */
    val hasAutoRequestedCameraPermission: Boolean = false
) {
    val winnerCandidate: CandidateOption?
        get() = (phase as? DecisionPhase.LockedResult)?.let { locked ->
            candidates.firstOrNull { it.id == locked.winnerId }
        }
}
