import AppKit

enum PanelAdjacentSnap {
    private static let gap: CGFloat = 12
    private static let radius: CGFloat = 36

    @MainActor
    static func nearestFrame(for proposed: CGRect, beside neighbors: [CGRect], excluding excluded: CGRect? = nil) -> CGRect? {
        var best: CGRect?
        var distance = CGFloat.infinity
        let screens = NSScreen.screens
        for neighbor in neighbors {
            let center = CGPoint(x: neighbor.midX, y: neighbor.midY)
            guard let display = screens.first(where: { $0.frame.contains(center) }),
                  let target = frame(for: proposed, beside: neighbor, in: display.visibleFrame, excluding: excluded)
            else { continue }
            let displacement = hypot(target.minX - proposed.minX, target.minY - proposed.minY)
            if displacement < distance {
                best = target
                distance = displacement
            }
        }
        return best
    }

    static func frame(
        for proposed: CGRect, beside neighbor: CGRect, in visibleFrame: CGRect, excluding excluded: CGRect? = nil
    ) -> CGRect? {
        let size = proposed.size
        let verticalAlignments = [neighbor.minY, neighbor.midY - size.height / 2, neighbor.maxY - size.height]
        let horizontalAlignments = [neighbor.minX, neighbor.midX - size.width / 2, neighbor.maxX - size.width]
        let horizontalNeighbors = [neighbor.minX - gap - size.width, neighbor.maxX + gap]
        let verticalNeighbors = [neighbor.minY - gap - size.height, neighbor.maxY + gap]

        var best: CGRect?
        var distance = radius
        func consider(x: CGFloat, y: CGFloat) {
            let target = CGRect(origin: CGPoint(x: x, y: y), size: size)
            guard target != excluded, visibleFrame.contains(target) else { return }
            let displacement = hypot(x - proposed.minX, y - proposed.minY)
            guard displacement <= distance else { return }
            distance = displacement
            best = target
        }

        for x in horizontalNeighbors {
            for y in verticalAlignments { consider(x: x, y: y) }
        }
        for y in verticalNeighbors {
            for x in horizontalAlignments { consider(x: x, y: y) }
        }
        return best
    }
}
