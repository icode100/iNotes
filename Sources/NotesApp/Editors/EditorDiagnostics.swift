#if os(macOS)
import AppKit
import SwiftUI
import NotesCore
import PencilKit
import PDFKit
import ImageIO

/// Models a key window with a local pointer position for stationary-cursor
/// tests without activating this offscreen app or moving the user's pointer.
private final class EditorDiagnosticWindow: NSWindow {
    var testPointerLocation: NSPoint?
    override var isKeyWindow: Bool { testPointerLocation != nil || super.isKeyWindow }
    override var mouseLocationOutsideOfEventStream: NSPoint {
        testPointerLocation ?? super.mouseLocationOutsideOfEventStream
    }
}

private final class PenBenchmarkWorker: @unchecked Sendable {
    private let lock = NSLock()
    private var outcome: Result<Int, Error>?
    var result: Result<Int, Error>? { lock.withLock { outcome } }

    func finish(_ result: Result<Int, Error>) {
        lock.withLock { outcome = result }
    }
}

@MainActor
private final class HeadingFieldDiagnosticState: ObservableObject {
    @Published var identity = 0
    @Published var visible = true
    @Published var readOnly = false
    @Published var rejectRenames = false
    @Published var dark = false
}

private struct HeadingFieldDiagnosticView: View {
    @ObservedObject var store: NotesStore
    @ObservedObject var state: HeadingFieldDiagnosticState
    let sheetID: UUID

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if state.visible {
                VStack(alignment: .leading, spacing: 12) {
                    SheetTitleField(title: store.library.node(id: sheetID)?.title ?? "", isReadOnly: state.readOnly) { candidate in
                        guard !state.rejectRenames else { return false }
                        store.rename(sheetID, to: candidate)
                        return store.library.node(id: sheetID)?.title == candidate
                    }
                    TagsField(store: store, pageID: sheetID)
                        .disabled(state.readOnly)
                }.id(state.identity)
            }
            LibrarySaveButton(store: store, placement: .workspace)
            Spacer(minLength: 0)
        }.padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .preferredColorScheme(state.dark ? .dark : .light)
    }
}

/// Explicitly invoked by --self-test. No global input events or user files are used.
@MainActor
enum EditorDiagnostics {
    struct Failure: Error, CustomStringConvertible {
        let description: String
    }

