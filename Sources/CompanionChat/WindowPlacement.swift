import AppKit
import ColorSync

enum PanelControlsPlacement: String, CaseIterable {
    case side, top

    var title: String {
        switch self {
        case .side: return L10n.text("Сбоку")
        case .top: return L10n.text("Сверху")
        }
    }
}

enum PanelAnimationStyle: String, CaseIterable, Codable {
    case fade, slide, scale, spring, zoomOut, pop, bounce, tilt, flipHorizontal, flipVertical

    var title: String {
        switch self {
        case .fade: return L10n.text("Плавное появление")
        case .slide: return L10n.text("Скольжение")
        case .scale: return L10n.text("Масштабирование")
        case .spring: return L10n.text("Пружина")
        case .zoomOut: return L10n.text("Уменьшение")
        case .pop: return L10n.text("Импульс")
        case .bounce: return L10n.text("Отскок")
        case .tilt: return L10n.text("Наклон")
        case .flipHorizontal: return L10n.text("Поворот по горизонтали")
        case .flipVertical: return L10n.text("Поворот по вертикали")
        }
    }

    var availableDirections: [PanelAnimationDirection] {
        switch self {
        case .fade: return [.stationary, .fromBottom, .fromTop, .fromLeft, .fromRight]
        case .slide: return [.fromBottom, .fromTop, .fromLeft, .fromRight]
        default: return []
        }
    }

    var defaultTiming: PanelAnimationTiming {
        switch self {
        case .fade: return PanelAnimationTiming(revealMilliseconds: 200, concealMilliseconds: 160)
        case .slide: return PanelAnimationTiming(revealMilliseconds: 240, concealMilliseconds: 180)
        case .scale: return PanelAnimationTiming(revealMilliseconds: 220, concealMilliseconds: 170)
        case .spring: return PanelAnimationTiming(revealMilliseconds: 320, concealMilliseconds: 200)
        case .zoomOut: return PanelAnimationTiming(revealMilliseconds: 220, concealMilliseconds: 180)
        case .pop: return PanelAnimationTiming(revealMilliseconds: 280, concealMilliseconds: 190)
        case .bounce: return PanelAnimationTiming(revealMilliseconds: 360, concealMilliseconds: 220)
        case .tilt: return PanelAnimationTiming(revealMilliseconds: 250, concealMilliseconds: 190)
        case .flipHorizontal, .flipVertical:
            return PanelAnimationTiming(revealMilliseconds: 300, concealMilliseconds: 220)
        }
    }
}

enum PanelAnimationDirection: String, Codable {
    case stationary, fromBottom, fromTop, fromLeft, fromRight

    var title: String {
        switch self {
        case .stationary: return L10n.text("Без движения")
        case .fromBottom: return L10n.text("Снизу")
        case .fromTop: return L10n.text("Сверху")
        case .fromLeft: return L10n.text("Слева")
        case .fromRight: return L10n.text("Справа")
        }
    }
}

struct PanelAnimationTiming: Codable, Equatable {
    static let durationRange = 50...1000

    var revealMilliseconds: Int
    var concealMilliseconds: Int

    func clamped() -> Self {
        let limits = Self.durationRange
        return Self(
            revealMilliseconds: min(max(revealMilliseconds, limits.lowerBound), limits.upperBound),
            concealMilliseconds: min(max(concealMilliseconds, limits.lowerBound), limits.upperBound)
        )
    }
}

struct PanelAnimationSettings: Equatable, Codable {
    var style: PanelAnimationStyle = .spring
    private var directions: [String: PanelAnimationDirection] = [:]
    private var timings: [String: PanelAnimationTiming] = [:]

    init() {}

    private enum CodingKeys: String, CodingKey {
        case style, directions, timings
    }

    private enum LegacyStyle: String, Codable {
        case fade, slideUp, slideDown, slideLeft, scale, spring

        var direction: PanelAnimationDirection? {
            switch self {
            case .slideUp: return .fromBottom
            case .slideDown: return .fromTop
            case .slideLeft: return .fromLeft
            default: return nil
            }
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        directions = (try? container.decode([String: PanelAnimationDirection].self, forKey: .directions)) ?? [:]
        if let savedStyle = try container.decodeIfPresent(String.self, forKey: .style) {
            if let legacyDirection = LegacyStyle(rawValue: savedStyle)?.direction {
                style = .slide
                direction = legacyDirection
            } else {
                style = PanelAnimationStyle(rawValue: savedStyle) ?? .spring
            }
        }
        if let savedTimings = try? container.decode([String: PanelAnimationTiming].self, forKey: .timings) {
            timings = savedTimings
        } else if let legacyTimings = try? container.decode([LegacyStyle: PanelAnimationTiming].self, forKey: .timings) {
            for (legacyStyle, timing) in legacyTimings {
                let key = legacyStyle.direction.map(Self.slideTimingKey(for:)) ?? legacyStyle.rawValue
                timings[key] = timing.clamped()
            }
        }
    }

