#if os(macOS)
import AppKit
import NotesCore

/// Existing archives may reuse a UUID across object types.
struct QuickAddSource: Equatable {
    let id: UUID
    var kind: PageObjectAnchorKind? = nil

    func lockState(in content: PageContent) -> Bool? {
        switch kind {
        case nil: return content.diagrams.first { $0.id == id }?.isLocked
        case .image: return content.images.first { $0.id == id }?.isLocked
        case .textBox, .equation: return nil
        }
    }

    @MainActor func frame(on page: UnifiedMacPageView) -> CGRect? {
        switch kind {
        case .image: return page.imageViews[id]?.frame
        case .textBox: return page.textBoxViews[id]?.frame
        case .equation: return page.equationViews[id]?.frame
        case nil:
            guard let object = page.diagramView.diagrams.first(where: { $0.id == id }) else { return nil }
            return page.diagramView.visualBounds(of: object)
        }
    }

    @MainActor func port(on page: UnifiedMacPageView, side: PageDiagram.AnchorSide, frame: CGRect) -> InkPoint {
        if kind == nil, let diagram = page.diagramView.diagrams.first(where: { $0.id == id }) {
            return PageDiagramGeometry.anchorPoint(on: diagram, side: side)
        }
        return PageDiagramGeometry.anchorPoint(in: frame, side: side)
    }
}

/// A window-local tracking area observes the page without intercepting its input.
/// Only the visible buttons become hit targets.
@MainActor
final class MacDiagramQuickAdd: NSObject {
    private weak var page: UnifiedMacPageView?
    let button = NSButton()
    let lockButton = NSButton()
    private(set) var source: QuickAddSource?
    private var sourceFrame = CGRect.null
    private var bridge = CGRect.null
    private var hoverRegions: [(diagram: PageDiagram, bounds: CGRect)]?
    private var choosing = false

