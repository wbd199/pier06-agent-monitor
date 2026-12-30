// Adapted from zoefix/agent-speed v1.13.2 OrbPositionRecord and OrbSnap (MIT). See ThirdParty/AgentSpeed.
import AppKit

/// Keep a near-edge inset or the center's fractional location, independently for each dimension.
struct StudioPosition: Codable, Equatable {
    private enum Axis: Codable, Equatable {
        case low(CGFloat), high(CGFloat), fraction(CGFloat)

        init(_ center: CGFloat, half: CGFloat, low: CGFloat, high: CGFloat) {
            let toLow = center - half - low
            let toHigh = high - (center + half)
            if toLow <= 24, toLow <= toHigh {
                self = .low(max(0, toLow))
            } else if toHigh <= 24 {
                self = .high(max(0, toHigh))
            } else {
                self = .fraction(high > low ? min(1, max(0, (center - low) / (high - low))) : 0.5)
            }
        }

        func origin(size: CGFloat, low: CGFloat, high: CGFloat) -> CGFloat {
            let value: CGFloat
            switch self {
            case .low(let d): value = low + d
            case .high(let d): value = high - size - d
            case .fraction(let f): value = low + f * (high - low) - size / 2
            }
            return max(low, min(value, high - size)).rounded()
        }
    }

    private let x: Axis
    private let y: Axis

    init(frame: CGRect, visible: CGRect) {
        x = Axis(frame.midX, half: frame.width / 2, low: visible.minX, high: visible.maxX)
        y = Axis(frame.midY, half: frame.height / 2, low: visible.minY, high: visible.maxY)
    }

    func frame(size: CGSize, visible: CGRect) -> CGRect {
        CGRect(x: x.origin(size: size.width, low: visible.minX, high: visible.maxX),
               y: y.origin(size: size.height, low: visible.minY, high: visible.maxY),
               width: size.width, height: size.height)
    }
}

extension NSScreen {
    var studioDisplayKey: String {
        guard let id = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
            let uuid = CGDisplayCreateUUIDFromDisplayID(id.uint32Value)?.takeRetainedValue()
        else { return "default" }
        return CFUUIDCreateString(nil, uuid) as String
    }
}