    static func runFloatingPaperCursorChecks() throws -> Int {
        _ = NSApplication.shared
        let window = EditorDiagnosticWindow(contentRect: NSRect(x: -5600, y: -5600, width: 1000, height: 600),
            styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { NSCursor.arrow.set(); window.close() }
        let scroll = PageZoomScrollView(frame: NSRect(x: 0, y: 0, width: 1000, height: 600))
        let clip = CenteredPageClipView()
        scroll.contentView = clip
        scroll.allowsMagnification = true
        scroll.minMagnification = 0.25
        let page = UnifiedMacPageView(frame: NSRect(origin: .zero, size: InkExport.paperSize))
        page.paperView.paper = .blank
        scroll.documentView = page
        window.contentView = scroll
        scroll.configureFloatingPage(EdgeInsets(top: 72, leading: 196, bottom: 64, trailing: 0), paperHex: page.theme.paperHex)
        var checks = 0
        func check(_ condition: Bool, _ detail: String) throws {
            guard condition else { throw Failure(description: "Floating paper cursor: \(detail)") }
            checks += 1
        }
        func tracking(_ type: NSEvent.EventType, at point: NSPoint) throws -> NSEvent {
            guard let event = NSEvent.enterExitEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 1, trackingNumber: 0, userData: nil) else {
                throw Failure(description: "Cannot construct local paper tracking event")
            }
            return event
        }
        func contact(_ type: NSEvent.EventType, at point: NSPoint) throws -> NSEvent {
            guard let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 0.6) else {
                throw Failure(description: "Cannot construct local paper contact event")
            }
            return event
        }
        for zoom in [0.34, 0.43] {
            scroll.applyZoom(.scale(zoom))
            scroll.layoutSubtreeIfNeeded()
            clip.scroll(to: NSPoint(x: clip.bounds.minX, y: 140))
            scroll.reflectScrolledClipView(clip)
            let paper = page.convert(page.bounds, to: nil)
            let viewport = scroll.convert(scroll.bounds, to: nil)
            let y = paper.intersection(viewport).midY
            try check(scroll.documentCursor === NSCursor.arrow, "the clip fallback is an arrow at \(zoom) zoom")
            for (edge, direction) in [(paper.minX, -1.0), (paper.maxX, 1.0)] {
                let gutter = NSPoint(x: edge + 3 * direction, y: y)
                let inside = NSPoint(x: edge - 3 * direction, y: y)
                try check(viewport.contains(gutter) && paper.contains(inside) && page.isInPaperGutter(at: gutter)
                    && page.hitTest(clip.convert(gutter, from: nil)) == nil,
                    "paper and nonwriting gutter land on opposite sides of the exact edge")
                page.inkView.mouseEntered(with: try tracking(.mouseEntered, at: inside))
                try check(NSCursor.current === page.inkView.tipCursor(), "entering either edge restores the pen dot")
                page.inkView.mouseExited(with: try tracking(.mouseExited, at: gutter))
                try check(NSCursor.current === NSCursor.arrow, "leaving either edge restores the arrow")
                page.textView.cursorUpdate(with: try tracking(.cursorUpdate, at: gutter))
                try check(NSCursor.current === NSCursor.arrow, "a late body cursor update respects the gutter")
            }
        }
        let paper = page.convert(page.bounds, to: nil)
        let y = paper.intersection(scroll.convert(scroll.bounds, to: nil)).midY
        let inside = NSPoint(x: paper.minX + 14, y: y)
        let gutter = NSPoint(x: paper.minX - 6, y: y)
        page.inkView.mouseEntered(with: try tracking(.mouseEntered, at: inside))
        page.inkView.mouseDown(with: try contact(.leftMouseDown, at: inside))
        page.inkView.mouseUp(with: try contact(.leftMouseUp, at: gutter))
        try check(NSCursor.current === NSCursor.arrow && page.inkView.strokes.last?.points.last?.x == 0,
                    "lifting outside restores the arrow and keeps the existing edge-clamped stroke")
        page.activeTool = .text
        page.textView.cursorUpdate(with: try tracking(.cursorUpdate, at: inside))
        try check(NSCursor.current === NSCursor.iBeam && scroll.documentCursor === NSCursor.arrow,
                    "Text keeps its native I-beam on paper and an arrow outside")
        return checks
    }

    /// Time direct AppKit event handlers and the real page commit on disposable notes.
    /// Event construction, visible drawing and compositor delivery are outside this measurement.
    static func measurePenWithHistory() throws -> String {
        _ = NSApplication.shared
        let fixture = FileManager.default.temporaryDirectory.appendingPathComponent("iNotes-pen-history-\(UUID())")
        let preferencesName = "io.inotes.pen-history.\(UUID())"
        guard let preferences = UserDefaults(suiteName: preferencesName) else {
            throw Failure(description: "Cannot allocate disposable pen benchmark preferences")
        }
        defer {
            preferences.removePersistentDomain(forName: preferencesName)
            try? FileManager.default.removeItem(at: fixture)
        }
        preferences.set(false, forKey: "autoSaveEnabled")
        try FileManager.default.createDirectory(at: fixture, withIntermediateDirectories: false)
        var library = NoteLibrary()
        let workbook = try library.create(kind: .workbook, title: "Pen benchmark")
        let chapter = try library.create(kind: .chapter, title: "Notes", parentID: workbook)
        let pageID = try library.create(kind: .sheet, title: "Writing", parentID: chapter)
        guard var page = library.node(id: pageID) else { throw Failure(description: "Missing pen benchmark page") }
        let seedStrokeCount = 500
        page.strokes = (0..<seedStrokeCount).map { index in
            let origin = Double(20 + index % 300)
            let points: [InkPoint] = (0..<80).map { step in
                InkPoint(x: 35 + Double(step) * 3, y: origin + sin(Double(step) / 3) * 4, pressure: 0.6)
            }
            return InkStroke(points: points)
        }
        page.attachments = [NoteAttachment(filename: "sample.dat", data: Data(repeating: 137, count: 6 * 1024 * 1024))]
        try library.update(page)
        let seed = try LibraryArchive.encode(library)
        let history = WorkbookHistory(destination: fixture, ownerID: UUID())
        _ = try history.record(seed, workbooks: [workbook])
        var archives: [URL] = []
        for number in 1...4 {
            try library.rename(id: pageID, title: "Writing \(number)")
            if number == 3, var replacement = library.node(id: pageID) {
                replacement.attachments[0].data = Data(repeating: 83, count: 6 * 1024 * 1024)
                try library.update(replacement)
            }
            let url = fixture.appendingPathComponent("snapshot-\(number).inotes")
            try LibraryArchive.encode(library).write(to: url, options: .atomic)
            archives.append(url)
        }
        let worker = PenBenchmarkWorker()
        let ready = DispatchSemaphore(value: 0)
        let group = DispatchGroup()
        let historyQueue = DispatchQueue(label: "io.inotes.diagnostic.pen-history", qos: .utility)
        let trials = 80
        func recordSamples(active: Bool) throws -> String {
            let name = active ? "active" : "idle"
            let trial = fixture.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: trial, withIntermediateDirectories: false)
            try seed.write(to: trial.appendingPathComponent("Library.json"), options: .atomic)
            let store = NotesStore(directory: trial, preferences: preferences)
            let canvas = InkDocumentView(frame: NSRect(x: 0, y: 0, width: 900, height: 740))
            canvas.tool = .pen
            canvas.strokes = page.strokes
            canvas.undoManager?.levelsOfUndo = 5
            canvas.commitStrokes = { strokes in store.update(pageID) { $0.strokes = strokes } }
            func event(_ type: NSEvent.EventType, x: Double, y: Double, pressure: Float) throws -> NSEvent {
                guard let event = NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: y), modifierFlags: [],
                    timestamp: 0, windowNumber: 0, context: nil, eventNumber: 1, clickCount: 1, pressure: pressure) else {
                    throw Failure(description: "Cannot construct pen benchmark event")
                }
                return event
            }
            let down = try event(.leftMouseDown, x: 120, y: 270, pressure: 0.55)
            let drags = try (1...10).map { step in
                try event(.leftMouseDragged, x: 120 + Double(step) * 3, y: 270 + sin(Double(step)) * 3, pressure: 0.6)
            }
            let lift = try event(.leftMouseUp, x: 153, y: 269, pressure: 0)
            if active {
                historyQueue.async(group: group) { [archives] in
                    ready.signal()
                    worker.finish(Result {
                        try archives.reduce(0) { published, url in
                            let bytes = try LibraryArchive.read(from: url)
                            return published + (try history.record(bytes, workbooks: [workbook])).publishedCount
                        }
                    })
                }
                guard ready.wait(timeout: .now() + 5) == .success else {
                    throw Failure(description: "The history workload did not start")
                }
            }
            var input: [Double] = [], lifts: [Double] = []
            func timed(_ perform: () -> Void) -> Double {
                let start = DispatchTime.now().uptimeNanoseconds
                perform()
                return Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
            }
            for _ in 0..<trials {
                autoreleasepool {
                    canvas.mouseDown(with: down)
                    var samples: [Double] = []
                    let overlaps = !active || worker.result == nil
                    for drag in drags { samples.append(timed { canvas.mouseDragged(with: drag) }) }
                    let liftTime = timed { canvas.mouseUp(with: lift) }
                    if overlaps && (!active || worker.result == nil) {
                        input.append(contentsOf: samples)
                        lifts.append(liftTime)
                    }
                }
            }
            guard lifts.count >= trials / 2, store.library.node(id: pageID)?.strokes.count == seedStrokeCount + trials else {
                throw Failure(description: "Too few overlapping pen samples or an incomplete pen fixture")
            }
            func summarize(_ values: [Double]) -> String {
                let sorted = values.sorted(), middle = sorted.count / 2
                let median = sorted.count.isMultiple(of: 2) ? (sorted[middle] + sorted[middle - 1]) / 2 : sorted[middle]
                let p95 = sorted[Int(ceil(Double(sorted.count) * 0.95)) - 1]
                return String(format: "n=%d, median %.3f ms, p95 %.3f ms", sorted.count, median, p95)
            }
            return "History \(name): drag (\(summarize(input))), lift (\(summarize(lifts)))"
        }
        let idle = try recordSamples(active: false)
        let active = Result { try recordSamples(active: true) }
        guard group.wait(timeout: .now() + 45) == .success, let result = worker.result else {
            throw Failure(description: "The pen benchmark history workload did not complete")
        }
        let published = try result.get()
        guard published == archives.count else { throw Failure(description: "The history workload missed one or more snapshots") }
        return "\(idle)\n\(try active.get())\n\(published) history revisions published; synthetic AppKit handler time only."
    }

    static func run() throws -> String {
        guard Bundle.main.bundleIdentifier != nil else {
            throw Failure(description: "Run --editor-test from the packaged iNotes.app; PencilKit requires an application bundle identifier.")
        }
        var checks = 0
        func check(_ condition: @autoclosure () -> Bool, _ message: String) throws {
            guard condition() else { throw Failure(description: "Editor diagnostic failed: \(message)") }
            checks += 1
        }

        _ = NSApplication.shared
        var text = "Native editing — café 日本語 📝"
        var rtf: Data?
        let richEditor = RichTextEditor(
            text: Binding(get: { text }, set: { text = $0 }),
            rtfData: Binding(get: { rtf }, set: { rtf = $0 })
        )
        let hosting = NSHostingView(rootView: richEditor)
        let window = EditorDiagnosticWindow(contentRect: NSRect(x: -4000, y: -4000, width: 640, height: 480),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil); window.close() }
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        func findTextView(_ view: NSView) -> NSTextView? {
            if let result = view as? NSTextView { return result }
            return view.subviews.lazy.compactMap(findTextView).first
        }
        guard let editor = findTextView(hosting) else { throw Failure(description: "Rich text view was not mounted") }
        try check(editor.isEditable && editor.isSelectable && editor.allowsUndo, "native editing and undo enabled")
        try check(editor.bounds.width > 100 && (editor.textContainer?.containerSize.width ?? 0) > 100,
                  "editor has usable text width after layout (view: \(editor.bounds.width), container: \(editor.textContainer?.containerSize.width ?? 0))")
        try check(editor.string == text, "initial Unicode text")
        try check(window.makeFirstResponder(editor), "editor accepts keyboard focus")
        editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
        editor.insertText("\nSecond line", replacementRange: editor.selectedRange())
        try check(text.hasSuffix("Second line"), "native typing updates binding")
        guard let encodedRTF = rtf else { throw Failure(description: "Native typing did not serialize RTF") }
        let decoded = try NSAttributedString(data: encodedRTF, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil)
        try check(decoded.string == text, "rich text Unicode roundtrip")

        editor.setSelectedRange(NSRange(location: 0, length: 6))
        RichTextEditor.perform(.heading)
        let headingFont = editor.attributedString().attribute(.font, at: 0, effectiveRange: nil) as? NSFont
        try check(headingFont?.pointSize == 26, "heading formatting")
        RichTextEditor.perform(.body)
        let bodyFont = editor.attributedString().attribute(.font, at: 0, effectiveRange: nil) as? NSFont
        try check(bodyFont?.pointSize == 16, "body formatting")
        RichTextEditor.perform(.bold)
        let boldFont = editor.attributedString().attribute(.font, at: 0, effectiveRange: nil) as? NSFont
        try check(boldFont.map { NSFontManager.shared.traits(of: $0).contains(.boldFontMask) } == true, "bold formatting")
        RichTextEditor.perform(.bold)
        let normalFont = editor.attributedString().attribute(.font, at: 0, effectiveRange: nil) as? NSFont
        try check(normalFont.map { !NSFontManager.shared.traits(of: $0).contains(.boldFontMask) } == true, "bold toggles off")
        editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
        RichTextEditor.perform(.checklist)
        try check(text.hasSuffix("☐ Second line"), "checklist insertion")
        // Each toolbar click normally arrives in its own AppKit event. These
        // synthetic calls share one event, so isolate the toggle's undo history.
        editor.breakUndoCoalescing()
        guard let textUndo = editor.undoManager else { throw Failure(description: "Native text undo manager is unavailable") }
        textUndo.removeAllActions()
        textUndo.beginUndoGrouping()
        RichTextEditor.perform(.checklist)
        editor.breakUndoCoalescing()
        textUndo.endUndoGrouping()
        try check(text.hasSuffix("☑ Second line"), "checklist toggle")
        try check(textUndo.canUndo, "checklist toggle registers native undo")
        textUndo.undo()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
        try check(text.hasSuffix("☐ Second line"), "native text undo (binding: \(text); view: \(editor.string); redo: \(textUndo.canRedo))")
        textUndo.redo()
        try check(text.hasSuffix("☑ Second line") && editor.string == text, "native text redo updates model and view")

        let canvas = InkDocumentView(frame: NSRect(origin: .zero, size: InkExport.paperSize))
        canvas.tool = .pen; canvas.lineWidth = 6; canvas.colorHex = "#30343B"
        let penCursor = canvas.tipCursor(magnification: 1)
        let zoomedCursor = canvas.tipCursor(magnification: 2)
        guard let penCursorTIFF = penCursor.image.tiffRepresentation, let penCursorBitmap = NSBitmapImageRep(data: penCursorTIFF),
              let zoomCursorTIFF = zoomedCursor.image.tiffRepresentation, let zoomCursorBitmap = NSBitmapImageRep(data: zoomCursorTIFF) else {
            throw Failure(description: "Cannot render the native pen-tip cursor")
        }
        func cursorAlphaBounds(_ bitmap: NSBitmapImageRep) -> NSRect {
            var result = NSRect.null
            for y in 0..<bitmap.pixelsHigh { for x in 0..<bitmap.pixelsWide {
                if (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.25 { result = result.union(NSRect(x: x, y: y, width: 1, height: 1)) }
            } }
            return result
        }
        let tipBounds = cursorAlphaBounds(penCursorBitmap), zoomTipBounds = cursorAlphaBounds(zoomCursorBitmap)
        try check(!tipBounds.isNull && penCursorBitmap.colorAt(x: penCursorBitmap.pixelsWide / 2, y: penCursorBitmap.pixelsHigh / 2)!.alphaComponent > 0.9
                  && penCursorBitmap.colorAt(x: 0, y: 0)!.alphaComponent == 0, "pen pointer renders a filled dot with transparent corners rather than crosshairs")
        try check(zoomTipBounds.width >= tipBounds.width * 1.6 && zoomTipBounds.width <= tipBounds.width * 2.4, "native pen-tip artwork grows with actual page magnification")
        try check(penCursor.hotSpot == NSPoint(x: penCursor.image.size.width / 2, y: penCursor.image.size.height / 2)
                  && canvas.tipCursor(magnification: 1) === penCursor, "native pen cursor keeps the ink point centered and reuses cached artwork")
        canvas.lineWidth = 3; canvas.tool = .highlighter
        guard let highlighterCursorTIFF = canvas.tipCursor(magnification: 1).image.tiffRepresentation,
              let highlighterCursorBitmap = NSBitmapImageRep(data: highlighterCursorTIFF) else { throw Failure(description: "Cannot render native chisel-tip cursor") }
        let cx = highlighterCursorBitmap.pixelsWide / 2, cy = highlighterCursorBitmap.pixelsHigh / 2
        let offset = max(2, highlighterCursorBitmap.pixelsWide / 6)
        let diagonalA = highlighterCursorBitmap.colorAt(x: cx + offset, y: cy - offset)?.alphaComponent ?? 0
        let diagonalB = highlighterCursorBitmap.colorAt(x: cx + offset, y: cy + offset)?.alphaComponent ?? 0
        try check(max(diagonalA, diagonalB) > 0.5 && min(diagonalA, diagonalB) < 0.25,
                  "highlighter pointer renders a slanted chisel tip instead of a dot")
        canvas.tool = .pen; canvas.lineWidth = 2.5
        var committed: [InkStroke] = []
        canvas.onChange = { committed = $0 }
        func event(_ type: NSEvent.EventType, x: CGFloat, y: CGFloat, pressure: Float, modifiers: NSEvent.ModifierFlags = []) throws -> NSEvent {
            guard let event = NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: y), modifierFlags: modifiers,
                                                timestamp: 0, windowNumber: 0, context: nil, eventNumber: 1,
                                                clickCount: 1, pressure: pressure) else {
                throw Failure(description: "Cannot construct local canvas event")
            }
            return event
        }
        let down = try event(.leftMouseDown, x: 100, y: 100, pressure: 0.2)
        let drag = try event(.leftMouseDragged, x: 180, y: 150, pressure: 0.8)
        let up = try event(.leftMouseUp, x: 180, y: 150, pressure: 0)
        canvas.mouseDown(with: down)
        canvas.mouseDragged(with: drag)
        canvas.mouseUp(with: up)
        try check(committed.count == 1 && committed[0].points.count == 2, "mouse gesture saves one stroke")
        try check(abs((committed.first?.points.last?.pressure ?? 0) - 0.8) < 0.001, "pressure is retained")
        canvas.undo(nil)
        try check(committed.isEmpty && canvas.strokes.isEmpty, "drawing undo")
        canvas.redo(nil)
        try check(committed.count == 1 && canvas.strokes.count == 1, "drawing redo")
        canvas.tool = .eraser
        canvas.mouseDown(with: down)
        canvas.mouseUp(with: up)
        try check(committed.isEmpty, "stroke eraser")
        canvas.undo(nil)
        try check(committed.count == 1, "eraser undo")
        let movingLift = try event(.leftMouseUp, x: 192, y: 150, pressure: 0)
        let flickLift = try event(.leftMouseUp, x: 108, y: 100, pressure: 0.35)
        let tapLift = try event(.leftMouseUp, x: 100, y: 100, pressure: 0)
        for tool in [InkTool.pen, .pencil, .marker, .highlighter] {
            let freehand = InkDocumentView(frame: canvas.frame)
            freehand.tool = tool
            var edits = 0
            freehand.onChange = { _ in edits += 1 }
            freehand.mouseDown(with: down)
            freehand.mouseDragged(with: drag)
            freehand.mouseUp(with: movingLift)
            let saved = freehand.strokes
            try check(edits == 1 && saved.count == 1 && saved[0].points.map(\.x) == [100, 180, 192],
                      "\(tool) commits the final movement at lift in the original stroke")
            try check(abs((saved[0].points.last?.pressure ?? 0) - 0.8) < 0.001,
                      "\(tool) keeps the last contact pressure when lifting at zero pressure")
            freehand.undo(nil)
            try check(freehand.strokes.isEmpty, "\(tool) undoes the entire flick at once")
            freehand.redo(nil)
            try check(freehand.strokes == saved, "\(tool) redoes the flick with its original endpoint")
            freehand.mouseDown(with: down)
            freehand.mouseUp(with: flickLift)
            try check(freehand.strokes.last?.points.map(\.x) == [100, 108]
                      && abs((freehand.strokes.last?.points.last?.pressure ?? 0) - 0.35) < 0.001,
                      "\(tool) keeps a down-to-up flick and its reported positive pressure")
            freehand.mouseDown(with: down)
            freehand.mouseUp(with: tapLift)
            try check(freehand.strokes.last?.points.count == 1, "\(tool) keeps stationary taps as dots")
            let wobble = try event(.leftMouseDragged, x: 104, y: 101, pressure: 0.7)
            freehand.mouseDown(with: down)
            freehand.mouseDragged(with: wobble)
            freehand.mouseUp(with: flickLift)
            let points = freehand.strokes.last!.points
            try check(points.count == 3 && points[0].x == 100 && points[2].x == 108
                      && points[0].y == points[2].y && points[1].x == 104
                      && abs(abs(points[1].y - points[0].y) - 0.82) < 0.000001
                      && abs(points[1].pressure - 0.7) < 0.001,
                      "\(tool) lightly damps an interior deviation and preserves the endpoints and pressure")
            freehand.mouseDown(with: down)
            freehand.mouseDragged(with: try event(.leftMouseDragged, x: 104, y: 102, pressure: 0.7))
            freehand.mouseUp(with: flickLift)
            let capped = freehand.strokes.last!.points
            try check(capped.count == 3 && abs(abs(capped[1].y - capped[0].y) - 1.74) < 0.000001,
                      "\(tool) caps the interior correction at 0.26 page points")
            freehand.mouseDown(with: down)
            freehand.mouseDragged(with: try event(.leftMouseDragged, x: 104, y: 100, pressure: 0.7))
            freehand.mouseUp(with: try event(.leftMouseUp, x: 104, y: 104, pressure: 0))
            let corner = freehand.strokes.last!.points
            try check(corner.count == 3 && corner[1].x == corner[2].x && corner[0].y == corner[1].y,
                      "\(tool) preserves a deliberate right-angle corner")
        }
        let adjustableInk = InkDocumentView(frame: canvas.frame)
        let adjustableDrag = try event(.leftMouseDragged, x: 104, y: 101, pressure: 0.7)
        for (level, expectedDeviation) in [(-1, 1.0), (0, 1.0), (4, 0.82), (10, 0.55), (99, 0.55)] {
            let prior = adjustableInk.strokes
            adjustableInk.penSmoothing = level
            try check(adjustableInk.strokes == prior, "changing Smoothing preserves saved strokes")
            adjustableInk.mouseDown(with: down)
            adjustableInk.mouseDragged(with: adjustableDrag)
            adjustableInk.penSmoothing = level == 0 ? 10 : 0
            adjustableInk.mouseUp(with: flickLift)
            guard let chosen = adjustableInk.strokes.last?.points, chosen.count == 3 else {
                throw Failure(description: "Adjustable smoothing must save the three supplied samples")
            }
            try check(abs(abs(chosen[1].y - chosen[0].y) - expectedDeviation) < 0.000001
                      && chosen[0].x == 100 && chosen[2].x == 108 && chosen[0].y == chosen[2].y
                      && abs(chosen[1].pressure - 0.7) < 0.001,
                      "Smoothing \(level) follows the bounded level chosen at contact and preserves endpoints and pressure")
        }
        let guardedInk = InkDocumentView(frame: canvas.frame)
        let guardedHistory = PageUndoManager()
        guardedHistory.groupsByEvent = false
        guardedInk.pageSelectionHistory = guardedHistory
        var rejectsInk = true
        var storedInk: [InkStroke] = []
        guardedInk.commitStrokes = { proposed in
            guard !rejectsInk else { return false }
            storedInk = proposed
            return true
        }
        guardedInk.mouseDown(with: down)
        guardedInk.mouseUp(with: flickLift)
        try check(guardedInk.strokes.isEmpty && storedInk.isEmpty && !guardedHistory.canUndo,
                  "a rejected pen lift removes its preview and creates no undo action")
        rejectsInk = false
        guardedInk.mouseDown(with: down)
        guardedInk.mouseUp(with: flickLift)
        let acceptedFlick = storedInk
        rejectsInk = true
        guardedInk.tool = .eraser
        guardedInk.mouseDown(with: down)
        guardedInk.mouseUp(with: tapLift)
        guardedHistory.undo()
        try check(!acceptedFlick.isEmpty && storedInk == acceptedFlick && guardedInk.strokes == acceptedFlick
                  && guardedHistory.canUndo && !guardedHistory.canRedo,
                  "rejected erasure and undo restore the same ink and keep undo retryable")
        rejectsInk = false
        guardedHistory.undo()
        rejectsInk = true
        guardedHistory.redo()
        try check(storedInk.isEmpty && guardedInk.strokes.isEmpty && guardedHistory.canRedo,
                  "a rejected ink redo keeps the page empty and redo retryable")
        rejectsInk = false
        guardedHistory.redo()
        try check(storedInk == acceptedFlick && guardedInk.strokes == acceptedFlick,
                  "retrying redo restores the exact accepted pen-up stroke")
        guard let png = InkExport.png(strokes: committed), let bitmap = NSBitmapImageRep(data: png) else {
            throw Failure(description: "Cannot render PNG")
        }
        try check(bitmap.pixelsWide == 1600 && bitmap.pixelsHigh == 2200, "PNG export dimensions")
        let pdf = InkExport.pdf(strokes: committed)
        try check(pdf.starts(with: Data("%PDF-".utf8)), "PDF export is a valid PDF stream")

        let source = InkStroke(points: [InkPoint(x: 10, y: 20, pressure: 0.5), InkPoint(x: 60, y: 40), InkPoint(x: 110, y: 20)],
                               colorHex: "#336699", width: 4)
        let pencilDrawing = PortableInkConverter.drawing(from: [source])
        try check(pencilDrawing.strokes.count == 1 && pencilDrawing.strokes[0].path.count == 3, "Mac ink constructs a PencilKit path")
        let nativeData = pencilDrawing.dataRepresentation()
        let nativeRoundtrip = try PKDrawing(data: nativeData)
        try check(nativeRoundtrip.strokes.count == 1, "PencilKit serialization")
        let transformed = nativeRoundtrip.transformed(using: CGAffineTransform(translationX: 40, y: 60))
        let returned = PortableInkConverter.strokes(from: transformed)
        try check(returned.count == 1 && (returned[0].points.count > 3), "PencilKit curve sampled into portable ink")
        try check(abs((returned.first?.points.first?.x ?? 0) - 50) < 2 && abs((returned.first?.points.first?.y ?? 0) - 80) < 2,
                  "PencilKit lasso translation is retained")
        try check(returned[0].colorHex == "#336699" && returned[0].width.isFinite && returned[0].width > 0,
                  "PencilKit color and width are retained")
        var maskedStroke = pencilDrawing.strokes[0]
        maskedStroke.mask = NSBezierPath(rect: NSRect(x: 0, y: 0, width: 55, height: 100))
        let visible = PortableInkConverter.strokes(from: PKDrawing(strokes: [maskedStroke]))
        try check(!visible.isEmpty && visible.flatMap(\.points).allSatisfy { $0.x <= 56 }, "PencilKit erasure mask does not resurrect hidden ink")
        let dot = PortableInkConverter.drawing(from: [InkStroke(points: [InkPoint(x: 20, y: 30)])])
        try check(!PortableInkConverter.strokes(from: dot).flatMap(\.points).isEmpty, "PencilKit single point ink survives conversion")

        for style in InkStyle.allCases {
            let styled = InkStroke(points: source.points, colorHex: source.colorHex, width: 5, style: style)
            let roundtrip = PortableInkConverter.strokes(from: PortableInkConverter.drawing(from: [styled]))
            try check(roundtrip.first?.style == style, "\(style.rawValue) survives PencilKit interchange")
            canvas.tool = InkTool(rawValue: style.rawValue) ?? .pen
            canvas.mouseDown(with: down); canvas.mouseDragged(with: drag); canvas.mouseUp(with: up)
            try check(canvas.strokes.last?.style == style, "\(style.rawValue) gesture saves its instrument")
        }
        let highlight = InkStroke(points: [InkPoint(x: 100, y: 100), InkPoint(x: 200, y: 100), InkPoint(x: 300, y: 100)],
                                  colorHex: "#000000", width: 6, style: .highlighter)
        guard let highlighterPNG = InkExport.png(strokes: [highlight], paper: .blank),
              let highlighterBitmap = NSBitmapImageRep(data: highlighterPNG),
              let gridPNG = InkExport.png(strokes: [], paper: .grid), let gridBitmap = NSBitmapImageRep(data: gridPNG) else {
            throw Failure(description: "Cannot render drawing instruments or grid paper")
        }
        func brightness(_ bitmap: NSBitmapImageRep, x: Int, y: Int) -> Double {
            let direct = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB)?.redComponent ?? 1
            let reflected = bitmap.colorAt(x: x, y: bitmap.pixelsHigh - y - 1)?.usingColorSpace(.deviceRGB)?.redComponent ?? 1
            return min(direct, reflected)
        }
        let highlightCenter = brightness(highlighterBitmap, x: 200, y: 100)
        let highlightSegment = brightness(highlighterBitmap, x: 150, y: 100)
        try check(highlightCenter > 0.6 && highlightCenter < 0.9, "highlighter is translucent")
        try check(abs(highlightCenter - highlightSegment) < 0.04, "highlighter joins do not accumulate dark seams")
        let verticalRule = brightness(gridBitmap, x: 28, y: 50), horizontalRule = brightness(gridBitmap, x: 50, y: 28)
        try check(verticalRule < 0.995 && horizontalRule < 0.995,
                  "grid paper has vertical and horizontal ruling (\(verticalRule), \(horizontalRule))")

        var pageText = "Typed text and handwriting on one page"
        var pageRTF: Data?
        var pageStrokes = [InkStroke(points: [InkPoint(x: 100, y: 180), InkPoint(x: 300, y: 180)], width: 6)]
        var pageNativeInk: Data?
        let sharedEditor = UnifiedPageEditor(text: Binding(get: { pageText }, set: { pageText = $0 }),
                                             rtfData: Binding(get: { pageRTF }, set: { pageRTF = $0 }),
                                             strokes: Binding(get: { pageStrokes }, set: { pageStrokes = $0 }),
                                             pencilKitData: Binding(get: { pageNativeInk }, set: { pageNativeInk = $0 }),
                                             tool: .text, paper: .grid, penSmoothing: 8)
        let sharedHost = NSHostingView(rootView: sharedEditor)
        window.contentView = sharedHost
        sharedHost.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        func findPage(_ view: NSView) -> UnifiedMacPageView? {
            if let page = view as? UnifiedMacPageView { return page }
            return view.subviews.lazy.compactMap(findPage).first
        }
        guard let page = findPage(sharedHost) else { throw Failure(description: "Shared page did not mount") }
        guard let pageScroll = page.enclosingScrollView else { throw Failure(description: "Shared page scroll view did not mount") }
        try check(page.textView.string == pageText && page.inkView.strokes == pageStrokes, "text and ink mount on the same paper")
        try check(page.inkView.penSmoothing == 8, "the mounted native page receives the configured Smoothing setting")
        try check(pageScroll.contentView is CenteredPageClipView, "shared page uses the centering clip without a replacement document hierarchy")
        guard let fitScroll = pageScroll as? PageZoomScrollView else { throw Failure(description: "Fit-width page scroll view did not mount") }
        func pageFitsVisibleWidth() -> Bool {
            let viewport = pageScroll.contentView.convert(pageScroll.contentView.visibleRect, to: pageScroll).width
            let renderedPaper = page.convert(page.bounds, to: pageScroll).width
            return viewport > 0 && abs(renderedPaper - viewport) < 1
        }
        try check(fitScroll.zoomSetting == .scale(1) && fitScroll.magnification == 1,
                  "An unconfigured page opens at exactly 100 percent")
        fitScroll.applyZoom(.fitWidth)
        try check(fitScroll.fitsPageWidth && pageFitsVisibleWidth(),
                  "Fit Width uses the actual visible clip viewport")
        let initialFit = pageScroll.magnification
        let originalWindowSize = window.contentView!.frame.size
        window.setContentSize(NSSize(width: originalWindowSize.width + 180, height: originalWindowSize.height))
        let fitResizeDeadline = Date(timeIntervalSinceNow: 1)
        repeat { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.016)) }
        while (!pageFitsVisibleWidth() || abs(pageScroll.magnification - initialFit) < 0.000001) && Date() < fitResizeDeadline
        try check(fitScroll.fitsPageWidth && pageFitsVisibleWidth() && pageScroll.magnification > initialFit,
                  "Selected width fitting follows native viewport resizing without forced layout")
        pageScroll.magnification = 1.25
        window.setContentSize(originalWindowSize)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        page.theme = .dark
        page.theme = .light
        try check(!fitScroll.fitsPageWidth && pageScroll.magnification == 1.25 && pageScroll.documentView === page,
                  "Explicit magnification leaves fit mode and survives viewport and theme changes")
        do {
            let clippedWindow = NSWindow(contentRect: NSRect(x: -5500, y: -5500, width: 520, height: 400),
                                         styleMask: [.titled], backing: .buffered, defer: false)
            clippedWindow.isReleasedWhenClosed = false
            defer { clippedWindow.close() }
            let viewport = NSClipView(frame: NSRect(x: 0, y: 0, width: 520, height: 400))
            let backing = PageZoomScrollView(frame: NSRect(x: 0, y: 0, width: 900, height: 400))
            backing.contentView = CenteredPageClipView()
            backing.allowsMagnification = true
            backing.minMagnification = 0.25
            backing.maxMagnification = 4
            let clippedPage = UnifiedMacPageView(frame: NSRect(origin: .zero, size: InkExport.paperSize))
            backing.documentView = clippedPage
            viewport.documentView = backing
            clippedWindow.contentView = viewport
            backing.applyZoom(.fitWidth)
            let deadline = Date(timeIntervalSinceNow: 1)
            func clippedWidthMatches() -> Bool {
                let visible = backing.contentView.convert(backing.contentView.visibleRect, to: backing)
                let paper = clippedPage.convert(clippedPage.bounds, to: backing)
                return visible.width > 0 && abs(paper.minX - visible.minX) < 1 && abs(paper.maxX - visible.maxX) < 1
            }
            repeat { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.016)) }
            while !clippedWidthMatches() && Date() < deadline
            let visible = backing.contentView.convert(backing.contentView.visibleRect, to: backing).width
            try check(backing.fitsPageWidth && backing.frame.width > visible + 200 && clippedWidthMatches(),
                      "Width fitting uses the unobscured viewport when a backing scroll view extends beyond its clipping ancestor")
            backing.applyZoom(.fitPage)
            let clippedViewport = backing.contentView.convert(backing.contentView.visibleRect, to: backing)
            try check(clippedViewport.insetBy(dx: -1, dy: -1).contains(clippedPage.convert(clippedPage.bounds, to: backing)),
                      "Fit Page centers the whole page inside the unobscured part of a wider backing view")
        }
        do {
            let originalInk = page.inkView.strokes
            fitScroll.applyZoom(.fitPage)
            func wholePaperVisible() -> Bool {
                let rendered = page.convert(page.bounds, to: pageScroll)
                let clip = pageScroll.contentView.convert(pageScroll.contentView.visibleRect, to: pageScroll)
                return clip.insetBy(dx: -1, dy: -1).contains(rendered)
                    && (abs(rendered.width - clip.width) < 1 || abs(rendered.height - clip.height) < 1)
            }
            try check(fitScroll.zoomSetting == .fitPage && wholePaperVisible(),
                      "Fit Page shows the whole paper at the largest scale that fits either dimension")
            page.inkView.strokes.append(InkStroke(points: [InkPoint(x: 85, y: 20_000)]))
            page.resizePaperToContent()
            try check(fitScroll.magnification < PageZoomSetting.manualRange.lowerBound && wholePaperVisible(),
                      "Fit Page includes content far below the manual zoom range as the paper grows")
            page.inkView.strokes = originalInk
            page.resizePaperToContent()
            try check(fitScroll.zoomSetting == .fitPage && wholePaperVisible(),
                      "Removing far-away ink fits the shortened page again")
        }
        pageScroll.magnification = 0.25
        pageScroll.contentView.scroll(to: .zero)
        pageScroll.layoutSubtreeIfNeeded()
        try check(abs(pageScroll.contentView.bounds.midX - page.frame.midX) < 1,
                  "zoomed-out paper is horizontally centered in its workspace")
        try check(pageScroll.documentView === page && page.textView.superview === page,
                  "centering preserves page input and text tracking owners")
        let constrained = pageScroll.contentView.constrainBoundsRect(NSRect(x: 0, y: 0, width: 2400, height: 2600))
        try check(abs(constrained.midX - page.frame.midX) < 1 && abs(constrained.midY - page.frame.midY) < 1,
                  "page centers in both dimensions whenever the whole sheet fits")
        pageScroll.magnification = 1
        pageScroll.contentView.scroll(to: .zero)
        let pageLayers = page.subviews.filter { $0 !== page.quickAdd?.button && $0 !== page.quickAdd?.lockButton }
        try check(!page.textView.drawsBackground && !page.inkView.drawsPaper
                  && pageLayers.firstIndex(of: page.textView)! < pageLayers.firstIndex(of: page.inkView)!
                  && pageLayers.last === page.selectionView && !page.selectionView.isOpaque,
                  "transparent ink overlays typed text on the same paper")
        try check(page.quickAdd?.button.isHidden == true && page.quickAdd?.lockButton.isHidden == true
                  && page.quickAdd?.buttonHit(at: .zero) == nil,
                  "the hover shortcut leaves the page layers and input unobstructed on blank paper")
        let textPoint = page.convert(NSPoint(x: 80, y: 80), to: page.superview)
        try check(page.hitTest(textPoint) === page.textView, "text tool routes mouse input to native rich text")
        var unrelatedEvents: [NSEvent] = []
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            guard let key = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: 0,
                                             windowNumber: 0, context: nil, characters: "a", charactersIgnoringModifiers: "a",
                                             isARepeat: false, keyCode: 0) else { throw Failure(description: "Cannot construct key regression event") }
            unrelatedEvents.append(key)
        }
        guard let cursor = NSEvent.enterExitEvent(with: .cursorUpdate, location: .zero, modifierFlags: [], timestamp: 0,
                                                  windowNumber: 0, context: nil, eventNumber: 1, trackingNumber: 0, userData: nil) else {
            throw Failure(description: "Cannot construct cursor-update regression event")
        }
        unrelatedEvents.append(cursor)
        for type in [NSEvent.EventType.appKitDefined, .systemDefined, .applicationDefined] {
            guard let other = NSEvent.otherEvent(with: type, location: .zero, modifierFlags: [], timestamp: 0,
                                                 windowNumber: 0, context: nil, subtype: NSEvent.EventSubtype.tabletPoint.rawValue,
                                                 data1: 0, data2: 0) else { throw Failure(description: "Cannot construct menu/system regression event") }
            unrelatedEvents.append(other)
        }
        for unrelated in unrelatedEvents {
            try check(!unrelated.isPenPointEvent && !unrelated.isPenProximityEvent && unrelated.safeInkPressure == nil
                      && page.inputView(at: NSPoint(x: 80, y: 80), event: unrelated) === page.textView,
                      "key/cursor/menu event type \(unrelated.type.rawValue) routes safely without tablet-only getters")
        }
        // Exercise native cursor ownership, not just the generated artwork.
        // NSTextView can receive a late update after the toolbar changed tools.
        let cursorBox = PageTextBox(x: 200, y: 140, width: 200, text: "Cursor regression")
        page.displayObjects(textBoxes: [cursorBox], equations: [], editable: true,
                            onTextBoxChange: { _, _, _ in }, onEquationEdit: nil)
        guard let boxEditor = page.textBoxViews[cursorBox.id]?.editor else {
            throw Failure(description: "Cursor test text box did not mount")
        }
        defer { NSCursor.arrow.set() }
        for tool in [InkTool.pen, .pencil, .marker, .highlighter, .line, .eraser, .select, .lasso] {
            page.activeTool = tool
            try check(!page.textView.isEditable && !page.textView.isSelectable && !boxEditor.isEditable && !boxEditor.isSelectable,
                      "\(tool.rawValue) retires native text interaction and its internal hover tracking")
            let expected = page.activePageCursor!
            NSCursor.iBeam.set()
            page.cursorUpdate(with: cursor)
            try check(NSCursor.current === expected, "\(tool.rawValue) parent page owns cursor updates")
            NSCursor.iBeam.set()
            page.selectionView.cursorUpdate(with: cursor)
            try check(NSCursor.current === expected, "\(tool.rawValue) overlay cursor updates resolve through the page responder chain")
            try check(pageScroll.documentCursor === expected, "\(tool.rawValue) keeps the enclosing scroll document cursor synchronized")
            for nativeText in [page.textView, boxEditor] {
                NSCursor.iBeam.set()
                nativeText.cursorUpdate(with: cursor)
                try check(NSCursor.current === expected,
                          "\(tool.rawValue) replaces stale I-beam from native body and movable text cursor updates")
            }
            if page.inkView.showsTipCursor {
                NSCursor.iBeam.set()
                page.inkView.cursorUpdate(with: cursor)
                try check(NSCursor.current === expected, "\(tool.rawValue) ink tracking restores the live tip")
            }
        }
        page.activeTool = .pen
        page.inkView.updateTrackingAreas()
        try check(page.inkView.trackingAreas.contains { $0.options.contains([.cursorUpdate, .inVisibleRect, .activeInKeyWindow]) },
                  "ink has cursor tracking over the visible page")
        guard let entry = NSEvent.enterExitEvent(with: .mouseEntered, location: .zero, modifierFlags: [], timestamp: 0,
                                                 windowNumber: window.windowNumber, context: nil, eventNumber: 2,
                                                 trackingNumber: 0, userData: nil) else { throw Failure(description: "Cannot create local entry event") }
        NSCursor.iBeam.set()
        page.inkView.mouseEntered(with: entry)
        try check(NSCursor.current === page.inkView.tipCursor(), "entering paper replaces the I-beam with the pen dot")
        window.testPointerLocation = page.convert(NSPoint(x: 80, y: 80), to: nil)
        NSCursor.iBeam.set()
        page.focus(tool: .pen)
        try check(NSCursor.current === page.inkView.tipCursor(), "reselecting unchanged Pen repairs a stationary stale I-beam (key: \(window.isKeyWindow), visible: \(page.visibleRect), point: \(page.convert(window.mouseLocationOutsideOfEventStream, from: nil)), hidden: \(page.isHiddenOrHasHiddenAncestor))")
        let thinCursor = page.inkView.tipCursor()
        page.inkView.lineWidth = 12
        page.textView.cursorUpdate(with: cursor)
        try check(NSCursor.current === page.inkView.tipCursor() && NSCursor.current !== thinCursor && pageScroll.documentCursor === NSCursor.current,
                  "text-layer cursor updates use the current pen width")
        pageScroll.magnification = 1.5
        boxEditor.cursorUpdate(with: cursor)
        try check(NSCursor.current === page.inkView.tipCursor() && pageScroll.documentCursor === NSCursor.current,
                  "textbox and document cursor updates follow page zoom")
        pageScroll.magnification = 1
        // Outside the clipped viewport, reselecting a tool must not replace a
        // toolbar/search cursor, even if the point is within the long page.
        window.testPointerLocation = page.convert(NSPoint(x: 80, y: 1800), to: nil)
        NSCursor.iBeam.set()
        page.focus(tool: .pen)
        try check(NSCursor.current === NSCursor.iBeam, "offscreen paper does not override cursors outside the viewport")
        window.testPointerLocation = nil
        page.inkView.lineWidth = 2.5
        page.activeTool = .text
        try check(page.textView.isEditable && page.textView.isSelectable && boxEditor.isEditable && boxEditor.isSelectable,
                  "Text restores native body and movable textbox interaction")
        try check(pageScroll.documentCursor === NSCursor.iBeam, "Text restores the enclosing document I-beam")
        for nativeText in [page.textView, boxEditor] {
            NSCursor.arrow.set()
            nativeText.cursorUpdate(with: cursor)
            try check(NSCursor.current === NSCursor.iBeam, "returning to Text restores the native I-beam")
        }
        try check(!page.inkView.showsTipCursor && !page.inkView.trackingAreas.contains { $0.options.contains(.cursorUpdate) },
                  "Text mode removes ink cursor tracking")
        checks += try runFloatingPaperCursorChecks()
        page.displayObjects(textBoxes: [], equations: [], editable: true, onTextBoxChange: { _, _, _ in }, onEquationEdit: nil)
        try check(!UnifiedMacPageView.inputIsTablet(event: nil), "no current event is safe during view layout")
        try check(!down.isPenPointEvent && !down.isPenProximityEvent && down.safeInkPressure != nil,
                  "ordinary mouse input retains valid pressure sampling")
        let moved = try event(.mouseMoved, x: 100, y: 100, pressure: 0)
        try check(!moved.isPenPointEvent && !moved.isPenProximityEvent && moved.safeInkPressure == nil,
                  "mouse hover never reads the unsupported pressure getter")
        guard let tabletMouse = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown,
                                        mouseCursorPosition: CGPoint(x: 100, y: 100), mouseButton: .left) else {
            throw Failure(description: "Cannot construct local tablet mouse regression event")
        }
        tabletMouse.setIntegerValueField(.mouseEventSubtype, value: Int64(NSEvent.EventSubtype.tabletPoint.rawValue))
        guard let tabletMouseEvent = NSEvent(cgEvent: tabletMouse) else { throw Failure(description: "Cannot wrap local tablet mouse event") }
        try check(tabletMouseEvent.isPenPointEvent && !tabletMouseEvent.isPenProximityEvent
                  && page.inputView(at: NSPoint(x: 80, y: 80), event: tabletMouseEvent) === page.textView,
                  "Text tool routes actual tablet mouse subtype to the native caret")
        try check(page.inputView(at: NSPoint(x: 12, y: 12), event: tabletMouseEvent) === page.textView,
                  "Text tool keeps blank page margins on the native typing path")
        page.focus(tool: .text)
        let textBeforeHover = pageText, inkBeforeHover = pageStrokes
        for nativeType in [CGEventType.tabletPointer, .tabletProximity] {
            guard let native = CGEvent(source: nil) else { throw Failure(description: "Cannot construct local native tablet event") }
            native.type = nativeType
            if nativeType == .tabletProximity { native.setIntegerValueField(.tabletProximityEventEnterProximity, value: 1) }
            guard let nativeEvent = NSEvent(cgEvent: native) else { throw Failure(description: "Cannot wrap native tablet event") }
            try check(UnifiedMacPageView.inputIsTablet(event: nativeEvent), "native tablet event type \(nativeType.rawValue) short-circuits subtype access")
            if nativeType == .tabletProximity { page.tabletProximity(with: nativeEvent) }
            else { page.inkView.tabletPoint(with: nativeEvent) }
        }
        try check(window.firstResponder === page.textView && pageText == textBeforeHover && pageStrokes == inkBeforeHover,
                  "tablet hover and proximity preserve Text keyboard focus and saved page content")
        page.textView.setSelectedRange(NSRange(location: (pageText as NSString).length, length: 0))
        page.textView.undoManager?.beginUndoGrouping()
        page.textView.insertText(" vlpbhet VLPBHET हिन्दी 日本語", replacementRange: page.textView.selectedRange())
        page.textView.undoManager?.endUndoGrouping()
        try check(pageText == textBeforeHover + " vlpbhet VLPBHET हिन्दी 日本語" && page.textView.string == pageText,
                  "native Text typing retains every tool letter and Unicode after tablet hover")
        do {
            guard let zoomScroll = pageScroll as? PageZoomScrollView else { throw Failure(description: "Keyboard zoom scroll view did not mount") }
            func zoomKey(_ key: String, flags: NSEvent.ModifierFlags = .command) throws -> NSEvent {
                guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                                                  windowNumber: window.windowNumber, context: nil, characters: key,
                                                  charactersIgnoringModifiers: key, isARepeat: false, keyCode: 24) else {
                    throw Failure(description: "Cannot construct local zoom key event")
                }
                return event
            }
            let equalsKey = try zoomKey("=")
            let plusKey = try zoomKey("+", flags: [.command, .shift])
            let shiftedEqualsKey = try zoomKey("=", flags: [.command, .shift])
            let minusKey = try zoomKey("-")
            try check(PageZoomActions.direction(for: equalsKey) == .zoomIn
                      && PageZoomActions.direction(for: plusKey) == .zoomIn
                      && PageZoomActions.direction(for: shiftedEqualsKey) == .zoomIn
                      && PageZoomActions.direction(for: minusKey) == .zoomOut,
                      "Command equals, plus, shifted equals and minus resolve to the requested zoom actions")
            let plainEquals = try zoomKey("=", flags: [])
            let alternatePlus = try zoomKey("+", flags: [.command, .option])
            let controlMinus = try zoomKey("-", flags: [.command, .control])
            try check(PageZoomActions.direction(for: plainEquals) == nil
                      && PageZoomActions.direction(for: alternatePlus) == nil
                      && PageZoomActions.direction(for: controlMinus) == nil,
                      "Ordinary typing and unrelated modified key chords remain outside page zoom")
            let beforeContent = page.selectionController?.content
            let beforeSelection = page.textView.selectedRange()
            let beforeUndo = page.textView.undoManager
            let beforeCanUndo = beforeUndo?.canUndo
            let beforeResponder = window.firstResponder
            let priorPointer = window.testPointerLocation
            // Model key-window ownership locally; no event is posted globally.
            window.testPointerLocation = .zero
            defer {
                window.testPointerLocation = priorPointer
                pageScroll.magnification = 1
                pageScroll.contentView.scroll(to: .zero)
            }
            pageScroll.magnification = 1
            try check(zoomScroll.performKeyEquivalent(with: equalsKey) && abs(pageScroll.magnification - 1.2) < 0.000001,
                      "Command equals zooms the mounted page through native key-equivalent routing")
            try check(zoomScroll.performKeyEquivalent(with: plusKey) && abs(pageScroll.magnification - 1.44) < 0.000001,
                      "Command plus zooms the same mounted page")
            try check(zoomScroll.performKeyEquivalent(with: minusKey) && abs(pageScroll.magnification - 1.2) < 0.000001,
                      "Command minus reduces page magnification")
            try check(pageScroll.documentView === page && window.firstResponder === beforeResponder
                      && page.textView.selectedRange() == beforeSelection
                      && page.textView.undoManager === beforeUndo && beforeUndo?.canUndo == beforeCanUndo
                      && page.selectionController?.content == beforeContent
                      && page.textView.string == pageText && page.inkView.strokes == pageStrokes,
                      "Keyboard zoom preserves the native page, focus, caret, undo history and complete page content")
            try check(!zoomScroll.fitsPageWidth, "Keyboard zoom preserves an explicit scale instead of returning to automatic fitting")
            try check(PageZoomActions.fit(.fitWidth, in: window) && zoomScroll.fitsPageWidth && pageFitsVisibleWidth()
                      && pageScroll.documentView === page && window.firstResponder === beforeResponder
                      && page.textView.selectedRange() == beforeSelection
                      && page.textView.undoManager === beforeUndo && beforeUndo?.canUndo == beforeCanUndo
                      && page.selectionController?.content == beforeContent,
                      "Fit Page Width restores automatic fitting without replacing content, focus, caret or undo history")
            pageScroll.magnification = 1.2
            let title = NSTextField(string: "Unrelated title input")
            title.frame = NSRect(x: 10, y: 10, width: 220, height: 24)
            sharedHost.addSubview(title)
            try check(window.makeFirstResponder(title), "Unrelated title field accepts focus for zoom routing")
            let titleResponder = window.firstResponder
            let beforeTitleZoom = pageScroll.magnification
            try check(zoomScroll.performKeyEquivalent(with: shiftedEqualsKey)
                      && pageScroll.magnification > beforeTitleZoom
                      && window.firstResponder === titleResponder && title.stringValue == "Unrelated title input",
                      "Shifted zoom-in alias leaves title input and its native focus intact")
            window.makeFirstResponder(page.textView)
            title.removeFromSuperview()
            for _ in 0..<30 { _ = page.zoom(.zoomIn) }
            try check(pageScroll.magnification == pageScroll.maxMagnification, "Keyboard zoom-in clamps at the existing maximum magnification")
            for _ in 0..<40 { _ = page.zoom(.zoomOut) }
            try check(pageScroll.magnification == pageScroll.minMagnification, "Keyboard zoom-out clamps at the existing minimum magnification")
            let inactiveWindow = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 300, height: 200),
                                          styleMask: [.titled], backing: .buffered, defer: false)
            inactiveWindow.isReleasedWhenClosed = false
            defer { inactiveWindow.close() }
            let inactiveScroll = PageZoomScrollView(frame: NSRect(x: 0, y: 0, width: 300, height: 200))
            inactiveScroll.allowsMagnification = true
            inactiveScroll.documentView = UnifiedMacPageView(frame: NSRect(origin: .zero, size: InkExport.paperSize))
            inactiveWindow.contentView = inactiveScroll
            let inactiveMagnification = inactiveScroll.magnification
            let activeMagnification = pageScroll.magnification
            try check(!PageZoomActions.perform(.zoomIn, in: inactiveWindow)
                      && inactiveScroll.magnification == inactiveMagnification
                      && pageScroll.magnification == activeMagnification,
                      "A zoom action addressed to an inactive window cannot zoom either page")
        }
        page.textView.undoManager?.undo()
        window.makeFirstResponder(page.inkView)
        // The notification's key-window guard is exercised by live UI QA;
        // this command-line application has no foreground AppKit lifecycle.
        page.focus(tool: .text)
        try check(window.firstResponder === page.textView, "explicitly focusing the already active Text tool restores native typing focus")
        page.activeTool = .pencil
        try check(page.hitTest(textPoint) === page.inkView && window.firstResponder === page.inkView
                  && page.inputView(at: NSPoint(x: 80, y: 80), event: tabletMouseEvent) === page.inkView,
                  "pencil tool focuses ink and routes both mouse and tablet points to the same page")
        let combinedPDF = UnifiedPageExport.pdf(text: pageText, rtfData: pageRTF, strokes: pageStrokes, paper: .grid)
        let combinedDocument = PDFDocument(data: combinedPDF)
        try check(combinedDocument?.pageCount == 1 && combinedDocument?.string?.contains(pageText) == true,
                  "unified PDF keeps searchable text on the same page as ink")
        guard let combinedPNG = UnifiedPageExport.png(text: pageText, rtfData: pageRTF, strokes: pageStrokes, paper: .blank),
              let combinedBitmap = NSBitmapImageRep(data: combinedPNG) else { throw Failure(description: "Cannot export unified page PNG") }
        let exportScale = Double(combinedBitmap.pixelsWide) / 1600
        let inkBrightness = brightness(combinedBitmap, x: Int(200 * exportScale), y: Int(180 * exportScale))
        try check(inkBrightness < 0.4, "unified export includes ink at shared page coordinates (scale: \(exportScale), brightness: \(inkBrightness))")
        let colored = NSMutableAttributedString(string: "White red", attributes: [.font: NSFont.systemFont(ofSize: 16), .foregroundColor: NSColor.white])
        colored.addAttribute(.foregroundColor, value: NSColor.red, range: NSRange(location: 6, length: 3))
        let coloredRTF = try colored.data(from: NSRange(location: 0, length: colored.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        let colorCoordinator = RichTextEditor.Coordinator(RichTextEditor(text: .constant(colored.string), rtfData: .constant(coloredRTF), theme: .light))
        colorCoordinator.load(text: colored.string, rtf: coloredRTF, into: page.textView)
        let normalizedBlack = page.textView.attributedString().attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        let preservedRed = page.textView.attributedString().attribute(.foregroundColor, at: 6, effectiveRange: nil) as? NSColor
        let lightText = InkRenderer.color(PageTheme.light.textHex)
        try check(normalizedBlack?.usingColorSpace(.sRGB)?.isEqual(lightText.usingColorSpace(.sRGB)) == true && preservedRed?.usingColorSpace(.sRGB)?.redComponent == 1,
                  "white paper normalizes invisible text while preserving user colors")
        page.textView.string = String(repeating: "Reachable long page line\n", count: 300)
        page.resizePaperToContent()
        try check(page.frame.height > 2200 && page.inkView.frame.height == page.frame.height && page.textView.frame.maxY <= page.frame.height,
                  "long typed notes extend the shared paper instead of clipping")
        let lineCanvas = InkDocumentView(frame: NSRect(origin: .zero, size: InkExport.paperSize))
        lineCanvas.tool = .line
        var committedLines: [InkStroke] = []
        lineCanvas.onChange = { committedLines = $0 }
        lineCanvas.mouseDown(with: try event(.leftMouseDown, x: 100, y: 100, pressure: 0.4))
        lineCanvas.mouseDragged(with: try event(.leftMouseDragged, x: 200, y: 350, pressure: 0.5))
        lineCanvas.mouseDragged(with: try event(.leftMouseDragged, x: 400, y: 245, pressure: 0.8))
        lineCanvas.mouseUp(with: try event(.leftMouseUp, x: 400, y: 245, pressure: 0))
        try check(committedLines.count == 1 && committedLines[0].points.count == 2 && committedLines[0].style == .pen,
                  "straight-line gesture discards wobble and stores two pen endpoints")
        try check(committedLines[0].points.allSatisfy { $0.pressure == 1 },
                  "straight-line endpoints use nominal width regardless of contact and lift pressure")
        try check(committedLines[0].points[0].x != committedLines[0].points[1].x && committedLines[0].points[0].y != committedLines[0].points[1].y,
                  "arbitrary line angles remain available")
        lineCanvas.undo(nil)
        try check(committedLines.isEmpty, "straight-line undo is one gesture")
        lineCanvas.redo(nil)
        try check(committedLines.count == 1 && committedLines[0].points.count == 2, "straight-line redo retains endpoints")
        lineCanvas.mouseDown(with: down)
        lineCanvas.mouseDragged(with: try event(.leftMouseDragged, x: 400, y: 120, pressure: 0.7))
        lineCanvas.mouseUp(with: try event(.leftMouseUp, x: 400, y: 120, pressure: 0))
        let horizontal = committedLines.last!.points
        try check(horizontal[0].y == horizontal[1].y && horizontal[0].x != horizontal[1].x, "table line auto-snaps near horizontal")
        lineCanvas.mouseDown(with: down)
        lineCanvas.mouseDragged(with: try event(.leftMouseDragged, x: 120, y: 400, pressure: 0.7))
        lineCanvas.mouseUp(with: try event(.leftMouseUp, x: 120, y: 400, pressure: 0))
        let vertical = committedLines.last!.points
        try check(vertical[0].x == vertical[1].x && vertical[0].y != vertical[1].y, "table line auto-snaps near vertical")
        try check(committedLines.allSatisfy { line in
            line.width == lineCanvas.lineWidth && line.points.allSatisfy { $0.pressure == 1 }
        }, "vertical, horizontal and diagonal lines store the same nominal width")
        lineCanvas.mouseDown(with: down)
        lineCanvas.mouseDragged(with: try event(.leftMouseDragged, x: 260, y: 200, pressure: 0.7, modifiers: .shift))
        lineCanvas.mouseUp(with: try event(.leftMouseUp, x: 260, y: 200, pressure: 0, modifiers: .shift))
        let shifted = committedLines.last!.points
        try check(shifted[0].y == shifted[1].y, "Shift forces the closest table axis")
        lineCanvas.linePattern = .dashed
        lineCanvas.mouseDown(with: down)
        lineCanvas.mouseUp(with: try event(.leftMouseUp, x: 400, y: 100, pressure: 0))
        try check(committedLines.last?.linePattern == .dashed, "straight lines retain the selected dash pattern")
        lineCanvas.undo(nil)
        try check(committedLines.last?.linePattern == .solid, "patterned-line undo restores prior lines")
        lineCanvas.redo(nil)
        try check(committedLines.last?.linePattern == .dashed, "patterned-line redo preserves dash metadata")
        lineCanvas.tool = .pen
        lineCanvas.mouseDown(with: down); lineCanvas.mouseUp(with: up)
        try check(committedLines.last?.linePattern == .solid, "line pattern selection does not unexpectedly dash freehand pen strokes")
        let malformedCanvas = InkDocumentView(frame: NSRect(origin: .zero, size: InkExport.paperSize))
        // Create the legitimate dot through native input so its page point
        // follows AppKit's flipped-coordinate conversion on an unattached view.
        malformedCanvas.tool = .pen
        malformedCanvas.mouseDown(with: down); malformedCanvas.mouseUp(with: down)
        try check(malformedCanvas.strokes.count == 1 && malformedCanvas.strokes[0].points.count == 1,
                  "one-point pen gesture remains a valid visible dot")
        malformedCanvas.strokes.insert(InkStroke(points: []), at: 0)
        malformedCanvas.tool = .eraser
        malformedCanvas.mouseDown(with: down); malformedCanvas.mouseUp(with: down)
        try check(malformedCanvas.strokes.isEmpty, "eraser safely removes a legacy empty stroke and a valid one-point dot without constructing an invalid range")
        let boundedPage = UnifiedMacPageView(frame: NSRect(origin: .zero, size: InkExport.paperSize))
        boundedPage.inkView.strokes = [InkStroke(points: [InkPoint(x: 20, y: 1e12)])]
        boundedPage.resizePaperToContent()
        try check(boundedPage.bounds.height == InkGeometryLimits.maximumPageDimension,
                  "in-memory extreme geometry cannot create an unbounded Mac page or export")

        func renderAppearanceSample(strokes: [InkStroke] = [], paper: InkPaper = .blank,
                                    theme: PageTheme = .light, template: PageTemplate = .none,
                                    pattern: LinePattern = .solid, canvas: InkDocumentView? = nil,
                                    clip: NSRect? = nil, scale: CGFloat = 1) -> NSBitmapImageRep? {
            guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 320, pixelsHigh: 240,
                                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
                  let graphics = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = graphics
            let region = NSRect(x: 0, y: 0, width: 320, height: 240)
            graphics.cgContext.scaleBy(x: scale, y: scale)
            let dirty = clip ?? region
            graphics.cgContext.clip(to: dirty)
            if let canvas { canvas.draw(dirty) }
            else {
                InkRenderer.draw(strokes: strokes, paper: paper, in: dirty, theme: theme,
                                 pageTemplate: template, templateLinePattern: pattern, pageBounds: region)
            }
            graphics.flushGraphics()
            NSGraphicsContext.restoreGraphicsState()
            guard let data = bitmap.representation(using: .png, properties: [:]) else { return nil }
            return NSBitmapImageRep(data: data)
        }
        func pixelDistance(_ a: NSColor?, _ b: NSColor?) -> CGFloat {
            guard let a = a?.usingColorSpace(.sRGB), let b = b?.usingColorSpace(.sRGB) else { return 0 }
            return abs(a.redComponent - b.redComponent) + abs(a.greenComponent - b.greenComponent) + abs(a.blueComponent - b.blueComponent)
        }
        func lineBitmaps(to end: CGPoint, pressure: Float) throws -> (preview: Data?, saved: Data?) {
            let canvas = InkDocumentView(frame: CGRect(x: 0, y: 0, width: 320, height: 240))
            canvas.tool = .line
            canvas.lineWidth = 8
            canvas.paper = .blank
            canvas.mouseDown(with: try event(.leftMouseDown, x: 80, y: 70, pressure: pressure))
            canvas.mouseDragged(with: try event(.leftMouseDragged, x: end.x, y: end.y, pressure: pressure))
            let preview = renderAppearanceSample(canvas: canvas)?.representation(using: .png, properties: [:])
            canvas.mouseUp(with: try event(.leftMouseUp, x: end.x, y: end.y, pressure: 0))
            let saved = renderAppearanceSample(canvas: canvas)?.representation(using: .png, properties: [:])
            return (preview, saved)
        }
        for end in [CGPoint(x: 83, y: 180), CGPoint(x: 200, y: 170)] {
            let gentle = try lineBitmaps(to: end, pressure: 0.1)
            let firm = try lineBitmaps(to: end, pressure: 0.95)
            try check(gentle.preview != nil && gentle.preview == gentle.saved
                      && gentle.saved == firm.preview && gentle.saved == firm.saved,
                      "light and firm pressure render the same straight-line pixels during preview and after lift")
        }
        let excessivePattern = InkStroke(points: (0..<1_000).map {
            InkPoint(x: $0.isMultiple(of: 2) ? 100 : 1500, y: 100)
        }, width: 0.5, linePattern: .dotted)
        guard let rejectedPattern = renderAppearanceSample(strokes: [excessivePattern]),
              let emptyPattern = renderAppearanceSample() else { throw Failure(description: "Pattern budget sample did not render") }
        try check(rejectedPattern.representation(using: .png, properties: [:]) == emptyPattern.representation(using: .png, properties: [:]),
                  "renderer rejects excessive patterned work before constructing or stroking its native path")
        let indexedCanvas = InkDocumentView(frame: CGRect(x: 0, y: 0, width: 320, height: 240))
        indexedCanvas.paper = .blank
        let samplePoints = (0..<150).map { i in
            InkPoint(x: 15 + Double(i) * 1.6, y: 70 + 20 * sin(Double(i) * 0.12),
                     pressure: Double(i % 9) / 8)
        }
        let coloredPen = InkStroke(points: samplePoints, colorHex: "#176D77", width: 4)
        let overlap = [coloredPen, InkStroke(points: samplePoints.reversed(), width: 3, style: .pencil),
                       InkStroke(points: samplePoints, colorHex: "#DB8900", width: 7, style: .highlighter),
                       InkStroke(points: samplePoints, colorHex: "#283EAA", width: 2, style: .marker),
                       InkStroke(points: samplePoints, width: 2, linePattern: .dashed),
                       InkStroke(points: [samplePoints[64]], width: 5)]
        indexedCanvas.strokes = overlap
        func canvasMatchesReference(_ clip: CGRect, scale: CGFloat = 1) -> Bool {
            guard let live = renderAppearanceSample(canvas: indexedCanvas, clip: clip, scale: scale),
                  let reference = renderAppearanceSample(strokes: indexedCanvas.strokes, theme: indexedCanvas.theme,
                                                         clip: clip, scale: scale) else { return false }
            return live.representation(using: .png, properties: [:]) == reference.representation(using: .png, properties: [:])
        }
        for scale in [0.5, 1.0, 2.0] {
            for rect in [indexedCanvas.bounds, CGRect(x: 116, y: 65, width: 10, height: 20),
                         CGRect(x: 75, y: 45, width: 23, height: 28)] {
                try check(canvasMatchesReference(rect, scale: scale), "clipped live ink matches the full renderer at scale \(scale), rect \(rect)")
            }
        }
        // Keep the same ID but move, recolor and resize all of its ink.
        var movedPen = coloredPen
        movedPen.points = movedPen.points.map { InkPoint(x: $0.x, y: $0.y + 130, pressure: $0.pressure) }
        movedPen.width = 9
        movedPen.colorHex = "#7469C0"
        indexedCanvas.strokes = [movedPen]
        indexedCanvas.theme = .dark
        try check(canvasMatchesReference(CGRect(x: 50, y: 178, width: 100, height: 55)),
                  "replacement with the same ID and a different theme uses current ink geometry and color")
        var overBudget = excessivePattern
        overBudget.points = overBudget.points.map { InkPoint(x: $0.x, y: $0.y + 600) }
        indexedCanvas.strokes = [overBudget, coloredPen]
        try check(canvasMatchesReference(indexedCanvas.bounds), "offscreen patterns still consume the live renderer's page budget")
        var lineCoverage: [LinePattern: Int] = [:]
        for pattern in LinePattern.allCases {
            let stroke = InkStroke(points: [InkPoint(x: 20, y: 120), InkPoint(x: 300, y: 120)],
                                   colorHex: "#30343B", width: 4, linePattern: pattern)
            guard let sample = renderAppearanceSample(strokes: [stroke]) else { throw Failure(description: "Line pattern did not render") }
            lineCoverage[pattern] = (25..<295).filter { x in
                pixelDistance(sample.colorAt(x: x, y: 119), sample.colorAt(x: x, y: 110)) > 0.5
            }.count
        }
        try check(lineCoverage[.solid]! > 260 && lineCoverage[.dashed]! > 80 && lineCoverage[.dashed]! < 250
                  && lineCoverage[.dotted]! > 30 && lineCoverage[.dotted]! < lineCoverage[.dashed]!,
                  "solid, dashed and dotted strokes render continuous, dashed and round-dot coverage respectively")
        for theme in PageTheme.allCases {
            for paper in InkPaper.allCases {
                for pattern in LinePattern.allCases {
                    guard let sample = renderAppearanceSample(paper: paper, theme: theme, template: .centerDivider, pattern: pattern) else {
                        throw Failure(description: "Template sample did not render")
                    }
                    let distinctPixels = (2..<238).filter { y in
                        pixelDistance(sample.colorAt(x: 160, y: y), sample.colorAt(x: 165, y: y)) > 0.15
                    }.count
                    try check(distinctPixels > 20, "\(theme.rawValue) \(paper.rawValue) paper has a visible \(pattern.rawValue) central divider")
                }
            }
            for paper in InkPaper.allCases {
                guard let sample = renderAppearanceSample(paper: paper, theme: theme, template: .leftMargin),
                      let plain = renderAppearanceSample(paper: paper, theme: theme) else { throw Failure(description: "Margin sample did not render") }
                let changedPixels = (2..<238).filter { y in
                    pixelDistance(sample.colorAt(x: 80, y: y), plain.colorAt(x: 80, y: y)) > 0.15
                }.count
                try check((paper == .blank || paper == .ruled) ? changedPixels > 20 : changedPixels == 0,
                          "left margin is restricted to ruled and plain paper in \(theme.rawValue)")
            }
        }
        guard let vintageSample = renderAppearanceSample(theme: .vintage) else { throw Failure(description: "Vintage paper did not render") }
        let vintagePixel = vintageSample.colorAt(x: 10, y: 10)!.usingColorSpace(.sRGB)!
        try check(vintagePixel.redComponent > 0.9 && vintagePixel.blueComponent < 0.9,
                  "vintage paper renders off-white independently of the system appearance")
        // Theme rendering is a view transformation: all original pen colors,
        // geometry, and undo snapshots stay canonical when the paper changes.
        let graphiteStroke = InkStroke(points: [InkPoint(x: 100, y: 180), InkPoint(x: 300, y: 180)], colorHex: "#30343B", width: 6)
        let selectedBlack = InkColors.canonicalHex(Color(hex: "#000000"))
        let blackPen = InkStroke(points: [InkPoint(x: 100, y: 220), InkPoint(x: 300, y: 220)], colorHex: selectedBlack, width: 6)
        let blackBrush = InkStroke(points: [InkPoint(x: 100, y: 260), InkPoint(x: 300, y: 260)], colorHex: selectedBlack, width: 6, style: .marker)
        let whitePen = InkStroke(points: [InkPoint(x: 100, y: 300), InkPoint(x: 300, y: 300)], colorHex: "#FFFFFF", width: 6)
        let whiteBrush = InkStroke(points: [InkPoint(x: 100, y: 340), InkPoint(x: 300, y: 340)], colorHex: "#FFFFFF", width: 6, style: .marker)
        let canonicalThemeStrokes = [graphiteStroke, blackPen, blackBrush, whitePen, whiteBrush]
        guard let darkPNG = InkExport.png(strokes: canonicalThemeStrokes, paper: .blank, theme: .dark),
              let darkBitmap = NSBitmapImageRep(data: darkPNG),
              let lightPNG = InkExport.png(strokes: canonicalThemeStrokes, paper: .blank, theme: .light),
              let lightBitmap = NSBitmapImageRep(data: lightPNG),
              let darkGridPNG = InkExport.png(strokes: [], paper: .grid, theme: .dark),
              let darkGridBitmap = NSBitmapImageRep(data: darkGridPNG),
              let lightGridPNG = InkExport.png(strokes: [], paper: .grid, theme: .light),
              let lightGridBitmap = NSBitmapImageRep(data: lightGridPNG),
              let darkDotPNG = InkExport.png(strokes: [], paper: .dotted, theme: .dark),
              let darkDotBitmap = NSBitmapImageRep(data: darkDotPNG) else {
            throw Failure(description: "Cannot render dark and light page themes")
        }
        func red(_ bitmap: NSBitmapImageRep, x: Int, y: Int) -> Double {
            Double(bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB)?.redComponent ?? 0)
        }
        func strongestRed(_ bitmap: NSBitmapImageRep, x: Int, y: Int) -> Double {
            max(red(bitmap, x: x, y: y), red(bitmap, x: x, y: bitmap.pixelsHigh - y - 1))
        }
        func lowestRed(_ bitmap: NSBitmapImageRep, x: Int, y: Int) -> Double {
            min(red(bitmap, x: x, y: y), red(bitmap, x: x, y: bitmap.pixelsHigh - y - 1))
        }
        let darkPaperRed = red(darkBitmap, x: 900, y: 900)
        try check(darkPaperRed < 0.2, "dark page exports a dark paper background")
        try check(strongestRed(darkBitmap, x: 200, y: 180) > 0.75, "canonical dark pen renders light and readable on dark paper")
        try check(selectedBlack == "#000000" && strongestRed(darkBitmap, x: 200, y: 220) > 0.75
                  && lowestRed(lightBitmap, x: 200, y: 220) < 0.1,
                  "explicit black Pen adapts to dark paper and renders black on light paper")
        try check(lowestRed(darkBitmap, x: 200, y: 260) < darkPaperRed * 0.2
                  && lowestRed(lightBitmap, x: 200, y: 260) < 0.1,
                  "explicit black Brush renders black on dark and light paper")
        try check(strongestRed(darkBitmap, x: 200, y: 300) > 0.9
                  && lowestRed(lightBitmap, x: 200, y: 300) < 0.1,
                  "saved white Pen renders white on dark paper and black on light paper")
        try check(strongestRed(darkBitmap, x: 200, y: 340) > 0.9
                  && lowestRed(lightBitmap, x: 200, y: 340) > 0.9,
                  "saved white Brush renders white on dark and light paper")
        let lightPaperRed = red(lightGridBitmap, x: 45, y: 45)
        let lightRuleRed = brightness(lightGridBitmap, x: 28, y: 45)
        let darkRuleRed = strongestRed(darkGridBitmap, x: 28, y: 45)
        try check(lightPaperRed - lightRuleRed > 0.25, "light grid ruling has visible contrast")
        try check(darkRuleRed - darkPaperRed > 0.2, "dark grid ruling has visible contrast")
        try check(strongestRed(darkDotBitmap, x: 28, y: 28) - darkPaperRed > 0.2, "dark dotted paper remains visible")
        page.inkView.strokes = canonicalThemeStrokes
        page.theme = .dark
        try check(page.inkView.theme == .dark && page.paperView.theme == .dark, "shared page applies the same theme to ink and paper")
        page.theme = .light
        try check(page.inkView.strokes == canonicalThemeStrokes, "switching paper themes preserves canonical ink data")
        guard let themedPagePNG = UnifiedPageExport.png(text: "Shared dark page", rtfData: nil, strokes: canonicalThemeStrokes, paper: .grid, theme: .dark),
              let themedPageBitmap = NSBitmapImageRep(data: themedPagePNG) else { throw Failure(description: "Cannot export themed shared page") }
        try check(red(themedPageBitmap, x: 900, y: 900) < 0.2, "combined page PNG preserves the selected dark theme")
        let themedPDF = PDFDocument(data: UnifiedPageExport.pdf(text: "Shared dark page", rtfData: nil, strokes: canonicalThemeStrokes, paper: .grid, theme: .dark))
        try check(themedPDF?.string?.contains("Shared dark page") == true, "dark shared-page PDF keeps searchable text")
        func clippedPaper(_ requested: NSRect) -> NSBitmapImageRep? {
            guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 32, pixelsHigh: 32,
                                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
                  let graphics = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = graphics
            graphics.cgContext.clip(to: CGRect(x: 0, y: 0, width: 32, height: 32))
            InkRenderer.draw(strokes: [], paper: .grid, in: requested, theme: .dark)
            graphics.flushGraphics()
            NSGraphicsContext.restoreGraphicsState()
            guard let png = bitmap.representation(using: .png, properties: [:]) else { return nil }
            return NSBitmapImageRep(data: png)
        }
        guard let unboundedPaper = clippedPaper(.infinite),
              let oversizedPaper = clippedPaper(NSRect(x: -1_000_000_000, y: -1_000_000_000, width: 2_000_000_000, height: 2_000_000_000)) else {
            throw Failure(description: "Cannot render clipped paper regressions")
        }
        try check(abs(red(unboundedPaper, x: 12, y: 12) - darkPaperRed) < 0.01, "infinite AppKit dirty rectangles clip to the actual bitmap (actual: \(red(unboundedPaper, x: 12, y: 12)), expected: \(darkPaperRed))")
        try check(abs(red(oversizedPaper, x: 12, y: 12) - darkPaperRed) < 0.01, "oversized paper requests build only the visible grid")
        let pickerColors = InkColors.palette.map(\.hex) + ["#FFFFFF", "#102040", "#27B8CD"]
        let extendedInk = NSColor(colorSpace: .extendedSRGB, components: [-0.2, 1.2, 0.5, 1], count: 4)
        try check(ThemeTextAttributes.hex(extendedInk) == "#00FF80",
                  "Extended native RGB components clamp to valid six-digit canonical ink")
        let p3Ink = InkColors.canonicalHex(Color(nsColor: NSColor(displayP3Red: 1, green: 0, blue: 0, alpha: 1)))
        try check(p3Ink == "#FF0000",
                  "Display P3 picker colors convert and clamp to opaque canonical sRGB")
        for appearanceName in [NSAppearance.Name.aqua, .darkAqua] {
            guard let appearance = NSAppearance(named: appearanceName) else {
                throw Failure(description: "Cannot create the color-picker appearance fixture")
            }
            var converted: [String] = []
            appearance.performAsCurrentDrawingAppearance {
                converted = pickerColors.map { InkColors.canonicalHex(Color(hex: $0)) }
            }
            try check(converted == pickerColors,
                      "native color-picker sRGB conversion preserves every palette and custom color in \(appearanceName.rawValue)")
        }
        let stored = "#cafe20,invalid,#CAFE20,#00ff55,#007277"
        try check(InkColors.storedColors(stored, limit: 2) == ["#CAFE20", "#00FF55"],
                  "palette preferences keep canonical, unique saved colors in order")
        let recent = ["#112233", "#223344", "#334455", "#445566", "#556677"].joined(separator: ",")
        let updatedRecent = InkColors.remembering("#aaffbb", in: InkColors.remembering("#334455", in: recent))
        try check(InkColors.storedColors(updatedRecent, limit: InkColors.recentLimit) ==
                    ["#AAFFBB", "#334455", "#112233", "#223344", "#445566"],
                  "recent colors move repeated choices first and cap the saved history")
        var themedBody = "Default custom"
        let canonicalText = NSMutableAttributedString(string: themedBody, attributes: [
            .font: NSFont.systemFont(ofSize: 16), .foregroundColor: ThemeTextAttributes.color("#30343B")
        ])
        canonicalText.addAttribute(.foregroundColor, value: ThemeTextAttributes.color("#102040"), range: NSRange(location: 8, length: 6))
        var themedRTF: Data? = try canonicalText.data(from: NSRange(location: 0, length: canonicalText.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        let originalRTF = themedRTF
        var textCallbacks = 0
        func themeEditor(_ theme: PageTheme) -> RichTextEditor {
            RichTextEditor(text: Binding(get: { themedBody }, set: { themedBody = $0 }),
                           rtfData: Binding(get: { themedRTF }, set: { themedRTF = $0 }), theme: theme,
                           onChange: { text, data in textCallbacks += 1; themedBody = text; themedRTF = data })
        }
        let themeCoordinator = RichTextEditor.Coordinator(themeEditor(.dark))
        let themeTextView = RichTextEditor.makeNativeTextView()
        themeTextView.delegate = themeCoordinator
        let themeScroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 640, height: 480))
        themeScroll.documentView = themeTextView
        window.contentView = themeScroll
        themeCoordinator.load(text: themedBody, rtf: themedRTF, into: themeTextView)
        let displayedCustom = themeTextView.attributedString().attribute(.foregroundColor, at: 8, effectiveRange: nil) as! NSColor
        try check(ThemeTextAttributes.hex(displayedCustom) == PageTheme.dark.resolvedInkHex("#102040"), "dark text lifts custom ink for readability")
        let canonicalCopy = ThemeTextAttributes.canonical(themeTextView.attributedString(), theme: .dark)
        let restoredCustom = canonicalCopy.attribute(.foregroundColor, at: 8, effectiveRange: nil) as! NSColor
        try check(ThemeTextAttributes.hex(restoredCustom) == "#102040", "custom rich-text ink restores its exact canonical color")
        for theme in PageTheme.allCases {
            themeCoordinator.parent = themeEditor(theme)
            themeCoordinator.load(text: themedBody, rtf: themedRTF, into: themeTextView)
            let expectedAppearance: NSAppearance.Name = theme.isDark ? .darkAqua : .aqua
            try check(themeTextView.appearance?.name == expectedAppearance,
                      "\(theme.rawValue) uses the matching native text appearance")
            let displayed = themeTextView.attributedString()
            let displayedInk = displayed.attribute(.foregroundColor, at: 8, effectiveRange: nil) as! NSColor
            let canonical = ThemeTextAttributes.canonical(displayed, theme: theme)
            let defaultInk = canonical.attribute(.foregroundColor, at: 0, effectiveRange: nil) as! NSColor
            let customInk = canonical.attribute(.foregroundColor, at: 8, effectiveRange: nil) as! NSColor
            try check(ThemeTextAttributes.hex(displayedInk) == theme.resolvedInkHex("#102040")
                      && ThemeTextAttributes.hex(defaultInk) == "#30343B"
                      && ThemeTextAttributes.hex(customInk) == "#102040",
                      "\(theme.rawValue) displays readable custom text while retaining exact canonical default and custom colors")
            try check(themeTextView.string == themedBody && textCallbacks == 0 && themedRTF == originalRTF,
                      "\(theme.rawValue) changes native presentation without writing text or stored RTF")
        }
        themeCoordinator.parent = themeEditor(.dark)
        themeCoordinator.load(text: themedBody, rtf: themedRTF, into: themeTextView)
        try check(textCallbacks == 0 && themedRTF == originalRTF, "theme-only rich-text switches never write notes or change stored RTF bytes")
        _ = window.makeFirstResponder(themeTextView)
        themeTextView.setSelectedRange(NSRange(location: (themedBody as NSString).length, length: 0))
        themeTextView.breakUndoCoalescing()
        guard let themeUndo = themeTextView.undoManager else { throw Failure(description: "Themed text undo is unavailable") }
        themeUndo.removeAllActions()
        themeUndo.beginUndoGrouping()
        themeTextView.insertText("!", replacementRange: themeTextView.selectedRange())
        themeTextView.breakUndoCoalescing()
        themeUndo.endUndoGrouping()
        try check(themedBody.hasSuffix("!") && textCallbacks > 0, "native dark-page typing updates the canonical model")
        guard let savedDarkRTF = themedRTF else { throw Failure(description: "Themed typing did not save rich text") }
        let savedDarkText = try NSAttributedString(data: savedDarkRTF, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil)
        let savedCustom = savedDarkText.attribute(.foregroundColor, at: 8, effectiveRange: nil) as! NSColor
        try check(ThemeTextAttributes.hex(savedCustom) == "#102040" && savedDarkText.attribute(ThemeTextAttributes.canonicalColorKey, at: 8, effectiveRange: nil) == nil,
                  "dark-page edits persist original ink rather than the display pastel or private metadata")
        themeUndo.undo()
        try check(themedBody == "Default custom" && themeTextView.string == themedBody, "dark-page text undo keeps the model and view synchronized")
        themeUndo.redo()
        try check(themedBody == "Default custom!" && themeTextView.string == themedBody, "dark-page text redo keeps the model and view synchronized")
        let selectionPage = UnifiedMacPageView(frame: NSRect(origin: .zero, size: InkExport.paperSize))
        let selector = MacPageSelectionController()
        selector.history.groupsByEvent = false // diagnostics drive separate gestures without a run-loop boundary
        selector.page = selectionPage; selectionPage.selectionController = selector; selectionPage.selectionView.controller = selector
        selectionPage.textView.pageUndoManager = selector.history
        selectionPage.inkView.pageSelectionHistory = selector.history
        selectionPage.activeTool = .lasso
        let selectionBody = NSAttributedString(string: "Alpha Beta", attributes: [.font: NSFont.systemFont(ofSize: 20), .foregroundColor: ThemeTextAttributes.color("#102040")])
        let selectionRTF = try selectionBody.data(from: NSRange(location: 0, length: selectionBody.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        let selectionRich = RichTextEditor.Coordinator(RichTextEditor(text: .constant(selectionBody.string), rtfData: .constant(selectionRTF)))
        selectionRich.load(text: selectionBody.string, rtf: selectionRTF, into: selectionPage.textView)
        let alphaRange = NSRange(location: 0, length: 5)
        guard let alphaRect = selector.bodyRect(range: alphaRange) else { throw Failure(description: "Cannot lay out native selection glyphs") }
        let selectedInk = InkStroke(points: [InkPoint(x: alphaRect.minX - 10, y: alphaRect.midY), InkPoint(x: alphaRect.maxX + 10, y: alphaRect.midY)], colorHex: "#102040", width: 2)
        let untouchedInk = InkStroke(points: [InkPoint(x: 600, y: 400), InkPoint(x: 650, y: 440)], colorHex: "#B14D55", width: 3)
        let originalSelectionContent = PageContent(text: selectionBody.string, rtfData: selectionRTF, strokes: [selectedInk, untouchedInk])
        selector.load(originalSelectionContent)
        var selectionWrites = 0
        selector.onRender = { value in
            selectionRich.load(text: value.text, rtf: value.rtfData, into: selectionPage.textView)
            selectionPage.inkView.strokes = value.strokes
            selectionPage.displayObjects(textBoxes: value.textBoxes, equations: value.equations, editable: false, onTextBoxChange: { _,_,_ in }, onEquationEdit: nil)
            selectionPage.resizePaperToContent()
        }
        selector.onCommit = { _ in selectionWrites += 1 }
        selector.onRender?(originalSelectionContent)
        let lassoBounds = alphaRect.insetBy(dx: 0.3, dy: 0.3)
        selector.select(polygon: PageSelectionGeometry.rectangle(from: InkPoint(x: lassoBounds.minX, y: lassoBounds.minY), to: InkPoint(x: lassoBounds.maxX, y: lassoBounds.maxY)))
        try check(selector.selection.strokes.contains(selectedInk.id) && selector.selection.textRanges == [alphaRange], "one lasso selects crossing ink and native typed glyphs together")
        try check(!selector.selection.strokes.contains(untouchedInk.id), "lasso excludes unrelated handwriting")
        let selectionClipboard = selector.clipboardPayload()
        try check(selectionClipboard?.textBoxes.first?.text == "Alpha" && selectionClipboard?.strokes.count == 1, "mixed copy includes rich typed text and handwriting")
        let promoted = selector.promotedContent()
        let movedSelectionContent = selector.translated(promoted.0, selection: promoted.1, dx: 80, dy: 120)
        selector.preview(movedSelectionContent)
        try check(selector.content == originalSelectionContent && selectionWrites == 0, "drag preview never persists partial mixed edits")
        selector.cancelPreview()
        try check(selectionPage.textView.string == originalSelectionContent.text && selectionWrites == 0, "cancelled selection drag restores the shared page without a write")
        selector.selection = promoted.1
        selector.commit(movedSelectionContent, action: "Move Selection")
        try check(selectionWrites == 1 && selector.content.text == " Beta" && selector.content.textBoxes.first?.text == "Alpha", "moving mixed selection promotes only its typed range in one atomic write")
        try check(selector.content.strokes[0].points[0].x == selectedInk.points[0].x + 80 && selector.content.strokes[1] == untouchedInk, "mixed move translates selected ink and leaves unselected ink exact")
        guard let movedTextRTF = selector.content.textBoxes.first?.rtfData else { throw Failure(description: "Moved typed text lost RTF") }
        let movedRich = try NSAttributedString(data: movedTextRTF, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil)
        try check(ThemeTextAttributes.hex(movedRich.attribute(.foregroundColor, at: 0, effectiveRange: nil) as! NSColor) == "#102040", "moving typed text preserves canonical rich-text color")
        selector.history.undo()
        try check(selector.content == originalSelectionContent, "one undo restores exact pre-lasso body, RTF and ink")
        selector.history.redo()
        try check(selector.content == movedSelectionContent, "one redo restores the complete mixed selection move")
        selector.perform(.delete)
        try check(selector.content.textBoxes.isEmpty && selector.content.strokes == [untouchedInk], "Delete removes selected typed objects and ink together")
        selector.history.undo()
        try check(selector.content == movedSelectionContent, "mixed delete is fully undoable")

        let equation = NoteEquation(latex: "\\frac{a}{b}", x: 60, y: 500, width: 180, height: 80)
        selector.load(PageContent(equations: [equation]))
        selector.selection = MacPageSelection(equations: [equation.id])
        selector.perform(.duplicate)
        try check(selector.content.equations.count == 2 && selector.content.textBoxes.isEmpty, "equation-only paste duplicates the equation without an extra LaTeX text box")
        try check(selector.content.equations[0].id != selector.content.equations[1].id, "duplicated equation receives a distinct object identity")
        selector.history.undo()
        try check(selector.content.equations == [equation], "equation duplication has one atomic undo")

        var maskedNative = PortableInkConverter.drawing(from: [selectedInk]).strokes[0]
        maskedNative.mask = NSBezierPath(rect: NSRect(x: 0, y: 0, width: 800, height: 800))
        let nativeSelection = PKDrawing(strokes: [maskedNative])
        let nativeSelectionContent = PageContent(strokes: PortableInkConverter.strokes(from: nativeSelection), pencilKitData: nativeSelection.dataRepresentation())
        selector.load(nativeSelectionContent)
        selector.selection = MacPageSelection(strokes: Set(nativeSelectionContent.strokes.map(\.id)), nativeStrokes: [0])
        selector.perform(.duplicate)
        guard let nativeDuplicateData = selector.content.pencilKitData else { throw Failure(description: "Native copied ink lost its archive") }
        let nativeDuplicate = try PKDrawing(data: nativeDuplicateData)
        try check(nativeDuplicate.strokes.count == 2 && nativeDuplicate.strokes[1].mask != nil && nativeDuplicate.strokes[1].randomSeed == maskedNative.randomSeed, "native ink copy retains mask and texture seed")
        #if compiler(>=6.4)
        if #available(macOS 27, *) {
            try check(nativeDuplicate.strokes[0].id != nativeDuplicate.strokes[1].id, "native ink paste allocates a fresh stroke identity")
        }
        #endif
        selector.history.undo()
        try check(selector.content.pencilKitData == nativeSelectionContent.pencilKitData, "native duplicate undo restores original archived bytes")

        do {
            selector.history.removeAllActions()
            var colored = maskedNative
            colored.ink = PKInk(.marker, color: ThemeTextAttributes.color("#FFFFFF").withAlphaComponent(0.25))
            let untouched = PortableInkConverter.drawing(from: [untouchedInk]).strokes[0]
            let native = PKDrawing(strokes: [colored, untouched])
            let source = PageContent(text: selectionBody.string, rtfData: selectionRTF, strokes: PortableInkConverter.strokes(from: native),
                                     pencilKitData: native.dataRepresentation(), equations: [equation])
            selector.load(source)
            selector.select(polygon: PageSelectionGeometry.rectangle(from: InkPoint(x: 0, y: 0), to: InkPoint(x: 450, y: 350)))
            let selected = selector.selection
            let bridge = PageInkSelectionStyle()
            bridge.bind(selector)
            let beforeWrites = selectionWrites
            try check(selected.nativeStrokes == [0] && selected.strokes == [source.strokes[0].id], "lasso selects only the masked handwriting to recolor")
            try check(bridge.apply("#1d53ac") && selectionWrites == beforeWrites + 1 && selector.selection == selected,
                      "handwriting recolor commits once and retains the mixed selection")
            let changed = selector.content
            let changedNative = try PKDrawing(data: changed.pencilKitData!)
            let originalNative = try PKDrawing(data: source.pencilKitData!)
            let edited = changedNative.strokes[0], original = originalNative.strokes[0]
            var expected = source
            expected.strokes[0].colorHex = "#1D53AC"
            expected.pencilKitData = changed.pencilKitData
            try check(changed == expected && ThemeTextAttributes.hex(edited.ink.color) == "#1D53AC"
                      && ThemeTextAttributes.hex(changedNative.strokes[1].ink.color) == ThemeTextAttributes.hex(originalNative.strokes[1].ink.color),
                      "custom RGB edits only selected ink, retaining portable IDs and every unrelated page field")
            try check(edited.mask?.bounds == original.mask?.bounds && edited.transform == original.transform && edited.path.count == original.path.count
                      && edited.path.creationDate == original.path.creationDate && edited.randomSeed == original.randomSeed
                      && edited.ink.inkType == original.ink.inkType && abs(edited.ink.color.cgColor.alpha - original.ink.color.cgColor.alpha) < 0.001,
                      "native recolor retains mask, path, transform, instrument, highlighter opacity and texture")
            #if compiler(>=6.4)
            if #available(macOS 27, *) {
                try check(edited.id == original.id, "native recolor preserves PencilKit stroke identity")
            }
            #endif
            try check(!bridge.apply("#1D53AC") && !bridge.apply("#Z12345") && selectionWrites == beforeWrites + 1,
                      "unchanged and malformed ink colors add no writes or undo steps")
            selector.history.undo()
            try check(selector.content == source && !selector.history.canUndo, "one ink-color undo restores the exact mixed page and native archive")
            selector.history.redo()
            try check(selector.content == changed, "one redo restores exact recolored ink")
            selectionPage.inkView.isInputEnabled = false
            try check(!bridge.apply("#004477") && selector.content == changed, "read-only pages reject recoloring")
            selectionPage.inkView.isInputEnabled = true
            selectionPage.activeTool = .pen
            selector.perform(.selectAll)
            try check(bridge.apply("#004477") && selector.content.strokes.allSatisfy { $0.colorHex == "#004477" }, "Select All from the pen tool recolors all handwriting")
            selector.perform(.clear)
            try check(!bridge.apply("#FFFFFF"), "recoloring without a selection does nothing")
            selectionPage.activeTool = .lasso
            selector.load(nativeSelectionContent)
        }
        let savedNativeContent = selector.content
        let writesBeforeInvalid = selectionWrites
        selector.history.removeAllActions()
        var invalidNative = PortableInkConverter.drawing(from: [untouchedInk]).strokes[0]
        invalidNative.transform = CGAffineTransform(translationX: 200_000, y: 0)
        let malformedNativeContent = PageContent(strokes: [untouchedInk], pencilKitData: PKDrawing(strokes: [invalidNative]).dataRepresentation())
        selector.commit(malformedNativeContent, action: "Invalid Native Import")
        try check(selector.content == savedNativeContent && selectionWrites == writesBeforeInvalid && !selector.history.canUndo,
                  "rejected native geometry cannot alter selection content, persisted writes or undo history")
        selector.load(malformedNativeContent)
        selector.selection = MacPageSelection(strokes: [untouchedInk.id], nativeStrokes: [0])
        let rejectedMove = selector.translated(malformedNativeContent, selection: selector.selection, dx: 10, dy: 10)
        try check(rejectedMove == malformedNativeContent && selector.clipboardPayload() == nil,
                  "invalid native selection cannot be silently converted into empty portable ink on move or copy")
        selector.perform(.delete)
        try check(selector.content == malformedNativeContent && selectionWrites == writesBeforeInvalid,
                  "invalid native delete leaves the original stored page intact")
        selector.load(savedNativeContent)

        // Native typing, native ink and spatial page edits must share one
        // chronology even after switching tools and first responders.
        selector.history.removeAllActions()
        selector.load(PageContent(text: "Chronology"))
        selector.onRender?(selector.content)
        selectionPage.textView.delegate = selectionRich
        selectionRich.parent.onChange = { text, rtf in selector.content.text = text; selector.content.rtfData = rtf }
        selectionPage.inkView.onChange = { strokes in selector.content.strokes = strokes; selector.content.pencilKitData = nil }
        window.contentView = selectionPage
        func nativeDot(x: CGFloat, y: CGFloat) throws {
            let location = selectionPage.inkView.convert(NSPoint(x: x, y: y), to: nil)
            selectionPage.inkView.mouseDown(with: try event(.leftMouseDown, x: Double(location.x), y: Double(location.y), pressure: 1))
            selectionPage.inkView.mouseUp(with: try event(.leftMouseUp, x: Double(location.x), y: Double(location.y), pressure: 0))
        }
        selectionPage.activeTool = .pen
        try nativeDot(x: 500, y: 500)
        let afterNativeInk = selector.content
        selectionPage.activeTool = .text
        window.makeFirstResponder(selectionPage.textView)
        selector.history.beginUndoGrouping()
        selectionPage.textView.setSelectedRange(NSRange(location: (selectionPage.textView.string as NSString).length, length: 0))
        selectionPage.textView.insertText("!", replacementRange: selectionPage.textView.selectedRange())
        selectionPage.textView.breakUndoCoalescing()
        selector.history.endUndoGrouping()
        let afterNativeTyping = selector.content
        selectionPage.activeTool = .lasso
        selector.perform(.selectAll)
        let allPromoted = selector.promotedContent()
        selector.selection = allPromoted.1
        selector.commit(selector.translated(allPromoted.0, selection: allPromoted.1, dx: 20, dy: 30), action: "Move Selection")
        let afterChronologicalMove = selector.content
        selectionPage.activeTool = .pen
        try nativeDot(x: 700, y: 700)
        selectionPage.inkView.undo(nil)
        try check(selector.content == afterChronologicalMove, "pen undo removes the newest stroke while preserving the preceding mixed move")
        selectionPage.inkView.undo(nil)
        try check(selector.content == afterNativeTyping, "pen undo reaches the preceding mixed text-and-ink move")
        selectionPage.textView.undoManager?.undo()
        try check(selector.content.text == afterNativeInk.text && selector.content.strokes == afterNativeInk.strokes, "native text undo retains the earlier ink across tool switches")
        selectionPage.inkView.undo(nil)
        try check(selector.content.strokes.isEmpty && selector.content.text == "Chronology", "old native ink undo follows the same shared chronological history")
        selectionPage.paperView.paper = .ruled
        let ruledMoved = selector.translated(promoted.0, selection: promoted.1, dx: 5, dy: 45)
        try check(ruledMoved.textBoxes[0].y - promoted.0.textBoxes[0].y == 56
                  && ruledMoved.strokes[0].points[0].y - promoted.0.strokes[0].points[0].y == 56,
                  "ruled mixed selection snaps the entire text-and-ink group to the same row delta")
        selectionPage.paperView.paper = .grid
        let freeMoved = selector.translated(promoted.0, selection: promoted.1, dx: 5, dy: 45)
        try check(freeMoved.textBoxes[0].y - promoted.0.textBoxes[0].y == 45
                  && freeMoved.strokes[0].points[0].y - promoted.0.strokes[0].points[0].y == 45,
                  "grid mixed selection retains free spatial movement")
        selectionPage.paperView.paper = .ruled
        let ruledBox = PageTextBox(x: 200, y: 117, width: 300, text: "Movable ruled text\nSecond row")
        let ruledContent = PageContent(text: "Main ruled text", strokes: [selectedInk], textBoxes: [ruledBox])
        selector.load(ruledContent); selector.onRender?(ruledContent)
        selectionPage.resizePaperToContent()
        func firstBaseline(_ view: NSTextView, pageY: CGFloat) -> CGFloat {
            guard let manager = view.layoutManager, let container = view.textContainer else { return -1 }
            manager.ensureLayout(for: container)
            return pageY + view.textContainerOrigin.y + manager.lineFragmentRect(forGlyphAt: 0, effectiveRange: nil).minY + manager.location(forGlyphAt: 0).y
        }
        let mainBaseline = firstBaseline(selectionPage.textView, pageY: selectionPage.textView.frame.minY)
        guard let ruledBoxView = selectionPage.textBoxViews[ruledBox.id] else { throw Failure(description: "Ruled text box did not render") }
        let boxBaseline = firstBaseline(ruledBoxView.editor, pageY: ruledBoxView.frame.minY + ruledBoxView.editor.frame.minY)
        try check(abs((mainBaseline + 1).truncatingRemainder(dividingBy: 28)) < 0.01
                  && abs((boxBaseline + 1).truncatingRemainder(dividingBy: 28)) < 0.01,
                  "main text and a moved text box share the page's absolute ruled baselines")
        selector.selection = MacPageSelection(strokes: [selectedInk.id], textBoxes: [ruledBox.id])
        selector.perform(.duplicate)
        try check(selector.content.textBoxes.last!.y - ruledBox.y == 28
                  && selector.content.strokes.last!.points[0].y - selectedInk.points[0].y == 28,
                  "ruled text-and-ink paste uses one row offset for both layers")
        selector.load(PageContent(text: "Top\nBottom")); selector.onRender?(selector.content)
        selector.selection = MacPageSelection(textRanges: [NSRange(location: 0, length: 3), NSRange(location: 4, length: 6)])
        try check(selector.clipboardPayload()?.text == "Top\nBottom", "multi-line selected text copies in page reading order")
        selectionPage.paperView.paper = .grid
        let edgeBox = PageTextBox(x: 1450, y: 100, width: 150, text: "Right edge")
        let edgeEquation = NoteEquation(latex: "x", x: 1400, y: 200, width: 80, height: 40)
        let edgeInk = InkStroke(points: [InkPoint(x: 1420, y: 130), InkPoint(x: 1500, y: 130)], width: 10)
        let edgeContent = PageContent(strokes: [edgeInk], textBoxes: [edgeBox], equations: [edgeEquation])
        selector.load(edgeContent); selector.onRender?(edgeContent)
        let edgeSelection = MacPageSelection(strokes: [edgeInk.id], textBoxes: [edgeBox.id], equations: [edgeEquation.id])
        let edgeMoved = selector.translated(edgeContent, selection: edgeSelection, dx: 500, dy: 20)
        try check(edgeMoved.textBoxes[0].x + edgeMoved.textBoxes[0].width <= 1600
                  && edgeMoved.textBoxes[0].x == edgeBox.x && edgeMoved.equations[0].x == edgeEquation.x
                  && edgeMoved.strokes[0].points[0].x == edgeInk.points[0].x,
                  "right-edge mixed move clamps one horizontal delta using complete object widths")
        selector.selection = edgeSelection
        selector.perform(.duplicate)
        try check(selector.content.textBoxes.count == 2 && selector.content.textBoxes.last!.x == edgeBox.x
                  && selector.content.equations.last!.x == edgeEquation.x
                  && selector.content.strokes.last!.points[0].x == edgeInk.points[0].x
                  && selector.content.textBoxes.last!.width == edgeBox.width,
                  "right-edge mixed paste preserves group spacing and text width instead of clipping or reflowing")
        let nibEdge = InkStroke(points: [InkPoint(x: 1590, y: 300), InkPoint(x: 1598, y: 310)], width: 12)
        let nibContent = PageContent(strokes: [nibEdge])
        selector.load(nibContent)
        let nibMoved = selector.translated(nibContent, selection: MacPageSelection(strokes: [nibEdge.id]), dx: 20, dy: 0)
        try check((InkRenderer.bounds(of: nibMoved.strokes[0])?.maxX ?? .infinity) <= 1600.001,
                  "horizontal ink movement includes the visible nib extent")
        let oversized = PageContent(textBoxes: [PageTextBox(x: 100, y: 100, width: 2000, text: "Imported wide text")])
        let writesBeforeOversize = selectionWrites
        selector.load(oversized); selector.onRender?(oversized)
        selector.selection = MacPageSelection(textBoxes: [oversized.textBoxes[0].id])
        selector.perform(.duplicate)
        try check(selector.content == oversized && selectionWrites == writesBeforeOversize
                  && selectionPage.textBoxViews[oversized.textBoxes[0].id]?.frame.width == 2000
                  && !selector.canMoveSelection(),
                  "oversized new paste is rejected while imported wide text retains its canonical width and position")
        let invalidClipboard = PageClipboardPayload(textBoxes: [PageTextBox(x: -1, y: 20, width: 400, text: "invalid")])
        let invalidClipboardData = try JSONEncoder().encode(invalidClipboard)
        try check((try? PageClipboardPayload.decodeValidated(invalidClipboardData)) == nil, "clipboard validation rejects invalid page coordinates")
        let sparseLongDrawing = PortableInkConverter.drawing(from: (0..<10).map { index in
            InkStroke(points: [InkPoint(x: 0, y: Double(index)), InkPoint(x: 100_000, y: Double(index))])
        })
        var samplingBudgetRejected = false
        do { _ = try PortableInkConverter.validatedClipboardDrawing(sparseLongDrawing.dataRepresentation(), fallback: []) }
        catch let error as LibraryError { samplingBudgetRejected = error == .tooLarge }
        try check(samplingBudgetRejected, "sparse long native clipboard paths are rejected before portable resampling amplifies their point count")
        var editableBox = PageTextBox(x: 100, y: 100, width: 200, text: "Edit me")
        selector.load(PageContent(textBoxes: [editableBox]))
        func renderEditableBox() {
            selectionPage.displayObjects(textBoxes: [editableBox], equations: [], editable: true,
                                         onTextBoxChange: { _, text, rtf in editableBox.text = text; editableBox.rtfData = rtf },
                                         onEquationEdit: nil)
        }
        renderEditableBox()
        selectionPage.activeTool = .select
        let editScroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 640, height: 480))
        editScroll.documentView = selectionPage
        window.contentView = editScroll
        let editPoint = selectionPage.convert(NSPoint(x: 110, y: 110), to: nil)
        guard let doubleClick = NSEvent.mouseEvent(with: .leftMouseDown, location: editPoint, modifierFlags: [], timestamp: 0,
                                                   windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 2, pressure: 0),
              let editableView = selectionPage.textBoxViews[editableBox.id]?.editor else {
            throw Failure(description: "Cannot prepare textbox double-click regression")
        }
        selectionPage.selectionView.mouseDown(with: doubleClick)
        try check(selectionPage.activeTool == .text && editableView.isEditable && window.firstResponder === editableView,
                  "double-clicking a selected textbox enters Text and focuses its native editor")
        selector.history.beginUndoGrouping()
        editableView.insertText("Changed", replacementRange: editableView.selectedRange())
        selector.history.endUndoGrouping()
        renderEditableBox()
        selector.history.beginUndoGrouping()
        editableView.insertText(" again", replacementRange: editableView.selectedRange())
        selector.history.endUndoGrouping()
        try check(editableBox.text == "Changed again" && editableView.isEditable,
                  "textbox editing continues after a model refresh in Text mode")
        checks += try selectAllChecks(window: window)
        checks += try selectionAppearanceChecks()
        checks += try imageChecks(window: window)
        checks += try textPaletteChecks(window: window)
        checks += try headingFieldChecks()
        checks += try DiagramDiagnostics.run()
        return "\(checks) native editor integration checks passed (shared text/ink page, straight lines, formatting, pressure, dark/light, searchable export, mixed text/ink lasso, atomic move/delete/undo, canonical rich text, native PencilKit masks and clipboard validation)."
    }

    private static func textPaletteChecks(window: NSWindow) throws -> Int {
        var checks = 0
        func check(_ value: Bool, _ message: String) throws {
            guard value else { throw Failure(description: "Text palette: \(message)") }
            checks += 1
        }
        let seed = NSMutableAttributedString(string: "Bold plain", attributes: [.font: NSFont.systemFont(ofSize: 16)])
        seed.addAttribute(.font, value: NSFont.boldSystemFont(ofSize: 16), range: NSRange(location: 0, length: 4))
        let box = PageTextBox(x: 15, y: 120, text: "Box letters")
        var content = PageContent(text: seed.string, rtfData: ThemeTextAttributes.rtf(seed), textBoxes: [box])
        let style = PageTextFormatting(color: nil)
        var rejectFormatting = false
        let appEditor = UnifiedPageEditor(
            text: Binding(get: { content.text }, set: { content.text = $0 }),
            rtfData: Binding(get: { content.rtfData }, set: { content.rtfData = $0 }),
            strokes: .constant([]), pencilKitData: .constant(nil),
            textBoxes: Binding(get: { content.textBoxes }, set: { content.textBoxes = $0 }),
            tool: .text, theme: .rubyDark, onPageChange: { content = $0 }, onPageValidate: { _ in !rejectFormatting }
        ).observingTextFormatting(style)
        let host = NSHostingView(rootView: appEditor)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        func findPage(_ view: NSView) -> UnifiedMacPageView? {
            if let page = view as? UnifiedMacPageView { return page }
            return view.subviews.lazy.compactMap(findPage).first
        }
        guard let page = findPage(host), let boxEditor = page.textBoxViews[box.id]?.editor,
              let manager = page.textView.pageUndoManager else { throw Failure(description: "Could not mount palette fixture") }
        let editor = page.textView
        try check(window.makeFirstResponder(editor), "body accepts keyboard input")
        let selected = NSRange(location: 0, length: 6)
        editor.setSelectedRange(selected)
        manager.removeAllActions()
        manager.groupsByEvent = false
        defer { manager.removeAllActions(); manager.groupsByEvent = true }
        func action(_ body: () -> Void) {
            manager.beginUndoGrouping()
            body()
            manager.endUndoGrouping()
        }
        func font(_ index: Int) -> NSFont? { editor.attributedString().attribute(.font, at: index, effectiveRange: nil) as? NSFont }
        func color(_ data: Data?, _ text: String, at index: Int) -> String? {
            guard let data, let rich = ThemeTextAttributes.readRTF(data, text: text), index < rich.length,
                  let value = rich.attribute(.foregroundColor, at: index, effectiveRange: nil) as? NSColor else { return nil }
            return ThemeTextAttributes.hex(value)
        }
        let original = content
        rejectFormatting = true
        style.chooseSize(48)
        try check(content == original && font(0)?.pointSize == 16 && editor.selectedRange() == selected
                  && !manager.canUndo && !manager.canRedo,
                  "a rejected size change preserves native text, range, stored bytes and empty history")
        rejectFormatting = false
        action { style.chooseSize(36) }
        try check(font(0)?.pointSize == 36 && font(5)?.pointSize == 36 && font(7)?.pointSize == 16,
                  "resizes the native selection and preserves surrounding text")
        try check(font(0).map { NSFontManager.shared.traits(of: $0).contains(.boldFontMask) } == true
                    && font(5).map { !NSFontManager.shared.traits(of: $0).contains(.boldFontMask) } == true,
                  "preserves mixed bold and regular fonts")
        rejectFormatting = true
        let acceptedSize = content
        manager.undo()
        try check(content == acceptedSize && font(0)?.pointSize == 36 && manager.canUndo && !manager.canRedo,
                  "a rejected formatting undo retains the accepted content and retryable native action")
        rejectFormatting = false
        manager.undo()
        try check(font(0)?.pointSize == 16, "size is undoable")
        manager.redo()
        try check(font(0)?.pointSize == 36 && editor.selectedRange() == selected, "size redo preserves the selected range")
        action { style.chooseColor("#FFFFFF") }
        try check(color(content.rtfData, content.text, at: 0) == "#FFFFFF" && color(content.rtfData, content.text, at: 6) != "#FFFFFF",
                  "chosen white persists in RTF and stays within the selection")
        manager.undo()
        try check(color(content.rtfData, content.text, at: 0) != "#FFFFFF", "undo restores the previous canonical color")
        manager.redo()
        try check(color(content.rtfData, content.text, at: 0) == "#FFFFFF", "redo restores intentional white")
        editor.setSelectedRange(NSRange(location: 10, length: 0))
        let beforeCaret = content
        style.chooseColor("#E2B84D")
        style.chooseSize(24)
        try check(content == beforeCaret, "choosing typing attributes alone leaves saved page content untouched")
        editor.setSelectedRange(NSRange(location: 7, length: 0))
        action {
            editor.insertText("XY", replacementRange: editor.selectedRange())
            editor.breakUndoCoalescing()
        }
        try check(content.text == "Bold plXYain" && color(content.rtfData, content.text, at: 7) == "#E2B84D"
                  && font(8)?.pointSize == 24, "typing at a moved caret uses the chosen palette color and size")
        let savedBody = content.rtfData
        try check(window.makeFirstResponder(boxEditor), "positioned text accepts keyboard input")
        boxEditor.setSelectedRange(NSRange(location: 4, length: 7))
        action { style.chooseColor("#102040") }
        let savedBox = content.textBoxes[0]
        try check(content.rtfData == savedBody && color(savedBox.rtfData, savedBox.text, at: 4) == "#102040"
                  && color(savedBox.rtfData, savedBox.text, at: 0) != "#102040", "formatting targets only the active text box range")
        return checks
    }

    /// Exercise the actual heading components and AppKit field editor, including
    /// direct native undo-manager calls rather than coordinator callbacks.
    private static func headingFieldChecks() throws -> Int {
        var checks = 0
        func check(_ condition: @autoclosure () -> Bool, _ message: String) throws {
            guard condition() else { throw Failure(description: "Heading field diagnostic failed: \(message)") }
            checks += 1
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("iNotes-heading-fields-\(UUID())")
        let suite = "io.inotes.heading-field-diagnostics.\(UUID())"
        guard let preferences = UserDefaults(suiteName: suite) else { throw Failure(description: "Missing isolated heading preferences") }
        let store = NotesStore(directory: directory, preferences: preferences)
        try store.selectWelcomePageForDiagnostics()
        guard let sheetID = store.selectedSheet?.id else { throw Failure(description: "Missing isolated heading sheet") }
        store.rename(sheetID, to: "")
        store.update(sheetID) {
            $0.body = "Untouched page — नमस्ते"
            $0.strokes = [InkStroke(points: [InkPoint(x: 20, y: 30), InkPoint(x: 60, y: 70)])]
            $0.textBoxes = [PageTextBox(x: 100, y: 120, text: "Keep this object")]
            $0.tags = ["existing"]
        }
        guard let originalContent = store.library.node(id: sheetID)?.pageContent else { throw Failure(description: "Missing heading page content") }
        let state = HeadingFieldDiagnosticState()
        let saveControls = WorkspaceDiagnosticControls()
        let host = NSHostingView(rootView: HeadingFieldDiagnosticView(store: store, state: state, sheetID: sheetID)
            .environment(\.workspaceDiagnosticControls, saveControls))
        host.frame = NSRect(x: 0, y: 60, width: 560, height: 190)
        host.autoresizingMask = [.width]
        let outer = NSView(frame: NSRect(x: 0, y: 0, width: 560, height: 280))
        outer.addSubview(host)
        let unrelated = NSTextField(string: "Unrelated input")
        unrelated.frame = NSRect(x: 20, y: 15, width: 450, height: 24)
        outer.addSubview(unrelated)
        let window = EditorDiagnosticWindow(contentRect: outer.bounds,
            styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = outer
        window.testPointerLocation = .zero // Local key-window fixture; no global input.
        window.makeKeyAndOrderFront(nil)
        window.setFrameOrigin(NSPoint(x: -6500, y: -6500))
        defer {
            window.makeFirstResponder(nil)
            window.orderOut(nil)
            window.close()
            _ = store.prepareForQuit()
            preferences.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        func passive(_ duration: TimeInterval = 0.08) {
            let deadline = Date(timeIntervalSinceNow: duration)
            repeat { RunLoop.main.run(until: min(deadline, Date(timeIntervalSinceNow: 0.016))) } while Date() < deadline
        }
        func waitUntil(_ condition: () -> Bool) {
            let deadline = Date(timeIntervalSinceNow: 1)
            repeat {
                RunLoop.main.run(until: min(deadline, Date(timeIntervalSinceNow: 0.016)))
            } while !condition() && Date() < deadline
        }
        func fields(in view: NSView) -> [MacHeadingNativeTextField] {
            let own = (view as? MacHeadingNativeTextField).map { [$0] } ?? []
            return own + view.subviews.flatMap { fields(in: $0) }
        }
        func mountedControls() throws -> (title: MacHeadingNativeTextField, tags: MacHeadingNativeTextField) {
            let all = fields(in: host)
            guard let title = all.first(where: { $0.role == .title }),
                  let tags = all.first(where: { $0.role == .tags }) else {
                throw Failure(description: "Actual title/tags components did not mount their owned native controls")
            }
            return (title, tags)
        }
        func checkHeights(_ controls: (title: MacHeadingNativeTextField, tags: MacHeadingNativeTextField), _ phase: String) throws {
            try check(abs(controls.title.bounds.height - MacSheetTitleFieldMetrics.current.height) < 0.5,
                      "\(phase) actual title control uses its own native font height")
            try check(abs(controls.tags.bounds.height - MacTagFieldMetrics.current.height) < 0.5,
                      "\(phase) actual tags control uses its own native font height")
        }
        func focus(_ field: NSTextField) throws -> NSTextView {
            try check(window.makeFirstResponder(field), "native heading/input field accepts first responder")
            guard let editor = field.currentEditor() as? NSTextView, window.firstResponder === editor else {
                throw Failure(description: "Actual native field editor did not receive heading focus")
            }
            return editor
        }
        func edit(_ editor: NSTextView, _ value: String, replacing range: NSRange? = nil) throws {
            guard let manager = editor.undoManager else { throw Failure(description: "Native field editor has no real undo manager") }
            editor.breakUndoCoalescing()
            manager.beginUndoGrouping()
            editor.insertText(value, replacementRange: range ?? editor.selectedRange())
            editor.breakUndoCoalescing()
            manager.endUndoGrouping()
        }
        func replace(_ editor: NSTextView, _ value: String) throws {
            try edit(editor, value, replacing: NSRange(location: 0, length: (editor.string as NSString).length))
        }

        waitUntil { fields(in: host).count == 2 }
        passive()
        var controls = try mountedControls()
        try checkHeights(controls, "initial")
        try check(controls.title.stringValue.isEmpty && store.library.node(id: sheetID)?.title == "",
                  "new title component displays and stores a blank title")
        let titleEditor = try focus(controls.title)
        try replace(titleEditor, "Physics ")
        waitUntil { store.library.node(id: sheetID)?.title == "Physics" }
        try check(titleEditor.string == "Physics " && controls.title.stringValue == "Physics ",
                  "live title normalization preserves an in-progress trailing space")
        try edit(titleEditor, "notes — café 日本語 नमस्ते vlpbhet VLPBHET")
        let unicodeTitle = "Physics notes — café 日本語 नमस्ते vlpbhet VLPBHET"
        waitUntil { store.library.node(id: sheetID)?.title == unicodeTitle }
        try check(titleEditor.string == unicodeTitle && store.library.node(id: sheetID)?.title == unicodeTitle,
                  "actual native title typing preserves multiword Unicode and plain tool letters")
        let selectAll = #selector(NSText.selectAll(_:))
        try check(window.firstResponder?.tryToPerform(selectAll, with: nil) == true
                  && titleEditor.selectedRange() == NSRange(location: 0, length: (unicodeTitle as NSString).length),
                  "Select All remains local to the actual title field editor")
        guard let plainToolLetter = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: "p", charactersIgnoringModifiers: "p", isARepeat: false, keyCode: 35) else {
            throw Failure(description: "Cannot create local title typing shortcut fixture")
        }
        try check(ToolShortcutMonitor.eligibleTool(for: plainToolLetter, in: window, activeTool: .pen) == nil,
                  "plain tool letters remain native title input while Pen is selected")
        titleEditor.setSelectedRange(NSRange(location: (unicodeTitle as NSString).length, length: 0))
        guard let titleUndo = titleEditor.undoManager else { throw Failure(description: "Missing title undo manager") }
        titleUndo.removeAllActions()
        try edit(titleEditor, " undo")
        waitUntil { store.library.node(id: sheetID)?.title == unicodeTitle + " undo" }
        try check(titleUndo.canUndo, "actual title typing registers a native field-editor undo action")
        titleUndo.undo()
        waitUntil { store.library.node(id: sheetID)?.title == unicodeTitle }
        try check(titleEditor.string == unicodeTitle && store.library.node(id: sheetID)?.title == unicodeTitle && titleUndo.canRedo,
                  "direct real undo-manager undo synchronizes title control, draft and stored model")
        titleUndo.redo()
        waitUntil { store.library.node(id: sheetID)?.title == unicodeTitle + " undo" }
        try check(titleEditor.string == unicodeTitle + " undo" && store.library.node(id: sheetID)?.title == unicodeTitle + " undo",
                  "direct real undo-manager redo synchronizes title control, draft and stored model")

        let caret = NSRange(location: 3, length: 2)
        titleEditor.setSelectedRange(caret)
        state.dark.toggle()
        store.update(sheetID) { $0.isFavorite.toggle() }
        passive()
        let refreshedControls = try mountedControls()
        try check(refreshedControls.title === controls.title && window.firstResponder === titleEditor
                  && titleEditor.selectedRange() == caret && titleEditor.undoManager === titleUndo,
                  "theme and unrelated model refresh retain native title instance, focus, caret and undo manager")
        store.rename(sheetID, to: "External title")
        waitUntil { titleEditor.string == "External title" }
        try check(titleEditor.string == "External title" && titleEditor.selectedRange() == caret && window.firstResponder === titleEditor,
                  "external title rename updates the active native field without stealing focus or resetting the caret")

        titleEditor.setSelectedRange(NSRange(location: (titleEditor.string as NSString).length, length: 0))
        let beforeComposition = store.library.node(id: sheetID)?.title ?? ""
        titleEditor.setMarkedText("かな", selectedRange: NSRange(location: 2, length: 0), replacementRange: titleEditor.selectedRange())
        try check(titleEditor.hasMarkedText(), "native title field editor accepts a synthetic IME marked range")
        store.update(sheetID) { $0.isFavorite.toggle() }
        state.dark.toggle()
        passive()
        try check(titleEditor.hasMarkedText() && titleEditor.string.contains("かな")
                  && store.library.node(id: sheetID)?.title == beforeComposition,
                  "model/theme refresh preserves marked title text and does not save partial composition")
        titleEditor.insertText("かな", replacementRange: titleEditor.markedRange())
        waitUntil { store.library.node(id: sheetID)?.title == beforeComposition + "かな" }
        try check(!titleEditor.hasMarkedText() && titleEditor.string == beforeComposition + "かな"
                  && store.library.node(id: sheetID)?.title == beforeComposition + "かな",
                  "committing native marked title text publishes the completed composition")

        state.rejectRenames = true
        passive()
        let acceptedTitle = store.library.node(id: sheetID)?.title ?? ""
        try replace(titleEditor, "Rejected rename")
        waitUntil { titleEditor.string == acceptedTitle }
        try check(titleEditor.string == acceptedTitle && store.library.node(id: sheetID)?.title == acceptedTitle,
                  "rejected live title rename restores the saved model and actual native field")
        state.rejectRenames = false
        passive()
        let oversizedTitle = String(repeating: "📝", count: 300)
        try replace(titleEditor, oversizedTitle)
        waitUntil { titleEditor.string.count == 256 && store.library.node(id: sheetID)?.title.count == 256 }
        try check(titleEditor.string == String(oversizedTitle.prefix(256))
                  && store.library.node(id: sheetID)?.title == titleEditor.string
                  && titleEditor.selectedRange().location <= (titleEditor.string as NSString).length,
                  "actual title input bounds a Unicode paste to 256 characters and keeps a valid native caret")
        try replace(titleEditor, "")
        waitUntil { store.library.node(id: sheetID)?.title == "" }
        try check(titleEditor.string.isEmpty && store.library.node(id: sheetID)?.title == "",
                  "clearing the actual title control restores the blank stored title")

        var tagsEditor = try focus(controls.tags)
        try replace(tagsEditor, "math, physics,  , café")
        passive()
        try check(store.library.node(id: sheetID)?.tags == ["existing"], "tags remain a native editing draft until committed")
        tagsEditor.doCommand(by: NSSelectorFromString("insertNewline:"))
        waitUntil { store.library.node(id: sheetID)?.tags == ["math", "physics", "café"] }
        try check(store.library.node(id: sheetID)?.tags == ["math", "physics", "café"],
                  "native Return commits parsed tags through the actual component")
        store.setAutoSaveEnabled(false)
        try check(store.flush(), "record the pre-draft archive in manual-only mode")
        let beforeTagSave = try LibraryArchive.read(from: store.libraryURL)
        tagsEditor = try focus(controls.tags)
        try replace(tagsEditor, "review,  café")
        try check(store.hasUnsavedChanges && !store.dirty && !store.prepareForQuit(),
                  "a focused tag-only draft requires a manual quit decision without changing stored tags")
        store.handleSceneDeactivation(background: true)
        let afterBackground = try LibraryArchive.read(from: store.libraryURL)
        try check(afterBackground == beforeTagSave, "backgrounding preserves the last saved archive with a tag-only draft")
        tagsEditor.setMarkedText("かな", selectedRange: NSRange(location: 2, length: 0), replacementRange: tagsEditor.selectedRange())
        let marked = tagsEditor.markedRange(), selection = tagsEditor.selectedRange(), history = tagsEditor.undoManager
        waitUntil { saveControls.control("library-save-workspace")?.isEnabled == true }
        try check(tagsEditor.hasMarkedText() && saveControls.control("library-save-workspace")?.perform() == true,
                  "a tag-only draft enables the mounted Save button during native composition")
        waitUntil { !store.hasUnsavedChanges }
        let tagRepository = LibraryRepository(url: store.libraryURL)
        let manuallySavedTags = try tagRepository.load()?.node(id: sheetID)?.tags
        try check(manuallySavedTags == ["review", "café"] && window.firstResponder === tagsEditor &&
                  tagsEditor.hasMarkedText() && tagsEditor.markedRange() == marked &&
                  tagsEditor.selectedRange() == selection && tagsEditor.undoManager === history,
                  "Save persists accepted tags while preserving the active field editor, composition, selection and undo manager")
        tagsEditor.insertText("かな", replacementRange: tagsEditor.markedRange())
        try check(!store.prepareForQuit() && store.prepareForQuit(saveUnsaved: true),
                  "Save and Quit accepts the completed tag composition after manual quit was declined")
        let confirmedTags = try tagRepository.load()?.node(id: sheetID)?.tags
        try check(confirmedTags == ["review", "caféかな"], "the explicit quit save includes the focused tags")
        store.setAutoSaveEnabled(true)
        try replace(tagsEditor, "auto, quit")
        try check(store.prepareForQuit(), "Auto Save on quit accepts a focused native tags draft")
        let autosavedTags = try tagRepository.load()?.node(id: sheetID)?.tags
        try check(autosavedTags == ["auto", "quit"], "the auto-save quit snapshot includes the focused native tags")
        tagsEditor = try focus(controls.tags)
        try replace(tagsEditor, "algebra, विश्लेषण")
        _ = try focus(unrelated)
        waitUntil { store.library.node(id: sheetID)?.tags == ["algebra", "विश्लेषण"] }
        try check(store.library.node(id: sheetID)?.tags == ["algebra", "विश्लेषण"],
                  "native focus loss commits trimmed Unicode tags")
        tagsEditor = try focus(controls.tags)
        let baseTags = tagsEditor.string
        guard let tagsUndo = tagsEditor.undoManager else { throw Failure(description: "Missing tags undo manager") }
        tagsUndo.removeAllActions()
        tagsEditor.setSelectedRange(NSRange(location: (baseTags as NSString).length, length: 0))
        try edit(tagsEditor, ", geometry")
        tagsUndo.undo()
        store.update(sheetID) { $0.isFavorite.toggle() }
        passive()
        try check(tagsEditor.string == baseTags && tagsUndo.canRedo,
                  "direct tags undo keeps the private draft synchronized through an unrelated model refresh")
        tagsUndo.redo()
        passive()
        try check(tagsEditor.string == baseTags + ", geometry", "direct tags redo restores the actual native draft")
        let titleBeforeUnrelated = store.library.node(id: sheetID)?.title
        let unrelatedEditor = try focus(unrelated)
        // The plain unrelated field has no heading coordinator to enable its
        // field editor's native undo support when editing begins.
        unrelatedEditor.allowsUndo = true
        waitUntil { store.library.node(id: sheetID)?.tags == ["algebra", "विश्लेषण", "geometry"] }
        print("Heading field scope fixture titleEditor=\(ObjectIdentifier(titleEditor)) tagsEditor=\(ObjectIdentifier(tagsEditor)) unrelatedEditor=\(ObjectIdentifier(unrelatedEditor))"
              + " titleManager=\(ObjectIdentifier(titleUndo)) tagsManager=\(ObjectIdentifier(tagsUndo)) unrelatedManager=\(unrelatedEditor.undoManager.map { String(describing: ObjectIdentifier($0)) } ?? "nil") allowsUndo=\(unrelatedEditor.allowsUndo)")
        guard let unrelatedUndo = unrelatedEditor.undoManager else { throw Failure(description: "Missing unrelated field undo manager") }
        try check(unrelatedEditor === tagsEditor && unrelatedEditor.allowsUndo,
                  "fixture exercises the shared native field editor with its actual undo manager")
        print("Heading field scope manager relationship unrelatedSharesTags=\(unrelatedUndo === tagsUndo) unrelatedSharesTitle=\(unrelatedUndo === titleUndo)")
        // AppKit may share the field editor while providing different managers
        // for each control. A stale heading-manager notification must remain
        // scoped even though its old editor object is now editing another field.
        let unrelatedBeforeNotifications = unrelatedEditor.string
        NotificationCenter.default.post(name: .NSUndoManagerDidUndoChange, object: tagsUndo)
        NotificationCenter.default.post(name: .NSUndoManagerDidRedoChange, object: titleUndo)
        passive()
        try check(unrelatedEditor.string == unrelatedBeforeNotifications
                  && store.library.node(id: sheetID)?.title == titleBeforeUnrelated
                  && store.library.node(id: sheetID)?.tags == ["algebra", "विश्लेषण", "geometry"],
                  "old heading undo-manager notifications cannot publish another control's shared-editor text")
        unrelatedUndo.removeAllActions()
        try replace(unrelatedEditor, "Unrelated changed")
        unrelatedUndo.undo()
        passive()
        try check(unrelatedEditor.string == "Unrelated input" && store.library.node(id: sheetID)?.title == titleBeforeUnrelated
                  && store.library.node(id: sheetID)?.tags == ["algebra", "विश्लेषण", "geometry"],
                  "undo in another control sharing the field editor never publishes into title or tags")

        tagsEditor = try focus(controls.tags)
        try replace(tagsEditor, "pending, last native edit")
        state.visible = false // Same turn: no draft-refresh turn before disappearance.
        waitUntil { store.library.node(id: sheetID)?.tags == ["pending", "last native edit"] }
        try check(store.library.node(id: sheetID)?.tags == ["pending", "last native edit"],
                  "heading disappearance commits the latest native tags without relying on a stale SwiftUI closure")
        state.visible = true
        waitUntil { fields(in: host).count == 2 }
        passive()
        controls = try mountedControls()
        try checkHeights(controls, "reinserted")
        for cycle in 1...4 {
            state.identity += 1
            passive()
            controls = try mountedControls()
            try checkHeights(controls, "component identity cycle\(cycle)")
        }
        window.makeFirstResponder(nil)
        state.readOnly = true
        waitUntil { fields(in: host).allSatisfy { !$0.isEditable && !$0.isSelectable && !$0.isEnabled } }
        controls = try mountedControls()
        try check(!controls.title.isEditable && !controls.title.isSelectable && !controls.title.isEnabled
                  && !controls.tags.isEditable && !controls.tags.isSelectable && !controls.tags.isEnabled,
                  "both actual native heading fields honor read-only state")
        try checkHeights(controls, "read-only")
        try check(store.library.node(id: sheetID)?.pageContent == originalContent,
                  "all heading input, undo, composition and reinsertions leave page text, ink and objects unchanged")
        try check(store.flush(), "native heading edits save to isolated storage")
        let reopened = NotesStore(directory: directory, preferences: preferences)
        try check(reopened.library.node(id: sheetID)?.title == ""
                  && reopened.library.node(id: sheetID)?.tags == ["pending", "last native edit"]
                  && reopened.library.node(id: sheetID)?.pageContent == originalContent,
                  "actual heading edits reopen with blank title, final tags and unchanged page payloads")
        return checks
    }

    private static func selectionAppearanceChecks() throws -> Int {
        var checks = 0
        func check(_ condition: Bool, _ message: String) throws {
            guard condition else { throw Failure(description: "Selection appearance: " + message) }
            checks += 1
        }
        let page = UnifiedMacPageView(frame: NSRect(origin: .zero, size: InkExport.paperSize))
        page.activeTool = .lasso
        let controller = MacPageSelectionController()
        controller.history.groupsByEvent = false
        controller.page = page
        let style = PageInkSelectionStyle()
        style.bind(controller)
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.boldSystemFont(ofSize: 16),
            .foregroundColor: ThemeTextAttributes.color("#202020")]
        let text = NSAttributedString(string: "Aβ😀Z", attributes: attributes)
        let rtf = ThemeTextAttributes.rtf(text)
        let box = PageTextBox(text: text.string, rtfData: rtf)
        let data = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==")!
        let image = PageImage(imageData: data)
        let equation = NoteEquation(latex: "x^2")
        let ink = InkStroke(points: [InkPoint(x: 10, y: 10), InkPoint(x: 20, y: 10)])
        let shape = PageDiagram(fill: true, text: "Input")
        let table = PageDiagram(kind: .table, rows: 1, columns: 1, cells: ["Output"])
        let arrow = PageDiagram(kind: .connector, endAttachment: PageDiagramAttachment(targetDiagramID: shape.id, side: .left))
        let untouched = PageDiagram(kind: .ellipse)
        let original = PageContent(text: text.string, rtfData: rtf, strokes: [ink], textBoxes: [box], equations: [equation],
            images: [image], diagrams: [shape, table, arrow, untouched])
        var writes = 0
        controller.onCommit = { _ in writes += 1 }
        controller.load(original)
        let selection = MacPageSelection(strokes: [ink.id], textBoxes: [box.id], equations: [equation.id], images: [image.id],
            diagrams: [shape.id, table.id, arrow.id], textRanges: [NSRange(location: 1, length: 3)])
        controller.selection = selection
        controller.onValidate = { _ in false }
        try check(!style.applySelectionColor("#1050F0") && !controller.history.canUndo && writes == 0 && controller.content == original,
                  "A rejected mixed edit retains the complete previous snapshot")
        controller.onValidate = nil
        try check(style.applySelectionColor("#1050f0") && writes == 1 && controller.selection == selection,
                  "A single palette operation changes the mixed selection")
        let colored = controller.content
        guard let bodyRTF = colored.rtfData, let boxRTF = colored.textBoxes[0].rtfData,
              let bodyText = ThemeTextAttributes.readRTF(bodyRTF, text: text.string),
              let boxText = ThemeTextAttributes.readRTF(boxRTF, text: text.string) else { throw Failure(description: "Missing colored text") }
        func hex(_ source: NSAttributedString, _ index: Int) -> String? {
            (source.attribute(.foregroundColor, at: index, effectiveRange: nil) as? NSColor).map(ThemeTextAttributes.hex)
        }
        try check(hex(bodyText, 0) == "#202020" && hex(bodyText, 1) == "#1050F0" && hex(bodyText, 4) == "#202020"
                  && hex(boxText, 0) == "#1050F0" && hex(boxText, 4) == "#1050F0", "Only the selected UTF-16 range and box change color")
        try check(colored.strokes[0].colorHex == "#1050F0" && colored.strokes[0].id == ink.id
                  && colored.equations[0].colorHex == "#1050F0" && colored.equations[0].latex == equation.latex,
                  "The ink and equation share the canonical selection color")
        try check(colored.diagrams.prefix(3).allSatisfy { $0.colorHex == "#1050F0" } && colored.diagrams[0].fill
                  && colored.diagrams[0].labelColorHex == "#1050F0" && colored.diagrams[1].labelColorHex == "#1050F0"
                  && colored.diagrams[2].endAttachment == arrow.endAttachment && colored.diagrams[3] == untouched,
                  "Selected shape, label, table, and arrow retain their geometry, fill and attachment")
        try check(colored.images[0].tintHex == "#1050F0" && colored.images[0].imageData == data && controller.canClearImageTint,
                  "Image color is a removable overlay on the original bytes")
        let externalPNG = MacPageImageCodec.clipboardRepresentation(of: colored.images[0])
        guard let bytes = externalPNG, let pixel = NSBitmapImageRep(data: bytes)?.colorAt(x: 0, y: 0)?.usingColorSpace(.sRGB) else {
            throw Failure(description: "Could not render image tint")
        }
        try check(pixel.blueComponent > pixel.redComponent + 0.1 && pixel.alphaComponent > 0.99,
                  "The exported image representation contains the selected blue tint and retains opacity")
        try check(!style.applySelectionColor("#1050F0") && writes == 1, "Selecting the same color adds no write or history entry")
        controller.history.undo()
        try check(controller.content == original && !controller.history.canUndo, "One undo restores all original bytes")
        controller.history.redo()
        try check(controller.content == colored, "Redo reproduces the complete selection style")
        try check(style.clearImageTint() && controller.content.images == original.images && controller.content.diagrams == colored.diagrams,
                  "Remove tint restores the original image without changing selected diagrams")
        controller.history.undo()
        try check(controller.content == colored && style.applySelectionTextSize(36), "Undo restores the tint and the selected text accepts a new size")
        let resized = controller.content
        guard let sizedRTF = resized.rtfData, let sized = ThemeTextAttributes.readRTF(sizedRTF, text: text.string),
              let inside = sized.attribute(.font, at: 1, effectiveRange: nil) as? NSFont,
              let outside = sized.attribute(.font, at: 0, effectiveRange: nil) as? NSFont else { throw Failure(description: "Missing sized runs") }
        try check(inside.pointSize == 36 && outside.pointSize == 16 && NSFontManager.shared.traits(of: inside).contains(.boldFontMask)
                  && hex(sized, 1) == "#1050F0" && resized.diagrams[0].labelFontSize == 36 && resized.diagrams[1].labelFontSize == 36
                  && resized.diagrams[2].labelFontSize == nil && resized.equations[0].fontSize == 36 && resized.images == colored.images,
                  "Size edits preserve rich text traits, selected color, image appearance, and unlabeled connectors")
        try check(!style.applySelectionTextSize(36) && !style.applySelectionTextSize(.infinity), "Repeated or invalid sizes leave history untouched")
        page.inkView.isInputEnabled = false
        try check(!style.applySelectionColor("#AA1155") && !style.clearImageTint() && controller.content == resized,
                  "Read-only pages reject all selection color edits")
        return checks
    }

    /// Responder-chain checks complement manual Cmd-A/menu testing; no global
    /// event injection or changes to the user's clipboard are needed here.
    private static func selectAllChecks(window: NSWindow) throws -> Int {
        var checks = 0
        func check(_ condition: @autoclosure () -> Bool, _ message: String) throws {
            guard condition() else { throw Failure(description: "Select All diagnostic failed: \(message)") }
            checks += 1
        }
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 640, height: 480))
        let scroll = NSScrollView(frame: host.bounds)
        let page = UnifiedMacPageView(frame: NSRect(origin: .zero, size: InkExport.paperSize))
        let controller = MacPageSelectionController()
        controller.page = page; page.selectionController = controller; page.selectionView.controller = controller
        page.textView.pageUndoManager = controller.history; page.inkView.pageSelectionHistory = controller.history
        controller.history.groupsByEvent = false
        scroll.documentView = page; host.addSubview(scroll); window.contentView = host
        let rich = RichTextEditor.Coordinator(RichTextEditor(text: .constant(""), rtfData: .constant(nil)))
        page.textView.delegate = rich
        let ink = InkStroke(points: [InkPoint(x: 40, y: 180), InkPoint(x: 110, y: 200)])
        let native = PortableInkConverter.drawing(from: [ink])
        let box = PageTextBox(x: 80, y: 100, text: "Movable caption")
        let equation = NoteEquation(latex: "x^2", x: 200, y: 240)
        let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==")!
        let image = PageImage(x: 30, y: 340, width: 160, height: 120, imageData: png)
        let original = PageContent(text: "Body text — नमस्ते", strokes: PortableInkConverter.strokes(from: native),
                                   pencilKitData: native.dataRepresentation(), textBoxes: [box], equations: [equation], images: [image])
        var saved = original, writes = 0
        rich.parent.onChange = { text, rtf in
            controller.content.text = text; controller.content.rtfData = rtf
        }
        controller.onRender = { content in
            if rich.lastText != content.text || rich.lastRTF != content.rtfData {
                rich.load(text: content.text, rtf: content.rtfData, into: page.textView)
            }
            page.inkView.strokes = content.strokes
            page.displayObjects(textBoxes: content.textBoxes, equations: content.equations, images: content.images,
                                editable: true, onTextBoxChange: { _,_,_ in }, onEquationEdit: nil)
            page.resizePaperToContent()
        }
        controller.onCommit = { saved = $0; writes += 1 }
        controller.load(original); controller.onRender?(original)
        var expected = original; expected.text += "!"
        try check(controller.commit(expected, action: "Earlier page edit"), "fixture retains a real earlier page undo action")
        let undoName = controller.history.undoActionName
        let selectAll = #selector(NSText.selectAll(_:))
        func sendSelectAll(from expectedFirst: NSResponder, to expectedTarget: NSResponder, context: String) throws {
            // Like the image Paste fixture below, this offscreen window need not
            // be NSApp.keyWindow in a CLI/hosted run. Start at its actual first
            // responder, assert the native chain's target, then use AppKit's own
            // responder-chain dispatch. Do not activate the app or bypass focus.
            try check(window.firstResponder === expectedFirst, "\(context) owns the fixture's actual first responder")
            var target = window.firstResponder
            while let responder = target, !responder.responds(to: selectAll) { target = responder.nextResponder }
            try check(target === expectedTarget, "\(context) resolves Select All through the expected native responder chain")
            let sender = NSMenuItem(title: "Select All", action: selectAll, keyEquivalent: "a")
            sender.keyEquivalentModifierMask = .command
            try check(window.firstResponder?.tryToPerform(selectAll, with: sender) == true,
                      "\(context) dispatches Select All through its native responder chain")
        }
        func allElementsSelected() -> Bool {
            controller.selection.strokes == Set(expected.strokes.map(\.id))
                && controller.selection.nativeStrokes == [0]
                && controller.selection.textBoxes == [box.id]
                && controller.selection.equations == [equation.id]
                && controller.selection.images == [image.id]
                && controller.selection.textRanges == [NSRange(location: 0, length: (expected.text as NSString).length)]
        }
        for tool in InkTool.allCases {
            controller.perform(.clear)
            page.activeTool = tool; page.inkView.tool = tool == .text ? .pen : tool; page.focus(tool: tool)
            let selecting = tool == .select || tool == .lasso || tool == .diagram || tool == .textBox
            let first: NSResponder = tool == .text ? page.textView : (selecting ? page.selectionView : page.inkView)
            let target: NSResponder = tool == .text || selecting ? first : page
            try sendSelectAll(from: first, to: target, context: tool.rawValue)
            try check(allElementsSelected(), "\(tool.rawValue) Select All includes body text, portable/native ink, text boxes, equations and images")
            try check(page.activeTool == tool && window.firstResponder === page.selectionView,
                      "\(tool.rawValue) keeps its chosen tool while page selection owns copy/cut/delete")
            try check(controller.content == expected && saved == expected && writes == 1
                      && controller.history.canUndo && controller.history.undoActionName == undoName,
                      "\(tool.rawValue) Select All preserves content and prior undo history")
            try check(page.textView.isEditable == (tool == .text) && page.textView.isSelectable == (tool == .text),
                      "\(tool.rawValue) preserves native text interaction and ink cursor ownership")
        }
        let payload = controller.clipboardPayload()
        try check(payload?.images == [image] && payload?.equations == [equation]
                  && payload?.textBoxes.contains(where: { $0.text == expected.text }) == true
                  && payload?.pencilKitData != nil, "Whole-page copy payload contains every selected content type")
        controller.perform(.clear)
        page.activeTool = .text
        guard let boxEditor = page.textBoxViews[box.id]?.editor else { throw Failure(description: "Missing movable text editor") }
        window.makeFirstResponder(boxEditor)
        try sendSelectAll(from: boxEditor, to: boxEditor, context: "Movable text box")
        try check(allElementsSelected(),
                  "Cmd-A from a movable native text box selects the whole page")
        page.selectionView.cancelOperation(nil)
        try check(controller.selection.isEmpty && page.activeTool == .text && window.firstResponder === page.textView,
                  "Escape clears temporary selection and restores the chosen Text tool")

        page.activeTool = .pen
        try sendSelectAll(from: page.inkView, to: page, context: "Pen before gesture")
        let point = NSPoint(x: 120, y: 220)
        guard let hover = NSEvent.mouseEvent(with: .mouseMoved, location: .zero, modifierFlags: [], timestamp: 0,
                                           windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0),
              let down = NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0,
                                          windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0) else {
            throw Failure(description: "Cannot construct page-local selection events")
        }
        _ = page.inputView(at: point, event: hover)
        try check(allElementsSelected(), "Ordinary hover keeps the temporary selection visible")
        try check(page.inputView(at: point, event: down) === page.inkView && controller.selection.isEmpty
                  && page.activeTool == .pen && writes == 1, "The next page gesture resumes Pen without modifying content")

        let unrelated = RichTextEditor.makeNativeTextView()
        unrelated.frame = NSRect(x: 0, y: 0, width: 200, height: 40); unrelated.string = "Unrelated editor"
        host.addSubview(unrelated); window.makeFirstResponder(unrelated)
        try sendSelectAll(from: unrelated, to: unrelated, context: "Unrelated text editor")
        try check(unrelated.selectedRange() == NSRange(location: 0, length: (unrelated.string as NSString).length)
                  && controller.selection.isEmpty, "Unrelated text editors retain native Select All")
        let field = NSTextField(string: "Search, title or equation source")
        field.frame = NSRect(x: 0, y: 45, width: 300, height: 30); host.addSubview(field); window.makeFirstResponder(field)
        guard let fieldEditor = window.firstResponder as? NSTextView else { throw Failure(description: "Native field editor unavailable") }
        try sendSelectAll(from: fieldEditor, to: fieldEditor, context: "Native search/title/equation field")
        try check(fieldEditor.selectedRange() == NSRange(location: 0, length: (field.stringValue as NSString).length)
                  && controller.selection.isEmpty, "Native search/title/equation fields keep Select All scoped to their input")

        var noBody = expected; noBody.text = ""; noBody.rtfData = nil
        controller.load(noBody); controller.onRender?(noBody); page.activeTool = .text; page.focus(tool: .text)
        let menuItem = NSMenuItem(title: "Select All", action: selectAll, keyEquivalent: "a")
        try check(page.textView.validateMenuItem(menuItem), "Select All stays enabled when the body is empty but page objects exist")
        controller.load(expected); controller.onRender?(expected); page.activeTool = .pen
        try sendSelectAll(from: page.inkView, to: page, context: "Pen before deletion")
        guard let deletion = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                             windowNumber: window.windowNumber, context: nil, characters: "\u{7f}",
                                             charactersIgnoringModifiers: "\u{7f}", isARepeat: false, keyCode: 51) else {
            throw Failure(description: "Cannot construct selection delete key")
        }
        controller.onValidate = { _ in false }
        page.selectionView.keyDown(with: deletion)
        try check(saved == expected && writes == 1 && allElementsSelected(), "Rejected whole-page deletion retains content and selection")
        controller.onValidate = nil
        page.selectionView.keyDown(with: deletion)
        try check(saved.text.isEmpty && saved.strokes.isEmpty && saved.textBoxes.isEmpty && saved.equations.isEmpty
                  && saved.images.isEmpty && writes == 2 && controller.history.undoActionName == "Delete Selection",
                  "Delete after tool-independent Select All commits one atomic mixed-page change")
        controller.history.undo()
        try check(saved == expected && writes == 3, "One undo restores every byte of the mixed page")
        controller.history.redo(); controller.history.undo()
        try check(saved == expected && writes == 5 && page.activeTool == .pen, "Whole-page delete redo/undo retains the selected drawing tool")
        controller.perform(.clear); page.inkView.isInputEnabled = false
        page.selectAll(nil)
        try check(controller.selection.isEmpty && saved == expected, "Disabled page input does not create an editable page selection")
        return checks
    }

    /// Uses a private pasteboard and disposable native page; never replaces the
    /// user's clipboard or touches the production library.
    private static func imageChecks(window: NSWindow) throws -> Int {
        var checks = 0
        func check(_ condition: @autoclosure () -> Bool, _ message: String) throws {
            guard condition() else { throw Failure(description: "Image diagnostic failed: \(message)") }
            checks += 1
        }
        func exportedColors(_ image: CGImage) throws -> (red: Bool, blue: Bool) {
            // Native export can carry an ICC color space that colorAt cannot
            // interpret. Convert rendered pixels into a known sRGB buffer;
            // do not infer image presence from the container or byte count.
            let width = min(1600, image.width)
            let height = max(1, Int(Double(image.height) * Double(width) / Double(image.width)))
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
                  let data = context.data?.assumingMemoryBound(to: UInt8.self) else {
                throw Failure(description: "Cannot normalize exported image pixels for verification")
            }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            var red = false, blue = false
            for offset in stride(from: 0, to: width * height * 4, by: 4) {
                red = red || (data[offset] > 204 && data[offset + 1] < 51 && data[offset + 2] < 51)
                blue = blue || (data[offset + 2] > 204 && data[offset] < 51 && data[offset + 1] < 51)
                if red && blue { break }
            }
            return (red, blue)
        }
        guard let fixtureSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let fixtureContext = CGContext(data: nil, width: 16, height: 8, bitsPerComponent: 8,
                                             bytesPerRow: 16 * 4, space: fixtureSpace,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else {
            throw Failure(description: "Cannot create image diagnostic fixture")
        }
        fixtureContext.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        fixtureContext.fill(CGRect(x: 0, y: 0, width: 16, height: 8))
        guard let fixtureImage = fixtureContext.makeImage() else {
            throw Failure(description: "Cannot render image diagnostic fixture")
        }
        let source = NSBitmapImageRep(cgImage: fixtureImage)
        guard let png = source.representation(using: .png, properties: [:]),
              let tiff = source.representation(using: .tiff, properties: [:]) else {
            throw Failure(description: "Cannot encode image diagnostic fixture")
        }
        let normalized = try MacPageImageCodec.normalize(png)
        let normalizedTIFF = try MacPageImageCodec.normalize(tiff)
        try check(MacPageImageCodec.decode(normalized)?.width == 16
                  && MacPageImageCodec.decode(normalizedTIFF)?.height == 8,
                  "PNG and TIFF normalize into bounded decodable page images")
        guard let normalizedFixture = MacPageImageCodec.decode(normalized),
              let normalizedTIFFFixture = MacPageImageCodec.decode(normalizedTIFF) else {
            throw Failure(description: "Cannot decode normalized diagnostic fixture")
        }
        let normalizedColors = try exportedColors(normalizedFixture)
        let normalizedTIFFColors = try exportedColors(normalizedTIFFFixture)
        try check(normalizedColors.red && !normalizedColors.blue && normalizedTIFFColors.red,
                  "PNG and TIFF fixtures contain opaque red pixels after normalization")
        try check((try? MacPageImageCodec.normalize(Data("not an image".utf8))) == nil,
                  "malformed external images are rejected")
        try check((try? MacPageImageCodec.normalize(Data(repeating: 0, count: PageImageLimits.maximumBytes + 1))) == nil,
                  "oversized external image bytes are rejected")

        let page = UnifiedMacPageView(frame: NSRect(origin: .zero, size: InkExport.paperSize))
        let controller = MacPageSelectionController()
        controller.history.groupsByEvent = false
        controller.page = page; page.selectionController = controller; page.selectionView.controller = controller
        page.textView.pageUndoManager = controller.history; page.inkView.pageSelectionHistory = controller.history
        page.inkView.isInputEnabled = true
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 640, height: 480))
        scroll.documentView = page; window.contentView = scroll
        let rich = RichTextEditor.Coordinator(RichTextEditor(text: .constant("Existing text"), rtfData: .constant(nil)))
        var saved = PageContent(text: "Existing text")
        var writes = 0
        controller.onRender = { value in
            rich.load(text: value.text, rtf: value.rtfData, into: page.textView)
            page.inkView.strokes = value.strokes
            page.displayObjects(textBoxes: value.textBoxes, equations: value.equations, images: value.images,
                                editable: true, onTextBoxChange: { _,_,_ in }, onEquationEdit: nil)
            page.resizePaperToContent()
        }
        controller.onCommit = { saved = $0; writes += 1 }
        controller.load(saved); controller.onRender?(saved)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setData(png, forType: .png)
        page.activeTool = .text
        page.textView.onPagePaste = { controller.pasteImage(from: board) }
        page.textView.paste(nil)
        try check(saved.images.count == 1 && saved.text == "Existing text" && writes == 1,
                  "native Text paste inserts a positioned image and preserves existing body text")
        guard let pasted = saved.images.first, let imageView = page.imageViews[pasted.id] else {
            throw Failure(description: "Pasted image did not produce a native page layer")
        }
        try check(pasted.width > 0 && pasted.height > 0 && abs(pasted.width / pasted.height - 2) < 0.001,
                  "pasted image keeps its aspect ratio")
        let afterPaste = saved
        controller.history.undo()
        try check(saved.images.isEmpty && saved.text == "Existing text", "image insertion has one reversible undo transaction")
        controller.history.redo()
        try check(saved == afterPaste, "image redo restores exact payload and geometry")
        let imageIndex = page.subviews.firstIndex(where: { $0 === page.imageViews[pasted.id] })
        let textIndex = page.subviews.firstIndex(where: { $0 === page.textView })
        let inkIndex = page.subviews.firstIndex(where: { $0 === page.inkView })
        try check(imageIndex != nil && textIndex != nil && inkIndex != nil
                  && imageIndex! < textIndex! && imageIndex! < inkIndex!,
                  "pasted image renders below native text and handwriting")
        let point = NSPoint(x: pasted.x + pasted.width / 2, y: pasted.y + pasted.height / 2)
        page.activeTool = .pen
        page.focus(tool: .pen)
        // This offscreen fixture does not take application focus from the user.
        // Inspect its actual first-responder chain instead of NSApp's key window.
        var pasteTarget: NSResponder? = window.firstResponder
        while let target = pasteTarget, !target.responds(to: #selector(NSText.paste(_:))) {
            pasteTarget = target.nextResponder
        }
        try check(window.firstResponder === page.inkView && pasteTarget === page,
                  "Pen first-responder chain exposes the shared page Paste action")
        try check(page.inputView(at: point, event: nil) === page.inkView
                  && imageView.hitTest(point) == nil && !page.textView.isEditable,
                  "image layer passes pointer input to ink without enabling native text")
        page.activeTool = .text
        page.textView.canPastePage = { true }
        try check(page.textView.validateMenuItem(NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")),
                  "native Text Paste menu remains enabled for supported page content")
        try check(page.inputView(at: point, event: nil) === page.textView && page.textView.isEditable,
                  "Text tool can type over the image on the same page")
        page.theme = .dark; controller.onRender?(controller.content)
        try check(controller.content.images == afterPaste.images && saved.images == afterPaste.images,
                  "dark appearance preserves canonical image bytes and geometry")
        page.theme = .light

        page.activeTool = .select
        let image = PageImage(x: 100, y: 200, width: 240, height: 120, imageData: normalized)
        let ink = InkStroke(points: [InkPoint(x: 120, y: 230), InkPoint(x: 290, y: 230)], colorHex: "#0000FF", width: 5)
        let mixed = PageContent(text: "Existing text", strokes: [ink], images: [image])
        controller.history.removeAllActions(); controller.load(mixed); controller.onRender?(mixed)
        controller.select(polygon: PageSelectionGeometry.rectangle(from: InkPoint(x: 90, y: 190), to: InkPoint(x: 350, y: 330)))
        try check(controller.selection.images == [image.id] && controller.selection.strokes == [ink.id],
                  "one rectangular selection includes an image and its ink annotation")
        let payload = controller.clipboardPayload()
        try check(payload?.images == [image] && payload?.strokes == [ink],
                  "mixed clipboard payload preserves image and annotation together")
        let moved = controller.translated(mixed, selection: controller.selection, dx: 45, dy: 60)
        controller.commit(moved, action: "Move Selection")
        try check(saved.images[0].x == image.x + 45 && saved.images[0].y == image.y + 60
                  && saved.strokes[0].points[0].x == ink.points[0].x + 45,
                  "image and annotation move using one shared displacement")
        controller.history.undo()
        try check(saved == mixed, "mixed image and ink movement undoes atomically")
        controller.history.redo()
        try check(saved == moved, "mixed image and ink movement redoes atomically")
        controller.selection = MacPageSelection(images: [image.id])
        let resized = controller.resizedImage(moved, id: image.id, width: 360)
        controller.commit(resized, action: "Resize Image")
        try check(saved.images[0].width == 360 && saved.images[0].height == 180 && saved.strokes == moved.strokes,
                  "image resize preserves aspect ratio and leaves annotations independently editable")
        controller.history.undo()
        try check(saved == moved, "image resize undo restores original dimensions")
        controller.perform(.delete)
        try check(saved.images.isEmpty && saved.strokes == moved.strokes, "deleting an image preserves its independent ink annotations")
        controller.history.undo()
        try check(saved == moved, "image deletion undo restores exact image payload")
        controller.selection = MacPageSelection(images: [image.id])
        controller.perform(.duplicate)
        try check(saved.images.count == 2 && saved.images[0].id != saved.images[1].id
                  && saved.images[0].imageData == saved.images[1].imageData,
                  "image duplication allocates an independent object and preserves bytes")

        board.clearContents(); board.setData(tiff, forType: .tiff)
        let countBeforeTIFF = controller.content.images.count
        try check(controller.pasteImage(from: board) && saved.images.count == countBeforeTIFF + 1,
                  "native TIFF clipboard input inserts a normalized image")
        controller.history.removeAllActions()
        let beforeDenied = controller.content, writesBeforeDenied = writes
        controller.onValidate = { _ in false }
        try check(controller.pasteImage(from: board) && controller.content == beforeDenied
                  && writes == writesBeforeDenied && !controller.history.canUndo,
                  "store-rejected image paste leaves page, persistence and undo unchanged")
        controller.onValidate = nil

        let retryBase = controller.content
        var retryChange = retryBase
        retryChange.images[0].x += 1
        controller.commit(retryChange, action: "Move Image")
        let retryUndoName = controller.history.undoActionName, writesBeforeUndoDenial = writes
        controller.onValidate = { _ in false }
        controller.history.undo()
        try check(controller.content == retryChange && saved == retryChange && writes == writesBeforeUndoDenial
                  && controller.history.canUndo && controller.history.undoActionName == retryUndoName,
                  "rejected undo retains its original content, action name and retryable history")
        controller.onValidate = nil
        controller.history.undo()
        try check(controller.content == retryBase && saved == retryBase,
                  "undo can be retried after the store accepts changes again")
        let retryRedoName = controller.history.redoActionName, writesBeforeRedoDenial = writes
        controller.onValidate = { _ in false }
        controller.history.redo()
        try check(controller.content == retryBase && saved == retryBase && writes == writesBeforeRedoDenial
                  && controller.history.canRedo && controller.history.redoActionName == retryRedoName,
                  "rejected redo retains its original content, action name and retryable history")
        controller.onValidate = nil
        controller.history.redo()
        try check(controller.content == retryChange && saved == retryChange,
                  "redo can be retried after the store accepts changes again")

        controller.history.removeAllActions()
        let groupBase = controller.content
        var groupFirst = groupBase
        groupFirst.images[0].x += 1
        var groupLast = groupFirst
        groupLast.images[0].x += 1
        controller.history.beginUndoGrouping()
        controller.commit(groupFirst, action: "Grouped Image Changes")
        controller.commit(groupLast, action: "Grouped Image Changes")
        controller.history.endUndoGrouping()
        let groupName = controller.history.undoActionName
        controller.onValidate = { $0 != groupBase }
        controller.history.undo()
        try check(controller.content == groupLast && saved == groupLast && controller.history.canUndo
                  && controller.history.undoActionName == groupName,
                  "partial grouped undo failure restores the complete pre-undo page and retryable group")
        controller.onValidate = nil
        controller.history.undo()
        try check(controller.content == groupBase && saved == groupBase,
                  "repaired multi-change undo group retries to its original page")
        controller.history.redo()
        try check(controller.content == groupLast && saved == groupLast,
                  "repaired multi-change group redoes all image changes")
        controller.onValidate = { $0 != groupFirst }
        controller.history.undo()
        try check(controller.content == groupLast && saved == groupLast && controller.history.canUndo,
                  "rejection of the first intermediate undo snapshot cannot apply later callbacks")
        controller.onValidate = nil
        controller.history.undo()
        try check(controller.content == groupBase && saved == groupBase,
                  "grouped undo retries after an intermediate snapshot becomes valid")
        controller.onValidate = { $0 != groupFirst }
        controller.history.redo()
        try check(controller.content == groupBase && saved == groupBase && controller.history.canRedo,
                  "rejection of the first intermediate redo snapshot leaves the group unchanged")
        controller.onValidate = nil
        controller.history.redo()
        try check(controller.content == groupLast && saved == groupLast,
                  "grouped redo retries after an intermediate snapshot becomes valid")

        guard let exportedPNG = UnifiedPageExport.png(text: "", rtfData: nil, strokes: [ink], paper: .blank, images: [image]),
              let exportedSource = CGImageSourceCreateWithData(exportedPNG as CFData, nil),
              let exportedImage = CGImageSourceCreateImageAtIndex(exportedSource, 0, nil) else {
            throw Failure(description: "Cannot export annotated image as PNG")
        }
        try exportedPNG.write(to: URL(fileURLWithPath: "/private/tmp/inotes-images-export.png"), options: .atomic)
        let pngColors = try exportedColors(exportedImage)
        try check(pngColors.red, "combined PNG export contains the actual image pixels")
        try check(pngColors.blue, "combined PNG export contains ink annotations over the image")
        let exportedPDF = UnifiedPageExport.pdf(text: "", rtfData: nil, strokes: [ink], paper: .blank, images: [image])
        guard let pdfDocument = PDFDocument(data: exportedPDF), let pdfPage = pdfDocument.page(at: 0),
              let pdfRaster = pdfPage.thumbnail(of: NSSize(width: 400, height: 550), for: .mediaBox).tiffRepresentation,
              let pdfSource = CGImageSourceCreateWithData(pdfRaster as CFData, nil),
              let pdfImage = CGImageSourceCreateImageAtIndex(pdfSource, 0, nil) else {
            throw Failure(description: "Cannot rasterize annotated image PDF")
        }
        let pdfColors = try exportedColors(pdfImage)
        try check(pdfColors.red, "combined PDF export contains the actual image pixels")
        try check(pdfColors.blue, "combined PDF export contains ink annotations over the image")
        return checks
    }

}
#endif