    var direction: PanelAnimationDirection {
        get {
            let available = style.availableDirections
            if let saved = directions[style.rawValue], available.contains(saved) { return saved }
            return available.first ?? .stationary
        }
        set {
            if style.availableDirections.contains(newValue) {
                directions[style.rawValue] = newValue
            }
        }
    }

    var timing: PanelAnimationTiming {
        get { (timings[timingKey] ?? style.defaultTiming).clamped() }
        set { timings[timingKey] = newValue.clamped() }
    }

    private var timingKey: String {
        style == .slide ? Self.slideTimingKey(for: direction) : style.rawValue
    }

    private static func slideTimingKey(for direction: PanelAnimationDirection) -> String {
        "slide.\(direction.rawValue)"
    }
}

struct WindowPlacementSettings: Codable, Equatable {
    nonisolated static let defaultInset: CGFloat = 24
    nonisolated static let insetRange: ClosedRange<CGFloat> = 0...1000

    enum Screen: Codable, Equatable {
        case cursor
        case display(id: String, name: String)
    }

    enum Anchor: String, CaseIterable, Codable {
        case bottomRight, bottomLeft, topRight, topLeft, center

        var title: String {
            switch self {
            case .bottomRight: return L10n.text("Правый нижний угол")
            case .bottomLeft: return L10n.text("Левый нижний угол")
            case .topRight: return L10n.text("Правый верхний угол")
            case .topLeft: return L10n.text("Левый верхний угол")
            case .center: return L10n.text("Центр")
            }
        }
    }

    var screen: Screen
    var anchor: Anchor
    var rememberPosition: Bool
    var size: NSSize
    var rememberSize: Bool
    var horizontalInset: CGFloat
    var verticalInset: CGFloat

    init(
        screen: Screen = .cursor, anchor: Anchor = .bottomRight, rememberPosition: Bool = true,
        size: NSSize = WindowPlacement.defaultSize, rememberSize: Bool = true,
        horizontalInset: CGFloat = Self.defaultInset, verticalInset: CGFloat = Self.defaultInset
    ) {
        self.screen = screen
        self.anchor = anchor
        self.rememberPosition = rememberPosition
        self.size = size
        self.rememberSize = rememberSize
        self.horizontalInset = Self.clampedInset(horizontalInset)
        self.verticalInset = Self.clampedInset(verticalInset)
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            screen: try container.decodeIfPresent(Screen.self, forKey: .screen) ?? .cursor,
            anchor: try container.decodeIfPresent(Anchor.self, forKey: .anchor) ?? .bottomRight,
            rememberPosition: try container.decodeIfPresent(Bool.self, forKey: .rememberPosition) ?? true,
            size: try container.decodeIfPresent(NSSize.self, forKey: .size) ?? WindowPlacement.defaultSize,
            rememberSize: try container.decodeIfPresent(Bool.self, forKey: .rememberSize) ?? true,
            horizontalInset: try container.decodeIfPresent(CGFloat.self, forKey: .horizontalInset) ?? Self.defaultInset,
            verticalInset: try container.decodeIfPresent(CGFloat.self, forKey: .verticalInset) ?? Self.defaultInset
        )
    }

    private static func clampedInset(_ value: CGFloat) -> CGFloat {
        min(max(value, insetRange.lowerBound), insetRange.upperBound)
    }
}

struct WindowDisplay {
    let id: String
    let name: String
}

@MainActor
final class WindowPlacement {
    nonisolated static let minimumSize = NSSize(width: 350, height: 330)
    nonisolated static let defaultSize = NSSize(width: 420, height: 430)
    private static let anchorTolerance: CGFloat = 0.75
    private static let snapRadius: CGFloat = 36

    private struct SavedGeometry: Codable {
        var size: NSSize?
        var offsets: [String: NSPoint] = [:]
        var anchors: [String: WindowPlacementSettings.Anchor]?
    }

    private let defaults: UserDefaults
    private var geometry: SavedGeometry
    var settings: WindowPlacementSettings {
        didSet {
            if oldValue != settings { saveSettings() }
        }
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        settings = defaults.data(forKey: "windowPlacement").flatMap {
            try? JSONDecoder().decode(WindowPlacementSettings.self, from: $0)
        } ?? WindowPlacementSettings()
        let saved = defaults.data(forKey: "windowGeometry").flatMap {
            try? JSONDecoder().decode(SavedGeometry.self, from: $0)
        }
        geometry = saved ?? SavedGeometry()
        if let legacySize = geometry.size {
            settings.size = legacySize
            geometry.size = nil
            saveSettings()
            saveGeometry()
        } else if saved == nil, let legacy = defaults.string(forKey: "panelFrame") {
            let frame = NSRectFromString(legacy)
            if frame.width >= Self.minimumSize.width, frame.height >= Self.minimumSize.height {
                settings.size = frame.size
                rememberOrigin(of: frame)
                saveSettings()
                saveGeometry()
            }
        }
    }

