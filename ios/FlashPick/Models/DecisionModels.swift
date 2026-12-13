import Foundation

enum ScenarioPreset: String, CaseIterable, Identifiable {
    case free
    case lottery
    case lunch
    case outfit
    case bag

    var id: String { rawValue }

    var hudCode: String {
        switch self {
        case .free: return "AUTO"
        case .lottery: return "TICKET"
        case .lunch: return "FOOD"
        case .outfit: return "OOTD"
        case .bag: return "BAG"
        }
    }

    var title: String {
        switch self {
        case .free: return "自由识别"
        case .lottery: return "刮刮乐"
        case .lunch: return "吃什么"
        case .outfit: return "选穿搭"
        case .bag: return "选包包"
        }
    }

    var hint: String {
        switch self {
        case .free: return "对准眼前犹豫不决的物品，AI 自动框选每一项"
        case .lottery: return "对准整排刮刮乐或彩票格，帮你盲选一张天选好票"
        case .lunch: return "拍下菜单、外卖页或一桌菜品，一键终结午餐纠结"
        case .outfit: return "拍下衣柜、挂杆或备选鞋服，瞬间锁定今日 OOTD"
        case .bag: return "对准纠结的几款包包或配饰，马上决定背哪只出门"
        }
    }

    var sfSymbol: String {
        switch self {
        case .free: return "sparkles"
        case .lottery: return "ticket.fill"
        case .lunch: return "fork.knife"
        case .outfit: return "tshirt.fill"
        case .bag: return "bag.fill"
        }
    }

    var detectionInstruction: String {
        switch self {
        case .free:
            return "识别图片中所有用户可能正在纠结挑选的独立候选项（例如商品、食物、饮料、衣服、卡片、菜单项或桌上的多个物件）。"
        case .lottery:
            return "重点识别图片中每一张独立的刮刮乐彩票、纸质彩票、盲盒或每一个单独的刮奖格子/摊位上的票叠。尽量把每一张可见的票分开框选，标签可写票面名称或如“第1张红票/左上票”。"
        case .lunch:
            return "重点识别图片中每一道独立的菜品、餐盒、饮品、小吃，或菜单/点餐屏幕上的每一个独立菜名选项。标签写具体菜名或食物名。"
        case .outfit:
            return "重点识别图片中每一件独立的衣服、外套、T恤、裤子、裙子、帽子或鞋子。标签简洁描述颜色与款式（如“白色卫衣”、“黑色牛仔裤”）。"
        case .bag:
            return "重点识别图片中每一个独立的包包、托特包、斜挎包、双肩包、手提包或配饰单品。标签简洁描述特征（如“棕色托特包”、“银色链条包”）。"
        }
    }
}

enum ResizeHandle: CaseIterable {
    case topLeft
    case top
    case topRight
    case right
    case bottomRight
    case bottom
    case bottomLeft
    case left
}

struct NormalizedBox: Equatable {
    var left: CGFloat
    var top: CGFloat
    var right: CGFloat
    var bottom: CGFloat

    var width: CGFloat { max(0, right - left) }
    var height: CGFloat { max(0, bottom - top) }
    var centerX: CGFloat { (left + right) * 0.5 }
    var centerY: CGFloat { (top + bottom) * 0.5 }
    var area: CGFloat { width * height }
}

struct CandidateOption: Identifiable, Equatable {
    let id: UUID
    var indexNumber: Int
    var label: String
    var box: NormalizedBox
    var isManual: Bool = false
}

enum DecisionPhase: Equatable {
    case viewfinder
    case scanning
    case readyToDraw
    case drawing(activeIndex: Int, stepTick: Int)
    case lockedResult(winnerId: UUID)
}
