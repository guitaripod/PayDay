import UIKit

extension UISheetPresentationController.Detent {
    /// Half a screen on a ground of its own: a half sheet is plain glass by itself, and the page below washes out what stands on it.
    static func solidHalf(_ ground: UIColor) -> UISheetPresentationController.Detent {
        let half = UISheetPresentationController.Detent.medium()
        if #available(iOS 26.1, *) { half.backgroundEffect = UIColorEffect(color: ground) }
        return half
    }
}
