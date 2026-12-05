import Foundation

enum TrackpadSpeed: String, CaseIterable {
    case slow, standard, fast

    var gain: CGFloat {
        switch self {
        case .slow: return 0.5
        case .standard: return 1
        case .fast: return 2
        }
    }
    var title: String {
        switch self {
        case .slow: return "慢"
        case .standard: return "标准"
        case .fast: return "快"
        }
    }
}

struct TrackpadPreferences {
    static let pointerKey = "trackpad.pointerSpeed"
    static let scrollKey = "trackpad.scrollSpeed"
    static let reverseKey = "trackpad.reverseScroll"

    var pointer: TrackpadSpeed = .standard
    var scroll: TrackpadSpeed = .standard
    var reverseScroll = false
}
