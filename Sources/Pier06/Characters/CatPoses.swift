import CoreGraphics
import Pier06Core

enum CatPose: Hashable {
    case typing(Int)
    case blink, mouse, scan, ponder, pause
    case sleep(side: Bool)
    case cheer, worry, question
    case drink, yawn, rub, scratch
    case stride(Int), run(Int)
    case approach(Int), away(Int)
    case chat(Int)
    case stretch, rack, sit, mug, book, explain, operate, portrait

    var size: CGSize {
        switch self {
        case .typing, .blink, .mouse, .scan, .ponder, .pause, .sleep, .cheer, .worry, .question,
            .drink, .yawn, .rub, .scratch:
            CGSize(width: 56, height: 47)
        case .stride, .run: CGSize(width: 64, height: 46)
        case .stretch: CGSize(width: 78, height: 49)
        case .portrait: CGSize(width: 72, height: 56)
        case .sit, .chat: CGSize(width: 66, height: 54)
        case .approach, .away: CGSize(width: 46, height: 51)
        default: CGSize(width: 60, height: 56)
        }
    }

    /// 同一组连续动作共用取景框，以脚下或桌面为基线。
    var height: CGFloat { size.height * 2.75 }
}

extension Actor {
    func catPose(_ pose: DeskPose) -> CatPose {
        if let gesture = pose.gesture {
            let reach = gesture.reach(at: clock)
            switch gesture.kind {
            case .drink: return reach < 0.45 ? .pause : .drink
            case .stretch: return reach < 0.45 ? .blink : .yawn
            case .rubEyes: return reach < 0.45 ? .blink : .rub
            case .scratch: return reach < 0.45 ? .pause : .scratch
            }
        }
        switch pose.body {
        case 3 where pose.work != .mouse && pose.work != .reading: return .blink
        case 4:
            let phase = ponderingTime
            if pose.work == .thinking && (5.9..<7).contains(phase) {
                return (6.1..<6.35).contains(phase) ? .blink : .pause
            }
            return .ponder
        case 6, 7: return .sleep(side: pose.body == 7)
        case 8: return .cheer
        case 9: return .worry
        case 10: return .question
        default: break
        }
        switch pose.work {
        case .mouse: return .mouse
        case .reading: return .scan
        case .waiting: return .pause
        default: return .typing(pose.body)
        }
    }

    var catOnFloor: CatPose? {
        guard style == .cats, desk == nil else { return nil }
        if movement.isWalking {
            if movement.chairBlend >= 0.55 { return .sit }
            let step = movement.strideFrame
            if movement.back { return .away(step) }
            if movement.facingFront { return .approach(step) }
            return .stride(step)
        }
        switch activity {
        case .chat(let index):
            // 两只猫共用对话节奏。一只抬爪打招呼，另一只等它放下爪子再回应。
            let t = chatTime(index)
            return .chat(t < 0.45 ? 1 : t < 1.65 ? 2 : t < 2.1 ? 1 : 0)
        case .roaming: return .portrait
        case .support:
            if still { return .chat(0) }
            let t = catTime.truncatingRemainder(dividingBy: 5.5)
            return .chat(t < 0.5 ? 1 : t < 1.2 ? 2 : 0)
        case .treadmill: return .run(still ? 0 : (tick / 2) % 4)
        case .stretch: return .stretch
        case .server: return .rack
        case .arcade, .fishing: return .operate
        case .reading: return .book
        case .lounge, .coffee: return .mug
        case .meeting(let i): return !still && speaking(at: i) ? .explain : .book
        default: return .sit
        }
    }
}
