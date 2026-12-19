#if os(macOS)
import AppKit

/// The formula remains part of its native text view. Only the pencil takes
/// mouse events away from the editor, including in positioned text boxes.
@MainActor
final class MarkdownEquationControls: NSObject {
    private weak var editor: NotesTextView?
    private var tracking: NSTrackingArea?
    private(set) var button: NSButton?
    private typealias Placement = (range: NSRange, frame: CGRect)
    private var placements: [Placement]?
    private var layoutSize = CGSize.zero
    private var hovered: Placement?
    private var bridge = CGRect.null

    init(_ editor: NotesTextView) {
        self.editor = editor
        super.init()
        refresh()
    }

    func refresh() {
        hide()
        placements = nil
        guard let editor else { return }
        if editor.mathLayout.starts.isEmpty {
            if let tracking { editor.removeTrackingArea(tracking) }
            tracking = nil
        } else if tracking == nil {
            let area = NSTrackingArea(rect: .zero,
                                      options: [.inVisibleRect, .mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow],
                                      owner: self, userInfo: nil)
            editor.addTrackingArea(area)
            tracking = area
        }
    }

    func hide() {
        guard hovered != nil else { return }
        button?.isHidden = true
        hovered = nil
        bridge = .null
    }

    private var activeEditor: NotesTextView? {
        guard let editor, editor.isEditable, editor.window != nil, !editor.isHiddenOrHasHiddenAncestor,
              !editor.hasMarkedText(), !editor.mathLayout.starts.isEmpty else { return nil }
        return editor
    }

    func buttonHit(at point: CGPoint) -> NSView? {
        guard let button, !button.isHidden, button.frame.contains(point) else { return nil }
        guard activeEditor != nil else { hide(); return nil }
        return button
    }

    @objc(mouseEntered:) private func entered(_ event: NSEvent) { moved(event) }
    @objc(mouseExited:) private func exited(_ event: NSEvent) { hide() }
    @objc(mouseMoved:) private func moved(_ event: NSEvent) {
        guard let editor, event.window === editor.window else { return }
        track(editor.convert(event.locationInWindow, from: nil))
    }

    func track(_ point: CGPoint) {
        guard let editor = activeEditor, editor.visibleRect.contains(point) else { hide(); return }
        // Defer layout until the first hover, then reuse it between moves.
        if placements == nil || layoutSize != editor.bounds.size {
            hide()
            layoutSize = editor.bounds.size
            placements = editor.mathLayout.placements(in: editor).map { ($0.formula.range, $0.frame) }
        }
        let target = bridge.contains(point) ? hovered : placements?.first(where: { $0.frame.contains(point) })
        guard let target else { hide(); return }
        // Both the body and a box covering it can receive tracking events.
        let page = (editor.superview as? UnifiedMacPageView) ?? (editor.superview?.superview as? UnifiedMacPageView)
        if let page {
            guard page.activeTool == .text, page.inkView.isInputEnabled,
                  page.textInput(at: page.convert(point, from: editor)) === editor else { hide(); return }
        }
        let visible = editor.visibleRect
        let zoom = max(0.25, editor.enclosingScrollView?.magnification ?? 1)
        let side = min(24 / zoom, visible.width, visible.height)
        let gap = 4 / zoom
        let frame = target.frame
        let right = frame.maxX + gap + side <= visible.maxX
        let anchor = CGPoint(x: right ? frame.maxX : frame.minX, y: frame.midY)
        let x = right ? anchor.x + gap : anchor.x - side - gap
        let rect = CGRect(x: max(visible.minX, min(visible.maxX - side, x)),
                          y: max(visible.minY, min(visible.maxY - side, anchor.y - side / 2)),
                          width: side, height: side)
        if hovered?.range == target.range, button?.frame == rect { return }
        if button == nil {
            let pencil = NSButton()
            pencil.title = ""
            pencil.bezelStyle = .circular
            pencil.controlSize = .small
            pencil.imagePosition = .imageOnly
            pencil.image = NSImage(systemSymbolName: "pencil", accessibilityDescription: nil)
            pencil.toolTip = "Edit equation"
            pencil.setAccessibilityLabel("Edit equation")
            pencil.target = self
            pencil.action = #selector(edit)
            editor.addSubview(pencil)
            button = pencil
        }
        hovered = target
        bridge = rect.union(CGRect(origin: anchor, size: CGSize(width: 1, height: 1))).insetBy(dx: -gap, dy: -gap)
        button?.frame = rect
        button?.bounds = CGRect(x: 0, y: 0, width: 24, height: 24)
        button?.isHidden = false
    }

    @objc private func edit() {
        guard let editor = activeEditor, let hovered, button?.isHidden == false,
              let target = editor.mathLayout.placements(in: editor).first(where: { $0.formula.range == hovered.range })
        else { hide(); return }
        hide()
        editor.openEquationEditor(for: target.formula.range, at: target.frame)
    }

    func handleMouseDown(_ event: NSEvent) -> Bool {
        guard event.type == .leftMouseDown, event.clickCount == 1 || event.clickCount == 2,
              event.modifierFlags.intersection([.shift, .control, .option, .command]).isEmpty,
              let editor = activeEditor, let window = editor.window, event.window === window else { return false }
        let point = editor.convert(event.locationInWindow, from: nil)
        guard let target = editor.mathLayout.placements(in: editor).first(where: { $0.frame.contains(point) }),
              window.makeFirstResponder(editor) else { return false }
        hide()
        if event.clickCount == 2 {
            editor.openEquationEditor(for: target.formula.range, at: target.frame)
        } else {
            // A caret inside the source reveals it and moves the rendered hit
            // target before AppKit can deliver the second click.
            editor.setSelectedRange(NSRange(location: NSMaxRange(target.formula.range), length: 0))
        }
        return true
    }
}
#endif
