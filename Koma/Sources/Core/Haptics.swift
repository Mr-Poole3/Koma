import UIKit

/// 页面 send_app_msg('trigger_haptic', [style]) → 系统触感。
/// global.min.js 里只有 hasUxBridge() 为真时才发，所以这条消息本身是"增强桥已就绪"的探针。
enum Haptics {
    static func play(_ style: String) {
        #if !targetEnvironment(macCatalyst)
        let s = style.lowercased()
        DispatchQueue.main.async {
            switch s {
            case "light":
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            case "medium":
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            case "heavy":
                UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
            case "soft":
                UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            case "rigid":
                UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
            case "success":
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            case "warning":
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
            case "error":
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            default:
                UISelectionFeedbackGenerator().selectionChanged()
            }
        }
        #endif
    }
}