    init(page: UnifiedMacPageView) {
        self.page = page
        super.init()
        for control in [button, lockButton] {
            control.title = ""
            control.bezelStyle = .circular
            control.imagePosition = .imageOnly
            control.controlSize = .small
            control.target = self
            control.isHidden = true
            page.addSubview(control, positioned: .above, relativeTo: page.selectionView)
        }
        button.image = NSImage(systemSymbolName: "plus", accessibilityDescription: nil)
        button.toolTip = "Add connected object"
        button.setAccessibilityLabel("Add connected object")
        button.action = #selector(openMenu)
        lockButton.action = #selector(toggleLock)
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .inVisibleRect, .activeInKeyWindow],
                                  owner: self, userInfo: nil)
        page.addTrackingArea(area)
    }

    /// Recompute regions lazily on the next hover, never during a drawing gesture.
    func contentDidChange() {
        hoverRegions = nil
        guard let page, let source else { return }
        if !page.inkView.isInputEnabled || source.frame(on: page) != sourceFrame || page.selectionController?.hasPreview == true {
            hide()
        } else if let controller = page.selectionController, let locked = source.lockState(in: controller.content) {
            updateLockButton(locked: locked)
        }
    }

    func hide() {
        source = nil
        sourceFrame = .null
        bridge = .null
        button.isHidden = true
        lockButton.isHidden = true
    }

    @objc(mouseEntered:) private func entered(_ event: NSEvent) { moved(event) }
    @objc(mouseMoved:) private func moved(_ event: NSEvent) {
        guard let page, event.window === page.window else { return }
        track(page.convert(event.locationInWindow, from: nil))
    }
    @objc(mouseExited:) private func exited(_ event: NSEvent) { if !choosing { hide() } }

    func buttonHit(at point: CGPoint) -> NSButton? {
        guard !button.isHidden, page?.inkView.isInputEnabled == true,
              page?.inkView.isDrawing == false, page?.selectionController?.hasPreview == false else { return nil }
        if button.frame.contains(point) { return button }
        if !lockButton.isHidden && lockButton.frame.contains(point) { return lockButton }
        return nil
    }

    func track(_ point: CGPoint) {
        guard !choosing else { return }
        guard let page, page.inkView.isInputEnabled, !page.inkView.isDrawing,
              let controller = page.selectionController, !controller.hasPreview,
              page.visibleRect.contains(point) else { hide(); return }
        // Let the pointer cross the gap even if another object lies beneath it.
        if bridge.contains(point) { return }
        let zoom = max(0.25, page.enclosingScrollView?.magnification ?? 1)
        let location = InkPoint(x: point.x, y: point.y)
        if hoverRegions == nil {
            let diagrams = page.diagramView.diagrams
            guard diagrams.count <= PageDiagramLimits.maximumObjects else { hide(); return }
            let targets = Dictionary(diagrams.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            hoverRegions = diagrams.map { value in
                // Resolve each arrow once per updated snapshot. Pointer moves
                // then test its bounds and reuse the renderer’s path/label hit.
                var hit = value
                if value.kind == .connector && !value.isLocked {
                    if let end = value.endAttachment, end.targetKind == nil, let target = targets[end.targetDiagramID] {
                        hit.end = PageDiagramGeometry.anchorPoint(on: target, side: end.side)
                    }
                    if let start = value.startAttachment, start.targetKind == nil, let target = targets[start.targetDiagramID] {
                        hit.start = PageDiagramGeometry.anchorPoint(on: target, side: start.side)
                    }
                    // The hover test uses the cached coordinates with an empty
                    // target list. Keep port directions for the elbow legs.
                }
                return (hit, page.diagramView.visualBounds(of: hit, in: []))
            }
        }
        let hitDiagram = hoverRegions?.reversed().first(where: {
            $0.bounds.insetBy(dx: -5, dy: -5).contains(point) && page.diagramView.hitTestDiagram($0.diagram, at: location, in: [])
        })?.diagram
        let hit: QuickAddSource
        let locked: Bool?
        // Text boxes and equations sit above diagrams, which sit above images.
        if let box = controller.content.textBoxes.reversed().first(where: { page.textBoxViews[$0.id]?.frame.contains(point) == true }) {
            hit = QuickAddSource(id: box.id, kind: .textBox)
            locked = nil
        } else if let equation = controller.content.equations.reversed().first(where: { page.equationViews[$0.id]?.frame.contains(point) == true }) {
            hit = QuickAddSource(id: equation.id, kind: .equation)
            locked = nil
        } else if let hitDiagram {
            hit = QuickAddSource(id: hitDiagram.id)
            locked = hitDiagram.isLocked
        } else if let image = controller.content.images.reversed().first(where: { page.imageViews[$0.id]?.frame.contains(point) == true }) {
            hit = QuickAddSource(id: image.id, kind: .image)
            locked = image.isLocked
        } else {
            hide()
            return
        }
        let visible = page.visibleRect
        // Leave the selected box's side grip and its hit area free.
        let resizingBox = hit.kind == .textBox && controller.singleSelectedTextBoxID == hit.id
        let size = 24 / zoom, gap = resizingBox ? 5 + 10 / zoom : 4 / zoom
        let groupWidth = locked == nil ? size : size * 2 + gap
        guard visible.width >= groupWidth, visible.height >= size, let rect = hit.frame(on: page) else { hide(); return }
        // Use an actual side port (including a triangle's inset ports). For a
        // long arrow, keep the control beside the part the user is pointing at.
        func port(_ side: PageDiagram.AnchorSide) -> InkPoint {
            if hit.kind == nil, let hitDiagram {
                return hitDiagram.kind == .connector ? location : PageDiagramGeometry.anchorPoint(on: hitDiagram, side: side)
            }
            return PageDiagramGeometry.anchorPoint(in: rect, side: side)
        }
        var anchor = port(.right)
        var x = anchor.x + gap
        let useLeft = x + groupWidth > visible.maxX
        if useLeft {
            anchor = port(.left)
            x = anchor.x - gap - groupWidth
        }
        let group = CGRect(x: max(visible.minX, min(visible.maxX - groupWidth, x)),
                           y: max(visible.minY, min(visible.maxY - size, anchor.y - size / 2)), width: groupWidth, height: size)
        bridge = group.union(CGRect(x: anchor.x, y: anchor.y, width: 1, height: 1)).insetBy(dx: -gap, dy: -gap)
        source = hit
        sourceFrame = rect
        button.frame = CGRect(x: useLeft ? group.maxX - size : group.minX, y: group.minY, width: size, height: size)
        button.bounds = CGRect(x: 0, y: 0, width: 24, height: 24)
        button.isHidden = false
        lockButton.isHidden = locked == nil
        if let locked {
            lockButton.frame = CGRect(x: useLeft ? group.minX : group.maxX - size, y: group.minY, width: size, height: size)
            lockButton.bounds = button.bounds
            updateLockButton(locked: locked)
        }
    }

    private func updateLockButton(locked: Bool) {
        let action = locked ? "Unlock object" : "Lock object"
        guard lockButton.toolTip != action else { return }
        lockButton.image = NSImage(systemSymbolName: locked ? "lock.fill" : "lock.open", accessibilityDescription: nil)
        lockButton.toolTip = action
        lockButton.setAccessibilityLabel(action)
        lockButton.setAccessibilityValue(locked ? "Locked" : "Unlocked")
    }

    @objc private func toggleLock() {
        guard !lockButton.isHidden, let source, let controller = page?.selectionController else { return }
        controller.toggleObjectLock(source)
    }

    @objc private func openMenu() {
        guard let source, let page, page.inkView.isInputEnabled, source.frame(on: page) != nil else {
            hide(); return
        }
        choosing = true
        let menu = menu(for: source)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY), in: button)
        choosing = false
        hide()
    }

    func menu(for source: QuickAddSource) -> NSMenu {
        let menu = NSMenu(title: "Add connected object")
        for (kind, title, symbol, roundedTableCorners) in Self.choices {
            let item = NSMenuItem(title: title, action: #selector(addObject(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = Choice(source: source, kind: kind, roundedTableCorners: roundedTableCorners)
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            menu.addItem(item)
        }
        return menu
    }

    private struct Choice {
        let source: QuickAddSource
        let kind: PageDiagram.Kind
        let roundedTableCorners: Bool
    }
    private static let choices: [(PageDiagram.Kind, String, String, Bool)] = [
        (.rectangle, "Rectangle", "rectangle", false), (.roundedRectangle, "Rounded rectangle", "capsule", false),
        (.ellipse, "Ellipse", "oval", false), (.triangle, "Triangle", "triangle", false),
        (.diamond, "Diamond", "diamond", false), (.table, "Table", "tablecells", false),
        (.table, "Rounded table", "tablecells", true)
    ]

    @objc func addObject(_ item: NSMenuItem) {
        guard let choice = item.representedObject as? Choice else { return }
        _ = page?.selectionController?.addConnectedObject(from: choice.source, kind: choice.kind,
                                                          roundedTableCorners: choice.roundedTableCorners)
    }
}

