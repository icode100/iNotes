# iNotes

**iNotes 2.0.1** adds font selection and Markdown with syntax-colored code
and offline LaTeX in both page text and text boxes. Each workbook opens in
its own window and keeps a browsable
history of saved changes. Open **Version History** to preview an earlier save
and recover a page or workbook as a copy. On Mac, choose **New Window** from
the Dock menu to open another workbook.

[Download the Apple silicon Mac installer](https://github.com/icode100/iNotes/releases/latest) ·
[2.0.1 release notes](docs/releases/2.0.1.md) ·
[2.0.0 release notes](docs/releases/2.0.0.md) ·
[1.6.1 build 2039 installer](https://github.com/icode100/iNotes/releases/download/v1.6.1/iNotes-1.6.1-build2039-arm64.dmg) ·
[1.6.1 release notes](https://github.com/icode100/iNotes/releases/tag/v1.6.1)

On Mac, choose **iNotes → Check for Updates…** to see what's new when
a build is available. The update window includes a short summary and a
link to the full release notes. Automatic installs on quit can skip this window.

Build 2037 added page and chapter reordering.
Drag a numbered page button to either side of another page in the same chapter
or topic, or drag a row in **Browse pages**. To reorder chapters, drag a chapter
name above or below another chapter in the workbook sidebar. With Auto Save
off, press **⌘S** to keep the new order.

Build 2036 added **Copy** and **Paste** beside Undo and Redo in the Mac drawing
toolbar and the customizable floating toolbar.

Build 2035 added individual locks for images, shapes, tables and arrows on
Mac. Hover over an object and click the padlock beside **+** to keep it in
place. Hover again to unlock it or add a connected object.

Build 2034 added unsaved dots when Auto Save is off. Each edited page and
its containing folders show a dot until the edits finish saving.

Build 2033 introduced reusable page templates. Choose
**Paper and appearance → Page template → Save page as template…** to save the current page.
The template includes its text, handwriting, images, diagrams, tables, equations,
attachments and paper guides. Choose its name under **Create a new page** to get
an independent copy. Choose **Workbook page template…** to use it for every new
page in that workbook, including pages in nested topics. Other workbooks keep
their own defaults. Saved templates travel with a library backup.

Auto Save is on by default. It waits for a pause in editing and spaces saves
further apart for larger libraries. Turn it off in **Notebook defaults** or the
Mac **File** menu to save manually. Use the toolbar's **Save** button or **⌘S**
to start a background save immediately.

**iNotes 1.5.1, build 2032** keeps five recent copies during a burst of
same-day backups. Daily and weekly recovery points use the device's backup
time, and unusually future-dated files are kept for review.

Build 2030 keeps the end of a handwritten stroke when you lift the pen on Mac.
On pages with lots of ink, the app redraws less of the page as you write and
saves your notes in the background.

Version 1.5.1 also lets you choose the buttons on the floating toolbar,
including shape fill and arrow style on Mac. Choose a palette color
before typing, highlight words to recolor them, or pick from 13 text sizes.
Select several page objects to change their colors together in one undo step.
[1.5.1 release notes](https://github.com/icode100/iNotes/releases/tag/v1.5.1)

**iNotes 1.5.0, build 2027** added grouped page buttons for long topics,
zoom step buttons, horizontal scrolling with hover navigation, and themed
workbook PDF covers, chapter dividers and topic headings.
[1.5.0 release notes](docs/releases/1.5.0.md)

**iNotes 1.4.2, build 2024**, introduced hover and pinned modes for the page
bar in a regular window, Full Page and macOS full screen. On iPad, tap the
bottom handle to reveal the bar. [1.4.2 release notes](docs/releases/1.4.2.md)

**iNotes 1.4.0, build 2022**, introduced numbered page navigation, topic
PDFs, workbook ZIP exports and a movable circular toolbar. It also added
connected diagram objects, resizable table cells, handwriting recoloring and
personal pen and paper defaults. [1.4.0 release notes](docs/releases/1.4.0.md)

**iNotes 1.3.0, build 2021** introduced Mac shapes, attached arrow connectors and
editable table cells. Published and independently verified on 6 November 2026.
Exact-source hosted Native checks, iPad compilation, signed release checks and
independent public-download verification passed. See the
[release notes](docs/releases/1.3.0.md) and [validation record](docs/TESTING.md).

Choose **Shapes and tables** in the toolbar and drag on the
page. Each placement returns to **Select**, ready to move or resize the object;
click blank paper to deselect. Pasted images also enter Select immediately.
Drag an arrow endpoint to reconnect it, or double-click a label/cell to edit its text.
The icon palette offers five
basic shapes, straight/elbow connectors, arrowheads, tinted fills and table
dimensions, with names on hover. Choose another icon or press **S** to arm the
next placement; **⌘⌥S** works while typing.
Diagram pages are read-only on iPad. The published 1.3.0 app writes archives
with diagrams in format 4 and also opens earlier formats.

The **v1.2 update (1.2.2, build 2020)** adds paper, ink, title and zoom changes:
scenery-matched paper, Vintage Black, Pitch Black/White, five pastel papers,
sixteen ink presets and a native custom color picker. New pages open blank
immediately; type in the underlined title at the top to name them, or leave it
empty. In v1.2, Mac pages opened fitted to the visible width. Command-Plus/Minus
zoom manually and View → Fit Page Width restores fitting.

The preceding Mac release was **1.2.2, build 2020**, published on 5 November 2026.
Exact-source Native checks passed on both branch and main, including iPad
compilation; signed release run 18 and independent downloaded-public-asset
verification also passed. See the [release notes](docs/releases/1.2.2.md) and
[validation record](docs/TESTING.md) for evidence and remaining limits.

The user passed the initial isolated 1.2.0 Mac QA app and authorized publication.
The unpublished [1.2.0](docs/releases/1.2.0.md) and
[1.2.1](docs/releases/1.2.1.md) attempts stopped during verification; their tags
and builds 2018/2019 remain preserved. The released version owns its Mac heading
controls and waits for native completion callbacks in diagnostics, retaining the
original geometry limits. This does not claim a runtime pane-policy fix or a new
manual QA pass.

Version 1.1.0 (v1.1), build 2017, introduced Arctic, Open Skyscape,
Ruby Hills, and Nature scenery, replaced Forest, and added Extra Broad nibs.
Coast and Alpine remain available. Extra Broad uses 1.5 mm for Pen, 1.3 mm for
Pencil and Straight Line, and 2 mm for Brush/Marker.

Its earlier results remain in the [v1.1 release notes](docs/releases/1.1.0.md)
and [validation history](docs/TESTING.md).

The existing fixes keep active pages numbered consecutively after
deletion, restoration, moves, and drag reordering. They also make **⌘A** select
the whole page from every tool.

A small, native, open-source notebook for Apple silicon Macs, with a shared iPad app target. Built with SwiftUI, AppKit/UIKit, and PencilKit, with Sparkle for signed Mac updates and SwiftMath for offline equations. No Electron, cloud SDK, account, or telemetry.

## Fonts, Markdown and math

Choose **Text**. Use the family menu next to the text sizing controls to
style a selection or set the font for new typing. **Popular** and **All
Fonts** use the families installed on your device.

Open **Preview Markdown** in the text toolbar or the floating **More page
tools** menu. **Syntax** provides examples. The preview shows page text
followed by its text boxes. The editor preserves your source. Complete an equation to see it typeset
in the text. In Text mode on Mac, double-click it or click the pencil that
appears on hover. Edit the LaTeX and choose the checkmark to apply the
change in one undo step. Cancel leaves it unchanged. With Auto Save turned
off, use **Save** to write your page as usual.

````markdown
# Study notes
* A **bold** claim with an *italic* aside
* Inline math \(e^{i\pi} + 1 = 0\)

$$\int_0^1 x^2 \,dx = \frac{1}{3}$$

```python
def square(x):
    return x * x
```
````

- Return continues bullets, numbered lists and tasks. Return on an empty
  item ends the list. Quotes, links, headings, strikethrough, pipe tables,
  horizontal rules and inline code are supported.
- Inline and fenced code use Menlo by default, with the system monospaced
  font as a fallback. Fenced blocks have rounded corners. The fence marks
  hide automatically. Position the caret between the marks to edit them.
- Code fences support language hints including Swift, Python, JavaScript,
  TypeScript, Java, C/C++, Rust, Go, SQL and shell. Brackets and quotes pair
  inside fences. Highlighting is lexical. No code executes.
- Inline `$...$` and display `\[...\]` also work. Rendering uses SwiftMath
  offline. Unsupported LaTeX, unusually complex content and unknown syntax
  may appear as source. Image links show their labels without downloading.
- Mac page PDF and PNG exports render the markup, which can change line
  breaks relative to handwriting. Text and RTF exports retain the source.
  Previewing and changing themes create no extra saved copies.

## Editing in iNotes

- **Float the toolbar.** Open **Appearance → Full-screen toolbar** and choose **Floating · always visible** or **Floating · show on hover**. Enter **Full Page** (⇧⌘F on Mac) or use the Mac window’s full-screen button. Drag the bubble to park it, then click it to open a circle of tools. In hover mode, move over the small **⋯** handle to reveal the bubble. Tap the handle on iPad. Click the center again to close the tools. The **More page tools** menu includes attachments and workspace controls.
- **Connect objects on Mac.** Hover over a shape, table, image, positioned text box, equation, or arrow and click the small **+**. Choose a shape or table to place it nearby with an attached arrow. Drag it below its parent and the arrow switches from the side edges to the parent’s bottom and the child’s top. On an existing arrow, **+** continues from its destination or connects its free end to the new object. Undo reverses the insertion in one step.
- **Lock an object on Mac.** Hover over an image, shape, table, or arrow and click the padlock beside **+**. You can then select and edit the objects around it while it stays in place. Hover again to unlock it or use **+** to add a connected object. A locked image keeps its size and tint. A locked arrow keeps its path until you unlock it. Lock and unlock both support Undo.
- **Edit an arrow on Mac.** Select one connector and click **Arrow**. Choose a straight or elbow route, arrowheads at the end or both ends, or no heads. Change the head style (open or filled), line pattern, width, and color, then click **Apply**. Drag either endpoint to the edge of a shape, table, image, positioned text box, or equation to reconnect it. Dragging an endpoint pins it to the chosen edge. For an arrow created in an earlier build, choose **Attachment sides → Automatic → Apply** to have its ends follow the layout.
- **Resize table cells on Mac.** Use **Select**, click a table, and drag an internal divider to give one row or column more room. The neighboring row or column shares the same space, and the outside edges stay put. Double-click a cell to edit its text.
- **Choose floating buttons.** Open **More page tools → Customize floating toolbar…** or **Appearance → Full-screen toolbar → Customize floating toolbar…**. Check the buttons you use, including **Shape fill and arrow style** on Mac and **Text size**. Click **Restore defaults** to return to the original layout.
- **Write in color.** Choose **Text**, pick a swatch such as **Yellow**, and type in the page body or a text box. Highlight existing words to recolor them. **Text size** offers 13 sizes from 10 to 72 pt and keeps bold and italic styling.
- **Recolor a selection.** Select or lasso the content, then click a swatch or choose **Selection color → Custom color → Apply**. On Mac this includes handwriting, typed text, diagram outlines and labels, tables, connectors, equations and images. Image tints keep the original PNG and can be removed with **Remove image tint**. Choose **Handwriting only** to recolor just the strokes in a mixed selection. Undo restores the previous colors together.
- **Set your defaults.** Open **Notebook defaults…** from **Appearance**. Set a preset or custom nib width and an optional starting color per drawing tool, including Shapes and arrows on Mac. Choose the paper, template, and template line for newly created pages. These preferences apply across workbooks on this device.

### Page navigation

Move the pointer to the bottom edge of the notebook to reveal the page numbers,
page browser and **+** button. Click the pin on the bar to keep it in view, or
choose **Appearance → Page navigation → Pin to bottom**. Choose **Show on
hover** to return to the edge handle. The same setting applies in a regular
window, in Full Page and in macOS full screen. With touch, tap the handle.
The handle sits just above the horizontal scrollbar when the
page is wider than the Mac editor. Drag the scrollbar to pan the page, or
move up to the handle to reveal navigation. In build 2029, the open bar
extends to the window edge even after the overlay scrollbar fades.
Long topics show a group of numbered buttons around the current page. Use the
chevrons to move through the topic by group, or **Browse and organize pages**
to jump directly to a page. The group adjusts as you resize the window. When
only the current number fits, clicking it opens the page browser.

### Per-page zoom

Pages start at **100%**. In the bottom page bar, drag the slider or type
a percentage from **25% to 400%** and press Return. Choose **Fit Page** to see
the entire page or **Fit Width** to fill the available width. In a narrow window, click the percentage to open
the controls. Fitting adapts as the viewport changes.

Click **−** or **+** beside the slider to zoom one
step. From 100%, **+** takes you to 120% and **−** takes you back to 100%.
The same buttons are available in Notebook defaults.

iNotes remembers the zoom you choose for each page on this device, including
after reopening the app. Open **Appearance → Notebook defaults… → Default
zoom** and choose **Percentage** to type a starting value for pages without a saved zoom.

### Export a workbook as one PDF

On Mac, right-click a workbook in the sidebar and choose **Export workbook as
single PDF…**, then choose where to save it. The PDF opens with the workbook
title, followed by a numbered divider for each chapter. Each topic and subtopic
gets a heading above its first note. PDF bookmarks follow the notebook hierarchy.
Choose **Export workbook as PDF bundle (ZIP)…** to save the separate folder PDFs.

In build 2027, the PDF cover, chapter dividers and topic headings use the
paper and text colors selected in iNotes when you export.

### Full Page window controls

When using Full Page in a regular Mac window, the red, yellow, and green
window buttons stay available. Open the floating toolbar and click its
inward-pointing arrows to return to the regular workspace. This also exits
macOS full screen when the window is in a full-screen Space.

## What works

- Numbered page dots at the bottom of the notebook switch pages. The adjacent **+** adds a blank page. **Browse pages** opens a searchable page list for finding and organizing notes. The drawing toolbar includes **Undo** and **Redo**.
- On Mac, open a folder’s context menu or the page’s **More page actions** menu to export a topic or chapter as one PDF. Each notebook page occupies one PDF page, even when it extends below the screen. Bookmarks follow nested topics. Choose **PDF bundle (ZIP)** for a workbook or topic to keep folders and subtopics as directories with separate PDFs. Choose the filename and destination in the save dialog.
- Workbooks → chapters → nested topics → pages, with distinct sidebar icons, renaming, moving, duplication, and recoverable Trash. Create workbooks using **New workbook** in the sidebar.
- Page numbers appear with creation dates in the page browser and header. Active pages are numbered consecutively within each chapter or topic and renumber after reordering, moving, deletion, and restoration. New pages open immediately with an empty underlined title. The breadcrumb identifies the containing chapter or topic.
- Text and handwriting share one scrollable, zoomable page. Select Text, pen, straight line, pencil, marker, highlighter, or eraser without hiding either text or ink. Native rich text includes headings, formatting, lists, links, spell checking, and undo/redo.
- **Text** routes every pointer, including a pen tablet or Apple Pencil, to the text caret and text selection. Choose a drawing tool for handwriting. Typing in Text mode keeps ordinary letters as text.
- **Text Box** lets you click or tap a spot on the page and type there. Choose **Select** and select one box. Drag inside to move it, or drag either side or any corner horizontally to change its width. Text wraps and the height adjusts automatically. Choose **Text** to edit it.
- **Select** draws a rectangular selection; **Lasso** follows a freehand outline. Select typed text, pen strokes, positioned text boxes, equations, images and diagrams together, then move, copy, cut, paste, duplicate, delete, or undo the selection. Moving or pasting selected typed text creates a positioned rich-text box on the same paper.
- On Mac, select an existing shape or table and choose **Fill → Filled** to tint it with its outline color, or **No fill** to clear it. You can change several shapes together. **Fill new shapes** in the Shapes palette sets the default for the next shape.
- **⌘A / Select All** from the page editor selects body text, ink, text boxes, equations, images and diagrams together with any tool selected. Search, title, and equation-source fields retain their own native Select All behavior.
- On Mac, paste a copied image or image file with **⌘V** into the open page, then write or draw over it with Text or the ink tools. Use **Select** to move an image, or drag its lower-right selection handle to resize it proportionally. Images and annotations can be selected and moved together; resizing an image alone leaves annotations independent. Images save with the page and appear in combined PDF/PNG exports. PNG, TIFF, JPEG, HEIC, GIF (first frame), and BMP clipboard images are accepted within the 10 MiB, 16-megapixel, and 8192-pixel-per-side limits. Image pasting is currently Mac-only.
- Editable LaTeX equations with a native live preview, fractions, roots, powers, Greek symbols, sums, integrals, and matrices. Equations share the page with text and handwriting and adapt to light/dark paper. Rendering uses the pinned, open-source SwiftMath 1.7.3 library entirely on the device.
- Straight-line pen tool for table borders, with near-horizontal/vertical snapping and Shift axis constraints on Mac.
- Mac pen and pencil cursors show a nib dot sized for the selected width and page zoom. The highlighter uses a slanted chisel-tip cursor.
- Fine is the factory starting width for each writing tool. The Extra Fine, Fine, Medium, Broad and Extra Broad nibs measure 0.3/0.45/0.7/1/1.5 mm for Pen, 0.3/0.45/0.7/1/1.3 mm for Pencil and Straight Line, and 0.5/0.7/1/1.5/2 mm for Brush (Marker). Highlighter has its own choices. Nib, paper, line, template, and theme menus show the selected choice, including custom saved nib widths.
- Pressure-aware pen-tablet input on Mac, including stylus proximity and hardware eraser events. Read-only HID presence detection excludes touchpads; the input indicator confirms actual pen activity. No global input capture or tablet SDK is required.
- In build 2030, Mac drawing tools keep the last movement as you lift the pen. Pages with lots of handwriting redraw faster under the pen, and automatic saves run in the background.
- Apple Pencil and native PencilKit tools on iPad, with palm rejection and actual Pencil touch detection. Basic ink paths and instrument styles transfer between Mac and iPad; native PencilKit data is retained. Grid, ruled, dotted, and blank paper save with each page.
- Ruled paper aligns typed baselines with its guides, including wrapped paragraphs, headings, and moved text boxes. The native layout follows whole ruled rows while preserving saved rich-text formatting and colors.
- Light, dark, and system appearance for the shared page, readable ink colors, and prominent grids, rules, and dots. Switching appearance preserves original note colors. The single-pencil app icon includes native light and dark appearances.
- Classic plus Coast, Alpine, Arctic, Open Skyscape, Ruby Hills, and Nature workspace scenery, with paired light/dark photographs. A saved Forest preference now shows Nature. The matching page-color choice follows scenery and appearance; explicit vintage, pitch and pastel papers stay fixed. Scenery never changes saved note content.
- Search across titles, text, positioned text boxes, equation source, diagram labels, table cells and tags; favorite pages; embedded file attachments.
- Automatic local saves, a previous-version backup, explicit damaged-library recovery, and external-change checks that prevent overwriting another app instance's changes.
- Portable `.inotes` import/export. Import creates a separate copy; it never replaces existing notebooks.
- Mac text/RTF export includes canonical typed text, positioned text, LaTeX source, diagram labels and table cells. Combined-page PDF/PNG export preserves rendered text, ink, text boxes, equations, images and diagrams together. Files export on iPad.
- Independent automatic iCloud Drive and Google Drive folder backups, including delayed checkpoints after saved edits and retries after failed writes. Quit waits for local saves. Pending history work can resume on the next launch. Connect both folders to keep Google Drive backups running when the iCloud folder is unavailable. No CloudKit database, cloud SDK, or OAuth secret is needed.
- ARM64 `.app` and drag-to-Applications `.dmg` packaging, with verification scripts.
- Native Mac update checks, verified Ed25519 downloads, and installation on quit. Release tags publish a signed feed through GitHub Releases after the signing secret is configured; see [release setup](docs/UPDATES.md).

## Tool shortcuts

These keys switch tools when the page has drawing/selection focus. While editing
text, use **⌘⌥** with the listed key; keep **Shift** for Pencil and Straight Line.
The modified shortcuts also work with an iPad hardware keyboard. Letters typed
in notes, titles, search, or the equation editor remain text.

| Tool | Page key |
| --- | --- |
| Select | V |
| Lasso | L |
| Pen | P |
| Pencil | Shift+P |
| Brush / Marker | B |
| Highlighter | H |
| Eraser | E |
| Text | T |
| Text Box | Shift-T |
| Straight Line | Shift+L |
| Shapes and tables (Mac) | S |

## Run on Mac

Requires an Apple silicon Mac and macOS 14+. Building the installer requires full Xcode 26+ for its adaptive light/dark icon. The application itself has no developer-tool requirement.

```sh
./scripts/test.sh
./scripts/build-macos.sh
./scripts/verify-macos.sh
open dist/iNotes.app
```

In v2, each workbook remembers its last open page. Choose **Clear last-page
cache** in the workspace toolbar to return to **Choose a chapter or topic**.
Selecting a page again sets a new starting point for the workbook.

The previous v1.6.1 build 2039 added last-page restoration and click-to-place text boxes.
[Native run 91](https://github.com/icode100/iNotes/actions/runs/48497742961) · [Signed release run 37](https://github.com/icode100/iNotes/actions/runs/48499678851)

The original v1.6.1 tag identifies the [build 2037 installer](https://github.com/icode100/iNotes/releases/download/v1.6.1/iNotes-1.6.1-arm64.dmg).
[Native run 84, attempt 3](https://github.com/icode100/iNotes/actions/runs/48091636872/attempts/3) ·
[Signed release run 35](https://github.com/icode100/iNotes/actions/runs/48246042322)

Build 2035 introduced object locks.
[Build 2035 installer](https://github.com/icode100/iNotes/releases/download/v1.6.0/iNotes-1.6.0-build2035-arm64.dmg) ·
[Rebuild source](https://github.com/icode100/iNotes/commit/61e5009726f63c6f98308bd2258edd9beab47c46) ·
[Native run 80](https://github.com/icode100/iNotes/actions/runs/47658776890) ·
[Signed release run 33](https://github.com/icode100/iNotes/actions/runs/47660365051)

Build 2034 added unsaved indicators.
[Build 2034 installer](https://github.com/icode100/iNotes/releases/download/v1.6.0/iNotes-1.6.0-build2034-arm64.dmg) ·
[Rebuild source](https://github.com/icode100/iNotes/commit/a4f0cc121688140ff82e6f4fcd27ff139391741e) ·
[Native run 78](https://github.com/icode100/iNotes/actions/runs/47636827031) ·
[Signed release run 32](https://github.com/icode100/iNotes/actions/runs/47639228053)

The original 1.6.0 release is available as [build 2033](https://github.com/icode100/iNotes/releases/download/v1.6.0/iNotes-1.6.0-arm64.dmg).
[Release source](https://github.com/icode100/iNotes/commit/9f8073cf336b38df9f56453566450cb0bd37b926) ·
[Native checks](https://github.com/icode100/iNotes/actions/runs/47621422475) ·
[Signed release build](https://github.com/icode100/iNotes/actions/runs/47624359106)

Earlier 1.5.1 installers are available for [build 2032](https://github.com/icode100/iNotes/releases/download/v1.5.1/iNotes-1.5.1-build2032-arm64.dmg),
[build 2031](https://github.com/icode100/iNotes/releases/download/v1.5.1/iNotes-1.5.1-build2031-arm64.dmg),
[build 2030](https://github.com/icode100/iNotes/releases/download/v1.5.1/iNotes-1.5.1-build2030-arm64.dmg),
[build 2029](https://github.com/icode100/iNotes/releases/download/v1.5.1/iNotes-1.5.1-build2029-arm64.dmg) and
[build 2028](https://github.com/icode100/iNotes/releases/download/v1.5.1/iNotes-1.5.1-arm64.dmg).
Earlier 1.5.0 installers are available for [build 2027](https://github.com/icode100/iNotes/releases/download/v1.5.0/iNotes-1.5.0-build2027-arm64.dmg),
[build 2026](https://github.com/icode100/iNotes/releases/download/v1.5.0/iNotes-1.5.0-build2026-arm64.dmg) and
[build 2025](https://github.com/icode100/iNotes/releases/download/v1.5.0/iNotes-1.5.0-arm64.dmg).
Unpublished versions 1.2.0/build 2018, 1.2.1/build 2019 and 1.4.1/build 2023 stay reserved.
Downloaded public builds use ad hoc signing without Apple notarization, so macOS
may report that Apple could not verify iNotes is free of malware.

If you trust the download from the [official releases](https://github.com/icode100/iNotes/releases), follow Apple's [per-app first-open procedure](https://support.apple.com/en-us/102445):

1. Open the DMG, drag **iNotes** into **Applications**, and open that installed copy.
2. If macOS blocks it, dismiss the warning and open **System Settings → Privacy & Security**. Find the iNotes warning under Security and click **Open Anyway**.
3. Confirm **Open** when prompted and authenticate if requested. This creates an exception for this app.

The updater's Ed25519 signatures verify release authenticity and integrity; they do not provide Apple Developer ID signing, notarization, or an Apple malware assessment. See [build instructions](docs/BUILD.md) for notarized distribution setup.

## iPad

Open `iNotes.xcodeproj` in full Xcode, select the **iNotes-iPad** scheme, set your development team, and build for an iPad simulator or physical iPad running iPadOS 17+. The target compiles for the iPad simulator and is included as source; no signed iPad installer is distributed here. Physical-device and Apple Pencil validation are still required before an iPad release.

## Workbook history and automatic folder backups

Open **Version History** to preview an earlier save and recover a page or
workbook as a copy. From **Workbooks**, choose **Recover Workbook** to browse
versions of workbooks you removed from your library.

Connected folders keep their own workbook histories under **iNotes Workbook
History**. Enable iCloud Drive or sign into Google Drive for desktop, then
open **Automatic backups**, choose the provider, and select **Connect
folder…**. On iPad, choose the provider’s location in Files. Connect both
folders separately if you use both providers.

| Workbook recovery points | Retention |
| --- | --- |
| Recent | Up to 20 saved changes |
| Daily | Last available revision for each of the previous 10 completed UTC days |
| Monthly | Last available revision for each of the previous 12 completed UTC months |

**500 MiB is the shared storage target across this library’s workbooks at each
destination.** The two newest verified revisions per workbook are protected.
With the remaining space, iNotes prioritizes monthly, daily, and then additional
recent recovery points. It counts data reused by versions of a workbook once.
Protected revisions or unavailable files can leave history above the target.

iNotes schedules automatic history checkpoints two minutes after saved changes
and skips unchanged workbooks. Use **Save Version Now** for device history
or **Back up now** for a connected folder to record the latest local save.
Use **File → Export Library Backup…** for a portable `.inotes` copy you can
import on another device. [Version history design and verification](docs/V2.md)

Backups made by earlier versions stay in the original `iNotes Backups` folder.
Choose **Automatic backups → [destination] → Review older backups…** to inspect
eligible older archives at the top level of that folder, select unwanted copies,
and confirm deletion. The two newest valid copies in the review are protected,
and a portable backup of the latest local save is verified before cleanup.
Large folders are reviewed in bounded batches. The cloud provider may upload
deletions to other devices.

A successful folder write confirms a local/provider write; it does not confirm a completed cloud upload. The app does not use CloudKit or automatically merge edits from multiple devices. A connected folder can also be on a local or external drive. Google documents [Finder access and offline behavior](https://support.google.com/drive/answer/13401938?hl=en).

## Data and recovery

### Independent workbook storage from 2.0.0 build 2045

Build 2045 removes the shared 64 MiB limit. Open **Automatic backups →
About storage & backups** for saved sizes by workbook, available disk space
and device history usage. The dashboard counts current objects once per
workbook. Prior generations, preserved originals and version history can
use additional disk space. Auto Save still waits for a 650 ms pause. Recurring
saves are spaced four to ten seconds apart. **⌘S** bypasses this wait.

Each workbook has a directory inside `Library.workbooks`. A small
`Library.index.json` selects a complete save across workbooks and templates.
The previous index and its referenced objects are retained for recovery.
Keep the entire data directory together. Copying the index alone does not
back up your pages. **File → Export Library Backup…** produces a portable
archive. **Automatic backups → Export workbook archive…** saves one workbook.
Each portable JSON file has a 512 MiB limit. Older readers still enforce
their own smaller limits.

Save and quit older copies before updating. Migration needs extra free space,
verifies the new copy and preserves the original JSON files.
Only newer builds read changes from the index. Avoid using an older app
to edit the same data folder. The new reader stops if the preserved
primary changes. Earlier workbook versions are protected from automatic
cleanup. New checkpoints use the existing 500 MiB target per destination.
Protected versions may exceed that target. The new history records require
build 2045 or later. The app still loads the library into memory and checks
individual stored objects against a 512 MiB safety limit.

The optional QA app has separate notes, settings and history. Edits in QA stay
in that copy.

### Published build 2044 and earlier

The local library is `~/Library/Application Support/iNotes/Library.json`; the previous saved version is `Library.previous.json`. Use **File → Show Library in Finder**. A malformed primary library is kept intact and saves pause. If a valid previous version exists, **Backups → Recover previous local version…** preserves the damaged file before restoring it. Always keep independent exported backups.

**Auto Save** is on by default. In 1.6 it waits for a 650 ms pause in editing.
Frequent saves are spaced at least four seconds apart, with longer intervals
for larger libraries. For example, a 16 MiB library gets about 16 seconds
between automatic saves. The toolbar **Save** button and **⌘S** save pending
edits immediately in the background. Repeated Save actions on a clean library
leave the archive and its recovery copy untouched.

Turn off **Auto Save** in **Notebook defaults** or the Mac **File** menu to
choose when to save. Unsaved edits then stay in memory when you switch apps.
Starting in build 2034, a dot marks each unsaved page in page navigation and
its containing topic, chapter and workbook in the sidebar. The dot clears
when those changes finish saving.
On Mac, quitting with unsaved changes offers a choice to save, discard or
cancel. On iPad, tap **Save** before closing the app to keep your work.

On filesystems that support cloning, iNotes preserves the previous version by
sharing the original file’s data blocks. For small changes to larger archives,
it also reuses unchanged blocks in the new primary file. It verifies the
completed archive before making it current. If the managed backup folder exceeds
2,048 entries, choose another folder or export a backup while organizing it.

iNotes 1.6.0 builds 2035 and 2036 read library formats 1 through 8. The first image or
diagram lock promotes the library to format 8. Reopening the saved library
requires build 2035 or later, even after you unlock all objects. Builds 2033
and 2034 read formats 1 through 7. A saved template requires at least format
7, including after its removal.

iNotes 1.5.1 reads library formats 1 through 6. New libraries start in format 2, which supports positioned text and equations. Images require format 3 and basic diagrams require format 4. Custom table dimensions, arrowheads and attachment options require format 5. Coloring equations, tinting images, styling diagram labels, or storing deliberately near-white text uses format 6. Opening these libraries requires iNotes 1.5.1 or later, even after you remove those styles. The iPad app opens pages containing images or diagrams read-only.

The attachment picker accepts files up to 10 MiB. Through build 2044 the entire archive was limited to 64 MiB, including its attachments. Text and attachments are stored locally in readable form and rely on macOS or iPadOS for device storage protection.

## Scope and compatibility

iNotes is an independent notebook inspired by OneNote's organization, not a complete implementation of Microsoft OneNote or its file format. `.one`/`.onepkg` import, Microsoft sync, live collaboration, OCR/handwriting recognition, audio/video recording, and automatic conflict merging are not implemented. Mac ink and PencilKit share basic paths; advanced PencilKit tools can render differently on Mac. The equation editor supports common LaTeX math syntax rather than full TeX documents, document packages, or arbitrary macros; unsupported expressions report an error. Source is limited to 16,384 characters, 64 nested groups, and 256 commands per equation.

Validated results and outstanding hardware/cloud checks are recorded in [testing](docs/TESTING.md). Physical pen pressure, palm rejection, every supported macOS version, physical iPad behavior, and actual iCloud/Google upload completion must be verified on the corresponding devices/services. Native ARM64 packaging does not itself establish M1–M5 hardware coverage.

## Project layout

`Sources/NotesCore` contains the platform-independent model, archive format, and persistence. `Sources/NotesApp` contains the shared UI and native editors. `Tests/NotesCoreTests` contains unit and integration tests; on Command Line Tools installations without XCTest, the same methods run through the standalone assertion runner. `--smoke-test` additionally runs store, persistence, and backup checks in temporary libraries. Add `--editor-test` in a graphical Mac session for native rich-text, drawing, equation rendering, and PencilKit interchange checks.

Contributions are welcome. Run the test and packaging scripts before proposing changes. See [MIT license](LICENSE).