    var displays: [WindowDisplay] {
        let screens = NSScreen.screens
        let nameCounts = Dictionary(grouping: screens, by: \.localizedName).mapValues(\.count)
        var nameNumbers: [String: Int] = [:]
        return screens.compactMap { screen in
            guard let id = Self.identifier(of: screen) else { return nil }
            let name = screen.localizedName
            if nameCounts[name, default: 0] > 1 {
                nameNumbers[name, default: 0] += 1
                return WindowDisplay(id: id, name: "\(name) (\(nameNumbers[name, default: 1]))")
            }
            return WindowDisplay(id: id, name: name)
        }
    }

    func frameForShowing(cursor: NSPoint, fallback: NSRect, using size: NSSize? = nil) -> NSRect {
        let screens = NSScreen.screens
        let cursorScreen = screens.first { $0.frame.contains(cursor) } ?? NSScreen.main ?? screens.first
        let screen: NSScreen?
        switch settings.screen {
        case .cursor:
            screen = cursorScreen
        case .display(let id, _):
            screen = screens.first { Self.identifier(of: $0) == id } ?? cursorScreen
        }
        guard let screen else { return fallback }
        let id = settings.rememberPosition ? Self.identifier(of: screen) : nil
        let offset = id.flatMap { geometry.offsets[$0] }
        let anchor = id.flatMap { geometry.anchors?[$0] } ?? settings.anchor
        return Self.positionedFrame(size: size ?? settings.size, visibleArea: screen.visibleFrame,
                                    anchor: anchor, offset: offset,
                                    horizontalInset: settings.horizontalInset, verticalInset: settings.verticalInset)
    }

    func isAtAnchor(_ frame: NSRect) -> Bool {
        guard let screen = Self.screen(containing: frame) else { return false }
        return anchor(near: frame, in: screen.visibleFrame, within: Self.anchorTolerance) != nil
    }

    func snapFrame(for frame: NSRect) -> NSRect? {
        guard let screen = Self.screen(containing: frame) else { return nil }
        return anchor(near: frame, in: screen.visibleFrame, within: Self.snapRadius)?.frame
    }

    private func anchor(
        near frame: NSRect, in visibleArea: NSRect, within radius: CGFloat
    ) -> (anchor: WindowPlacementSettings.Anchor, frame: NSRect)? {
        guard frame.width <= visibleArea.width, frame.height <= visibleArea.height else { return nil }
        var nearest: (anchor: WindowPlacementSettings.Anchor, frame: NSRect)?
        var distance = radius
        for anchor in WindowPlacementSettings.Anchor.allCases {
            let target = Self.positionedFrame(
                size: frame.size, visibleArea: visibleArea, anchor: anchor, offset: nil,
                horizontalInset: settings.horizontalInset, verticalInset: settings.verticalInset
            )
            let targetDistance = hypot(target.minX - frame.minX, target.minY - frame.minY)
            if targetDistance <= distance {
                nearest = (anchor, target)
                distance = targetDistance
            }
        }
        return nearest
    }

    func followsCursorToAnotherDisplay(from currentScreen: NSScreen?, cursor: NSPoint) -> Bool {
        guard settings.screen == .cursor, let currentScreen,
              let cursorScreen = NSScreen.screens.first(where: { $0.frame.contains(cursor) }) else { return false }
        return currentScreen.frame != cursorScreen.frame
    }

    func constrainVisible(_ frame: NSRect, on screen: NSScreen? = nil) -> NSRect {
        guard let screen = screen ?? Self.screen(containing: frame) ?? NSScreen.main ?? NSScreen.screens.first else {
            return frame
        }
        return Self.clamped(frame, to: screen.visibleFrame)
    }

    func frameForResizing(_ frame: NSRect, to size: NSSize) -> NSRect {
        guard let screen = Self.screen(containing: frame) ?? NSScreen.main ?? NSScreen.screens.first else {
            return frame
        }
        return Self.resizedFrame(frame, to: size, in: screen.visibleFrame)
    }

    func didMove(to frame: NSRect) {
        if rememberOrigin(of: frame) {
            saveGeometry()
        }
    }

    @discardableResult
    func didResize(to frame: NSRect) -> Bool {
        didMove(to: frame)
        let updated = NSSize(width: frame.width.rounded(), height: frame.height.rounded())
        guard settings.rememberSize, updated != settings.size,
              updated.width >= Self.minimumSize.width, updated.height >= Self.minimumSize.height else {
            return false
        }
        settings.size = updated
        return true
    }

