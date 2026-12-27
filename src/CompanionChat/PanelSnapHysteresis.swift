import CoreGraphics

struct PanelSnapHysteresis {
    private static let releaseRadius: CGFloat = 48
    private var retainedTarget: CGRect?

    mutating func target(
        for draggedFrame: CGRect, enabled: Bool,
        canRetain: (CGRect) -> Bool = { _ in true }, nearest: () -> CGRect?
    ) -> CGRect? {
        guard enabled else {
            retainedTarget = nil
            return nil
        }
        if let target = retainedTarget, draggedFrame.size == target.size,
           hypot(target.minX - draggedFrame.minX, target.minY - draggedFrame.minY) <= Self.releaseRadius,
           canRetain(target) {
            return target
        }
        retainedTarget = nearest()
        return retainedTarget
    }
}