@MainActor
extension MacPageSelectionController {
    @discardableResult
    func toggleObjectLock(_ source: QuickAddSource) -> Bool {
        guard let page, page.inkView.isInputEnabled, !page.inkView.isDrawing, !hasPreview,
              page.window?.attachedSheet == nil else { return false }
        var next = content
        let locked: Bool
        switch source.kind {
        case nil:
            guard let index = content.diagrams.firstIndex(where: { $0.id == source.id }) else { return false }
            let object = content.diagrams[index]
            let frames = object.hasExternalAttachment ? page.externalAnchorFrames(in: content) : [:]
            next.diagrams[index] = PageDiagramGeometry.togglingLock(on: object, in: content.diagrams, frames: frames)
            locked = next.diagrams[index].isLocked
        case .image:
            guard let index = content.images.firstIndex(where: { $0.id == source.id }) else { return false }
            next.images[index].isLocked.toggle()
            locked = next.images[index].isLocked
        case .textBox, .equation: return false
        }
        return commit(next, action: locked ? "Lock Object" : "Unlock Object")
    }

    /// Attach both objects before committing so limit failures and Undo cannot
    /// leave a shape without its arrow. A free-ended arrow is completed in place.
    @discardableResult
    func addConnectedObject(from source: QuickAddSource, kind: PageDiagram.Kind, roundedTableCorners: Bool = false) -> Bool {
        guard let page, page.inkView.isInputEnabled, !hasPreview, !page.inkView.isDrawing, kind != .connector,
              var sourceFrame = source.frame(on: page) else { return false }
        let arrowIndex = source.kind == nil ? content.diagrams.firstIndex(where: { $0.id == source.id && $0.kind == .connector }) : nil
        var anchor: QuickAddSource? = source
        if let arrowIndex {
            let arrow = content.diagrams[arrowIndex]
            anchor = nil
            sourceFrame = CGRect(x: arrow.end.x, y: arrow.end.y, width: 0, height: 0)
            if let attachment = arrow.endAttachment {
                let target = QuickAddSource(id: attachment.targetDiagramID, kind: attachment.targetKind)
                guard let rect = target.frame(on: page) else { return false }
                if !arrow.isLocked || target.port(on: page, side: attachment.side, frame: rect) == arrow.end {
                    anchor = target
                    sourceFrame = rect
                }
            }
        }
        let size = kind == .table ? CGSize(width: 360, height: 180) : CGSize(width: 240, height: 140)
        var obstacles = content.diagrams.filter { $0.kind != .connector }.map { CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height) }
        obstacles.append(contentsOf: page.imageViews.values.map(\.frame))
        obstacles.append(contentsOf: page.equationViews.values.map(\.frame))
        obstacles.append(contentsOf: page.textBoxViews.values.map(\.frame))
        guard let (frame, sides) = connectedPlacement(near: sourceFrame, size: size, pageWidth: page.bounds.width, obstacles: obstacles) else {
            onPasteError?("There isn’t room for another connected object here."); return false
        }
        let options = page.diagramOptions
        let object = PageDiagram(kind: kind, x: frame.minX, y: frame.minY, width: frame.width, height: frame.height,
                                 colorHex: page.inkView.colorHex, lineWidth: page.inkView.lineWidth,
                                 linePattern: page.inkView.linePattern, fill: options.fill,
                                 rows: min(PageDiagramLimits.maximumRows, max(1, options.rows)),
                                 columns: min(PageDiagramLimits.maximumColumns, max(1, options.columns)),
                                 roundedTableCorners: kind == .table && roundedTableCorners)
        let end = PageDiagramGeometry.anchorPoint(on: object, side: sides.1)
        let endAttachment = PageDiagramAttachment(targetDiagramID: object.id, side: sides.1, followsTarget: true)
        var next = content
        next.diagrams.append(object)
        if let arrowIndex, anchor == nil, !content.diagrams[arrowIndex].isLocked {
            next.diagrams[arrowIndex].end = end
            next.diagrams[arrowIndex].endAttachment = endAttachment
        } else {
            // A locked free end can start a branch, but the existing arrow keeps
            // its geometry. The new arrow starts at that frozen page coordinate.
            let start = anchor?.port(on: page, side: sides.0, frame: sourceFrame)
                ?? InkPoint(x: sourceFrame.midX, y: sourceFrame.midY)
            let startAttachment = anchor.map {
                PageDiagramAttachment(targetDiagramID: $0.id, side: sides.0, targetKind: $0.kind, followsTarget: true)
            }
            let connector = PageDiagram(kind: .connector, colorHex: page.inkView.colorHex,
                lineWidth: page.inkView.lineWidth, linePattern: page.inkView.linePattern,
                start: start, end: end,
                startAttachment: startAttachment,
                endAttachment: endAttachment, route: options.route, arrowHeads: .end)
            next.diagrams.append(connector)
        }
        next.diagrams = PageDiagramGeometry.routedConnectors(in: next.diagrams, frames: page.externalAnchorFrames(in: next),
                                                           movedDiagramIDs: [object.id])
        do { try PageDiagramLimits.validate(next) }
        catch { onPasteError?(error.localizedDescription); return false }
        guard commit(next, action: "Add Connected Object") else { return false }
        finishObjectPlacement(selecting: MacPageSelection(diagrams: [object.id]))
        page.scrollToVisible(frame.insetBy(dx: -12, dy: -12))
        return true
    }

    private func connectedPlacement(near source: CGRect, size: CGSize, pageWidth: CGFloat, obstacles: [CGRect])
        -> (CGRect, (PageDiagram.AnchorSide, PageDiagram.AnchorSide))? {
        let gap: CGFloat = 56, margin: CGFloat = 12
        guard pageWidth >= size.width + 2 * margin else { return nil }
        let x = min(max(source.midX - size.width / 2, margin), pageWidth - margin - size.width)
        let y = max(margin, source.midY - size.height / 2)
        let candidates: [(CGPoint, PageDiagram.AnchorSide, PageDiagram.AnchorSide)] = [
            (CGPoint(x: source.maxX + gap, y: y), .right, .left),
            (CGPoint(x: x, y: source.maxY + gap), .bottom, .top),
            (CGPoint(x: source.minX - gap - size.width, y: y), .left, .right),
            (CGPoint(x: x, y: source.minY - gap - size.height), .top, .bottom)
        ]
        let allowed = CGRect(x: margin, y: margin, width: pageWidth - 2 * margin, height: 100_000 - 2 * margin)
        func fits(_ rect: CGRect) -> Bool {
            allowed.contains(rect) && !obstacles.contains { $0.insetBy(dx: -margin, dy: -margin).intersects(rect) }
        }
        for (origin, from, to) in candidates {
            let rect = CGRect(origin: origin, size: size)
            if fits(rect) { return (rect, (from, to)) }
        }
        // A crowded diagram can expand vertically. Skip occupied rows in one
        // sorted pass rather than retrying arbitrary offsets until one works.
        var below = CGRect(x: x, y: source.maxY + gap, width: size.width, height: size.height)
        for obstacle in obstacles.sorted(by: { $0.minY < $1.minY }) {
            let padded = obstacle.insetBy(dx: -margin, dy: -margin)
            if padded.intersects(below) { below.origin.y = padded.maxY + gap }
        }
        return fits(below) ? (below, (.bottom, .top)) : nil
    }
}
#endif