    @discardableResult
    private func rememberOrigin(of frame: NSRect) -> Bool {
        guard settings.rememberPosition, let screen = Self.screen(containing: frame),
              let id = Self.identifier(of: screen) else { return false }
        let visibleArea = screen.visibleFrame
        if let match = anchor(near: frame, in: visibleArea, within: Self.anchorTolerance) {
            guard geometry.anchors?[id] != match.anchor || geometry.offsets[id] != nil else { return false }
            if geometry.anchors == nil { geometry.anchors = [:] }
            geometry.anchors?[id] = match.anchor
            geometry.offsets.removeValue(forKey: id)
            return true
        }
        let offset = NSPoint(x: frame.minX - visibleArea.minX, y: visibleArea.maxY - frame.maxY)
        guard offset != geometry.offsets[id] else { return false }
        geometry.offsets[id] = offset
        geometry.anchors?.removeValue(forKey: id)
        return true
    }

    private func saveGeometry() {
        if let data = try? JSONEncoder().encode(geometry) {
            defaults.set(data, forKey: "windowGeometry")
        }
    }

    private func saveSettings() {
        if let data = try? JSONEncoder().encode(settings) {
            defaults.set(data, forKey: "windowPlacement")
        }
    }

    private static func identifier(of screen: NSScreen) -> String? {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let value = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue()
        else { return nil }
        return CFUUIDCreateString(nil, value) as String
    }

    private static func screen(containing frame: NSRect) -> NSScreen? {
        NSScreen.screens.filter { $0.frame.intersects(frame) }.max {
            let first = frame.intersection($0.frame)
            let second = frame.intersection($1.frame)
            return first.width * first.height < second.width * second.height
        }
    }

    static func positionedFrame(
        size: NSSize, visibleArea: NSRect, anchor: WindowPlacementSettings.Anchor, offset: NSPoint?,
        horizontalInset: CGFloat = WindowPlacementSettings.defaultInset,
        verticalInset: CGFloat = WindowPlacementSettings.defaultInset
    ) -> NSRect {
        let width = min(size.width, visibleArea.width)
        let height = min(size.height, visibleArea.height)
        if let offset {
            let restored = NSRect(
                x: visibleArea.minX + offset.x, y: visibleArea.maxY - height - offset.y,
                width: width, height: height
            )
            return clamped(restored, to: visibleArea)
        }
        let xInset = min(horizontalInset, (visibleArea.width - width) / 2)
        let yInset = min(verticalInset, (visibleArea.height - height) / 2)
        let left = visibleArea.minX + xInset
        let right = visibleArea.maxX - width - xInset
        let bottom = visibleArea.minY + yInset
        let top = visibleArea.maxY - height - yInset
        let origin: NSPoint
        switch anchor {
        case .bottomRight: origin = NSPoint(x: right, y: bottom)
        case .bottomLeft: origin = NSPoint(x: left, y: bottom)
        case .topRight: origin = NSPoint(x: right, y: top)
        case .topLeft: origin = NSPoint(x: left, y: top)
        case .center: origin = NSPoint(x: visibleArea.midX - width / 2, y: visibleArea.midY - height / 2)
        }
        return clamped(NSRect(origin: origin, size: NSSize(width: width, height: height)), to: visibleArea)
    }

    static func resizedFrame(_ frame: NSRect, to size: NSSize, in visibleArea: NSRect) -> NSRect {
        let width = min(max(size.width, minimumSize.width), visibleArea.width)
        let height = min(max(size.height, minimumSize.height), visibleArea.height)
        let x = resizedOrigin(min: frame.minX, max: frame.maxX, length: width,
                              areaMin: visibleArea.minX, areaMax: visibleArea.maxX)
        let y = resizedOrigin(min: frame.minY, max: frame.maxY, length: height,
                              areaMin: visibleArea.minY, areaMax: visibleArea.maxY)
        return clamped(NSRect(x: x, y: y, width: width, height: height), to: visibleArea)
    }

    private static func resizedOrigin(
        min: CGFloat, max: CGFloat, length: CGFloat, areaMin: CGFloat, areaMax: CGFloat
    ) -> CGFloat {
        let nearInset = min - areaMin
        let farInset = areaMax - max
        // Keep a centered axis centered even when the frame has been rounded to whole points.
        if abs(nearInset - farInset) <= 1 { return (min + max - length) / 2 }
        return nearInset < farInset ? min : max - length
    }

    private static func clamped(_ frame: NSRect, to area: NSRect) -> NSRect {
        let width = min(frame.width, area.width)
        let height = min(frame.height, area.height)
        return NSRect(
            x: min(max(frame.minX, area.minX), area.maxX - width),
            y: min(max(frame.minY, area.minY), area.maxY - height),
            width: width, height: height
        )
    }
}
