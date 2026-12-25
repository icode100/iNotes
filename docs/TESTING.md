# Validation

## iNotes 2.0.1 build 2047, 25 December 2026

### Hosted candidate and local checks

The user requested publication after the build and tests passed.
[Native run 107](https://github.com/icode100/iNotes/actions/runs/51791085823)
passed on `45dd07176d66e0af7e405105949f9c46227c280e`. The Mac runner used
macOS 26.7.3, Xcode 26.6, Swift 6.3.3 and the macOS and iPhone Simulator
26.5 SDKs. It passed 206 core tests, 1,563 editor checks including 551
diagram checks, 32 equation, 11 shortcut, 12 ruled-text, 2,455 workspace,
33 PDF/ZIP and 271 font and Markdown checks. Five Rust retention tests
passed on each of macOS, Windows and Linux. The iPad simulator target
compiled. The opt-in iPad touch diagnostics were not run.

The development artifact matched GitHub's digest. The 39,048,656-byte
candidate DMG had SHA-256
`34698027157180517881a4eb39a48bb53c425d9fb16f0abbe314c46d1ff89e66`.
On macOS 27.3, the checksum and disk image passed verification. The
read-only mount verified the 54,218,271-byte app's ARM64 architecture,
ad hoc signature, version, build and update configuration. The mounted
binary passed 551 diagram checks including resize gestures, 271 font
and Markdown checks, both large-workbook paste and restore cases,
persistence, history and 33 PDF/ZIP checks. The test installer and its
ZIP were removed after verification.

### Signed release and public update

[Native run 108 on main](https://github.com/icode100/iNotes/actions/runs/51794162328)
and [signed release run 45](https://github.com/icode100/iNotes/actions/runs/51794179118)
passed on the same commit as run 107. Both passed 206 core tests, 1,563
editor checks including 551 diagram checks, 2,455 workspace, 33 PDF/ZIP
and 271 font and Markdown checks. Run 108 also built the iPad simulator
target. Run 45 verified the mounted installer, passed all six update
signature checks and published the installer, checksum and signed feed
on the [existing release](https://github.com/icode100/iNotes/releases/tag/v2.0.1).

Independent checks confirmed that the original annotated tag still
points to the build 2046 source and the earlier installer and checksum
retain their asset IDs and digests. The latest and versioned feeds
returned identical bytes with SHA-256
`425b78dc518efc576923aca782e3550b64a1f8a6cd045b813b79e80193d2a41f`.
The build number, version, full notes link and embedded
[resize summary](releases/2.0.1-build2047.txt) matched the release files.

The 39,048,577-byte public installer was streamed into memory. Its
SHA-256 matched GitHub and the published checksum file at
`db378551dc0d6efcaa963a4d741c25834fe80c8b98a130d5f1dfca6a96244006`.
Both the feed and installer passed Ed25519 verification against the
committed public key. Local mounted checks used the development candidate.
The public installer was neither saved nor mounted locally. The Mac app
uses ad hoc code signing and Sparkle update signatures. Testing did not
include Apple notarization, an in-place update, physical stylus or iPad
input, or manual user QA.

## Text Box Resize QA 1, 25 December 2026

The local Mac used macOS 27.3 (26C62) and Command Line Tools. The
standalone runner passed all 206 core tests, including the resize bounds
and archive round-trip. The isolated app uses its own library and the
Swift retention planner and omits Sparkle.

The first native drag checks passed. A subsequent Markdown test found
that the final equation on ruled paper extended to y=287 in a box with
height 285 after narrowing from 600 to 160 points. The height calculation
now includes the last line fragment for typeset math. The unchanged
containment check then passed on dotted and ruled paper.

The optimized QA app (50,585,256 bytes) passed 13 font, 38 typing and
220 Markdown presentation checks. It passed 1,565 editor checks including
551 diagram checks, 32 equation, 11 shortcut, 12 ruled-text, 2,455 workspace
and 33 PDF/ZIP checks. Both large-workbook paste and recovery cases passed.
The executable SHA-256 was
`e19f5b514a03fb3d51b23ed6b1ebe68dd4c5c8f89af9d93a929b04386144ca63`.

The Mac tests used synthetic mouse events, native text layout and a
disposable store. They exercised both sides and all corners, moving after
resizing, changed line counts, attached arrows, Quick Add hit testing,
unchanged RTF, final mouse-up coordinates, Escape, rejected edits, undo,
redo and reopening. For manual QA, try a long text box in Select and
Lasso, then narrow and widen it and drag its center. The automated runs
do not establish physical input or a manual QA result.

A separate offscreen AppKit harness linked the debug build's object
files. At 25%, 50%, 100%, 125%, 200% and 400% zoom, it sent 90 drag
samples per resize to a selected box containing inline code. The sample
reflowed from three lines to two. Each gesture committed only on release.
Undo and switching to Pen during another drag both restored the original
frame and contents. The harness used synthetic text and events.

## iNotes 2.0.1 build 2046, 19 December 2026

### Hosted candidates and local installer checks

[Native run 104](https://github.com/icode100/iNotes/actions/runs/50458889502)
passed on `4f217ccea366824bd5671ef431952ecf336912e6` after the changes to
Menlo, code fences and in-place math. The next commit added build-specific
update notes to the packaging and signature checks.
[Native run 105](https://github.com/icode100/iNotes/actions/runs/50459507039)
passed on `b07f0943c3e7647d0feddee2e190d5a494fa1e44`. The Mac runner used
macOS 26.7.3, Swift 6.3.3, Xcode 26.6 and the 26.5 macOS and iPhone
Simulator SDKs. It passed 204 core tests, 1,517 editor, 32 equation,
11 shortcut, 12 ruled-text, 2,455 workspace and 33 PDF/ZIP checks. Mounted
checks passed 13 font, 38 Markdown typing and 214 presentation checks.
The iPad simulator app compiled. Five Rust retention tests passed on each
of macOS, Windows and Linux.
In run 105, six unchanged saves added zero logical bytes to both the
library and its history. Forty strokes added 24,822 live bytes and
323,572 history bytes, with 20 versions retained.

The development DMG from run 105 was 39,028,543 bytes with SHA-256
`dc3e8e50ab14c2291655a0aea2de3d121f406a3ae8cb7e80194e58e5070e40e5`.
On macOS 27.3, the checksum and image passed verification. The read-only
mount contained a 54,171,423-byte ARM64 app. Its ad hoc signature, version,
build, public update key and feed configuration passed inspection. The
mounted app passed the 265 font and Markdown checks, both large-workbook
paste and recovery cases, persistence, history and 33 PDF/ZIP checks.

### Signed build and public verification

[Native run 106 on main](https://github.com/icode100/iNotes/actions/runs/50461431647)
and [signed release run 44](https://github.com/icode100/iNotes/actions/runs/50461448876)
passed on the same commit as run 105. Both passed 204 core tests, 1,517
editor, 32 equation, 2,455 workspace, 33 PDF/ZIP and 265 font and Markdown
checks. Run 106 also compiled the iPad simulator app. Run 44 passed all
six update signature checks, including rejection of a changed summary.
It published the [installer](https://github.com/icode100/iNotes/releases/download/v2.0.1/iNotes-2.0.1-arm64.dmg),
checksum and signed feed. The annotated tag `v2.0.1` points to the tested
commit. The original `v2.0.0` tag and all 13 previous asset names, IDs
and digests matched the pre-release record.

Independent downloads matched GitHub's digests and the checksum file. The
versioned and latest appcasts were byte-identical. Both the feed and DMG
passed Ed25519 verification. The summary, version, build number and full
release link matched the release files. A disposable macOS client reporting
2.0.0 build 2045 used Sparkle 2.10.1's information-only check against the
public latest URL. Sparkle validated the signature and selected build 2046.
Passing that item to the standard user driver with a simulated manual check
displayed all four changes. The client had automatic checks, installation,
downloads and profiling disabled.

On macOS 27.3 the 39,028,843-byte public DMG passed image verification
and mounted read-only. The 54,171,423-byte ARM64 app passed strict ad hoc
signature, version, build and updater checks. The public binary passed all
265 font and Markdown checks, both large-library paste and restore cases
(including a 75,504,121-byte workbook), autosave, reopen, backup rotation,
duplicate suppression, offline retry and all 33 PDF/ZIP checks. Testing used
temporary notes. No physical iPad, stylus, IME, live cloud upload or in-place
upgrade of an active library was tested. The app is ad hoc signed and has
no Apple notarization.

| Public artifact | SHA-256 |
| --- | --- |
| DMG | `e38ae8da487b169bf1cbd71c77cd8a189f8734e2235f28b345570e7c8170b22f` |
| App executable | `1e30468f9bb066735a2af6b2a43634077016776d5f9e2cbd2e7f8a2a0c8eb4a9` |
| Signed appcast | `15907cc5d08a40a5994a43afbf405b9cebaa36a810f9a918fed7e583857bf245` |

## iNotes 2.0.1 Markdown QA, 19 December 2026

The local Mac used macOS 27.3 (26C62), the 27.3 SDK and Swift 6.4.4
Command Line Tools. The standalone runner passed 204 core tests, including
the Markdown parser and typing cases. Markdown QA 1 uses its own identity,
Swift retention and disposable notes. It omits Sparkle.

The first font rejection fixture opened an empty undo group, which by
itself made `canUndo` true in a separate Foundation probe. The fixture now
calls the rejected command without opening a group and checks both note
equality and an unchanged empty history. The debug app passed 13 font
and 38 typing checks. The final debug rendering suite passed 38 checks,
including preservation of source RTF, typed code colors, table alignment,
unsupported symbols, a mounted preview, searchable body and text box labels,
and a raster comparison between a formula PDF and a blank page. This
replaced a thumbnail check that could outlive its PDF document.

An earlier debug build passed 1,519 editor, 32 equation, 11 shortcut, 12
ruled-text, 2,455 workspace and 33 PDF/ZIP checks, as well as the scheduled
save, history and restore cases. These are automated results. They do not
establish physical keyboard, stylus or iPad behavior or visual QA by the user.

The optimized QA 1 native run passed 13 font, 38 typing,
38 presentation, 1,519 editor, 2,455 workspace and 33 PDF/ZIP checks and both
large-workbook fixtures. The first hosted candidate passed Native run 103
on `2a35c5606810bba3c81c9350cbe449e31ead20ac`. That build predates the
follow-up feedback on code blocks and in-place math.

QA 2 added rounded code blocks and hidden fence marks. Its first dark
raster assertion compared the sampled color against numeric sRGB inputs.
A reference swatch rendered on the same display reproduced the HDR color
conversion. The final check compares both through the same drawing path and
still checks the transparent corner and the filled top and blank rows.
QA 3 has a separate bundle identity and library. Its additional fixtures
type the last dollar sign after a C++ block, check the formula at its text
location, test hover and double-click, reject invalid or stale drafts, and
confirm source, undo and redo in the body and boxes on dotted and ruled paper.

The optimized QA 3 app (50,538,754 bytes) passed 13 font, 38 typing
and 214 presentation checks. Its executable SHA-256 was
`98798f4d93d638400815b2f1e32c7a724b58d0cdd74a658278b5a5666ccb469a`.
Both large-workbook paste and recovery cases passed. The run also passed
1,519 editor, 32 equation, 11 shortcut, 12 ruled-text, 2,455 workspace and
33 PDF/ZIP checks, plus persistence and history. The standalone suite
passed all 204 tests again after the fence and C++ changes.

A separate local Sparkle 2.10.1 exercise used an ad hoc signed disposable
Mac app, temporary signing identity and two ZIP filenames corresponding
to the normal and numbered rebuild paths. The initial unsigned fixture
was rejected by the packaging tool. The signed fixture embedded the four
changes and full notes link. Both paths passed six signature checks,
including rejection of altered notes, plus five malformed summary checks.
A separate offline test passed the four changes to Sparkle's standard
user driver in a temporary host with a simulated update state. Its native
update pane displayed the complete summary. These tests used no production
signing key or in-place installation. Markdown QA apps omit Sparkle.

Manually check a new note in each editor with a mixed-size font selection,
a fenced code block, repeated Return in a list, inline math and a display
fraction. Check Preview on light and dark paper, close it, undo a font change
and reopen the note. Compare the Markdown source with the searchable text
and math in its PDF. Check wrapped lines against any handwriting.

## iNotes 2.0.0 build 2045, 19 December 2026

### Hosted candidate

The first attempt at [Native run 101](https://github.com/icode100/iNotes/actions/runs/50350760328)
passed the portable history tests on Windows and Linux. GitHub cancelled the
Mac job after 15 minutes without assigning a runner. [Attempt 2](https://github.com/icode100/iNotes/actions/runs/50350760328/attempts/2)
passed on `c72d39fe1fc20adf0c60816834abd8bd2700b8e1`. The Mac runner
used macOS 26.7.3, Swift 6.3.3, Xcode 26.6 and the macOS and iPhone Simulator
26.5 SDKs. It tested Rust-linked history, passed 191 core tests, 1,517 editor
checks (including 505 diagram checks), 32 equation, 2,455 workspace and 33
PDF/ZIP checks, tested the mounted installer and compiled the iPad simulator
app. Six unchanged saves added zero bytes. Forty one-point strokes and
checkpoints added 24,826 live bytes and 323,572 history bytes, with 20
same-day versions retained.

On macOS 27.3 the downloaded development artifact matched GitHub's SHA-256.
The DMG digest was `c4b099c69100338117d40feb684fd8ffb5535b3549460acad014c98d832c3d7f`.
The read-only mount verified version 2.0.0, build 2045, ARM64, the ad hoc
signature and Sparkle configuration. The 53,427,551-byte app passed both
large-workbook paste, undo, redo, save, reopen, export and restore cases,
along with persistence, workbook history and all 33 PDF/ZIP checks.
The release workflow builds its own installer from this same source.

### Signed release and public downloads

[Native run 102 on main](https://github.com/icode100/iNotes/actions/runs/50434479430)
and [signed release run 43](https://github.com/icode100/iNotes/actions/runs/50434507864)
both passed on the same commit. Each passed 191 core tests, 1,517 Mac
editor, 32 equation, 2,455 workspace and 33 PDF/ZIP checks, plus both
mounted storage cases. Native run 102 also compiled the iPad simulator app.
Run 43 passed all five update signature checks, published the
[build 2045 installer](https://github.com/icode100/iNotes/releases/download/v2.0.0/iNotes-2.0.0-build2045-arm64.dmg),
checksum and signed feed, then verified both public feed URLs.

Independent downloads matched GitHub’s digests and the SHA-256 checksum.
The latest and versioned feeds returned identical bytes and the feed and
DMG passed Ed25519 verification against the committed public key. The
original annotated tag still identifies `d5f41d113c8eaf5baf98930d81c5c8abc0cd59a1`.
All five earlier installers and checksums retained their asset IDs and digests.

On macOS 27.3 the 38,755,871-byte public disk image passed image verification
and mounted read-only. The 53,427,551-byte app passed strict ad hoc signature,
ARM64, updater configuration and version checks. Both large-workbook cases
passed. The first history test timed out at “Workbook history task completes”
during a session that included system sleep from 08:42 to 08:58 IST.
This does not establish the cause. With idle sleep prevented, two consecutive
fresh runs of the unchanged public binary passed both storage cases, history
rotation, restore, independent destinations, offline retry, persistence and
all 33 PDF/ZIP checks with the original five-second history deadline.
No real cloud upload, physical stylus test, Apple notarization or in-place
installation on a user's active library was performed.

| Public artifact | SHA-256 |
| --- | --- |
| DMG | `89cdcc3cabee29cc9abe725306196afcd97671acb4a75dbd5864bc2cb31f395e` |
| App executable | `4a6db4bec360d3bc1bef4d24383456d426a1819dc2683c21536bde700520c451` |
| Signed appcast | `e69dfcbf9112eb43adaf51657417a108f40015e5ae082281dbbc9fa8d4b999e7` |

## Build 2045 local release checks, 18 December 2026

The user requested direct publication of 2.0.0 build 2045 after rigorous
testing. On macOS 27.3 (26C62), the revised Swift history writer passed
191 standalone tests including original schema 1 recovery under pressure,
schema 2 retention, and rejection without leaving partial object sets.
The 40-stroke storage fixture retained 20 versions and added 24,820 bytes
live and 323,566 bytes in history. Six unchanged saves added zero bytes.

The rebuilt isolated Mac QA app was 49,834,307 bytes. The executable
SHA-256 was `057c2242b640e1756551b627275dfcaac2d3cd608cb1ff4bcc36d790a36649e0`.
Its optimized reader reopened the isolated data, recovered the earlier
generation, round-tripped the portable archive and restored the copied
pre-upgrade versions in memory.

One full run stopped waiting for the floating toolbar before Exit Full Page.
The Mac entered idle sleep during that session. A causal link was not
established. Keeping the Mac awake, the unchanged executable passed all 382
focused floating-toolbar checks, then the full suite with 1,519 editor,
32 equation, 2,455 workspace and 33 PDF/ZIP checks. The local toolchain
uses Swift retention and the QA bundle has no active updater.

In a separate temporary stress test, 42 distinct synthetic PNGs produced a
74,446,574-byte workbook. Twenty ink saves in a second workbook left every
file in the first unchanged. After another 20 ink saves in the first
workbook, all 42 images retained their file identities, sizes and modification
times. Reopen, previous-generation recovery and both history restores passed.
The first test comparison had used the page timestamp from before the update.
The corrected test compared the complete saved page including its committed
timestamp. The synchronous edit and save took 2.26 ms at p95 in the second
workbook and 25.17 ms in the image workbook.

The private pasteboard test passed with both six references to a shared
8 MiB attachment and nine distinct 8 MiB attachments. Each run pasted a
PNG, undid and redid the paste, added ink, saved, reopened, exported and
restored a checkpoint. The second case used 75,504,124 live bytes and
100,667,340 portable bytes. One local run measured 1.770 and 0.450 ms
for the two synthetic paste calls and 17.184 and 25.027 ms for each ink
edit with a synchronous save. These samples exclude display latency.

In `--pen-history-benchmark` the 95th percentile pen lift handler took
0.060 ms idle and 0.051 ms with four background revisions (80 samples per
condition, 800 drag events each). The ink-heavy reorder test measured
0.014 ms and 0.013 ms at p95 for page and chapter moves. These are synthetic
AppKit measurements. They establish no physical stylus result.

`scripts/benchmark-workbook-history.swift` passed four fresh-process
restores, process termination before publication, retry without an object
rewrite and recovery of three older versions with the newest object missing.
In 20 sparse edits, the full-archive comparison wrote 446,504,960 process
bytes and retained 446,461,063 bytes. Workbook history wrote 35,590,144
and retained 48,449,933 bytes. The 46-edit attachment-heavy timeline
wrote 1,314,349,056 and 646,299,648 process bytes respectively, retaining
520,108,134 and 508,053,395 bytes. These figures depend on the workload
and exclude cloud uploads and physical SSD write amplification.

## iNotes 2.0.0 Storage QA 1, 18 December 2026

This unpublished Mac build uses the isolated `io.inotes.qa.workbook-storage1`
identity, a private Application Support directory, independent history and
the Swift retention planner. It uses the same marketing version as build 2044.
The ad hoc signed ARM64 bundle contained 49,832,915 logical file bytes,
including twelve theme assets and Latin Modern. The executable SHA-256 was
`43a2b873e1bcd4122c26d21a964b792c968b503488e93f90648fc44b1283b0e0`.
Bundle signature verification passed. No updater or document handler was installed.

On macOS 27.3 (26C62), Swift 6.4.4 in Swift 5 mode, `bash scripts/test.sh`
passed 190 standalone tests. Sandboxed runs had 30 file coordination
failures in temporary folders. The successful run used normal macOS file
coordination. Migration fixtures cover template coverage, Trash, independent
workbook writes, interruption, recovery, missing objects and external edits.
An early debug build refused a retry after a displaced index returned with
a changed ctime. The repository now rechecks identity and every byte before
accepting that repaired index. Other changes still block the save.

The optimized app passed `--smoke-test --storage-test` using a private
pasteboard and a disposable workbook. It pasted a PNG, undid and redid the
paste, added handwriting, saved, reopened, exported 67,112,538 JSON bytes
and restored from history. Six identical 8 MiB attachments contributed
one shared payload to the 8,394,029-byte live workbook. This synthetic
fixture deliberately uses repeated data. Distinct images occupy distinct files.

The storage growth test uses fifty references to an 8 MiB attachment, enough
to exceed the portable JSON safety bound. Live save, previous recovery,
history and reopen all worked. Six unchanged saves grew neither store.
After 40 separate one-point strokes and checkpoints, the two live generations
and indexes grew by 24,822 bytes, and local history grew by 324,182 bytes
with 20 same-day recovery points. The file identities of both original
attachment objects were preserved. These are changes in logical retained
bytes, excluding filesystem allocation, device writes and provider traffic.

The optimized QA app passed `--smoke-test --editor-test`, including 1,519
editor checks (505 diagram), 32 equation, 2,455 workspace and 33 PDF/ZIP
checks. Scheduled saves, stale-writer protection, history restore, offline
destination isolation and retry also passed.

A separate seeded QA copy passed migration, reopen, canonical portable
comparison and reconstruction of its copied local versions. Refreshing it
from a more recent saved snapshot used the workbook writer and retained
the earlier QA generation for recovery. No test edits targeted the installed
library. No provider upload, physical stylus, iPad simulator, Rust-linked Mac
build, public release or manual user approval is established by these checks.
The machine has Command Line Tools without the simulator SDK or Rust compiler.


## iNotes 2.0.0 build 2044, 14 December 2026

Editable tables, shapes, arrows, and equations now use adaptive colors on
light and dark paper. The Mac fixture switches a synthetic page between Pitch
White and Pitch Black and checks table borders, both dividers, cell text,
shape fill, and arrowheads without changing the saved objects. The initial
hosted run stopped at the arrowhead sample. The corrected diagnostic samples
inside the arrowhead and passed 505 diagram checks in a local one-pixel-per-point
render on macOS 27.2.1.

Source `80aa266135805d82b55bfa775ebe727843eb65ac` passed 179 core tests and
1,517 Mac editor checks, including 505 diagram checks. A separate suite passed
32 equation checks. The hosted runner used macOS 26.7.3, Xcode 26.6, and macOS and iPhone
Simulator SDK 26.5. The iPad simulator target compiled. This establishes
simulator compilation; rendering was verified on Mac. [Native checks](https://github.com/icode100/iNotes/actions/runs/49219642867)

Signed release run 42 uploaded build 2044 and the signed feed. GitHub marked
the job failed when the versioned feed did not return the expected bytes
within 120 seconds. Independent downloads returned matching latest and
versioned feeds and passed the installer checksum and both Ed25519 signatures.
A read-only mount on macOS 27.2.1 confirmed version 2.0.0, build 2044, strict
code-signature verification, and an ARM64 executable. The original tag still
resolves to `d5f41d113c8eaf5baf98930d81c5c8abc0cd59a1`. [Signed release run](https://github.com/icode100/iNotes/actions/runs/49222154531)

| Public artifact | SHA-256 |
| --- | --- |
| DMG | `1c61d2af88cd790f711e2112ecfb7c84eda2e448f710fbeef0a011222775de7e` |
| App executable | `a552a9698c052c8f58c4d11035d1bbd7be4cde9c8a8df8b30b15426cb0a468bd` |
| Signed appcast | `68408c75ec7b240e5cb66cb928723a9a66c315bd6fda215af5bf02a157c0e077` |

## iNotes 2.0.0 — 12 December 2026

### Light-blue icon rebuild — build 2041

The user approved the thinner light-blue pencil with a more defined shoulder
and a rounded tip after reviewing the native light and dark previews at 256,
32, and 16 pixels. The earlier draft's Native run 95 was cancelled. The exact
refinement source `c9a58fbe4bc30fe4ba4053773230342bf7a44d11` passed
[Native run 96](https://github.com/icode100/iNotes/actions/runs/48953884606),
including Mac packaging, mounted Mac checks, and iPad simulator compilation.

[Signed release run 39](https://github.com/icode100/iNotes/actions/runs/48955236913)
published the separate build 2041 installer and signed feed. The workflow
then timed out after 120 seconds reading back the versioned feed and was
marked failed. Independent downloads passed checksum and Ed25519 verification.
The standard latest and versioned feeds returned the same signed bytes and
offered build 2041. The original v2.0.0 tag still points to build 2040's source
and its installer checksum is unchanged.

The mounted build passed ARM64, signing, and disposable workbook backup
checks on macOS 27.2.1. The adaptive asset catalog contained both Aqua and
Dark Aqua icon stacks. The ICNS light fallback matched the approved local
preview's blue silhouette and pencil color at 1024 and 32 pixels. The DMG
contains 38,728,349 bytes and the app contains 53,317,711 regular-file bytes.

| Public artifact | SHA-256 |
| --- | --- |
| DMG | `39c12bc0514f88297b95e20f450553b4beb7beecf11c7b343f0a9b8b9aea44bd` |
| App executable | `47aad37c25374fd4b3f5f2f5f3d0cde01097757f675e5e4a6e305ce0642a05d2` |
| Signed appcast | `357358a54b2dcc7b418444eb44b5b7a1cc75ed6c33b73512c65a83bf8f187c5f` |

The mounted-app log is
`.build/inotes-v2-qa/public-v2-blue.d3onjo/mounted-verification.log`.

### Hosted and public build 2040

[Native run 93](https://github.com/icode100/iNotes/actions/runs/48946618566)
passed on `d5f41d113c8eaf5baf98930d81c5c8abc0cd59a1`, including the packaged Mac
checks, iPad simulator compilation, and Rust retention tests on Mac, Linux,
and Windows. The annotated `v2.0.0` tag identifies that source.
[Signed release run 38](https://github.com/icode100/iNotes/actions/runs/48947770674)
passed and published the Mac DMG, checksum, and Sparkle feed.

Independent public downloads passed SHA-256 and Ed25519 verification. The
latest and versioned feeds were byte-identical and offered 2.0.0/build 2040.
The public DMG mounted read-only on macOS 27.2.1. The mounted app passed strict
signing and ARM64 checks, contained both native icon appearances and the Rust
planner, and passed the disposable persistence and workbook-history checks.
The DMG contains 38,895,420 bytes. The app contains 53,536,037 regular-file bytes.

| Public artifact | SHA-256 |
| --- | --- |
| DMG | `a15108c2c0e4844f82d0efd8fdf294409b1e55d9583b67488625232b168f2468` |
| App executable | `ae710ff87ad44f7ef5854cb5b326739689feb597d457672e0e4657e21c5de608` |
| Signed appcast | `88370330c639968734459b0a6a86ba8dc219578a6eaeb25aeb5c8cd6e08695c0` |

The mounted-app log is
`.build/inotes-v2-qa/public-v2.aJHCu7/mounted-verification.log`.

### Upgrade rehearsal from 1.6.1 build 2039

The released 2039 writer source created a disposable format-8 library with
two workbooks, eight nodes and one saved page template. A test executable
using the v2 production `NotesStore` opened that library in place. It retained
the Auto Save preference and resolved the existing ordinary backup-folder
bookmark. The first scheduled checkpoint made two workbook revisions each
on device and in the simulated connected folder. All four restored
byte-for-byte. The primary, previous local recovery file, and all three v1
backups kept their original hashes, inodes and modification times. Importing
an older v1 backup added independent copies.

The rehearsal injected a 260 ms interval to exercise startup scheduling. A
security-scoped bookmark failed across the two ad hoc test signatures. If
macOS denies an existing scoped bookmark after an update, reconnecting the
folder grants fresh access. The rehearsal used disposable data and local
folders. Its log is
`.build/inotes-v2-qa/production-upgrade-rehearsal.DMyP8F/upgrade.log`.

## iNotes v2 workbook preview — 12 December 2026

The isolated ARM64 preview uses its own bundle identifier and disposable
library under `.build/inotes-v2-qa/notes-3`. The updater feed is disconnected.
Mac deployment-target 14 and Mac Catalyst source checks passed. The latter
compiled the shared app and NotesCore with UIKit and PencilKit against the
local Mac SDK. The iPad simulator build and adaptive icon compilation need
full Xcode.

The standalone core run completed **172 tests with zero failures** on
macOS 27.2.1. New cases covered isolated workbook histories, page/workbook
recovery copies, interrupted publication and retry, missing/corrupt objects,
out-of-order object arrival, two-version protection, and the shared quota.
The Rust-linked filesystem fixture and five Rust unit tests passed on Mac.
The preview’s native two-window fixture passed for independent editors,
sidebar scope, search, favorites, Trash, and workbook-specific last-page
restoration and clearing. The fixture measured the final sidebar’s four
11-point gutters and sampled the visible corner and card colors in both light
and dark appearances.

QA 3 passed **1,470 native editor checks**, **2,455 workspace checks**, the
scheduled-save and provider-ordering suite, the mounted workbook history
and recovery checks, and **33 PDF/ZIP checks**. Earlier runs exposed a stale
retry status in the folder fixture and a Full Page exit that needed to
finish before the fixture injected a new fullscreen transition. The final
fixture observes the native completion within the existing deadline.

### Preview bundle and smoothing

The ad hoc QA app is **2.0.0 / build 3** with identifier
`io.inotes.qa.v2.workbook3`. It contains **49,630,563 regular-file bytes**,
including the linked Rust planner and the validated multi-resolution ICNS.
The executable SHA-256 is
`18b5f567a00cc0dd27e1c11ed711a01acd7ab8dd8bd53e5ea8db1ce59264a438`.
The Icon Composer source has separate default and dark gradients. Standard
installer verification uses `assetutil` to require both Aqua and Dark Aqua
renditions after full Xcode compilation.

The Mac Smoothing preference runs from 0 to 10. Native gesture fixtures check
raw samples at 0, the approved correction at 4, stronger correction at 10,
bounds enforcement, and per-gesture stability. Pressure and endpoints are
compared, and changing the control leaves prior strokes intact.

QA 3’s synthetic pen benchmark issued 800 drag samples and 80 lifts
per phase through the native AppKit handlers. A concurrent worker published
four workbook versions, including a 6 MiB attachment replacement. Drag p95 was
0.001 ms in both phases. Pen-lift median/p95 was 0.081/0.091 ms while idle and
0.085/0.104 ms with history active. The benchmark excludes physical tablet
delivery, compositor response and the time a new stroke takes to appear on
the display.

### Explicit black ink in v2 source

The drawing palette has a Black swatch. Chosen pure black stays black on
dark paper in handwriting, straight lines, and explicit diagram and equation
colors. Saved pure-black drawing colors display as black when reopened.
Graphite and automatic text foregrounds retain their theme behavior. The
archive format is unchanged.

All 173 core tests passed. Mac and Catalyst source checks succeeded. An
AppKit PNG rendering probe measured a red channel of 0.0 for black ink
and 0.9433 for adaptive Graphite on dark paper. Physical iPad input remains
unverified. These checks cover the source follow-up to QA 4. The packaged
QA 4 executable retains its recorded checksum.

### Graphite icon preview

QA 4 has the same app code as QA 3, with the graphite pencil artwork and a
separate bundle identity and test library. The rebuilt bundle passed the
native light/dark sidebar and workbook-window check, workbook-history
integration, and all 33 PDF/ZIP checks. The signed ARM64 app contains
**50,124,392 regular-file bytes**. Its executable SHA-256 is
`9e742a9f71b6f89e461c22054de023574c4eb4aaaeae3d610f3080d151d84efe`.
The ICNS in the bundle matches the newly generated fallback. Native
`iconutil` and ImageIO read back all ten fallback representations
from 16 to 1,024 pixels. The checked-in foreground matches the native
generator output. Distinct light and dark source colors and both rendered
design previews were checked. The exact-source adaptive asset compilation
and `assetutil` checks require the full-Xcode build.

### Floating panes, Straight Line and yellow pencil icon preview

The isolated ARM64 app is **2.0.0 / build 5** with bundle identifier
`io.inotes.qa.v2.workbook5` and disposable notes under
`.build/inotes-v2-qa/notes-5`. Its ad hoc signature passed strict verification.
The app contains **50,882,461 regular-file bytes**. Its executable SHA-256 is
`6f8004562511b209e604c7d8e706a4a9fa61db4a6fb9da2d10931fdf48fd4217`.
This build also includes the explicit black-ink fix. QA 4 retains its
previously recorded executable checksum.

Native AppKit checks in light and dark workbook windows confirmed that the
sidebar, heading, tools and pinned page bar overlay one continuous canvas.
The paper starts clear of the controls and scrolls underneath them. Ink receives
hits in the left, top and bottom gaps, and the Add Page control retains its
own hit target. A separate native SwiftUI fixture checked the AppKit Dock
action beside an existing workbook and again with all windows closed. The
signed QA 5 bundle passed the focused Dock and workbook-window checks.

On macOS 27.2.1, the standalone suite passed all **173 core tests**. The QA 5
bundle passed **1,474 native editor checks**, **2,455 workspace checks** and
**33 PDF/ZIP checks**, along with scheduled save, workbook history and recovery.

New Straight Line strokes use the selected nib width for preview and storage.
An AppKit rendering probe produced pixel-identical previews and saved lines
at pressure 0.10 and 0.95 for horizontal, vertical and diagonal gestures.
The saved width was 8 points. A freehand control stroke retained its variable
input pressure. The Catalyst Debug source check passed with the updated iPad
PencilKit path. Physical pen input and iPad runtime checks are still pending.

The approved layered amber pencil artwork uses a black line on the light plate
and a silver line on the dark plate. `iconutil` and ImageIO read all ten fallback
sizes. Both designs were rendered and checked locally. The isolated preview
uses the light ICNS because this Mac has Command Line Tools. The standard
full-Xcode path compiles both adaptive appearances.

### Compact floating bottom pane

In QA 5, AppKit added 72 points of paper scroll room to the scrollbar's
position, which also lifted the page controls. QA 6 keeps the horizontal
scrollbar at the window edge and leaves an 11-point gutter above its track.
The end of the paper still scrolls clear of the page bar. The signed QA 6
workbook diagnostic crossed the overflow threshold at 75% zoom in the same
window, verified hover reveal and pinning, and panned the paper with native
knob drags in collapsed, revealed, and pinned modes. An independent native
probe checked the layout and knob hit with both scrollbar styles. The QA 6
fixture waits for the zoom session's clearance update before measuring the
frames. All **382 native floating toolbar checks** also passed on macOS 27.2.1.

The isolated **2.0.0 / build 6** app has bundle identifier
`io.inotes.qa.v2.workbook6`, disposable notes under `.build/inotes-v2-qa/notes-6`,
and **50,900,893 regular-file bytes**. Its executable SHA-256 is
`450959b018653dde7b43b6dea9c97a13efbd0b1fcd5cec4f50e9104f4182a763`.

### Writable paper edges and cursor

An offscreen native editor sample followed both blank-paper shadows while
panning at 40% and 54% zoom in Light, Dark, and Pitch Black. Hit testing
reached ink one point inside either edge and returned outside the ink view
one point beyond it. Blank PNGs from the native export path had identical
edge and center pixels in all three themes. These checks measure native
rendering and hit routing. Physical stylus hover remains untested.

The signed **2.0.0 / build 7** bundle passed the light and dark workbook
diagnostic, including its blank-paper pixel samples and compact footer checks.
The **20 native paper cursor checks** exercised arrow and pen-tip callbacks
at both edges after zooming and scrolling, pen-up in the gutter, and the
Text I-beam on paper. They did not capture the displayed system cursor.
QA 7 also passed **1,494 native editor checks**, **2,455 workspace checks**,
workbook history and recovery, and **33 PDF/ZIP checks** on macOS 27.2.1.
The isolated bundle `io.inotes.qa.v2.workbook7` contains **50,920,269
regular-file bytes**. Its executable SHA-256 is
`8b994deece3ea8facf0816d69719a9e95a28233345016b3d0e7578da8f8c1084`.

### Bloom-backed workbook navigation search

All **177 core tests** passed, including deterministic parity checks for
Bloom candidates, folder names, explicit tags, scope, edits and Unicode.
An optimized disposable benchmark compared the same metadata fields in a
5,121-entry synthetic workbook drawn from 15,363 nodes. All 28 query result
sets were identical. Median warm lookup for a mixed and prefix batch was
**2.111 ms** with Bloom filtering and **7.851 ms** for exact scanning. ASCII
misses took **0.588 ms** and **9.618 ms** respectively. Queries of one or two
characters took about 5.5 ms with either method. Median build time for the
whole index was 3.570 ms with the filter and 1.643 ms for cached exact fields.
These measurements cover metadata matching. Rendering and full-text search
were outside the benchmark.

The signed **2.0.0 / build 8** Mac preview passed the workbook-window
diagnostic with separate workbook scopes, folder and tagged-page activation,
title-only exclusion from tag results, and full-text matching in Browse Pages.
The same fixture checked live rename and committed tag updates, scope updates
after moves, Favorites, Trash, blank-paper edges and native scrollbar drags.
The focused Dock and paper cursor checks passed. On macOS 27.2.1 the bundle
also passed **1,494 native editor**, **2,455 workspace**, **382 floating
toolbar**, and **33 PDF/ZIP** checks, plus workbook history and recovery.
The shared sources passed a Mac Catalyst Debug typecheck. The full iPad
build and physical stylus tests remain pending.

The isolated bundle `io.inotes.qa.v2.workbook8` contains **51,238,957
regular-file bytes**. Its executable SHA-256 is
`47a84da73886692058de1b946f7b681035d16dabfa4128f25da6d96b4411c986`.

### Rounded paper and editable rounded tables

The mounted Mac workbook check sampled all four paper edges in light and dark
windows, scrolled to both ends, and checked that corner cutouts take gutter
input. An independent AppKit probe at 28% and 31% zoom verified edge shadows,
24 desk-colored cutout samples, and nearby ink in Light, Dark and Pitch Black.
Rectangular PNG exports retained synthetic ink at the top corners. The
focused 20 paper cursor checks passed. These are native rendering and
routing tests. Physical stylus hover remains untested.

All **178 core tests** passed, including the legacy-compatible rounded table
flag, cell and divider geometry, connector attachment and clipboard behavior.
The Mac Catalyst Debug source check passed for the shared iPad preview code.
Older readers use the existing square table appearance with the same cell data.
QA 9 passed **490 diagram checks** within **1,501 native editor checks**,
**2,455 workspace checks**, and **33 PDF/ZIP checks**. The diagram fixture
also sampled rounded table geometry in PDF output.

The isolated signed app is **2.0.0 / build 9**, bundle identifier
`io.inotes.qa.v2.workbook9`. It contains **51,273,885 regular-file bytes**.
The executable SHA-256 is
`9373c283f6b91feb0e43f43e6af05b0f913e654877b4fc706e36f86b6bde94ec`.

### System Liquid Glass for floating panes

On macOS 26 and later, floating workspace shells use regular native Liquid
Glass. They use solid colors when the system requests Reduce Transparency
or Increase Contrast. A disposable AppKit probe confirmed that the native
effect mounts a compositor backdrop in both appearances. AppKit's offscreen
bitmap cache cannot capture that backdrop, so the workspace fixture tests
input and geometry with its normal material policy and checks light and dark
pixels in separately mounted opaque workspaces.

QA 10 passed the scoped workbook and **382 floating toolbar checks**. The
same bundle passed **1,501 native editor checks**, **2,455 workspace checks**,
and **33 PDF/ZIP checks**, plus workbook history and recovery. The app targets
macOS 14 and weak-links the macOS 26 SwiftUI Glass symbols. A Mac Catalyst
Debug source check passed. The isolated **2.0.0 / build 10**
bundle `io.inotes.qa.v2.workbook10` contains **51,415,328 regular-file bytes**.
Its executable SHA-256 is
`0a44648b00bcaf22d14e916a66fa3820037f6c6a0fe5d94883840e4fd380579c`.

### Rounded paper content and Workbooks window handoff

The Mac editor applies one native rounded clip to paper, guides, and child
content. The offscreen workbook fixture verified all four arcs and the pen
boundary, and sampled a native child view that remains opaque inside the
corner and transparent beyond it. A separate editor probe passed 36 curved
shadow samples at 28%, 31%, and 38% in Light, Dark, and Pitch Black paper.
A viewport-sized AppKit probe at the 110,000-point document limit drew
500-by-500-point visible areas with and without the native clip. The PDF and
PNG export paths continue to use a rectangular paper view.

The exact workspace glass helper mounted native glass in Light and Dark
offscreen windows and the solid accessibility surface in the same fixtures.
Apple documents that native glass follows the macOS 27 Clear-to-Tinted
slider. This run did not change the system setting or capture an onscreen
style transition. [Apple’s macOS 27 developer briefing](https://developer.apple.com/videos/play/wwdc2026/102/?time=1370)

An isolated native SwiftUI scene fixture exercised the production Workbooks
window handoff and Dock command. Selecting a workbook closes the originating
chooser, leaves a second chooser and other workbooks open, and reuses an
already-open workbook. Creating a workbook from the Name sheet waits for
the native sheet to finish before closing its chooser. Dock New Window also
opens a chooser after all other windows have closed.

The signed **2.0.0 / build 11** app passed the focused workbook, Dock, and
20 paper cursor checks. The final native run passed **1,501 editor checks**,
**2,455 workspace checks**, workbook history and recovery, and **33 PDF/ZIP
checks**. A provisional combined run stopped while waiting for Zoom Out. The
focused toolbar rerun and final combined run passed the existing assertion.
The shared sources passed a Mac Catalyst Debug typecheck. The isolated bundle
`io.inotes.qa.v2.workbook11` contains
**51,451,120 regular-file bytes**. Its executable SHA-256 is
`3c45e4e8453edcb255588dcc574b80a02369aa9fa58aee2a891235958ea11a13`.

### Workbook version-store write comparison

An optimized Rust-linked comparison used the same local Mac, disposable folders,
and a 17.2 MB synthetic archive with two PNGs, 28,800 ink points, a nested folder,
and attachments. A fresh process verified all four revisions. Another process
terminated after writing objects and before publishing its record. Resuming wrote
zero objects. After loss of the newest PNG, all three previous revisions opened
again in fresh processes. Both writers recorded zero write bytes for a duplicate.

| Workload | QA full archives | V2 workbook versions |
| --- | ---: | ---: |
| 20 sparse and mixed edits, process write bytes | 446,504,960 | 35,590,144 |
| 20 edits, write bytes per edit | 22,325,248 | 1,779,507 |
| 20 edits, bytes per second of active writer time | 136,272,300 | 15,686,905 |
| 20 edits, retained logical bytes / files | 446,461,028 / 20 | 48,449,191 / 72 |
| 20 edits, peak logical bytes before cleanup | 463,671,557 | 48,452,661 |
| 46 attachment-heavy edits spanning calendar periods, process write bytes | 1,314,349,056 | 646,299,648 |
| 46 edits, write bytes per edit | 28,572,805 | 14,049,992 |
| 46 edits, bytes per second of active writer time | 96,094,730 | 102,453,290 |
| 46 edits, retained logical bytes / files | 520,108,094 / 19 | 508,051,983 / 150 |
| 46 edits, peak logical bytes before cleanup | 605,815,496 | 524,832,956 |

Both writers committed every changed edit. In the 20-edit run a title change
accounted for 8 KiB, a stroke append 16 KiB, and replacing a PNG about 1.8 MB
with the version store. The attachment-heavy run exercised daily and monthly
rollover and the 500 MiB budget. V2 wrote fewer total bytes and retained more
individual files. The heavy run also had a higher bytes-per-second rate during
the shorter active write interval. The comparison excludes initial writes and
fixture preparation from timed edits. Logical peaks include calendar clones at
their logical lengths. Process disk-write counters do not measure provider
uploads, physical SSD wear, memory pressure, or the reason macOS closed an app.

### Workbook backup retention and Mac write-rate QA

On macOS 27.2.1, two disposable destinations exercised real workbook histories
with the Rust retention planner. Each retained 42 Research Notebook revisions
and four Project Notebook revisions, with 101,610 logical bytes of managed
history per destination. All 92 revisions restored in a fresh process. The
test verified object and manifest hashes, checked the restored content and
attachments, and confirmed that a missed connected-folder checkpoint caught
up independently. The Finder inspection fixture is under
`.build/inotes-v2-qa/Workbook History QA - 2026-12-12`.

The focused writer audit made 30 identical backup requests with no new
revisions, no changes to managed files, and zero process write bytes. The
interruption probe exited a separate process after object writes and before
revision publication. The previous revision restored in a new process and
retry published the new revision without rewriting objects. A missing object
was repaired without creating another revision. A second owner and a separate
destination were unchanged. A forced 48 KiB shared target pruned 14 out of 18
revisions. At an intentionally impossible target, the writer retained two
verified revisions per workbook and reported the overage.

Ten fresh destinations also passed a two-wave parallel-writer check outside
the tool sandbox. Each first wave of 12 processes published one revision in
total. Each repeat wave of 12 published zero, left usage unchanged, and
restored the original page. Initial sandboxed runs intermittently returned
file-not-found while opening the lock file for creation. The same binary
passed all 240 process calls outside the tool sandbox.

An edit followed by an exact undo exposed a timestamp-only revision. The
regression checks compare the durable archives before and after the undo, verify
that history keeps the same revision, and confirm that a genuine change still
round-trips with its saved metadata. A separate workbook does not gain a
revision when a change elsewhere promotes the library's archive format.

An optimized diagnostic build of the QA 11 storage and scheduler sources used
the production 120-second interval. The fixture started with an 11,587,671-byte
library containing one 8 MiB attachment, 192 strokes, and a second workbook.
It used one-second samples of the macOS per-process disk-write counter.

| Phase | Process bytes | Mean B/s | Peak sampled B/s |
| --- | ---: | ---: | ---: |
| Idle, 10.057 s | 0 | 0 | 0 |
| First 44 s, 22 small edits | 606,208 | 13,777 | 272,328 |
| Edits through the last local autosave, 46.002 s | 12,206,080 | 265,339 | 11,718,190 |
| Entire ordinary run, 126.004 s | 12,247,040 | 97,195 | 11,718,190 |
| Identical manual checkpoints, 6.021 s | 0 | 0 | 0 |
| 8 MiB replacement, local save and both backups, 10.032 s | 28,393,472 | 2,830,287 | 16,885,848 |

The ordinary run completed five local autosaves. The final local save, after
the edits stopped, wrote 11,599,872 bytes in its sample, consistent with the
full archive size. Both automatic backups ran in sample 121, 120 seconds
after the first durable save. This sample accounted for 40,960 write bytes
or 39,580 B/s, and neither adjacent sample reported writes. The checkpoints
added one revision per destination and roughly 13,662 logical bytes each. The
unchanged workbook stayed at one revision in both destinations. The results
cover synthetic files and local folder writes. Physical SSD writes and
cloud-provider uploads were outside the measurement.

The deduplication changes are packaged in isolated **2.0.0 / build 12**
(`io.inotes.qa.v2.workbook12`). Strict app signing checks passed. The bundle
contains 51,453,712 regular-file bytes. Its executable SHA-256 is
`2ff421d4b5da04bbe887baea05d09d8e75c01e14cf3b000733cd739f0388ca5c`.
All 179 shared core tests and nine focused tests with the Rust planner passed.
The signed app passed 1,501 native editor checks, 2,455 workspace checks,
the scheduled-save and workbook-history suites, and 33 notebook PDF and ZIP
checks. The packaged diagnostic log is `.build/inotes-v2-qa/native-qa12-final.log`.
The paced trace and correctness logs are under
`.build/inotes-v2-qa/write-rate/run.kEme2V` and
`.build/inotes-v2-qa/backup-final-audit.g61j3o` respectively.

## Backup Policy QA 1 — 11 December 2026

The local Mac candidate includes the user-approved handwriting and compact heading.
The backup policy and its storage measurements used disposable libraries and
destinations on macOS 27.2.1. The production library and connected cloud folders
were outside the fixture.

All 164 core tests passed. A flat managed history spanning fourteen months was
organized on an unchanged backup request. Checks verified the contents of each
calendar representative, the 20/10/12 maxima, UTC boundaries, missing periods,
shared quota, duplicate retries, and preservation of corrupted and unrelated files.
A separate final executable check covered backup rotation, independent destinations,
local recovery, and all 33 PDF/ZIP checks. The preceding local build passed 1,457
editor and 2,455 workspace checks before the final change to re-read deletion
candidates and show retained size alongside cleanup warnings. Shared iPad sources
passed Debug and Release type checks against the Mac Catalyst SDK.

The write fixture used valid JSON archives padded to exactly 43 MiB and the
process disk-write counter from `proc_pid_rusage`. Starting with a cold history
of sixteen archives, an unchanged request removed five and retained 473 MiB.
On the local clone-capable volume, six subsequent identical requests recorded
zero bytes written, one changed request recorded 45,088,768 bytes, and rollover
to a verified 43 MiB daily archive recorded zero bytes written. These measurements
cover iNotes process I/O in the fixture. Provider uploads, SSD controller writes
and physical wear were outside the measurement.

## iNotes 1.6.1 — build 2039 — last-page restoration and text boxes

### Hosted and public build 2039 — 10 December 2026

Native run 90 stopped when Xcode could not type-check the workspace view.
The release source split the SwiftUI expression and extracted the file import
handler. The approved local QA covered the preceding build. Hosted Native
checks on `adc8824742174db658f7474d8ea2393e5118171c` passed, including the iPad simulator
compile. Signed run 37 published the assets, then timed out during its 120-second readback of the versioned feed. [Native run 91](https://github.com/icode100/iNotes/actions/runs/48497742961) · [Signed release run 37](https://github.com/icode100/iNotes/actions/runs/48499678851)

Independent downloads returned identical signed feeds. The public installer
was 37,494,152 bytes with SHA-256 `cad08ac59a564eb404d829e6af9437fd00f7a2c989cd13bd30b85c22384ab57d`.
The feed and DMG passed Ed25519 verification. The mounted Apple silicon app
passed the workspace-cache, diagram (including text box placement), backup
and export checks. The original tag and the build 2037 and 2038 installers
retained their identities and digests.

### Text Box QA 2 — 10 December 2026

This candidate includes last-page restoration and direct placement of text
boxes. The Mac fixture uses a page with existing text and drawing objects.
It clicks with Text Box armed, checks the stored coordinates and native
first responder, types into the new box, saves, and reopens the archive.
It also exercises rejected placement and the complete typing and insertion
undo/redo sequence. The geometry check round-tripped boxes at the origin,
in the page interior, and at two positions near the right edge.

On macOS 27.2.1 the packaged ARM64 app passed 1,445 editor checks (including
483 diagram and page-object checks), 2,455 workspace checks, the last-page
cache fixture and 33 PDF/ZIP checks. All 162 core tests passed. The app uses
isolated sample notes, QA build 2 and bundle ID `io.inotes.qa.v161.textbox2`.
Its signed executable SHA-256 is
`29069cf2a5d604745152a560871f41bd0015b266462facb9d46712236b9c1a07`.
The delivered bundle at `dist/iNotes 1.6.1 Text Box QA 2.app` passed strict
signature verification. The 26 iPad app sources passed Debug and Release
Mac Catalyst type-checks. iPad touch and keyboard runtime testing remains pending. The user tested
both text boxes and last-page restoration in the combined local Mac app on
10 December 2026 and approved the source push and build 2039 release.

### Workspace Cache QA 1 — 10 December 2026

The isolated Mac app uses bundle ID `io.inotes.qa.v161.workspacecache1`,
QA build 1 and a sample library with two workbooks. It launches with an
empty cache. Its updater is disconnected. Production keeps the last page's
36-byte UUID at `~/Library/Caches/iNotes/LastPage`. The QA app keeps its
bookmark under the isolated library's `Caches/iNotes` directory.

The Mac fixture opened a saved library with Auto Save off and an empty cache,
then selected the second page in a nested topic. It reopened the library in
a fresh store and checked the native editor's text, all four enclosing
folders and the collapsed sibling branches. It invoked the toolbar action
with an unsaved edit and checked the empty-workspace prompt, the unsaved text
in memory, the original archive bytes and the absence of the cache file. It
also exercised malformed, unknown, folder and trashed-page bookmarks.

An initial editor run exposed a crash when more than one lifecycle callback
waited on the same cache write. The store now drains the serial queue and
releases the pending work item. The cache fixture exercises repeated
background and quit preparation before checking the restored page.

The final packaged ARM64 executable passed the focused cache fixture, 1,425
native editor checks, 2,455 workspace checks, page and chapter drag checks,
the store and backup suites, and 33 PDF/ZIP checks on macOS 27.2.1. All 162
core tests passed. Its SHA-256 is
`d2abe2b13d1ecfe87835c518f731a2d7c5217ea4b3b23a2df72b4beb667ba438`.
The bundle passed strict code-signature verification at
`dist/iNotes 1.6.1 Workspace Cache QA 1.app`. Local packaging reused existing
icon resources. Command Line Tools type-checked all 26 iPad target sources
for Mac Catalyst in Debug and Release. iPad simulator runtime and hands-on
Mac relaunch testing remain pending.

## iNotes 1.6.1 — build 2038 — tool changes and object selection

### Selection QA 1 — 10 December 2026

The isolated Mac app is `dist/iNotes 1.6.1 Selection QA 1.app`, bundle
`io.inotes.qa.v161.selection1`, QA build 1. Its sample notebook contains a
rectangle and a table. The updater is disconnected. The signed ARM64 QA
executable SHA-256 is `81f4826b574d44e4bbdd904b0cd3ddbe84cd3e1b91530c6f5f6193f161d57a7f`.

The mounted editor fixture clicked one member of a selection, started moving
it, switched to Pencil, delivered the late mouse-up and returned to Select.
It verified a single selected shape after the click, immediate dismissal on
switch, ink focus, the saved geometry and the prior undo action. The packaged
QA app passed 1,425 editor checks (470 diagram), 2,455 workspace checks and
33 PDF/ZIP checks. All 162 core tests passed with isolated temporary storage
after the initial sandboxed run encountered temporary-file access errors.

The 26 iPad app sources passed Debug and Release Mac Catalyst type-checks.
This run used Command Line Tools and reused the packaged icon resources.
The user confirmed the selection fix worked on 10 December and then
approved the same-version release. Hands-on testing covered the local Mac app.

### Hosted Native checks

[Native run 88](https://github.com/icode100/iNotes/actions/runs/48477455888)
passed on its first attempt at
`42fee1ac06b5f8a07a4d77a5873683331190a2a7`. The run passed 162 core tests,
1,423 native editor checks (470 diagram), 2,455 workspace checks, 33 PDF/ZIP
checks and mounted-installer verification. The iPad simulator app compiled.

### Signed release and public downloads — 10 December 2026

[Signed run 36](https://github.com/icode100/iNotes/actions/runs/48485911364)
built the Apple silicon installer on the same source and passed 162 core tests,
1,423 native editor checks, 2,455 workspace checks, 33 PDF/ZIP checks and the
update signature checks. It published the build-specific installer, checksum
and signed feed on the existing v1.6.1 release. It read back the versioned
feed, then finished with a failure after its 120-second latest-feed readback
timed out.

Independent downloads from the versioned and latest URLs returned identical
feeds with SHA-256 `2ae7950b898e64ae2e40f551fa4ca5a9f7e18a1b892c506d4b32ff68894f97b5`.
The build 2038 installer was 37,559,915 bytes with SHA-256
`c2463c411a369c4f2353b3b83bdd90964077b05d6701f0ccea24c08989db5fe4`.
The public installer and feed passed Ed25519 verification against the
project key. The original v1.6.1 tag still points to the build 2037 source
and the original installer retained its published digest.

On macOS 27.2.1 the read-only mounted public installer passed strict code
signature verification. Its ARM64 app reported build 2038 and passed 470
diagram checks, including clicking one group member and switching to Pencil
during a drag. Tests using isolated notes passed 84 page numbering and store
checks, 16 updater checks, backup rotation, persistence and all 33 PDF/ZIP
checks.

### Local archive write measurement, 10 December 2026

A separate test used the release-configuration repository writer on APFS
with a 1,050,041-byte synthetic library containing an attachment. After
seeding the file, saving unchanged content added zero process-accounted
write bytes. Replacing a three-character workbook title with another of
the same length added 16,384 bytes. Extending that title by one character
added 1,052,672 bytes. Another unchanged save added zero bytes. Each revision
reopened correctly. This test isolates local archive writes and excludes
autosave timing, provider backups and physical SSD measurements.

## iNotes 1.6.1 — page and chapter reordering

On 8 December 2026 the user tested the isolated Reorder QA 2 app, confirmed
that dragging pages and chapters felt smooth, and approved the source push
and publication of v1.6.1. The release source and tests matched the QA 2
build snapshot.

### Public build 2037 — 9 December 2026

[Signed run 35](https://github.com/icode100/iNotes/actions/runs/48246042322)
published the Apple silicon installer, checksum and signed feed from the
annotated `v1.6.1` tag. The run passed the core tests, 1,414 native editor
checks, 2,455 workspace checks, 33 PDF/ZIP checks and update signature checks.

The independently downloaded DMG was 37,559,616 bytes with SHA-256
`ec8279d3d6cd69b11f4a81b4df7f36106d66765896c5795d16054e52b8990cb9`.
The checksum file and GitHub asset digest matched. The latest and versioned
feeds were byte-identical and both the feed and installer passed Ed25519
verification with the project's public key. The verifier rejected a changed
feed, an unsigned feed, a changed installer and a different key.

On macOS 27.2.1 the read-only mounted installer passed strict code signature
verification. Its production app reported 1.6.1/build 2037. Using isolated
notes, the Mac pointer fixture passed on the page strip, Browse pages and chapter
sidebar. Persistence, backup rotation and all 33 PDF/ZIP checks passed.
The user's hands-on drag assessment applies to QA 2.

### Hosted checks on the approved source

On 8 December, [Native run 84, attempt 3](https://github.com/icode100/iNotes/actions/runs/48091636872/attempts/3)
passed on `2cbd787212ea29ce3cb9cb91dfd3da9c1db9914e`. It passed 162 core
tests, 1,414 native editor checks, 2,455 workspace checks, the Mac pointer
fixture for all three reorder surfaces, 33 PDF/ZIP checks and mounted-DMG
verification. The iPad simulator target compiled and the artifact upload passed.

The first two attempts failed to acquire a GitHub-hosted Mac. The alternate
Xcode 27 runner also failed to acquire a worker. The macOS 15 fallback acquired
a worker and passed all 162 core tests, then Xcode 26.3's asset catalog agent
crashed while compiling the app icon. The successful retry used the original
macOS 26 workflow and approved source. [Xcode 27 run](https://github.com/icode100/iNotes/actions/runs/48098896801) ·
[macOS 15 run](https://github.com/icode100/iNotes/actions/runs/48099569223)

### QA 2 — drag responsiveness

The user tested QA 1 and reported lag when picking up an item and moving it
across its siblings. The second test app is `dist/iNotes 1.6.1 Reorder QA 2.app`,
bundle ID `io.inotes.qa.v161.reorder2`, version 1.6.1, QA build 2. It uses
its own sample workbook in `.build/reorder-qa2/notes`. Drag a numbered page
slowly across several neighbors, reverse direction and release. Repeat with a
chapter label and with a row in **Browse pages**. A click should still open
the page or chapter.

QA 1 revalidated and encoded the full library on the UI thread when a drop
changed the order. QA 2 updates the sibling positions and page numbers and
computes the change in encoded size. The full save still runs through the
existing writer. The core suite passed 162 tests, including comparison with
the fully encoded archive and atomic rejection of an edit that would exceed
the 64 MiB limit.

The Mac controls prepare a small label image before pickup. They hand that
image to AppKit at the pointer and let the native drag session track it.
In a synthetic sweep with 240 hover updates and one midpoint crossing,
the insertion indicator received 3 state assignments in QA 2 and 242 in
QA 1. Preparing a two-line Browse pages preview from a 510,000-byte text
page took a median 0.004 ms in QA 2 and 3.10 ms in QA 1 over 20 iterations.
Both previews began with the same 320 characters.

The packaged app passed `--smoke-test --reorder-pointer-test`. In its
offscreen Mac window, 2 points of motion followed by release selected the
page. On the page strip, chapter sidebar and Browse pages popover, the
3-point mouse-dragged event produced exactly one prepared AppKit drag
item. The fixture also exercised both insertion edges, cancellation and
the rejection of a cancelled item's token. It delivered the native item's
data to the mounted drop handlers and verified ordering, selection and
manual-save isolation. The event timestamps were synthetic. The test
intercepted the handoff to the system drag session and did not measure
physical input latency or on-screen frame rate.

A separate inspection of the mounted views found a visible drag destination
covering all three kinds of label and accepting the private drag item's
type. The transparent source view registered no competing destination.

The same `--smoke-test --reorder-benchmark` fixture ran first on QA 1
sources and then on the signed QA 2 app on the same idle Mac. Each result
times 20 alternating main-thread reorder calls after two warmups. Each run
checked page identity, order, on-disk bytes before and after manual Save,
and the reopened page payloads. File I/O, AppKit delivery and rendering
were outside the timed interval.

| Sample library | Item moved | QA 1 median / p95 (ms) | QA 2 median / p95 (ms) |
| --- | --- | ---: | ---: |
| 12 text pages, 7,193 bytes | Page | 0.163 / 0.173 | 0.006 / 0.007 |
| 12 text pages, 7,193 bytes | Chapter | 0.156 / 0.167 | 0.006 / 0.006 |
| 96 pages with images and 147,456 ink points, 5,457,333 bytes | Page | 119.163 / 120.970 | 0.013 / 0.014 |
| Same 96-page library | Chapter | 118.844 / 120.673 | 0.011 / 0.012 |

On macOS 27.2.1 the signed ARM64 release-configuration QA 2 executable
passed 1,416 native editor checks, 2,455 workspace checks, the focused
pointer test, persistence and backup checks, and 33 PDF/ZIP checks.
Its SHA-256 is
`65c28e293d67cdd4ffc3f2e9ad9c61b94db3bcb2402aed94e8807900e50ce982`.
The iPad target sources passed Debug and Release type-checks with the
iOS 17 Mac Catalyst target. This host lacks the iPad simulator SDK.

### QA 1 — initial reorder controls

The isolated Apple silicon app for manual testing is
`dist/iNotes 1.6.1 Reorder QA.app`. It reports version 1.6.1, QA build 1,
uses bundle ID `io.inotes.qa.v161.reorder1` and has its update feed disabled.
Opening the bundle uses a sample notebook in `.build/reorder-qa/notes`.
It contains three chapters, one nested topic and thirteen named pages.

In **Planning**, drag **Next steps** (initially Page 3) to the left half of
Page 1. Check the new page numbers, then try the same move from **Browse
pages**. Drag **Review** above **Planning** in the sidebar and expand it to
check its pages. Save, quit and reopen the QA app to check both orders.

The local build used macOS 27.2.1, Swift 6.4.2, the pinned dependencies
and the icon assets and packaged Sparkle framework from installed build
2036. The standalone core suite passed 160 tests. All 26 sources in the
iPad target and 15 NotesCore sources passed Debug and Release type-checking
against the Mac Catalyst SDK for iOS 17. This host has Command Line Tools
and lacks the iPad simulator SDK.

The QA app passed strict code signature and ARM64 verification. Its signed
executable SHA-256 is
`70e9fa23cc81f73c0fd8a8201e19579123d15c324c068addc73e80b8197321b6`.
All 84 store and numbering checks passed. They cover older chapters with
tied order values, page numbering around nested topics and Trash, dirty
indicators, and exact save and reload. In manual-save mode the library bytes
on disk stayed identical until Save.

The signed app passed 1,416 native editor checks, 2,452 workspace checks,
the persistence and backup suites, and 33 PDF/ZIP checks. The workspace
fixture invoked the mounted controls' drag and drop handlers with native
item providers. It checked both halves of page buttons, browser rows and
chapter rows, cancellation, rejected cross-folder and multi-item drops,
and the current page's caret and typing undo after a reorder. Physical
pointer and touch gestures are outside this automated coverage.

## iNotes 1.6.0 / build 2036 — Mac clipboard toolbar

On 8 December 2026 the user confirmed screenshot paste worked in Clipboard
QA 1 and approved the source push and same-version release. The running QA
app and its automated fixtures covered the docked and floating toolbar
commands. [Rebuild source](https://github.com/icode100/iNotes/commit/25a65c770af95a18b1d8b5df5e60990da01cfd2b) ·
[Local QA and cross-process test](#mac-clipboard-toolbar--local-qa)

[Native run 82](https://github.com/icode100/iNotes/actions/runs/47991342090) passed on the rebuild commit with Swift 6.3.3 and Xcode 26.6 on
ARM64 macOS 26.7.2. It passed 160 core tests, 1,414 native editor checks,
2,431 workspace checks and 33 PDF/ZIP checks. It verified the mounted
development DMG and compiled the iPad simulator app with SDK 26.5.

The independently downloaded development ZIP was 36,321,933 bytes with SHA-256
`e9bcf1d012b6bb89f32047ea784e032c70b908141fda6eb0fb9e969dac3f9d9f`.
The enclosed DMG was 37,380,776 bytes with SHA-256
`9296e960bfcba49aa26a281ed1e41cec27230c121e6b5958a69485cfe5e38be4`. On
macOS 27.2.1 its read-only mount passed signature and resource checks. It
reported the production identity, version
1.6.0/build 2036 and the expected update feed and key. The mounted app
passed 2,431 workspace checks, including the clipboard fixtures. Persistence,
templates, backups and all 33 PDF/ZIP checks passed using temporary notes.

[Signed release run 34](https://github.com/icode100/iNotes/actions/runs/47993495980) repeated the 160 core tests, 1,414 editor checks, 2,431 workspace
checks and 33 PDF/ZIP checks. It verified the mounted app and signatures,
then published the DMG, checksum file and signed appcast to the existing
v1.6.0 release. The runner's final step failed at 11:05:58 IST when the
versioned feed did not match the expected signed bytes within its 120-second
readback window.

| Build 2036 public asset | Bytes | SHA-256 |
| --- | ---: | --- |
| Apple silicon DMG | 37,380,789 | `b8b9376ede7279ac8d4b6a89b403f80b2e7fdd6f8b1f9d0057618ce52d440fd5` |
| DMG checksum file | 99 | `4bc1748b98976e29ff1c462a5f6c4c819f859e2a5529cc3efb0618cad49597a0` |
| Signed Sparkle feed | 1,278 | `2940022d03eaf76149fa2f4b46ea9786ddc848c989cd0e7c703ae36b5e1cddb6` |

Independent downloads matched all three published asset sizes and SHA-256
digests. Both public feed URLs returned identical signed bytes for build
2036. All five independent Ed25519 checks passed against the committed
public key. The original v1.6.0 tag still identifies build 2033 at
`9f8073cf`. The DMGs and checksum files for builds 2033, 2034 and 2035
retained their asset IDs, URLs, sizes and SHA-256 digests.

On macOS 27.2.1 the independently downloaded public DMG passed read-only
mount, strict signature and resource checks. The ARM64 app reported the
production identity, version 1.6.0/build 2036 and the expected feed and
key. Its 1,414 native editor checks (including 461 diagram checks), 2,431
workspace checks (including both Mac clipboard buttons), persistence,
templates, backups and all 33 PDF/ZIP checks passed. The public release
notes match the versioned notes and identify rebuild source `25a65c77`.

## Mac clipboard toolbar — local QA

The 8 December 2026 candidate adds Mac Copy and Paste to the drawing toolbar
and the floating toolbar. The buttons use the macOS general pasteboard. The
floating toolbar shows both by default and keeps each user's saved button
list. They can also be enabled individually in toolbar customization.

The test workbook contains a page with sample text, a diagram and an image,
and an empty destination page. To test the system clipboard manually, copy a
few words from iNotes into TextEdit, then copy text or an image from another
Mac app and click Paste in iNotes. A diagram can also be copied and pasted
onto the second page. Test the floating buttons in Full Page.

The ad hoc signed ARM64 app uses version 1.6.0, QA build 1 and bundle ID
`io.inotes.qa.v160.clipboard1`. Its settings and temporary notebook are
separate from the installed app, and the QA bundle has no update feed.
The local release configuration compiled with Swift 6.4.2 on macOS 27.2.1
using the pinned dependencies and the installed build 2035 icon assets and
Sparkle framework. Strict bundle signature verification passed. The signed
QA executable SHA-256 is
`d9b6d2630022f90ed94006e9201dc4a0e4b524533d74cbca1b82413b40778b44`.

A separate AppKit process read text copied by the mounted toolbar and wrote
underlined rich text back to a named system pasteboard. Clicking Paste
replaced the highlighted text at the caret and retained the underline. The
second process then supplied a 240 × 135 PNG. Paste inserted and selected
the image, and Copy made it readable as a PNG of the same dimensions in the
second process. All 21 checks passed. Using a private pasteboard kept the
desktop clipboard available throughout the test.

The core suite passed 160 tests. The packaged app passed 1,416 native editor
checks, 2,431 workspace checks, the persistence and backup checks, and all
33 PDF/ZIP checks. The clipboard fixtures covered both toolbar layouts,
keyboard focus in a native field, Undo, pasting mixed objects with new IDs,
and excluding locked objects from a copy. They checked both commands on a
read-only page and that an inactive window cannot replace the clipboard.
All 26 iPad app sources and 15 core sources passed Debug and Release
type-checks using the installed Catalyst support. A simulator build requires
full Xcode. On 8 December 2026 the user confirmed that screenshot paste
worked in Clipboard QA 1 and approved publication as v1.6.0 build 2036.

## iNotes 1.6.0 / build 2035 — object locks

On 6 December 2026 the user confirmed image and diagram locks worked in
Object Locks QA 2 and authorized the source push and same-version release.
The approved sources and tests matched the local QA snapshot. The source
commit was pushed to `main`. [Rebuild source](https://github.com/icode100/iNotes/commit/61e5009726f63c6f98308bd2258edd9beab47c46) ·
[Local QA record](#inotes-160--object-locks-local-qa)

[Native run 80](https://github.com/icode100/iNotes/actions/runs/47658776890)
passed on the rebuild commit on ARM64 macOS 26.7.2 with Swift 6.3.3 and
Xcode 26.6. It passed 160 core tests, 1,414 native editor checks (including
461 diagram checks), 2,399 workspace checks and 33 PDF/ZIP checks. It
verified the mounted development DMG and compiled the iPad simulator app
with SDK 26.5.

The independently downloaded 36,232,508-byte development ZIP matched
GitHub’s SHA-256 `c9cb9a6d2f3c24e63ee20bcf362e07fe06f9a3985637393f72beca0f3442fb96`.
The enclosed 37,293,117-byte DMG matched its checksum
`f362af8bd3212597b28bcd79cdefeb7ddedfc7f3d14013852d8bb4b31d027d0e`.
On macOS 27.2.1 its read-only mount passed strict signature checks and reported
the production identity, version 1.6.0 and build 2035. The app passed all
461 diagram checks, persistence, templates, backups and 33 PDF/ZIP checks.

[Signed release run 33](https://github.com/icode100/iNotes/actions/runs/47660365051)
repeated the 160 core tests, 1,414 editor checks, 2,399 workspace checks and
33 PDF/ZIP checks. It verified the mounted ARM64 app, passed all five Ed25519
checks, and published the build-specific DMG, checksum and signed Sparkle feed
on the existing v1.6.0 release. Both public feed URLs returned the expected
signed bytes before the workflow's publication step ended at 20:06 IST.

| Build 2035 public asset | Bytes | SHA-256 |
| --- | ---: | --- |
| Apple silicon DMG | 37,293,378 | `3fb9ac1ae4cd01bde3e73b4246f456d5955d34ae5887f33063f9799887559b54` |
| DMG checksum file | 99 | `40f664f5d23f24738d255ed9eea4c130f84b6651ed05e768db4ce01281c0cd6d` |
| Signed Sparkle feed | 1,278 | `85062e6ef0a1e6ad6fc015c6460024a9ac778d55dbe81fb95e1fcfda5610e267` |

Independent downloads matched the published asset sizes and SHA-256
digests. The versioned and latest feed URLs returned identical build 2035
bytes. All five independent Ed25519 checks passed against the committed
public key. The original v1.6.0 tag still identifies build 2033 at
`9f8073cf`. Both earlier installers and their checksum files retained their
GitHub asset IDs, URLs, sizes and SHA-256 digests.

On macOS 27.2.1 the read-only public DMG passed strict signing and resource
checks. The mounted app reported version 1.6.0/build 2035 with the production
bundle identity, feed and update key. It passed 461 diagram checks, including
image and diagram locks, plus persistence, templates, backups and all 33
PDF/ZIP checks on temporary notes.

## iNotes 1.6.0 — object locks local QA

On 6 December 2026 the Mac candidate added hover lock and unlock controls
for individual shapes, tables and connectors. The isolated **Object Locks QA**
app uses version 1.6.0, QA build 1 and bundle ID `io.inotes.qa.v160.objectlocks1`.
Opening the app from Finder uses a separate temporary workbook with a rectangle,
a table and an attached arrow. The updater is disconnected. The ARM64 release
executable's SHA-256 is
`c3de0edea8a19c66e81864db9a22ced25d8f9b89744b4dff65a2c387a9e37a3f`.
Strict code-signature verification passed. The app was built from the working
tree on macOS 27.2.1 with Swift 6.4.2. The QA bundle uses the installed
build 2034 icon assets and Sparkle framework.

The standalone core suite passed **159 tests**. New tests cover format 8
promotion, legacy pages, archive round-trips, duplication, import, templates,
frozen elbow routes at page boundaries, and moving or deleting attachment
targets. The first sandboxed test attempt hit temporary-folder permission
errors and a fixture used a page from a different decoded library. The final
run used the corrected fixture and native access to temporary folders.

The native AppKit fixtures exercise the two hover hit targets across tools,
click and lasso selection, Select All and Delete with an unlocked neighbor,
table-cell editing, resizing, Quick Add, Undo/Redo, and a rejected unlock.
The counter in the hover fixture checks that hovering alone makes zero page
commits. The iPad project's 26 app sources and 15 core sources passed Debug
and Release type-checks against the Mac Catalyst SDK with UIKit and PencilKit.
QA 1 passed 1,405 native editor checks, including 450 diagram checks,
2,399 workspace checks and 33 PDF/ZIP checks on macOS 27.2.1.
An iPad simulator build requires full Xcode.

The user then requested the same lock for images. **Object Locks QA 2**
uses a new bundle identity, `io.inotes.qa.v160.objectlocks2`, version 1.6.0,
QA build 2 and its own temporary workbook with a landscape image, rectangle,
table and attached arrow. The ARM64 executable passed strict bundle-signature
verification. Its SHA-256 is
`cc4de0262ee7f7ac39f7718f1366672385ddb921a80815d4fc69401c2f88433c`.
The 160 core tests passed. Image coverage includes
preserving the exact PNG, tint, frame and lock during archive round-trips,
template reuse and duplication. The QA 2 app passed 1,416 native editor checks
(including 461 diagram checks), 2,399 workspace checks, scheduled saves,
templates, backup integration and 33 PDF/ZIP checks. Native target-action
tests locked and unlocked a tinted image next to a shape with the same ID,
tested selection and deletion, rejected resizing and tint changes, and
connected a new shape via **+** while the image stayed locked. The final
shared sources again passed Debug and Release Catalyst type-checks.
On 6 December 2026 the user tested Object Locks QA 2, confirmed the image and
diagram locks worked and approved the source push and publication as v1.6.0
build 2035.

## iNotes 1.6.0 / build 2034 — unsaved page indicators

On 6 December 2026 the user requested a same-version rebuild showing which
pages and chapters have unsaved changes with Auto Save off. The indicator
uses in-memory edit revisions and tag drafts. The archive format and local
save schedule are the same as in build 2033. The standalone core suite
passed 156 tests on macOS 27.2.1.

A focused native store run passed on temporary libraries. It tested two
queued save requests across pages, edits made after Save, pending and
reverted tags, a failed save after an external change, toggling Auto Save,
reopening, and moving and removing pages. The initial sandboxed run timed
out in a provider bookmark check. The same binary passed with native folder
access. The 26 iPad app sources passed Debug and Release type checks via
Mac Catalyst.

The isolated ARM64 app was version 1.6.0, QA build 1, bundle ID
`io.inotes.qa.v160.unsaved1`, with its own notes and a disconnected updater.
Its executable SHA-256 was
`cf1fd94a979d0d37f0d4935e22e75138191404531b7a83adce7d2082bb635382`.
All 89 frozen source, test, project and manifest files matched rebuild commit
`a4f0cc121688140ff82e6f4fcd27ff139391741e`.

The mounted page strip, current-page badge, Browse pages row, chapter and
workbook displayed a dot for the manual edit, kept the number button's hit
target, and cleared when the save completed. The first full run passed
these checks, then exceeded the five-second native Full Page transition
limit in the pen fixture. A full repeat of the same executable passed in
181.6 seconds with 1,384 editor, 2,399 workspace and 33 PDF/ZIP checks.

Eight manual-mode edits over 15 seconds produced zero primary or recovery
replacements and zero process-accounted write bytes. A mounted manual-mode
replay added 20 characters and 20 pen lifts to a 500-stroke page. It retained
the 520 strokes and accepted text and cleared the indicators on Save. Across
two runs of each version, pen-lift p95 was 0.222–0.227 ms on the 2033 source
and 0.227–0.232 ms on the candidate. This was synthetic AppKit input.
In a separate Auto Save overlap replay, the first attempts on both versions
reopened the earlier 500-stroke checkpoint before the third save. During
those attempts, wall time advanced hundreds of seconds in about seven seconds
of uptime. An instrumented repeat observed all 520 strokes in the editor and
store when its wall-clock timeout expired after two saves. Two runs on each
unchanged binary observed all three automatic replacements and reopened all
520 strokes and their expected endpoints. The manual-mode results above come
from the separate runs with the indicators visible.

The user tested the isolated Unsaved Indicators QA app, confirmed it worked
and reiterated permission to publish the same-version rebuild.
[Native run 78](https://github.com/icode100/iNotes/actions/runs/47636827031)
passed on the exact rebuild commit with macOS 26.7.2, Swift 6.3.3 and
Xcode 26.6. It passed 156 core tests, 1,382 Mac editor checks, 2,399
workspace checks, 33 PDF/ZIP checks, mounted DMG verification and iPad
simulator compilation with SDK 26.5.

The independently downloaded development ZIP matched GitHub's SHA-256
`f3efc9cf5e57602fcd4bd50c7799646087ecfffdfacf901dae204bf510591a30`.
The enclosed 37,267,970-byte DMG matched its checksum
`16845a6a438d4cb4ee1bce6a6f83c13097379e49689ebae796a0865d638e2df2`.
Its read-only build 2034 mount passed strict signing, templates, persistence,
backup rotation and all 33 PDF/ZIP checks on macOS 27.2.1.

[Signed run 32](https://github.com/icode100/iNotes/actions/runs/47639228053)
verified the existing v1.6.0 release, built the reviewed commit, checked the
installer and signed feed, and published build 2034 on the existing release.
It passed all 156 core tests, 1,382 editor checks, 2,399 workspace checks,
33 PDF/ZIP checks and five Ed25519 checks. Its post-publication byte
comparisons passed for both public feed URLs.

| Build 2034 public asset | Bytes | SHA-256 |
| --- | ---: | --- |
| Apple silicon DMG | 37,267,972 | `98b48deb447ffe69c913c190c586f4e373c426ab3188f052722bdca1762d4624` |
| DMG checksum file | 99 | `2f2205e07594a9f6ded20865f6c36a479789a18736f1c4ff79a1fed1b5e1938b` |
| Signed Sparkle feed | 1,278 | `08acbf3fda4cf1b7d4f13f52b72b808635cbdaecc91de9d15f342c1367abb755` |

Independent downloads matched these sizes and SHA-256 digests. The two
public feed URLs returned identical build 2034 bytes. The original build
2033 installer and checksum retained their GitHub asset IDs and file bytes,
and the original annotated `v1.6.0` tag still points to `9f8073cf`.
All five independent Ed25519 acceptance and rejection checks passed. On
macOS 27.2.1 the read-only public mount passed disk integrity, strict
app and nested code signatures, ARM64 and resource checks. It contained
version 1.6.0/build 2034 and the expected production feed and key.
Persistence, template, backup and all 33 PDF/ZIP checks passed using
temporary libraries.

The first additional full diagnostic on the public mount passed all 1,382
editor checks and the new store-level page and ancestor indicator tests.
It then timed out waiting for the default docked toolbar in a fresh Full
Page window, before reaching the mounted visual indicators fixture.
An isolated workspace repeat on the unchanged read-only public app passed
the docked-toolbar assertion and all 2,399 workspace checks. It verified the
dots on the numbered and current page controls, Browse pages row, chapter
and workbook, the unchanged page-button hit target and clearing after Save.

## iNotes 1.6.0 / build 2033 — 6 December 2026

The user tested page templates, manual Save and Auto Save in the isolated
QA 3 app and approved pushing the source and publishing v1.6.0. The source
commit is `9f8073cf336b38df9f56453566450cb0bd37b926`.

[Native run 76](https://github.com/icode100/iNotes/actions/runs/47621422475)
passed on that commit on an ARM64 macOS 26.7.2 runner with Xcode 26.6 and
Swift 6.3.3. All 156 core tests passed. The Mac app passed 1,382 editor
checks (429 diagram), 2,392 workspace checks, 33 PDF/ZIP checks and the
template, persistence and backup suites. The workflow verified the mounted
development DMG and compiled the iPad app against the 26.5 simulator SDK.

An independent download of the Native run 76 development artifact matched
GitHub's ZIP digest `6e369100e05979fc47621c3f852196817de3a1fc698dcb58c38679d945d27ef2`.
Its enclosed 37,247,924-byte DMG matched its own checksum
`bba6308ba05e58b15c22dfcb6a8cb524d707f7338020e920b996357b6e5717c7`.
On macOS 27.2.1 the read-only development mount passed strict signing,
template, persistence, backup and all 33 PDF/ZIP checks.

After those checks, the remote main commit, unused release tag, public
1.5.1/build 2032 appcast and signed-release counter 30 were verified.
The annotated `v1.6.0` tag on the same commit started signed release run 31.

[Signed release run 31](https://github.com/icode100/iNotes/actions/runs/47624359106)
repeated all 156 core tests and the Mac editor, workspace and export suites.
It verified the mounted ARM64 installer and passed five Ed25519 checks on
the signed feed and installer, including tampering and wrong-key tests.
GitHub published the three assets as the latest stable release. [v1.6.0 release](https://github.com/icode100/iNotes/releases/tag/v1.6.0)

| Build 2033 public asset | Bytes | SHA-256 |
| --- | ---: | --- |
| Apple silicon DMG | 37,247,955 | `f2e3f67abb301a33e6664dcdbef9c55baa54be399e249335ac7464dafc7c63a5` |
| DMG checksum file | 89 | `763aaa9c445b7b28edaa98c424a50fdbc4ee7584f0f1ee1d8e35990ce262fb49` |
| Signed Sparkle feed | 1,268 | `c77878ad4a72719c23492a6d692a1fb5fcd87f05e43083b1ee4f936d6f0af043` |

Independent public downloads matched all three GitHub asset digests and the
published installer checksum. The latest and versioned feed URLs returned
identical bytes pointing to version 1.6.0/build 2033.

All five independent Ed25519 checks passed against the committed public key.
The public DMG passed disk integrity verification and mounted read-only.
The app and nested components passed strict code signature verification.
Its ARM64 executable, resources, version 1.6.0/build 2033, macOS 14 minimum,
production feed URL and embedded key matched the release settings.
On macOS 27.2.1 (26B131) the mounted public app passed persistence, updater,
template and workbook-default checks, all 62 numbering checks, backup
rotation and all 33 PDF/ZIP checks using temporary libraries.

## iNotes 1.6.0 local QA — 6 December 2026

The working tree based on `5600fa9` adds saved page templates, per-workbook
defaults, grouped autosaves and copy-on-write recovery files on supported
filesystems. The published comparison build is 1.5.1/build 2032.

### Local QA build 1 — page templates and automatic writes

On macOS 27.2.1 (26B131), the Command Line Tools standalone runner passed
155 core tests. Template fixtures covered mixed page content, attachment and
connector preservation, independent copies, workbook defaults, archive
imports, format 7 validation and atomic rejection at the 64 MiB limit.
Recovery fixtures covered prior file independence, failed recovery-file
rotation, external changes and damaged-library restoration.

The Standard security review of the comparison source found that an owner’s
managed folder could keep accumulating archives once it exceeded the
2,048-entry inspection bound. Directory contents can also come from a
connected provider. The candidate stops before writing or pruning in that
case. A small injected inspection budget exercised repeated retries, unchanged
files and a healthy independent destination. The initial fixture compared URL
spellings from the temporary directory and file coordinator. Comparing entry
names within that directory and checking every original file’s bytes passed.

An optimized Mac harness drove the real `NotesStore` against the same
1,050,056-byte seed library in two temporary directories on APFS. It made eight
edits one second apart, watched the primary and recovery files, then reopened
both archives. Each contained its expected revision and 786,432-byte attachment.

| Eight-edit session | Published source | 1.6 candidate |
| --- | ---: | ---: |
| Primary archive replacements | 8 | 3 |
| Recovery file replacements | 8 | 3 |
| New primary archive payload (bytes) | 8,400,441 | 3,150,166 |
| macOS process disk-I/O bytes written | 16,842,752 | 3,158,016 |
| Additional replacements during five idle seconds | 0 | 0 |

The last primary contained edit 8 in both cases. The recovery copy contained
the prior saved revision, edit 7 on the baseline and edit 5 on the candidate.
A separate observer found shared APFS data blocks in all three candidate
recovery pairs and none of the eight baseline pairs. The 81% reduction in
process-accounted writes applies to this workload. Physical NAND writes,
device endurance and cloud traffic remain unmeasured.

A second QA 1 workload made 31 edits at 0.2-second intervals. Continuous
editing reached a durable checkpoint at edit 21, about four seconds in. An
explicit save followed by a fresh reload took 5.46 ms in the final QA app and recovered
edit 31. The previous version still held edit 21.

The ad hoc signed ARM64 QA app is version 1.6.0, QA build 1, bundle identifier
`io.inotes.qa.v160.template`. Its executable SHA-256 is
`778bd48929ba406360130b8ad98cb4bdda0ea6bec70561e6c8e673a654c51c69`.
The QA configuration uses a separate temporary library, a disconnected updater
and temporary diagnostic entry points. The local bundle passed strict
signature verification. Its storage check reopened its own QA library.
All 26 iPad target app source files type-checked against UIKit/PencilKit
through Mac Catalyst in Debug and Release. iPad simulator execution and
physical-device testing remain outstanding.

The packaged app passed the template/store, backup and 33 PDF/ZIP checks. Its
first full native run from `dist` passed 1,374 editor checks and the scheduled
save checks, then timed out waiting for the fresh Full Page window's docked
toolbar. The earlier instrumented build passed that assertion. The cause of
the timeout is undetermined. A standalone repeat from the identical signed QA
1 executable passed 1,374 editor checks (429 diagram), 2,381 workspace, 32
equation, 9 shortcut, 12 ruled-text and 33 PDF/ZIP checks. Store, templates,
scheduled saves, backup integration and page numbering passed as well.

### Local QA build 2 — manual Save

The toolbar and Command-S share the same background save request. QA 2
retains the earlier 650 ms quiet period throughout uninterrupted
typing. This removes the extra mid-stream checkpoint measured in QA 1.
A native queue fixture holds the writer while multiple requests arrive, then checks
the latest page and the prior recovery revision. A separate conflict fixture
delivers an old success callback during a same-revision retry following an
external change. Each callback belongs to a specific write request.

The build 2032 comparison source has the same `InkEditor`,
`UnifiedPageEditor`, `NotesStore`, `NoteLibrary` and `LibraryRepository`
sources as handwriting build 2030. The 2030 release record below documents
the original pen-lift, clipped redraw and autosave measurements.

In a fixed 15-second observation window with eight edits at one-second
intervals and no connected backup provider, the published baseline made eight
local saves (0.533/s) and the QA 2 candidate made three (0.200/s). macOS
accounted for 1,122,850 bytes/s and 210,534 bytes/s respectively. These rates
include the five-second idle check and represent this 1.05 MB library.

The handwriting fixture mounted the normal SwiftUI workspace and native Mac
editor with 500 strokes and 40,000 points. Each trial added 20 characters and
20 strokes and issued 10 manual saves. Trial order was baseline, candidate,
candidate, baseline. Both versions reopened with all text, all 520 strokes
and the expected lift positions. The editor retained its identity and focus.

| Measured time (ms), range across two runs | Published baseline | Final QA 2 |
| --- | ---: | ---: |
| Manual Save handler, median | 35.175–35.870 | 0.011 |
| Manual Save handler, p95 | 36.318–40.167 | 0.014–0.015 |
| Native text input, p95 | 0.581–0.616 | 0.562–0.582 |
| Native pen-lift handler, p95 | 0.235–0.249 | 0.250–0.255 |
| Main-loop callback interval, p95 | 58.824–62.555 | 45.000–47.329 |

The Save handler returns before the background write completes. Callback
intervals include the full workload. Physical stylus delivery and visible
screen latency were outside this synthetic AppKit measurement.

The packaged QA 2 app passed 1,374 editor, 2,392 workspace, 32 equation,
9 shortcut, 12 ruled-text and 33 PDF/ZIP checks, along with store, template,
scheduled-save and backup checks. Its executable SHA-256 is
`0b9e2e3fd123711d8e4e9f0ad3d4109a7ce7bc2ab8285044d1d6c1a64fe0e4db`.

### Local QA build 3 — Auto Save, manual-only mode and SSD writes

Auto Save keeps the 650 ms editing pause and spaces recurring writes by the
larger of four seconds and one second per MiB of serialized library size.
The first save after an idle interval, explicit Save and a required lifecycle
flush can occur sooner. A manual-only edit stays in memory until saved.
Automatic provider backups use locally saved revisions.

A preliminary QA 3 run exercised size-based pacing and cloned recovery files.
With a 12,584,517-byte library, eight edits one second apart, no provider and
a 15-second observation window, the published baseline made eight saves and
wrote 201,392,128 process-accounted bytes. QA 3 made two saves and wrote
25,174,016 bytes. The second automatic save settled at 12.733 seconds. The
last edit and both attachments reopened correctly. The subsequent APFS primary
optimization reuses matching 16 KiB blocks when at least half of a 256 KiB
or larger archive can be retained. It compares the complete staged file
with the intended archive before atomic replacement.

The final core suite passed 156 tests. In the additional repository test,
sparse edits, growth, truncation and a broad payload replacement produced
byte-for-byte correct primary and recovery archives. An open descriptor to
the former primary retained its original contents through every replacement.
The test also replaced a read-only primary in a writable directory as a
non-root user.

The ad hoc signed ARM64 QA 3 app uses the bundle identifier
`io.inotes.qa.v160.template3`, its own temporary library and a disconnected
updater. Its executable SHA-256 is
`f688a3cd22c42b9d38f4f043e10a4d4278c4acf91944ab1fdde7947ca1a407cf`.
Debug and Release type-checks passed for all 26 iPad app sources via
Mac Catalyst. This Mac has the Command Line Tools without an iPad simulator.

The final signed app and the baseline each processed eight edits one second
apart on copies of the same seed files on APFS, without a connected provider.
Each observation lasted 15 seconds and allowed the last autosave to finish
without a manual flush. A separate five-second idle check observed zero
additional replacements.

| Serialized library | Version | Completed local saves | Process bytes written | Average bytes/s | Highest sampled one-second write volume |
| --- | --- | ---: | ---: | ---: | ---: |
| 1,050,056 bytes | Build 2032 source | 8 | 16,842,752 | 1,122,850 | 4,210,688 bytes |
| 1,050,056 bytes | QA 3 | 3 | 61,440 | 4,096 | 20,480 bytes |
| 12,584,517 bytes | Build 2032 source | 8 | 201,392,128 | 13,426,142 | 50,348,032 bytes |
| 12,584,517 bytes | QA 3 | 2 | 25,174,016 | 1,678,268 | 12,587,008 bytes |

The total measured reduction was 99.64% for the smaller fixture and 87.5%
for the larger one. In the larger run, changes in encoded timestamp length
shifted the attachment bytes, so both saves used a full primary replacement.
The last save finished at 12.746 seconds. Both generations of both archives
reopened with their expected edits and attachment contents. All observed
QA 3 recovery files shared blocks with their former primaries. These numbers
measure macOS process I/O. Actual SSD writes and endurance depend on the
filesystem and device.

With Auto Save off, the same eight edits to the 1,050,056-byte seed produced
zero primary or recovery replacements and zero process-accounted writes over
15 seconds. The active app held edit 8 and a fresh reader saw edit 0. After
manual Save, edit 8 reopened in 18.584 ms and recovery retained edit 0.
The next five idle seconds produced zero writes. In a separate run, 32 Save
requests on a clean library made zero writes, and one dirty Save made the
new revision available to a fresh reader in 10.993 ms.

The mounted SwiftUI scene dispatched its single File → Save keyboard
command through the native menu. The app saved the edit and retained the
caret with Auto Save both on and off. Selecting File → Auto Save changed
the preference for a freshly opened store.

The final 500-stroke handwriting trial started with 40,000 points and added
20 characters and 20 native strokes. Trials ran in baseline, candidate,
candidate, baseline order. With automatic saving alone, each run observed
three automatic primary replacements, with two text events and two pen
lifts delivered while a write was pending. All trials reopened the expected
text, 520 strokes and lift endpoints.

| Native handler time (ms), range across two runs | Build 2032 source | QA 3 |
| --- | ---: | ---: |
| Typing with Auto Save on, p95 | 1.269 | 1.225–1.231 |
| Pen lift with Auto Save on, p95 | 0.202–0.203 | 0.213–0.226 |
| Pen lift with Auto Save on, maximum | 1.016–1.072 | 0.528–0.766 |
| Manual Save under input load, median | 35.930–36.145 | 0.011 |
| Manual Save under input load, p95 | 43.750–44.181 | 0.015–0.016 |

Manual Save timing measures how long the command occupies the UI thread.
The write continues in the background. Physical stylus input and visible
compositor latency require separate testing.

The first complete-suite attempt passed 1,384 native editor checks (429
diagram), scheduled saves and provider ordering, 32 equation, 9 shortcut
and 12 ruled-text checks. It then stopped at the workspace assertion for
the editor's leading inset after passively hiding the native sidebar.
The trace showed the sidebar marked collapsed while its former 189.5-point
inset still occupied the editor's leading edge.

A full repeat using the identical signed QA 3 executable and fresh temporary
notes passed in 181.3 seconds. It passed the original sidebar assertion,
1,384 editor and 2,392 workspace checks, along with all 33 PDF/ZIP checks.
Page templates and workbook defaults, 62 sheet-numbering/store checks,
the focused tag draft, provider ordering, manual and automatic saves,
backup integration and the updater configuration checks also passed.
The cause of the first sidebar failure remains undetermined. On 6 December
2026 the user tested templates, manual Save and Auto Save in this local
QA 3 build, confirmed they worked and authorized pushing the source and
publishing v1.6.0. All 89 frozen source, test, project and package files
matched the release working tree before the push.

The completed Standard scan was `ebc20952-02be-4913-bbf2-05f43706b6b1`
on the pre-1.6 source. Its single Medium finding and the regression check
are recorded under QA 1 above. The previously registered Deep scan
(`ee2d80fd-8347-4238-9fbf-68867725a44a`) still showed discovery at handoff.

## iNotes 1.5.1 / build 2032 — 5 December 2026

The user approved build 2032 after the public build 2031 smoke test found a
same-day backup rotation regression. Source
`50e0d907b03a0092e84496517fbe623ba953961e` was pushed to `main`. The fix uses
the device's backup time for calendar buckets when accepted filenames run
ahead of the clock. The strengthened rapid-write regression checks the
retained count after every write. Existing clock-rollback, future-file and
midnight tests cover the earlier backup protections.

The isolated ARM64 QA app from the same source passed three consecutive
backup, persistence and 33 PDF/ZIP check runs on macOS 27.2.1 (26B131), the
Mac that found the build 2031 failure. It used an optimized local executable,
pinned dependencies, verified Sparkle archive bytes, existing icon assets, a
separate bundle identity, a disconnected updater and temporary libraries.

[Native run 74](https://github.com/icode100/iNotes/actions/runs/47489262560)
passed 149 core tests, 1,372 Mac editor checks, 2,381 workspace checks and 33
PDF/ZIP checks. It verified the Mac disk image, compiled the iPad simulator app
and uploaded the development installer. The hosted runner used macOS 26.7.2
and Xcode 26.6.

Before signed publication, the downloaded development artifact matched its
GitHub SHA-256 digest and the enclosed DMG checksum. On macOS 27.2.1, the
read-only mount passed strict code signing and resource checks. The packaged
app reported build 2032 and passed backup rotation, persistence and all 33
PDF/ZIP checks on temporary libraries.

[Signed release run 30](https://github.com/icode100/iNotes/actions/runs/47492002812)
repeated the core and Mac suites, passed the five signature checks and
published build 2032 on the existing `v1.5.1` release. Both public feed URLs
returned the expected signed bytes before the workflow completed.

| Build 2032 public asset | Bytes | SHA-256 |
| --- | ---: | --- |
| Apple silicon DMG | 36,184,877 | `ad7177c59f806dffe2cbfd1d99bf5d47f8c9a91189e3e406a5a66b610182fecb` |
| DMG checksum file | 99 | `2a8c6ff80cfa0e7726d4516f5ebe5fe49069be4b48e4c734926a7614e05d5f61` |
| Signed Sparkle feed | 1,278 | `b30f0d74f3c35e03b1c898d65015e862f2742e23dcce7699556b6a531f743d1e` |

Independent downloads matched the published checksum and asset digests. Both
appcast URLs served identical bytes pointing to build 2032. Ed25519 checks
accepted the public feed and installer and rejected a modified feed, unsigned
feed, modified installer and different key. The original tag and the build
2028 through 2031 installers and checksums retained their GitHub identities and
digests. The read-only public mount passed disk integrity, code signing, ARM64,
resource and version checks. On macOS 27.2.1, the mounted app passed backup
rotation, persistence and all 33 PDF/ZIP checks. Verification used temporary
libraries and simulator compilation. [GitHub release](https://github.com/icode100/iNotes/releases/tag/v1.5.1)

## iNotes 1.5.1 / build 2031 — 5 December 2026

The user requested this same-version rebuild after reviewing the Standard
Security Scan's low-severity backup-retention finding. Source
`c02410a5225d3e48f101df66098b939746a5794d` was pushed to `main` on 5 December
2026. Daily and weekly retention now use the device's backup time. The writer
preserves unusually future-dated files outside managed history.

The local standalone runner passed 149 core tests in temporary directories.
The new tests cover future timestamps in both filename formats and a filename
rollover across UTC midnight. The existing rapid-write and clock-rollback
checks also passed. The sandboxed run hit macOS file-coordination errors.
Running the same test methods outside the command sandbox resolved those errors.

[Native run 72](https://github.com/icode100/iNotes/actions/runs/47485461623)
passed 149 core tests, 1,372 Mac editor checks, 2,381 workspace checks and 33
PDF/ZIP checks on macOS 26.7.2 with Xcode 26.6. It verified the mounted Mac
disk image and compiled the iPad simulator app. GitHub marked the workflow
failed because its final development artifact upload timed out after five
attempts. The signed workflow builds its installer from the reviewed source.

[Signed release run 29](https://github.com/icode100/iNotes/actions/runs/47487862173)
repeated the core and Mac suites, passed all five signature checks and
published build 2031 on the existing `v1.5.1` release. Both public feed URLs
returned the expected signed appcast before the workflow completed.

| Build 2031 public asset | Bytes | SHA-256 |
| --- | ---: | --- |
| Apple silicon DMG | 36,181,746 | `2e1fe17452362ef0f14082b1cd424e4b1130bf5f0e15676267d7092db3d581f4` |
| DMG checksum file | 99 | `1f76c7ca691e98f2174ef41908eab7abad9e893632df28d11ee51b2461620124` |
| Signed Sparkle feed | 1,278 | `d00a29a8a6c66bd69488d4d407a03f4496b08605f1b23f89be8ccbed500bef19` |

Independent downloads matched the published checksum and asset digests. Both
public feeds returned identical bytes pointing to the build 2031 installer.
The installer and feed passed Ed25519 verification against the project's
public key. The original tag and the build 2028, 2029 and 2030 installers and
checksums had the same GitHub identities and digests before and after the rebuild.
[GitHub release](https://github.com/icode100/iNotes/releases/tag/v1.5.1)

The read-only public mount passed disk integrity, strict code signing,
ARM64, build metadata and bundled resource checks on macOS 27.2.1 (26B131).
The independent signature probes rejected a modified feed, an unsigned feed,
a modified installer and a different key. The packaged
app's `--smoke-test` then failed the same-day backup rotation assertion.
Rapid writes can generate a filename slightly later than the current backup
time. Those newer copies qualify for recent retention, while an older
same-day copy still qualifies as the day's representative. This can leave
six same-day recovery copies. Hosted checks passed on the exact release
source. The local public smoke run stopped before PDF/ZIP verification.

The local follow-up uses the backup time for calendar buckets when accepted
filename timestamps run ahead of the clock. The strengthened rapid-write test
checks the retained count after every write. The local follow-up passed all
149 core tests, including the future-file and midnight regressions. The
[build 2032 record](#inotes-151--build-2032--5-december-2026) documents the
hosted and public verification of that follow-up.

## iNotes 1.5.1 / build 2030 — 28 November 2026

The user authorized publication of the Mac handwriting fixes from
`2ec83dd28c1d6d3906af16ad4ba540230a95dd00`. Native run 70 passed 147 core
tests, 1,372 Mac editor checks, 2,381 workspace checks and 33 PDF/ZIP checks.
It verified the mounted disk image and compiled the iPad simulator app.
[Native run 70](https://github.com/icode100/iNotes/actions/runs/46122568203)

Signed release run 28 repeated the core and Mac suites and passed the five
signature checks. It published the build-numbered installer, checksum and
signed feed. GitHub marked the run failed when its final latest-feed readback
exceeded the shared 120-second deadline. Independent downloads subsequently
returned identical signed bytes at both public feed URLs, each pointing to
the build 2030 installer. The release notes identify the exact source. The
original v1.5.1 tag and the build 2028 and 2029 installer and checksum assets
retained their original identities and bytes.
[Signed release run 28](https://github.com/icode100/iNotes/actions/runs/46124611496) ·
[GitHub release](https://github.com/icode100/iNotes/releases/tag/v1.5.1)

| Build 2030 public asset | Bytes | SHA-256 |
| --- | ---: | --- |
| Apple silicon DMG | 36,181,482 | `e79542865dfba49317855730cfbe92bf70e7980f1c0b75621ccec9136a67aee0` |
| DMG checksum file | 99 | `660153cb18c58440f1998fcab1dfa74afd996efcc179f50c19f8a694ed6f4e66` |
| Signed Sparkle feed | 1,278 | `96cc4c8ec333abbfa2da6ba7ddadcbaf26ae85c925b990799d804188332b570e` |

Independent Ed25519 checks accepted the public feed and installer and rejected
a changed feed, an unsigned feed, a changed installer and a different key.
The read-only mounted download contained the ad hoc signed ARM64 production
app `io.inotes.app`, version 1.5.1, build 2030, with the expected updater key
and feed. It passed persistence and all 33 PDF/ZIP checks on temporary notes.

See the [local handwriting measurements](#mac-cursive-handwriting-fixes-local-qa--28-november-2026)
for the input replay, redraw, pen-lift and autosave timings. Physical tablet
and driver behavior remain unmeasured.

## iNotes 1.5.1 / build 2029 — 28 November 2026

The user requested a same-version rebuild for windowed page navigation.
Native run 68 passed on `9e0337d69fae6139d965de23e4776be2cd420b22`,
including 146 core tests, 1,333 editor checks (429 diagram), 32 equation,
9 shortcut, 12 ruled-text, 2,381 workspace and 33 PDF/ZIP checks. It verified
the mounted Mac installer and compiled the iPad simulator target.
[Native run 68](https://github.com/icode100/iNotes/actions/runs/46108532632)

Signed release run 27 repeated the core and Mac suites with those counts.
The installer, checksum and new signed feed were published to the existing
1.5.1 release. The final workflow readback of the versioned feed timed out at
120 seconds, so the run is marked failed. The original tag still identifies
build 2028.
[Signed release run 27](https://github.com/icode100/iNotes/actions/runs/46109418594)

Independent downloads after the timeout returned byte-identical latest and
versioned feeds. Both pointed to the build 2029 installer. Its SHA-256 matched
the published checksum. Ed25519 verification accepted the feed and installer
with the project's public key and rejected a modified feed, an unsigned feed,
a modified installer and a different key. The build 2028 installer and its
checksum retained their GitHub asset IDs and matched their pre-release bytes.
[GitHub release](https://github.com/icode100/iNotes/releases/tag/v1.5.1)

| Build 2029 public asset | Bytes | SHA-256 |
| --- | ---: | --- |
| Apple silicon DMG | 36,155,530 | `a43a426e5482962d71fa76456ab02ab0f7f0e5b1d631f11961c34bcd7314dbf9` |
| DMG checksum file | 99 | `87858d3e8e73f69766f3dbf5658e6e00022dd604ee3e1b1df41dd85fecbad559` |
| Signed Sparkle feed | 1,278 | `2b1921493bf3973aeecf0d0bfce54429e83c0dacccac39c9eada19cf64fab319` |

The read-only mounted download contained the ad hoc signed ARM64 app
`io.inotes.app`, version 1.5.1, build 2029. It passed the persistence smoke
test and all 33 PDF/ZIP checks using temporary notes. The footer resize and
drag results below came from automated Mac fixtures. Manual acceptance on
this build and physical iPad testing were not recorded.

## Windowed page navigation rebuild — 28 November 2026

An isolated Mac window at 75% zoom exercised the footer at 940 and 1,600
points wide. The first candidate, `91aae6d`, stopped at the narrow-window
assertion. The footer controls began 17 points above the bottom edge, but
the background view reported 748 visible points. The editor was only 508
points tall. The correction explicitly clips the background view and its
paint to the scrollbar lane. The fixture retains the original visible-area
assertion, checks a rendered pixel and verifies stacking below the native
scrollbar.

On the first candidate the local standalone suite passed 146 tests after
two sandboxed runs encountered filesystem errors in their temporary fixtures.
The native run passed 1,335 editor checks, 32 equation checks, 9 shortcut
checks and 12 ruled-text checks before the footer assertion. A separate local
export run passed 33 PDF/ZIP checks.

Hosted Native run 67 reproduced the same failure at 940 points wide. Its
backing reported 622 visible points, the editor was 382 points tall and the
controls began 17 points above the window edge. The run had passed 146 core
tests and 1,333 editor, 32 equation, 9 shortcut and 12 ruled-text checks.
[Native run 67](https://github.com/icode100/iNotes/actions/runs/46108318189)

On the clipped source, `9e0337d69fae6139d965de23e4776be2cd420b22`,
the local instrumented fixture passed 334 checks on macOS 27.2.1. The visible
backing measured 17 points, had an opaque center pixel, and sat between the paper
and the native overlay scroller. Pinning, collapsing and widening the window
removed it. The fixture also dragged the native scrollbar with the bar open,
collapsed and pinned. The release-mode QA executable passed 1,335 editor, 32
equation, 9 shortcut, 12 ruled-text, 2,381 workspace and 33 PDF/ZIP checks
with disposable notes. Separate workspace and export invocations also passed.

## Mac cursive handwriting fixes, local QA — 28 November 2026

The isolated Handwriting QA app uses a separate identity, an independent
notebook with a blank page and a page of 500 synthetic strokes, and a disabled
updater. The following measurements used optimized Mac code and temporary
notes on macOS 27.2.1 (ARM64). The comparison used the build 2029 fixtures
described below.

- The private AppKit tablet replay preserved all 4,128 supplied down and
  movement samples, including 1,056 light-pressure samples. Pen, Pencil,
  Brush and Highlighter recorded both the 12-point final flick and the
  8-point down-to-up stroke at their exact lift locations. Stationary taps
  still made one dot. The native checks covered a positive release pressure,
  zero-pressure fallback, a sub-threshold final movement and rejected edits.
- With 192 stored strokes, median clipped redraw time fell from 18.60–18.69
  ms to 0.224–0.227 ms. All 240 original redraws exceeded 16.67 ms and all
  240 candidate redraws finished within it. Native bitmap comparisons at
  three zoom factors matched the reference renderer, including translucent
  overlaps, pressure, dash phase, moved geometry and the page pattern budget.
- The 20-lift native benchmark measured medians of 0.09, 0.09 and 0.13 ms
  with 1, 100 and 500 existing strokes. On the 500-stroke page the original
  median was 53.55 ms, and the 95th percentile fell from 57.81 to 0.14 ms.
  Explicit synchronous save took 27.41 ms at the median on that page.
  Each size reopened with the expected ink. A separate archive test at the
  64 MiB limit accepted the stroke that fit and rejected the next one.
- With 500 strokes and a 120 Hz input timer, the median interval between
  main-thread callbacks spanning autosave completion fell from 59.24 ms
  to 8.35 ms (6.39–10.17 ms in five candidate trials). Every delivered
  sample reached the stroke. A queue-gated native fixture verified newer
  edits survive an older save receipt, explicit save and quit wait for
  pending writes, a busy provider leaves local saving available, and an
  external file modification is reported with local edits still dirty.
- A separate fixture mounted the normal SwiftUI workspace and AppKit editor,
  added eight strokes to a 500-stroke page, and measured 0.23–0.28 ms inside
  the lift handler. It verified all eight final positions, undo and redo,
  the existing typed text, native editor identity and the full set of
  508 strokes after reopening the autosaved archive.

The final standalone suite passed 147 core tests. The ad hoc signed local QA app
passed 1,374 native editor checks, 2,381 workspace checks, 32 equation
checks, 9 shortcut checks, 12 ruled-text checks, and 33 PDF/ZIP checks.
The scheduled save, store, updater, hierarchy and backup checks also passed.
All 25 iPad app source files type-checked in Debug and Release against the
Mac Catalyst UIKit/PencilKit SDK. The iPad simulator and physical hardware
were not exercised. The pen timings measure the Mac input and rendering
paths with synthetic events. Physical tablet delivery and on-screen latency
remain unmeasured.

## Mac cursive handwriting investigation on build 2029 — 28 November 2026

The user reported intermittent skips while writing in cursive. These tests
used the Mac ink code from `9e0337d69fae6139d965de23e4776be2cd420b22`,
synthetic input and temporary notes on macOS 27.2.1 (ARM64).

- **Stroke endings.** A private AppKit replay mixed tablet-point events with
  drags. All 4,128 supplied down and movement samples across 32 strokes
  retained their positions and pressures, including 1,056 light-pressure
  samples. When the lift was 12 page points past the last drag, Pen, Pencil,
  Brush and Highlighter each stopped 12 points short. An 8-point down-to-up
  movement with no intervening drag produced a dot. Straight Line retained
  the lift in both cases.
- **Painting while writing.** An optimized harness drew a moving Pen stroke
  into a clipped 800 × 400 bitmap at 1×. Each previously completed stroke
  had 96 points. Two passes in opposite order each measured 120 redraws per
  condition. Median redraw time was 0.10 ms on an empty page, 4.75–4.80 ms
  with 48 strokes and 18.60–18.69 ms with 192 strokes. All 240 redraws in
  the last condition exceeded the 16.67 ms budget for a 60 Hz frame.
  The renderer visits the existing strokes even when the dirty rectangle
  covers only the pen tip. In a separate bitmap check, a complete 321-point
  looped stroke produced one connected trail at both tested pressures (0.05
  and 0.6), with Fine and Extra Fine Pen at four scales from 0.5× to 2×.
- **Work at pen lift.** With 1, 100 and 500 existing 64-point strokes,
  adding a 64-point stroke took a median of 0.22, 10.38 and 53.55 ms.
  The 95th percentile on the 500-stroke page was 57.81 ms. Each condition
  used two warmups and 20 measured lifts. The native handler registered undo
  and called the page's normal store update, which validates the change and
  measures both versions of the page for the archive size limit. Nearly all
  the measured lift time was inside that update. Explicitly flushing the
  500-stroke fixture to disk took a further 28.67 ms at the median in a
  separate measurement. Each saved page matched the ink after reopening.
- **Autosave during the next stroke.** After a pen lift scheduled the usual
  650 ms autosave, a main-thread timer supplied movement at 120 Hz for the
  next 0.88-second stroke. Five measured trials followed one warmup for each
  page size. On the page seeded with 500 strokes, the median interval between
  callbacks spanning the save was 59.24 ms (range 49.01–65.30 ms). On the
  page seeded with one stroke, it was 7.85 ms. Outside the save, typical
  intervals were 8.33 ms on both pages. Every supplied point was retained.
  The timer itself paused with the main thread, so this test cannot count
  any points a real tablet or macOS might queue or combine during the pause.

The replay establishes an application-side loss of the final movement when
it arrives only at lift. The timings measure main-thread work that can delay
visual feedback on fuller pages. Physical tablet and driver delivery, visible
screen latency and the cause of the user's particular skips remain unmeasured.

## iNotes 1.5.1 / build 2028 published and verified — 27 November 2026

The user requested publication as 1.5.1. The release tag identifies
`f40ed27b4463c06c11494f7332c2ac8777a56fb8`. Native run 65 passed 146 core tests,
1,333 editor checks (429 diagram), 32 equation, 9 shortcut, 12 ruled-text, 2,355
workspace and 33 PDF/ZIP checks and compiled the iPad simulator target. Signed
release run 26 repeated the core and Mac suites with the same counts and published
the Apple silicon disk image, checksum and signed update feed.
[Native run 65](https://github.com/icode100/iNotes/actions/runs/46033541976) ·
[Signed release run 26](https://github.com/icode100/iNotes/actions/runs/46036254033) ·
[GitHub release](https://github.com/icode100/iNotes/releases/tag/v1.5.1)

The isolated Mac candidate before the native formatting rejection checks passed
1,333 editor, 32 equation, 2,355 workspace and 33 PDF/ZIP checks. The first run on
the release source passed 1,335 editor checks, including formatting rejection and
retryable Mac undo. It then reached the five-second limit entering Full Page with
the heading and page navigation hidden. The native navigation owner stayed the
same and generation 2 still had a pending completion. A second run of the
identical binary passed the editor checks and stopped while waiting for the
initial Docked Full Page transition to settle. Neither exact-source local run
completed the workspace suite. A subsequent workspace-only run also stopped at the
initial Docked transition.

The standalone suite passed 146 tests. All 25 Swift sources in the iPad target
passed separate local Debug and Release type-checks against Mac Catalyst UIKit and
PencilKit for iOS 17. No manual acceptance run on 1.5.1 or physical iPad, Pencil
or IME result was recorded.

| Build 2028 public asset | Bytes | SHA-256 |
| --- | ---: | --- |
| Apple silicon DMG | 36,149,301 | `f1f73249c0fc7b32de16080d5592a72d1a3e1038b1e98fb037ec954ce3093c15` |
| DMG checksum file | 89 | `c438b805bebaefdd9802121c9026b24cd500e5e0f1a312276c5103111a89968b` |
| Signed Sparkle feed | 1,268 | `047b6e56173215760b4b90e4272771b431f0adca3910d49dc99e13bc40308006` |

Independent public downloads matched the published checksum and GitHub asset
digests. The versioned and latest feeds matched on the first read and advertised
the verified enclosure. The Ed25519 checks accepted the feed and installer and rejected four
tampering cases. The read-only mounted ARM64 app passed its smoke test and all 33
PDF/ZIP checks with temporary notes. The executable contained the floating toolbar
customization, text size and selection appearance labels. Its ad hoc signed
`io.inotes.app` bundle contained 106 regular files totaling 47,118,139 bytes. The
12,151,120-byte executable had SHA-256
`d92d2342a3a87447821ac1b2d753c6c0044c4fbf528a0a9c815ea464f81c8208`.

## iNotes 1.5.1 formatting and floating toolbar candidate — 27 November 2026

The local standalone suite passed 146 tests with disposable files. It exercised
archive and clipboard format selection, reopening and importing colored objects,
preservation of original image bytes, and atomic rejection of invalid colors and
label sizes. A separate offscreen AppKit fixture exercised caret typing, selected
text resizing across bold and regular fonts, explicit white text, and Undo/Redo.
An isolated SwiftUI host passed 14 floating-toolbar checks covering visibility
preferences, empty-toolbar recovery and restoring the default buttons.

## iNotes 1.5.0 / build 2027 published and verified — 27 November 2026

The user approved publishing the isolated Page Strip QA changes as another
build of 1.5.0. The release source is
`af0e168d6af21cfc692ff3aa626924b08858cea3`. Native run 63 compiled
the iPad simulator target and passed 144 core tests, 1,304 Mac editor checks (429 diagram), 31 equation,
9 shortcut, 12 ruled-text, 2,323 workspace and 33 PDF/ZIP checks.
[Native run 63](https://github.com/icode100/iNotes/actions/runs/46026018264)

Signed release run 25 repeated the core and Mac suites with the same counts.
It published the build 2027 DMG, checksum and signed Sparkle feed on the
existing 1.5.0 release. Independent downloads confirmed that both earlier
installers and their checksum files retained their GitHub asset IDs and
digests. The original annotated tag still points to build 2025 at
`795513689e7d759a56dc141ddbdd87368461bdab`.
[Signed release run 25](https://github.com/icode100/iNotes/actions/runs/46028849332) ·
[GitHub release](https://github.com/icode100/iNotes/releases/tag/v1.5.0)

| Build 2027 public asset | Bytes | SHA-256 |
| --- | ---: | --- |
| Apple silicon DMG | 35,984,283 | `ffbb2346bf8dc4e82683201fca41634e897faddad5e2f638760d27a3baaf61fe` |
| DMG checksum file | 99 | `d3246b90d3ed3038d8c54c92cd9ea9341832328b8fc85a0fdec9437906472dd5` |
| Signed Sparkle feed | 1,278 | `b8956428b947bb1d7e0032ea60464240ac4964bdb44d4b4294615a1bddd8b9c1` |

The installer matched the public checksum. The versioned and latest feeds
matched each other and advertised the build 2027 DMG. Independent Ed25519
checks verified the feed and installer and rejected four tampering probes.
The read-only mounted ARM64 app passed the smoke test and all 33 PDF/ZIP
checks with disposable notes. The executable contained the workbook PDF and
ZIP menu labels. The check for withdrawn EPUB menu and renderer markers
found none. Its ad hoc signed `io.inotes.app` bundle
contained 106 regular files totaling 46,370,283 bytes. The
11,403,264-byte executable had SHA-256
`5ad04c50ef1fe514c7ea04de54483a4faa13a9f3496dd9cf5999e4025d1b7936`.

## Build 2027 candidate — hosted Native run 62

Native run 62 tested `5db5c27a38de9fb95b7fedcc34ecc7578548a209`.
The Apple silicon app built and 144 core tests, 1,304 editor checks, 31
equation checks, 9 shortcut checks and 12 ruled-text checks passed. The
workspace test stopped when it could not find the zoom controls by walking
the offscreen window's accessibility tree. No zoom button was pressed at
that point. Installer verification, iPad compilation and publication were
not reached. The earlier local Page Strip QA app and its accessibility
measurements are recorded separately below.
[Native run 62](https://github.com/icode100/iNotes/actions/runs/46023328745)

The follow-up fixture measures the mounted zoom controls and page-group arrows
with passive probes. It sends mouse-down and mouse-up to its own window and
checks the resulting zoom, enabled limits and selected page. The probes are
present only in the fixture environment. The local accessibility checks below
remain separate evidence.

## Build 2027 corrected fixture — local Full Page observations

On the release source, the mounted zoom and page-group mouse checks passed.
The full local suite later reached its five-second deadline on Full Page exit
generation 9. One native completion was pending, the navigation owner was
stable, and the measured viewport was 16.5 points wider than its prior
completed width. A fresh run of the same source and a fresh run of the
previously approved Zoom Buttons QA app both stopped while waiting for the
initial Docked Full Page transition to reach quiescence. These runs did not
complete the local suite. The earlier isolated Page Strip QA app passed the
full local suite on its original source as recorded below.

## Long-topic page navigation — local development QA, 27 November 2026

At 720 points wide with page 20 of 128 selected, the previous Mac footer
clipped the outer page numbers. Seven offscreen renders of the replacement
covered 320–1,100-point widths in light and dark appearances, with pinned
and hover navigation. All visible numbered targets fit inside the footer,
aligned with Add Page and stayed clear of the zoom controls. The page-number
strip had no horizontal scrollbar. A 49,000-page case showed all five digits
on page 48,152 and its neighbors.

The local core suite passed 144 tests. All 25 iPad target sources type-checked
in debug and release against the Mac Catalyst UIKit SDK.

The isolated Page Strip QA app passed 1,306 editor, 2,314 workspace and
33 PDF/ZIP checks on macOS 27.2.1. The native workspace fixture resized a
14-page topic, navigated both ways in a 104-page topic, zoomed the selected
page and added page 105. A separate compact-window accessibility check opened
Browse pages from the lone current badge and dismissed it while keeping page
100 selected. The QA notebook for manual testing starts at page 20 of 120.

## Zoom buttons — local development QA, 27 November 2026

Offscreen Mac renders of the page bar at its 252-point minimum expanded zoom
width and its 306-point maximum showed both step buttons and a continuous
slider in light and dark appearance. The percentage field, range label and
both fit buttons fit alongside the track at both widths.

An isolated 320-point Mac window opened the compact zoom popover. Native
accessibility presses stepped from 100% to 120% and back while the popover
stayed open. Separate checks pressed the page and defaults controls at
fractional zoom, at both manual limits and from a fitted 5% scale. The
slider's accessibility adjustment retained its one-percentage-point step.
The local core suite passed 144 tests. The 25 iPad target sources type-checked
in debug and release against Mac Catalyst UIKit.

The isolated Zoom Buttons QA app (`io.inotes.qa.zoombuttons.20261127`)
passed 1,306 editor, 31 equation, 12 ruled-text, 9 shortcut, 2,285 workspace
and 33 PDF/ZIP checks on macOS 27.2.1. Mounted page controls preserved
per-page zoom, stepped from Fit Width, and disabled the outward button at each
manual limit. In the defaults form, button changes stayed in the draft until
Save. This was local QA before publication.

## Themed workbook PDF and page navigation — earlier isolated QA, 27 November 2026

The user requested a same-version rebuild with the scrollbar and PDF changes.
The following measurements cover the earlier isolated QA app, which also
contained an EPUB export prototype withdrawn before publication.

The standalone core suite passed 145 tests. The native export suite passed
33 PDF/ZIP checks and 28 EPUB checks against disposable notebooks. It sampled
paper and foreground colors on the workbook cover, chapter divider and topic
heading in Ruby Hills (dark) and Pastel Mint. Poppler renders of both PDFs
were also inspected visually.

EPUBCheck 5.4.0 reported zero errors and zero warnings on the workbook,
chapter and nested-topic EPUBs produced by the app. Native checks covered
reading order, nested table of contents, packaged resources, escaped Unicode
text, formatting, and cancellation with an existing destination. A WebKit
preview of the extracted workbook showed the image, handwriting, diagram
and formatted text. Apple Books import and physical iPad reading remain
unverified.

The shared iPad sources type-checked in debug and release against Mac Catalyst
UIKit. The local host did not have the iPad simulator SDK.

The native Mac fixture dragged the horizontal scrollbar knob and measured the
change in the visible page's horizontal position with the footer collapsed,
revealed and pinned. It repeated all three cases in a regular window, in
Full Page and under window-scoped full-screen notifications. The fixture used
window-local mouse events and a persistent native scrollbar. A separate
offscreen check exercised both overlay and persistent scrollbar styles at
35%, 100%, 220%, Fit Width and Fit Page. On this Mac, the reported clearance
was 17 points during horizontal overflow and zero when the page fit.

The isolated Apple silicon QA app (`io.inotes.qa.exportnavigation.20261127`)
passed 1,306 editor checks, 31 equation checks, 12 ruled-text checks, 9
shortcut checks and 2,274 workspace checks on macOS 27.2.1, followed by
the store, backup and export suites. Its executable SHA-256 is
`c2cf303073aa2f0b08a33633073923fb6a721eba285aef8aa33eaa66a87534d7`.
These results apply to the local QA build.

## iNotes 1.5.0 / build 2026 published and verified — 27 November 2026

The same-version rebuild uses source
`dbc5704e008dd051484076c34565157bb10d56cc` and the build-specific installer
`iNotes-1.5.0-build2026-arm64.dmg`. The original version tag identifies
build 2025 at `795513689e7d759a56dc141ddbdd87368461bdab`.

The hosted run compiled the iPad simulator target and passed 144 core tests,
1,304 Mac editor checks (429 diagram), 31 equation, 12 ruled-text, 9 shortcut,
2,241 workspace and 25 PDF/ZIP checks on the rebuild source.
[Native run 59](https://github.com/icode100/iNotes/actions/runs/45965423493)

Signed release run 24 repeated the core and Mac suites with the same counts,
published the build-numbered installer and checksum, then updated the signed
Sparkle feed. Independent downloads confirmed the original build 2025 installer
and checksum retained their GitHub asset IDs and SHA-256 digests. Release ID
`460279787` and the original annotated tag were also preserved.
[Signed release run 24](https://github.com/icode100/iNotes/actions/runs/45969254520) ·
[GitHub release](https://github.com/icode100/iNotes/releases/tag/v1.5.0)

| Build 2026 public asset | Bytes | SHA-256 |
| --- | ---: | --- |
| Apple silicon DMG | 35,932,820 | `7d76d0c21a43576c3a768250497b2c0d72549e786633150201aaddf7a176683b` |
| DMG checksum file | 99 | `f883d561fb0c14ae7098e0aa9dd400e2d6db3880b2d6d82ffb7556ea1c99e4ea` |
| Signed Sparkle feed | 1,278 | `97f9da68555c0eb154127348c01022d77e0aec725ebed5f8722b256768e1ab10` |

The installer matched the published checksum. The latest and versioned feeds
matched on the first read and pointed to the build 2026 DMG. Ed25519 checks
verified the feed and archive and rejected all four tampering probes. The
read-only mounted ARM64 app passed the production bundle checks and a smoke
test with temporary notes. The ad hoc signed bundle `io.inotes.app` contained
106 regular files totalling 46,280,651 bytes. Its 11,313,632-byte executable
had SHA-256 `49ccdc10fd73e0d1310e7dd1bed57988e1b98bb623df8708a1b2be66aa4bfc5b`.

## Zoom slider tick marks — local QA, 27 November 2026

The user tried the isolated slider QA build and approved publishing the fix
as a new build of version 1.5.0 on 27 November 2026.

In build 2025 the page bar and Notebook defaults each requested 376 native slider
positions from 25% through 400%. Offscreen Mac renders reproduced the dense
row of tick marks below the track. The updated shared zoom control matched a
continuous native slider pixel for pixel at 120 and 260 points wide in both
light and dark appearances. Its native accessibility increment and decrement
moved from 100% to 101% and back, matching the released stepped control.
Dragging rounds to whole percentages. The adjacent percentage field still
accepts fractional values independently. The offscreen accessibility fixture
could not focus the slider for an arrow-key test.

Isolated QA build 1 (`io.inotes.qa.zoomslider.20261127`) passed the Mac
suite on macOS 27.2.1, including 1,306 editor, 2,241 workspace and 25 PDF/ZIP
checks. The shared iPad sources type-checked in debug and release against
Mac Catalyst UIKit. The iPad simulator SDK was unavailable on this host.

## iNotes 1.5.0 / build 2025 published and verified — 27 November 2026

[Native run 57](https://github.com/icode100/iNotes/actions/runs/45955599647)
passed on `795513689e7d759a56dc141ddbdd87368461bdab`. It compiled the
iPad simulator target and passed 144 core tests, 1,304 native Mac editor
checks (429 diagram), 31 equation, 12 ruled-text, 9 shortcut, 2,241 workspace
and 25 notebook PDF/ZIP checks. The local records below describe the
separately built QA apps and their manual and automated coverage.

[Signed release run 23](https://github.com/icode100/iNotes/actions/runs/45957266875)
repeated the Mac and core suites on the tagged source with the same check
counts. It verified the mounted installer, signed the update and published
the Apple silicon DMG, its SHA-256 checksum and the Sparkle appcast.
[GitHub release](https://github.com/icode100/iNotes/releases/tag/v1.5.0)

Independent downloads matched the sizes and SHA-256 digests reported by
GitHub. The downloaded installer matched its published checksum. The latest
Sparkle feed matched the versioned feed on the first read. The Ed25519 checks
verified the feed and installer and rejected a modified feed, an unsigned
feed, a modified installer, and a signature checked against a different key.

| Public asset | Bytes | SHA-256 |
| --- | ---: | --- |
| Apple silicon DMG | 35,925,649 | `7e51933cd2a61dedc971bc68beeaee18616abdabd2c5e21deb0b3a9e6e0da66d` |
| DMG checksum file | 89 | `f8101340ec0d36cef7121d8ccc2af8f4380fef3ceda6e9989179c3142801e003` |
| Signed Sparkle feed | 1,268 | `8463d0e35d91d01de8c5b22d4e710644816df7d26803d4bc183f7ef27bddd4b9` |

The read-only mounted installer passed the production bundle checks and
a smoke test using temporary notes. The ad hoc signed ARM64 app has bundle
ID `io.inotes.app`, version 1.5.0 and build 2025. Its 106 regular files
totalled 46,266,715 bytes. The executable was 11,299,696 bytes with SHA-256
`688c3ce882b65aa4a6a63f8ef7f630b34a6adad2d21cf660ef11bcb2fe03728b`.

## Typed zoom and single-PDF workbook export — local QA, 27 November 2026

The user tried isolated QA build 2, reported that it worked, and approved
publication of version 1.5.0 on 27 November 2026.

The isolated ARM64 Mac app is QA build 2, `io.inotes.qa.workbookpdf.20261127`,
with temporary notes and a disconnected updater. On macOS 27.2.1 this bundle
passed 1,306 native editor checks (429 diagram), 31 equation, 9 shortcut,
12 ruled-text, 2,241 workspace and 25 notebook PDF/ZIP checks, plus store,
updater and backup integration. Its strict ad hoc signature passed verification.
The executable SHA-256 is
`b82ef1f5a6c7ff82f871be7bdfa748ee66fe4e18358ed9a71be51dca1d96a209`.

The standalone core suite passed 144 tests. Export planning covers saved page
order, empty workbooks and chapters, skipped Trash, and nested topics whose
first note belongs to a descendant. The existing chapter/topic PDF and ZIP
fixtures also ran against the extended export planner.

The Mac export fixture writes `Compiler Design.pdf` and reopens it with PDFKit.
Its nine pages comprise a cover, three numbered chapter dividers, and five
notes. The fixture checks the bookmark destinations, searchable note text,
room above the original note for the topic and subtopic headings, and the
absence of a repeated heading on the next page. It cancels a second export
after the cover and checks the previously saved PDF byte for byte.

The exported fixture was rendered separately with Poppler. The cover and
first divider showed the workbook and chapter titles. The first topic note
retained its image, ink and diagram below the heading. On the nested note,
“Top-down Parsing” appeared above “Predictive Parsing” and the original text
started below both. PDFKit found both headings by name. PDFium and pdfminer
extracted both in reading order. The pypdf plain-text extractor added spaces
within the ancestor heading.

The native footer fixture types `127.5%`, checks that the page holds its scale
while typing, and commits with Return. It checks Escape, out-of-range input,
and applying `75` when focus moves away. Both the footer and Notebook defaults
use the same percentage field. In this checkout the iPad target’s 25 Swift
sources passed DEBUG and release type-checking against the iOS 17 Mac Catalyst
UIKit SDK. The iPad simulator SDK is unavailable on this host.

## Per-page zoom and Full Page controls — local QA, 27 November 2026

The isolated Mac app uses bundle ID `io.inotes.qa.pagezoom.20261127`, QA
build 1, temporary notes and a disconnected updater. The standalone core
suite passed all 142 tests with temporary-folder access. An earlier restricted
run reported 25 fixture failures while creating temporary backup and storage
files. The final QA executable's SHA-256 is
`6fcb23472df1b6de78f4e49df56756d64ac546de67f4828cb7bb7eb6fb6d9203`.
Its optimized ARM64 binary and strict ad hoc signature passed verification.
The complete macOS 27.2.1 run passed 1,306 native editor checks (including
429 diagram), 31 equation, 9 shortcut, 12 ruled-text, 2,232 workspace and
13 notebook PDF/ZIP checks, plus store, updater and backup integration.

The zoom fixtures use the native editor and the bottom page bar. They switch
from a page at 118% to one at the factory 100%, select both fit modes, return
to the first page, and reopen the temporary library. They also check a new
150% default, migration of saved pen and paper preferences, and that the fit
buttons show the selected mode. A separate AppKit fixture fitted a 20,080-point
page at about 1.99% and checked centering in a clipped viewport.

The window fixture inspects the enabled state, visibility and center hit
target of each native Close, Minimize and Zoom button before, during and after
windowed Full Page. The floating exit fixture exercises Full Page, native full
screen and both together. It records the native toggle request on the owning
test window and simulates the exit notification without switching macOS Spaces.
The fixtures check the selected page, content, caret, undo manager and zoom.

All 25 app sources in the iPad target type-checked in DEBUG and release
configurations against Mac Catalyst UIKit and PencilKit for the iOS 17 target.
The local Command Line Tools installation lacks the iPad simulator SDK.
Physical trackpad, Pencil, iPad runtime and interactive macOS Space transitions
remain manual checks.

## iNotes 1.4.2 / build 2024 published and verified — 26 November 2026

[Native run 55](https://github.com/icode100/iNotes/actions/runs/45808324178)
passed on `f21afe8db77b4df8ee3e3aaabd19afebaf0c8a93`. The macOS
26.7.2 runner passed 142 core tests, 1,299 native editor checks
(429 diagram), 31 equation, 9 shortcut, 12 ruled-text, 2,170 workspace
and 13 notebook PDF/ZIP checks. It verified the Mac disk image and compiled
the iPad simulator target. An isolated native run from the same source on
macOS 27.2.1 passed 1,301 editor and 2,170 workspace checks, as well as
the notebook exports and storage regressions. The user's hands-on approval
applies to isolated 1.4.1 QA build 1. Native full-screen coverage in the
fixture uses the window's notification state.

[Signed release run 22](https://github.com/icode100/iNotes/actions/runs/45810819768)
passed the native suite on the tagged source, verified the mounted installer
and signed updates, and published all three assets to the
[GitHub release](https://github.com/icode100/iNotes/releases/tag/v1.4.2).
Independent public downloads matched the GitHub asset sizes and digests.
The latest Sparkle feed matched the versioned feed on the first read.
The downloaded installer matched its checksum. The valid feed and DMG passed
verification. The checker rejected a changed feed, an unsigned feed,
a changed archive and a signature checked against the wrong key.

| Public asset | Bytes | SHA-256 |
| --- | ---: | --- |
| Apple silicon DMG | 35,828,588 | `49eae6bd4f32c69fc8e48231e8d11fd49cea0202afe12634415bf7bdc46218a3` |
| DMG checksum file | 89 | `58247e2f802b7c49a6a50ad6d01c1231a4c21e98f5a15ed2c466feb85c46cdf4` |
| Signed Sparkle feed | 1,268 | `8a0101667d36a4d1a3d1d4ac285850e8b027bf2482fa896452803bf0f4b40f4a` |

Mounted read-only, the production app passed signature and resource verification
and a smoke test with temporary notes. The ARM64 bundle used `io.inotes.app`,
version 1.4.2/build 2024, ad hoc app signing and the production update key.
Its 106 regular files totalled 45,830,539 bytes. The executable was 10,863,520
bytes with SHA-256 `f8b775a9333ff2cb57fffa3945024009f0a133cf00d8433d47ac01ffa9ff9ec5`.

## Page navigation release follow-up — 26 November 2026

An instrumented offscreen run of the original windowed sequence (browse,
close, then pin) observed the footer controls and saved pin preference
ready while the native editor was still 508 points high. The first native
scroll-frame change arrived 22 ms later at 458 points, exactly 50 points
shorter. The same ordering occurred in Full Page and the native full-screen
notification fixture. The original release log lacks the frames needed to
attribute its failure to that timing.

The revised check observes a native frame change on the same scroll view,
the reservation spacer mounting or disappearing, and completion of navigation
callbacks before it compares the geometry. It keeps the five-second bound
and footer tolerance, checks that unpinning restores the viewport, and
records the first changed frame and the relevant rectangles on failure.

[Native run 54](https://github.com/icode100/iNotes/actions/runs/45806342738)
at `14c1480e02b1616670765c2b9c26346b7db15d4b` then recorded the windowed
host growing from 622 to 636 points during the check. The editor's top
remained at 240. After pinning, its bottom met the top of the reserved
50-point footer at 586. Its height fell by 36 points because the host had
gained 14. The check failed its fixed-host assumption before iPad
compilation. No release tag or build was allocated for this Native run.
The follow-up checks the original editor insets against the current host
bounds and requires the editor, reserved spacer and visible footer to meet.
A regression uses the hosted measurements, including rejection of the
transient displaced editor frame and a missing reservation.

A preliminary local diagnostic revision passed the footer checks and later
timed out at the existing five-second native callback boundary when
establishing an earlier Full Page session (generation 28). The callback
deadline and original regression remain in place.
The subsequent local run from `14c1480` completed 1,301 editor, 2,169
workspace and 13 notebook PDF/ZIP checks on macOS 27.2.1. The 142 core
tests also passed.

## Unpublished 1.4.1 / build 2023 — 26 November 2026

[Native run 53](https://github.com/icode100/iNotes/actions/runs/45794540819)
passed on source `164868ff1f9412f13fb90158c3372c6bd7f4bd82`, including the
Mac installer and iPad simulator build. It recorded 142 core tests, 1,299
native editor checks (429 diagram), 31 equation, 9 tool-shortcut, 12
ruled-text, 2,158 workspace and 13 notebook PDF/ZIP checks.

[Release run 21](https://github.com/icode100/iNotes/actions/runs/45802621276)
built the Mac DMG from that same source. The windowed workspace fixture
stopped at the comparison between the native editor viewport and the pinned
page footer. The log retained the assertion message but did not include the
actual frame measurements. Ed25519 signing and publication were never reached.
The `v1.4.1` tag and build 2023 remain reserved.

## Bottom-edge page navigation — local QA, 26 November 2026

The 1.4.1 QA build uses the separate bundle ID
`io.inotes.qa.notebook.navigation.20261126`, build 1, a disposable copy of
the previous QA notebook and a disconnected updater.
The user approved pushing the source after this QA build. The packaging
candidate uses version 1.4.1 and build 2023.

The native fixture opened the page bar from the bottom edge of the window,
including below the visible sidebar. It checked the tracking area, footer
position and hit routing in an ordinary window, Full Page and the owning
window's native full-screen notification state. Hover kept the editor at its
original size; pinning reserved exactly one footer. The checks also covered
the page browser staying open after pointer exit, adding and revisiting a page,
and preservation of the native editor, zoom and undo history across
presentation changes. The persistent menu choices were checked in a separate
native menu fixture.

An initial native run passed the new navigation checks. Later in the existing
Trash fixture it reached the five-second native sidebar completion limit with
one callback still pending for generation 12. The window had explicitly hidden
page navigation. The same run retained the pre-transition sidebar inset and
stable owner throughout the timeout. Both the timeout and the geometry checks
remain in place. A separate offscreen pointer fixture found a first-mount issue
with the edge tracking area and its visible rectangle. The corrected tracker
registers two explicit areas at first layout and updates both during a resize.
The same fixture passed 12 checks, including native button clicks, click-through
to the page and synthetic enter/exit events carrying each registered area.

The final optimized ARM64 QA bundle passed strict ad hoc signature verification.
Its executable SHA-256 is
`26f3f0dbd07f8538c124244f1191689a199825fce7f813acfbf225dfc5940f1a`.
The full native run exited successfully on macOS 27.2.1. It passed 1,301 editor,
31 equation, 9 shortcut, 12 ruled-text, 2,158 workspace and 13 notebook PDF/ZIP
checks, plus store and backup checks. The earlier Trash transition completed in
0.280 seconds in this run. All 142 core tests passed with a writable temporary
directory. The shared sources passed iPad-target syntax checking; full iPad
compilation needs the iPad SDK. The Mac fixture exercised full-screen
notifications and registered tracking areas, with physical pointer use and
macOS Space transitions left to manual QA.

## v1.4.0 / build 2022 published and independently verified — 26 November 2026

The [GitHub release](https://github.com/icode100/iNotes/releases/tag/v1.4.0)
ships source `d2f3a180df370d72ba69c0f734e3410adac67238`.
[Native run 51](https://github.com/icode100/iNotes/actions/runs/45776994590)
passed the Mac package, editor checks, disk-image verification and iPad simulator
compilation. [Signed release run 20](https://github.com/icode100/iNotes/actions/runs/45784645826)
passed on macOS 26.7.2 (25G332), signed the installer and feed with the
established Ed25519 identity, and published all three assets. Both jobs passed
142 core tests, 1,299 native editor checks (429 diagram), 31 equation,
9 shortcut, 12 ruled-text, 2,082 workspace and 13 notebook PDF/ZIP checks.
The corrected local workspace suite also passed 2,082 checks on macOS 27.2.1.
The user approved the earlier isolated QA build 5. The follow-up changed the
diagnostic for docked history controls. Physical iPad and Pencil testing and
manual installation of this public build were outside these checks.

Separate public downloads matched the GitHub API asset sizes and SHA-256
digests. The installer matched the published checksum, and the latest update
feed matched the versioned feed byte for byte. The valid feed and installer
passed Ed25519 verification. The verifier rejected a modified feed, an unsigned
feed, a modified installer and a different public key.

| Published asset | Bytes | SHA-256 |
| --- | ---: | --- |
| `iNotes-1.4.0-arm64.dmg` | 35,758,722 | `b2cc5654677d9e4c6f95cd73b13d1654af7c04989db1a90002bc6992372634c1` |
| `iNotes-1.4.0-arm64.dmg.sha256` | 89 | `c8183c2a38f92aed5bdd1f548148a1520e7fcebbb36db7d6fca08041b66158b8` |
| `appcast.xml` | 1,268 | `df3d605fe388b8f05a7e6620da1dbe47f3a22f02f6cdacaba5f3502b1a7a0592` |

The read-only mounted DMG contained the production ARM64 `io.inotes.app`,
version 1.4.0/build 2022, its production update feed and original public key.
The bundle passed strict ad hoc signature, resource and updater-configuration
checks and ran the smoke test with a disposable notebook. Its 106 regular files
totaled 45,512,731 bytes. The independent machine-readable record is in
`dist/public-v1.4.0/verification.json`.

## v1.4.0 hosted toolbar history follow-up

[Native run 50](https://github.com/icode100/iNotes/actions/runs/45775476467)
tested `07ab9d57213c070273a0a235d77541fc970d46ed`. All 142 core tests and
the Mac build passed. It completed 1,299 editor checks including 429 diagram
checks, followed by 31 equation, 9 shortcut and 12 ruled-text checks. In the
workspace fixture the docked Undo action restored the native text, the second
page retained its contents, and the native undo manager could redo. The next
attempt to operate the mounted Redo button failed its combined enablement and
action guard. That observation did not distinguish a disabled button from
another unmet action precondition. The job stopped before the iPad build.

The fixture had been waiting for the saved text to change. The toolbar reads
the undo manager on the next main-queue refresh, and SwiftUI then updates the
button. The follow-up fixture checks the mounted control before pressing it and
verifies the result against the page content and native history.

## v1.4.0 release authorization — 26 November 2026

The user authorized publication after the isolated floating-toolbar QA build 5.
Its local results are recorded below. Production packaging targets build 2022
under the existing updater identity. QA build 5 has a separate application
identity and an independent temporary library.

## Floating full-screen toolbar — 26 November 2026

The isolated 1.4.0 QA build 5 adds a movable circular toolbar in Full Page and
in the Mac window’s native full screen. Docked remains the initial preference.
The QA build has the bundle ID `io.inotes.qa.notebook.toolbar.20261126`, a
disconnected updater and its own temporary copy of the routing QA notebook.

The standalone core suite passed 142 tests. An offscreen native workspace
fixture switched between docked, floating and hover modes, checked the mounted
Pen, Undo and Redo actions against the same editor, and verified that ordinary
page input still reaches the ink view inside the open ring. It checked anchor
persistence, the hover handle, restoration after hiding the toolbar, editor
identity, caret, history and zoom. Native full-screen notifications were
delivered to the fixture window and to an unrelated window to check ownership.
A separate geometry check exercised 60 viewport, anchor and command-count
combinations, including paginated rings and the compact popover fallback.

Nine additional checks delivered mouse events directly to a separate offscreen
Mac window hosting the same toolbar source. Clicking the bubble opened all
15 Mac commands, selecting a tool kept the ring open, and clicking the center
closed it. Drags from both an open and a closed ring tracked the pointer within
1.5 points. Each mouse-up saved the new position once, and the next click
reopened the ring.

The packaged executable completed `--smoke-test --editor-test` with exit
status 0. It passed 1,301 editor checks (429 diagram), 31 equation, 9 shortcut,
12 ruled-text, 2,081 workspace and 13 notebook PDF/ZIP checks. Store,
numbering, hierarchy, backup and archive round-trip checks passed in that run.

The optimized Apple silicon QA bundle passed strict ad hoc signature
verification. Its 50,380,512 regular-file bytes include an executable with SHA-256
`9950ae7e49a20e63d1dddd80659fb0228ad6fae5e020f12172fc6bf8cb438b39`.
The shared sources passed an iPad-target Swift syntax check and the Xcode
project passed plist validation. Full iPad compilation requires an iPad SDK.
Physical pointer, Pencil and native macOS Space transitions await manual QA.

## Automatic connector attachment sides — 26 November 2026

The user tested QA build 3 and reported that moving a Quick Add rectangle
below its rounded parent kept the original right-to-left connection. The
Mac regression invokes the actual **+** picker, moves the rectangle during
an app-local mouse gesture, and samples the rendered connector near the
facing edge before and after mouse-up. It repeats the move to the left,
compares a manually attached arrow on the same objects, exercises undo/redo
and verifies detached clipboard coordinates and an archive round-trip.
Additional checks exercise the Arrow inspector on an earlier fixed arrow and
verify that text growth, manual repinning and PDF export share the new geometry.

The standalone core runner passed 142 tests in 3.95 seconds. Coverage includes
all four relative directions, resizing, vertical elbows, free and pinned ends,
scoped external targets, v4 compatibility and v5 archive/clipboard behavior.
An intermediate run reached 1,301 editor checks before it was stopped to test
the final executable, which also preserves the caller’s copied label when using
a separate geometry snapshot.

The final executable then passed the complete integrated run with 1,301 native
editor checks (429 diagram), 31 equation, 12 ruled-text, 9 shortcut, 2,028
workspace and 13 notebook PDF/ZIP checks. Store, hierarchy, backup and updater
configuration checks passed in the same run. The process exited with status 0.

The isolated 1.4.0 QA build 4 uses `io.inotes.qa.notebook.routing.20261126`
and a disposable copy of the previous QA notebook. Its ad hoc ARM64 signature
passed strict verification. The bundle contains 49,768,510 regular-file bytes,
with executable SHA-256
`e1dbcc56e8bf13737cd41b4c9fc8debb3243fb7fd141c0efc32c4cee2117c726`.
The shared Swift sources passed an iPad-target syntax check and the Xcode project
passed `plutil -lint`. This Command Line Tools host lacks the iPad SDK.

## Drawing tools and selected handwriting — 26 November 2026

Local 1.4.0 QA build 3 uses `io.inotes.qa.notebook.drawing.20261126`, an
independent temporary library and a disconnected updater. Its disposable
**Drawing practice → Canvas tools → Ink, tables and arrows** page includes a
pen stroke, a three-row table and a shape for the hover shortcut.

The final standalone core run passed 140 tests in 3.93 seconds, including archive
and clipboard compatibility, typed connector targets that share the same UUID,
table proportions, and format promotion. The separate workspace run passed
2,028 checks, including saved per-tool settings, new-page defaults, restoring
factory settings and preserving the native editor while applying preferences.

An intermediate Mac test found a two-point difference between an attached
arrow’s saved endpoint and its displayed endpoint after typing into a text
box. The in-progress text measured 80 points high, while the saved RTF laid
out at 82 points. The corrected edit measures the saved text using the same
native text-box layout as page rendering. The layering fixture now checks
the order of all content layers and checks the hover button separately for
visibility and hit testing on blank paper.

Native typing undo restored the original text. Its saved RTF measured 27
points high where the initial legacy plain-text box measured 26. The fixture
reopens the restored text independently and compares its exact frame, saved
attachment, on-screen port and exported connector against that snapshot.

The optimized ARM64 QA app passed 1,245 native editor checks, including 373
diagram checks, plus 31 equation, 12 ruled-text and 9 shortcut checks. The
editor fixture selected old handwriting through the lasso, applied a custom
RGB color and checked the stored native ink, original opacity, stroke identity,
mask, path, transform, untouched page content and single-step undo/redo. It
also exercised same-color, invalid-color and read-only requests, and Select All
from Pen. The diagram fixtures exercised live internal table-divider drags,
the hover menu’s real actions, mixed-object anchors and clipboard remapping,
arrow styling, undo, save/reopen and rendering. Native mouse gestures were
delivered to the app’s isolated fixtures.

The same `--smoke-test --editor-test` run completed all 2,028 workspace checks,
13 PDF/ZIP checks, 62 numbering/store checks, the 49,127-node hierarchy fixture,
and the autosave, backup and updater configuration checks. It exited with status 0.

The ad hoc QA signature passed strict verification. The bundle has 49,674,548
regular-file bytes and executable SHA-256
`ec5c18102b2504f94cb829cb0ca31213059bdc8975073356d34871f806576d36`.
The source and test directories used for the build matched the working tree.
The shared iPad sources passed a syntax check and the Xcode project passed
`plutil -lint`. This Command Line Tools host lacks the iPad SDK. The added iPad
PencilKit fixture, physical stylus input and manual interaction with this QA
build still require separate verification.

## Page terminology follow-up — 26 November 2026

The user tried the first notebook QA build, reported smooth operation and
requested “Page” throughout the app. The revised Mac badge, page metadata,
sidebar, menus, title-field accessibility help and export labels use the new
wording. Untitled pages use their number in page lists and PDF bookmarks.

The standalone core runner passed all 135 tests in 3.97 seconds. A legacy
archive fixture checks that a blank title displays as “Page 1” while a
user-entered title of “Sheet 1” survives decoding and keeps its own number.
The encoded node kind remains `sheet`.

The locally signed ARM64 app is labeled 1.4.0 QA build 2, with bundle ID
`io.inotes.qa.notebook.pages.20261126` and an independent copy of the previous
QA notebook. Its executable SHA-256 is
`dfc972e4ac4f34d44e59401181c288dd105dbacefe3da19a9916837853106dc9`.
Its integrated Mac run passed 1,067 editor checks (207 diagram), 31 equation,
12 ruled-text, 9 shortcut, 2,022 workspace and 13 PDF/ZIP checks, alongside
the store, hierarchy and backup fixtures. The PDF test reopened a nested
bookmark named “Page 1” and retained a different page’s literal title “Sheet 1”.
Shared iPad sources passed a syntax check. Full iPad compilation requires Xcode.

## Notebook navigation, PDF exports and diagram editing — 26 November 2026

Local development QA used macOS 27.2.1 (26B131), Swift 6.4.2 and the macOS
27.2 Command Line Tools SDK. The isolated ARM64 app uses bundle identity
`io.inotes.qa.notebook.20261126`, temporary notes and a disconnected updater.
The local candidate is labeled 1.4.0, QA build 1. Its temporary sample
workbook contains two connected boxes, two chapter pages and a nested topic.

- All 135 core test methods passed in the standalone runner (3.89 seconds).
  This includes page order, nested PDF bookmarks, filename collisions and
  excluding trashed content. Restricted runs could not write backup fixture
  directories; the successful run used normal access to disposable folders.
- The optimized app passed 1,067 native editor checks, including 207 diagram
  checks. These exercised mixed-selection fill, read-only rejection, undo/redo,
  and saving and reopening the edited page. The 68 connector checks included
  actual app-local mouse gestures for picking up boxes, snapping to an edge,
  moving and resizing attached targets, preserving free ends, and changing
  appearance mid-drag. The fixture checked the live native drawing model
  before mouse-up as well as the committed page.
- The same app passed 31 native equation, 12 ruled-text and 9 shortcut
  checks. The iPad-target Swift parser and project plist checks passed.
- All 2,022 workspace checks passed with `--smoke-test --editor-test`,
  including 100 heading hide/show cycles, passive sidebar and narrow-window
  transitions, add-page on an empty chapter with nested pages, carousel
  switching/reordering and per-page toolbar undo/redo. The inactive offscreen
  host did not expose its SwiftUI buttons through accessibility enumeration.
  Fixture-only probes recorded the mounted button bounds, states and production
  actions. An intermediate probe registry lost the successor Undo control
  when the outgoing sheet detached. Per-view registrations retained the new
  control through that transition. OS-level accessibility click delivery and
  physical input remain unverified.
- The integrated run also passed 62 sheet-numbering and store checks, the
  49,127-node hierarchy regression, autosave, failed-save restart protection,
  backup integration and 16 signed-updater configuration checks.
- The export fixture reopened the multi-page PDF with PDFKit, checked ordered
  text and nested bookmark destinations, rendered its ink and pasted image,
  and verified a diagram below the first screen on the same tall PDF page.
  It extracted the ZIP and opened each topic/chapter PDF independently.
  Canceling mid-export preserved an existing ZIP byte-for-byte. All 12 checks
  passed in the integrated run.
- The Mac build used the pinned dependencies, release optimization and existing
  QA icon resources. It was built from the working tree based on `0c9c663`.
  The verified ad hoc signed QA bundle contained 48,899,097 regular-file
  bytes. Its ARM64 executable SHA-256 was
  `a4dbc3085415e7e6af3152f04466847a89c241886d3037ea154101dcd0a23a09`.
  Full Xcode, `actool` and the iPad simulator SDK are
  unavailable on this host. Manual save-dialog interaction, physical stylus
  input and release distribution require separate verification.

## v1.3.0 / build 2021 published and independently verified — 6 November 2026

Published [v1.3.0](https://github.com/icode100/iNotes/releases/tag/v1.3.0) uses
source `4c9ea4fc29af53b6bf08ee4e0e2822b30db96e28` and build **2021**.
The user approved isolated QA build 2 and publication, then reported the updated
public application works. That report does not instrument the update method or
establish physical stylus/IME coverage.

Both exact-source Native runs passed: [branch 47](https://github.com/icode100/iNotes/actions/runs/42252454734)
and [main 48](https://github.com/icode100/iNotes/actions/runs/42256653087), including
mounted-DMG verification and iPad simulator compilation. Main used macOS
**26.6.2 (25G83)**, image **20261026.0455.2**, Swift **6.3.3**, Xcode **26.6** and
SDK **26.5**. It passed **133 XCTest tests, zero failures, 10.399 seconds (10.433
wall)** and **978 editor checks including 119 diagram / 2,000 workspace / 31
equation / 12 ruled-text / 9 shortcut / 62 numbering-title-store checks**, plus
16 updater configurations, indexed hierarchy and independent backup integration.

[Signed release run 19](https://github.com/icode100/iNotes/actions/runs/42256653390)
passed its independent build and complete native gates, mounted bundle checks,
Ed25519 signature probes, asset publication and signing-seed cleanup. It used
macOS **26.7.2 (25G332)**, image **20261102.0473.1**, Xcode **26.6** and macOS SDK
**26.5**; its compiler version was not separately printed. It repeated **133
XCTest tests, zero failures, 12.398 seconds (12.457 wall)** and the same native
counts. Each run retained all 100 correct heading allocations and six sheet
switches with zero measured frame/title/tag drift. Main recorded 55 completion
waits, 23 still pending beyond the original 0.4-second observation, maximum
**0.996478 seconds**; release recorded 55/15/**0.912715 seconds**. Narrow-hide
completion was **0.400749 seconds** on main and **0.492150 seconds** on release.
Maximum sheet-switch sample gaps were **0.976373/1.088821 seconds** respectively;
samples do not establish continuity through those gaps. Strict assertions,
first completed-state failures and the five-second limit were preserved. These
hosted passes do not erase or explain the local CLT failure below.

Independent verification downloaded release **436774445** from the public URLs.
Actual tag dereferencing matched the source above; API SHA-256 digests/lengths,
installer checksum and exact latest/versioned feed equality passed on the first
readback attempt. The public artifacts are:

- DMG **34,888,223 bytes**, SHA-256
  `4592a301c65c736f754e81ed66633e4eb71a0a1977194dd9b80a564eb12caf7c`.
- Feed **1,268 bytes**, SHA-256
  `668335a400eeeca5a354d40e04d1d95ee5dfed753491fd650105332b14c02f2f`.
- Mounted executable **7,533,888 bytes**, SHA-256
  `92694509f29c4edd1c3873621a74475828ab2ea428bee628fd034ac1c39e5c4b`.
  The app contains **42,500,907 regular-file bytes** across **106 files**; file
  sizes are not RAM measurements.

The existing signature script independently passed all five checks: valid feed/
archive plus changed feed, unsigned feed, changed archive and wrong-key rejection.
Read-only mounted verification passed strict ad hoc signatures, ARM64, macOS 14
target, Applications link, twelve scenery hashes, native icon/math/license
resources and isolated persistence/backup smoke checks. Additional inspection
confirmed `io.inotes.app`, **1.3.0/2021**, no QA/environment overrides and the
unchanged update key/policies. All **12** prior releases' asset identities/sizes/
digests and **30** prior tag refs remained unchanged, including failed 1.2.0/1.2.1
tags. No production notes or external UI control were used. Distribution remains
ad hoc signed, not Apple notarized. No new physical Pencil/stylus, actual IME,
live cursor capture, older-OS or cloud-delivery result is claimed; iPad diagram
pages remain read-only.

Ignored evidence: `dist/public-v1.3.0/{verification,download-verification}.json`;
complete logs/JSONs under `/private/tmp/inotes-v1.3-{native47,main48,release19}-*`;
public logs `inotes-v1.3-public-{download,signatures,bundle-verification,inspection}.log`
and preservation record `inotes-v1.3-preservation.json`. Defaults match published
1.3.0/build 2021. The next fresh signed-release run 20 must use build **2022**
after a live feed/counter check; preserve all earlier reservations.

## v1.3.0 exact-source hosted Native checks — 6 November 2026

Source `4c9ea4fc29af53b6bf08ee4e0e2822b30db96e28` passed
[branch Native run 47](https://github.com/icode100/iNotes/actions/runs/42252454734),
attempt 1. All steps passed, including ARM64 packaging, the unchanged combined
native harness, mounted-DMG verification and iPad simulator compilation.
This is the same app/resource input manifest approved in isolated QA build 2;
the intervening commit records user approval and release documentation only.

The runner used macOS **26.7.2 (25G332)**, image **20261102.0473.1**, Swift
**6.3.3**, Xcode **26.6**, macOS SDK **26.5** and iPhoneSimulator SDK **26.5**.
Results: **133 XCTest tests, zero failures, 11.959 seconds (11.994 wall)**;
**978 editor checks including 119 diagram checks**, **2,000 workspace / 31
equation / 12 ruled-text / 9 shortcut / 62 numbering-title-store checks**, plus
16 updater configurations and the hierarchy/backup integration. SDK-dependent
editor counts differ from the local CLT result.

The narrow sheets hide completed in **0.444661 seconds**, and restoration in
**0.401570 seconds**, at the strict callback-ready boundary. The local failure
below did not reproduce in this hosted run and remains preserved; this pass
does not establish its cause or a general fix. No production pane-policy or
geometry/timeout relaxation was made. Logs and evidence are under
`/private/tmp/inotes-v1.3-native47-*`; complete ZIP SHA-256 is
`988e9fdb0a78e002400233ef210bc30ac6c2071ca329e6e6a2afc8f3f28e013e`.

The user approved QA build 2 and publication on 6 November. The exact source was
fast-forwarded to main and tagged `v1.3.0`; independent main Native run 48 and
signed release run 19/build 2021 subsequently passed, followed by independent
public asset verification (recorded above). These hosted native fixtures and
simulator compilation do not add a physical stylus/Pencil, actual IME,
live displayed-cursor, older-OS or cloud
delivery result.

## 1.3.0 shapes, connectors and tables candidate — 6 November 2026

### Placement UX follow-up / QA build 2

The user tried the initial QA app and requested single-placement tools, easier
image deselection and icons in the shape chooser. The follow-up switches native
input and toolbar state to Select only after successful image/diagram insertion;
the next blank click deselects instead of creating another diagram. Ordinary
text paste and rejected transactions keep their tool/focus behavior. A compact
icon palette replaces the text list and retains tooltips, visible checks and
accessibility names/selection values. NotesCore sources are unchanged from
`c4e8753`; the 133 core-test result below covers that same portable model.

Optimized ARM64 compilation passed on the same Swift 6.4.2 / macOS SDK 27.2
host (`/private/tmp/inotes-v1.3-ux-build-1.log`). The full native invocation
passed **119 diagram / 979 total editor / 31 equation / 12 ruled-text / 9
shortcut checks**. New cases deliver actual app-local pointer events and native
image paste: successful placement updates Select/focus/arrow, the next blank
click clears selection without content/undo changes, re-arming permits another
shape, the first post-paste image drag moves it, and rejected insertions preserve
the tool, selected objects, stored page, callback count and undo action.

The full run then **failed**, exit **1**, at “Hide sheets at narrow width reaches
callback quiescence on the same native owner within five seconds”. Generation
17 retained one pending completion and the old 236.5-point viewport through the
five-second boundary. All 100 heading cycles had correct native heights. Weak
fixture observations reported window/host/page/controller released after the
autorelease pool, so object release alone does not establish a complete remedy
for this recurring failure. Production navigation policy and strict assertions
are unchanged. Preserve `/private/tmp/inotes-v1.3-ux-native-tests-1.log`; this
local invocation does not establish a full pass or release readiness. The remaining
store/backup steps were not reached in this invocation.

QA build 2 is `dist/iNotes-QA-1.3.0-UX.app`, identity
`io.inotes.qa.v130.ux2.20261106`, with an independent copy of prior temporary QA
notes at `/private/tmp/inotes-v1.3-ux-7a11us_8`. QA build 1 and its notes were not
changed. Updater configuration is absent. Strict deep ad hoc signatures and
plist syntax passed. Executable **7,457,024 bytes**, SHA-256
`babaade7e5078e3930c1d0201e91a706a72bd359ee7a9d979c431b4719a633e1`;
source/package manifest SHA-256
`bc1b44837767c8785aced59fd2fff6477ccce0ea67013aee173c3cf352ddcf0a`.
The QA bundle has **47,482,259 regular-file bytes** across **127 files**, not a
RAM or distribution-size measurement. Ignored `dist/qa-v1.3-ux.json` and
`dist/qa-v1.3-ux-source-manifest.json` record its inputs. User QA of the new
interaction/icon palette passed on 6 November 2026, followed by explicit source
push/publication authorization. The approved QA source is `0c18958474ab46b447a26190f08c891a24b28b11`.
At that local checkpoint, hosted validation, iPad compilation and installer
packaging were pending. They subsequently passed as recorded above. User approval
does not replace any automated gate or erase the local failure.

### Initial candidate / QA build 1

At this initial checkpoint the candidate was local and unpublished. The previous 1.2.2 results below do not
establish validation of this new patch. The worktree adds archive-format-4 vector
objects, bounded tables/cell text, attached connectors, native Mac editing and a
read-only iPad preview. No dependencies or production notes are used.

The frozen portable model passed `TMPDIR=/private/tmp bash scripts/test.sh`:
**133 standalone tests, zero failures, 3.93 seconds**, including seven new diagram
cases and all existing core tests. Evidence is
`/private/tmp/inotes-v1.3-core-tests.log`.

Local ARM64 release compilation uses Swift **6.4.2**, macOS SDK **27.2** and
macOS **27.2 (26B123)** through Command Line Tools. Native diagram fixtures cover
gesture preview/commit, attached-arrow movement, resizing/reconnection, table
cell Save/rejection, exact mixed-content undo/redo, bounded clipboard remapping,
save/reopen, canonical theme changes, searchable PDF/PNG, and native body/text-box
typing/font/paragraph undo. The toolbar's actual Bold action is exercised through
its app-local active-editor fallback; this is not a physical keyboard/IME result.

An intermediate run found that a diagram-only undo serialized unchanged body
and text-box text, materializing RTF that was absent in the original snapshot.
The shared native text observer now checks canonical attributed content before
serializing. Actual Unicode attribute-run captures identified `NSOriginalFont`
provenance on fallback glyphs; only that metadata is omitted from comparison,
while real fonts and paragraph attributes remain significant. Persistence itself
is unchanged. Exact nil-RTF and already-formatted snapshots, plus real native
typing/font/paragraph undo/redo, are retained as regressions. Gesture coordinate
checks allow only 0.000001 unzoomed page point for native event-transform rounding;
IDs, content snapshots, text and attachment semantics remain exact.

The nested-fixture full runs in `inotes-v1.3-native-tests-9.log` and `-10.log`
each passed **104 diagram / 964 total editor / 31 equation / 12 ruled-text /
9 shortcut checks**, but failed the narrow-window sheets-hide completion check.
Generation 17 remained pending for the full five seconds while frequent passive
samples retained the old 236.5-point viewport. All 100 heading cycles retained
correct native allocations. This was a genuine failed fixture transition,
distinct from the older fixed-0.4-second assumption; the timeout and geometry
assertions were not relaxed. The failed executable's SHA-256 was
`37955be84bfcce6d8f654c6df1cfa7592a118378a5c35aa68f8bb8b19f64453c`.

A fresh-process `--smoke-test --workspace-test` invocation passed **2,000 workspace
checks**, store/updater checks (16 configurations), **62 numbering/title/store
checks**, the 49,127-node hierarchy case and independent backup integration.
The same narrow collapse completed in **0.311608 seconds**. Evidence is
`/private/tmp/inotes-v1.3-workspace-only.log`. This scoped pass does not replace
the failed full-suite result. The optional `--diagram-test` and `--workspace-test`
drivers isolate fixtures; the regular `--editor-test` pipeline remains the full
release check.

Running standalone Diagram → Workspace also failed the first sheets-hide
transition (generation 2), so moving the fixture outside its parent alone was
not sufficient. The final change scopes the complete diagram fixture in an
autorelease pool, letting Swift locals and deferred window closure finish before
draining Cocoa temporaries. Passive weak-reference logging confirms the fixture
window, hosting view, native page and selection controller are released after
that boundary, with no modal sheet and balanced undo grouping. No native layout,
animation flush, forced drawing, geometry tolerance or pane-policy change was
introduced. These observations do not establish an internal AppKit mechanism.

The final full `--smoke-test --editor-test` run exited **0** and passed:

- **964 native editor checks**, including **104 diagram checks**.
- **2,000 workspace / 31 equation / 12 ruled-text / 9 shortcut checks**.
- Store/updater integration (16 configurations), **62 numbering/title/store
  checks**, the **49,127-node** hierarchy case and independent backup integration.
- All **100** passive heading cycles and the strict callback-completion,
  visible-viewport, rapid-reversal and sheet-switch checks.

Evidence: `/private/tmp/inotes-v1.3-native-tests-11.log` and optimized compilation
`/private/tmp/inotes-v1.3-build-13.log`. Earlier failed and scoped logs above remain
distinct evidence; the pass does not erase them. The baseline public 1.2.2 copy
was prepared and verified in temporary storage but was not run.

The isolated app is `dist/iNotes-QA-1.3.0.app`, identity
`io.inotes.qa.v130.20261106`, version **1.3.0 / QA build 1**, with a disconnected
updater and demo/practice sheets at `/private/tmp/inotes-v1.3-qa-rg6yxp_r`.
Strict deep ad hoc signature and plist/project syntax checks passed. Source and
package-file manifest SHA-256:
`cc38571de82a93a844ddd2a4c7777cc7d41ece246a42cb6c999f9133ea1dfde2`.
Executable **7,312,864 bytes**, SHA-256
`038b585f11baa8698104ebc0fa1056a074026e2abd508fa677d4b67b87529eb4`.
The QA template contains **47,338,087 regular-file bytes** across **127 files**;
these are QA artifact sizes, not a distribution-size or RAM result. Ignored
`dist/qa-v1.3-source-manifest.json` records individual source hashes. Manual user
QA and publication approval were pending at this initial checkpoint; later
approvals and final hosted/public verification are recorded above.

Full Xcode/iPad SDK and installer icon compilation are unavailable on this
Command Line Tools host. `bash scripts/build-macos.sh` stopped at the explicit
missing-`actool` preflight (`inotes-v1.3-packaging-preflight.log`); no candidate
DMG, mounted-installer or Ed25519 artifact result is claimed. iPad source includes
read-only diagram/paste/viewport fixtures but has not compiled or run here.
Hosted checks and user QA remain required before publishing. No new physical
stylus, iPad, actual IME, displayed-cursor capture or cloud-delivery result is
implied. All new checks use temporary notes and app-local input, without external
computer control.

## v1.2.2 / build 2020 published and independently verified — 5 November 2026

Published [v1.2.2](https://github.com/icode100/iNotes/releases/tag/v1.2.2) uses
source `aa392994ed290e38819a74e0a21f5dad520642a3`, tag `v1.2.2`, version
**1.2.2** and build **2020**. Both exact-source hosted Native runs passed:
[branch 42041114016](https://github.com/icode100/iNotes/actions/runs/42041114016)
and [main 42046399201](https://github.com/icode100/iNotes/actions/runs/42046399201),
including mounted-DMG verification and iPad compilation.

[Signed release run 18 / 42046511381](https://github.com/icode100/iNotes/actions/runs/42046511381)
completed **successfully** on macOS **26.6.2**, image **20261026.0455.2**.
It repeated **126 XCTest tests, zero failures, 13.675 seconds** (13.707 wall),
ARM64 packaging, **852 editor / 2,000 workspace / 31 equation / 12 ruled-text /
8 shortcut / 62 numbering-title-store checks**, the existing updater/backup
integration and mounted-bundle/resource/icon/persistence verification.
All 100 heading cycles retained correct native allocations. Fifty-five completion
waits included **17** pending observations beyond 0.4 seconds; the maximum
completion time was **0.611975 seconds**. All six sheet switches retained zero
observed frame/field-height drift; the first injected-stall gap was **0.913775
seconds**. Sampling gaps do not establish unsampled continuity. Feed/archive
Ed25519 verification, all five tamper probes, asset publication and signing-seed
cleanup passed. The release compiler/SDK was not separately printed; iPad
compilation belongs to the Native runs above.

Independent verification downloaded the three assets from public release
**435327898**, published at **14:45:40 UTC**. API SHA-256 digests and lengths,
the checksum file, and versioned/latest feed byte equality passed on the first
readback attempt. The signed feed advertises **1.2.2/build 2020**, the exact
versioned HTTPS enclosure and its measured installer length.

- Public DMG: **34,632,864 bytes**, SHA-256
  `8e54abc82f09d00c9cff36e76ffbba4ee32e71a39b275538b646839b9eefc645`.
- Public feed: **1,268 bytes**, SHA-256
  `968b72d9c7afcc300f160f9f43bd3784510b612c187f6eab5ddf10632de8bed0`.
- Mounted app: **41,809,499 regular-file bytes** across 106 files; executable
  **6,842,480 bytes**, SHA-256
  `091762ecb137731322a4411a0d28bed5245868e55bad512a9878fc8faeaac7e1`.
  These are artifact file sizes, not RAM measurements.

The existing signature script independently passed all **five** public
feed/archive checks against the committed Ed25519 key. `verify-macos.sh` mounted
the downloaded DMG read-only and passed checksum, strict ad hoc signatures,
ARM64, macOS 14 deployment target, Applications link, all twelve scenery hashes,
math resources, native light/dark icon stacks and isolated persistence/backup
smoke checks. Additional read-only inspection confirmed production identity
`io.inotes.app`, version/build, no QA/environment overrides, the unchanged update
public key and required production updater settings. The public tag resolves to
the exact validated source. Prior v1.1.0/v1.0.4 asset identities/digests and tags,
and failed v1.2.0/v1.2.1 tags, remain unchanged.

Public evidence is in ignored `dist/public-v1.2.2/verification.json` and temporary
logs `inotes-v1.2.2-public-download.log`, `inotes-v1.2.2-public-signatures.log`,
`inotes-v1.2.2-public-bundle-verification.log`, `inotes-v1.2.2-public-inspection.log`
and `inotes-v1.2.2-prior-preservation.log` under `/private/tmp`.
The release evidence is
`/private/tmp/inotes-v1.2.2-signed-release-evidence-summary.json`.
Initial user manual QA applies to 1.2.0; these results do not add a physical
stylus/Pencil/IME, displayed-cursor capture, older-OS, cloud-delivery or actual
updater-installation result. No production notes or external computer control
were used. Current distribution remains ad hoc signed and not Apple notarized.
Failed unpublished builds 2018/2019 remain reserved; the next fresh release run
19 must use build 2021 or higher after a live feed/counter check.

## v1.2.2 exact-source local and hosted validation — 5 November 2026

Source `aa392994ed290e38819a74e0a21f5dad520642a3` passed the final isolated local
native harness and [hosted Native checks 42041114016](https://github.com/icode100/iNotes/actions/runs/42041114016).

The local optimized ARM64 build ran on macOS **27.2**, Swift **6.4.2**, with
Command Line Tools. Its native executable exited **0**. Hosted checks used macOS
**26.6.2**, image `macos-26-arm64` `20261026.0455.2`, Swift **6.3.3**, Xcode
**26.6**, and iPhoneSimulator SDK **26.5**.

| Check | Local | Hosted |
| --- | --- | --- |
| Native editor | 853 passed | 852 passed |
| Workspace | 2,000 passed | 2,000 passed |
| Equations / ruled text / shortcuts | 31 / 12 / 8 passed | 31 / 12 / 8 passed |
| Numbering/title/store | 62 passed | 62 passed |
| Core XCTest | Not rerun in this final local native invocation | 126 tests, zero failures, 15.311 seconds (15.361 wall) |

Hosted ARM64 packaging, mounted-DMG verification and iPad simulator compilation
passed. The local CLT native harness is a separate artifact and does not establish
full installer packaging. Both runs passed **100 heading hide/restore cycles**;
actual owned native controls retained **34-point title** and **13-point Tags**
heights. Native input checks cover raw multiword/Unicode drafts, local Select All,
direct undo/redo synchronization, caret preservation/clamping, synthetic marked
text, rejection/truncation, tag commits, and read-only transitions.

The completion-wait correction leaves production pane policy unchanged. Readiness
uses accepted intent, native completion/ownership and queued work, with an
absolute **five-second** timeout; it does not wait for desired geometry. The first
completed geometry result is retained, so later recovery cannot replace a failure.
Deterministic virtual-clock checks enforce that rule and reject stalled or
permanently pending callbacks.

Hosted evidence contains **55 completion waits**: **16** were still pending beyond
the former 0.4-second window; the longest completed at **0.649535 seconds**. For
“exit full page with tools hidden”, the preserved **0.429329-second** observation
still had generation 12 pending with last completion 11. The first idle observation
at **0.451123 seconds** had pending zero, completion 12 and the correct **582-point**
viewport width. Geometry thresholds were unchanged.

Each run passed all **six sheet switches**, retaining the strict **0.6-second
minimum, 12 post-turn observations and five-second deadline**, zero observed
frame/title/tag drift, stable probe identity and no collapse events. The largest
logged sample gap was **0.740945 seconds locally** and **1.102507 seconds hosted**,
including the injected stall. These observations do not establish continuity
through unsampled intervals.

Healthy hosted logs print motion summaries and collapse observations, but detailed
actual action-delivery traces remain unprinted on success; nominal rapid-action
offsets alone do not establish delivery cadence. These are isolated in-process
fixtures and simulator compilation, not physical stylus/Pencil, actual IME,
displayed-hover, older-OS or cloud-delivery validation.

## v1.2.1 exact-source hosted Native checks — 5 November 2026

Source [`adf533e4`](https://github.com/icode100/iNotes/commit/adf533e4f4ad190422111e531c8c038e72bbfbb6)
passed [branch Native checks 42035913994](https://github.com/icode100/iNotes/actions/runs/42035913994)
and [duplicate main Native checks 42037619009](https://github.com/icode100/iNotes/actions/runs/42037619009).
Both completed all workflow steps, including mounted-DMG verification and iPad
simulator compilation. They are separate from the failed signed-release build.

The branch run used macOS **26.6.2**, image **20261026.0455.2**, Swift **6.3.3**.
It recorded **126 XCTest tests, zero failures, 10.861 seconds** (10.893 wall),
**852 editor, 1,940 workspace, 31 equation, 12 ruled-text, 8 shortcut and 62
numbering/title/store checks**, plus the existing updater/backup integrations.
All **100** passive heading cycles kept actual native title/tag heights at
**34/13 points**. All six sheet switches retained zero measured frame, title-height
and tag-height drift, stable probe identity and no collapse events, with **13
total / 12 post-turn observations** each. The injected **0.785981-second** stall
produced a **1.088668-second** sampling gap; later samples do not establish
continuity across that gap.

Evidence: `/private/tmp/inotes-v1.2-nativecontrol-evidence-summary.json` and
`/private/tmp/inotes-v1.2-nativecontrol-42035913994-logs.zip`.
These passes establish the recorded builds' results; they do not establish a
separately rebuilt public release, physical input devices or every older OS.

## v1.2.1 / build 2019 signed release failed before publication — 5 November 2026

[Signed release run 17 / 42037656071](https://github.com/icode100/iNotes/actions/runs/42037656071)
used exact source `adf533e4f4ad190422111e531c8c038e72bbfbb6`, version **1.2.1**,
build **2019**, macOS **26.6.2 (25G83)** and image **20261026.0455.2**.
It passed **126 XCTest tests, zero failures, 10.459 seconds** (10.493 wall),
ARM64 app/DMG creation and packaging smoke checks, including 62 numbering/store
and 16 updater configurations plus independent backup integration.

The native step passed **852 editor, 31 equation, 12 ruled-text and 8 shortcut
checks**, and all **100** heading repetitions retained correct title/tag native
heights. It then failed “leaving full page restores the previous navigation
layout”: viewport width was **813** versus baseline **582** points. The captured
probe had `transitionInProgress=true`, generation **12**, one pending native
completion and queued synchronization/geometry work. Its last completion was
entry generation 11. Current item references matched; both panes' model collapse
flags were already false, while their frames were still moving. The snapshot
therefore did not establish completed final geometry.

The trace also showed an earlier native completion taking **0.469956 seconds**
after its deferred start, exceeding the general fixed **0.4-second** settling
assumption. Generation 9 began about **10 ms** before generation 8 completed.
The old failure snapshot lacked a monotonic capture time, so generation 12's
precise age cannot be recovered from buffered output timestamps. These facts
justify completion-based readiness, without establishing a production pane fix
or permitting geometry thresholds or early motion evidence to be discarded.

`verify-macos.sh` and the Ed25519 scripts were **not reached** in that step;
publication was **skipped** and seed cleanup **passed**. There are no public
1.2.1 assets to verify. Preserve its annotated tag object
`c6006556a0b38f1f3a9609119c99604ad953e47e`, peeled source `adf533e4` and build
2019 reservation. Evidence is
`/private/tmp/inotes-v1.2.1-signed-release-evidence-summary.json` and
`/private/tmp/inotes-v1.2.1-signed-release-verification.log`.

## v1.2.1 owned heading inputs — local verification, 5 November 2026

Source [`adf533e4`](https://github.com/icode100/iNotes/commit/adf533e4f4ad190422111e531c8c038e72bbfbb6)
replaces the Mac title/tag inputs with an owned native field and container for
each fixed role. Font assignment precedes native measurement, and the actual
child's height follows its own font metrics. The iPad input path remains SwiftUI.
The earlier outer-frame-only attempt is not treated as a successful fix.
The archive format, stored page content, pressure behavior and pane policy did
not change in this correction.

The exact local source/manifests SHA-256 is
`f34b07cd0d2e12615b2f826c87a1b3d7afcbd29518026f172781a8f9632a786b`.
On Apple silicon, macOS **27.2 (26B123)**, Swift **6.4.2**
(`swiftlang-6.4.2.1.9 clang-2100.4.1.1`) with Command Line Tools:

- **126 standalone core tests, zero failures, 3.75 seconds**.
- The frozen ARM64 native build and complete isolated `--smoke-test --editor-test`
  run passed: **853 editor, 1,940 workspace, 31 equation, 12 ruled-text,
  8 shortcut, 62 numbering/title/store and 16 updater-configuration checks**,
  plus the existing store and independent-backup integrations.
- All **100** repeated passive heading cycles completed with actual native
  title/tag allocations checked alongside viewport geometry. Sheet-switch
  samples recorded zero measured frame, title-height or tag-height drift,
  stable probe identity and no native collapse events. The original sampling
  counts, thresholds and deadlines were retained. The injected first-turn stall
  produced a **0.741288208 s** maximum sample gap; later observations do not
  establish continuity through that unsampled interval.
- Actual component input checks passed native typing and trailing-space/Unicode
  title normalization, local Select All/tool-letter protection, direct native
  UndoManager undo/redo synchronization, external/model/theme refresh with
  retained focus/caret, rejected rename rollback, the 256-character Unicode
  bound, clearing, Tags Return/blur/disappearance commits, read-only/reinserted
  heights and save/reopen with unchanged page text, ink and objects.
- The native marked-text fixture passed composition preservation during model
  and theme updates and publication after commit. This exercises the native
  input-client path synthetically; it is not physical input-method validation.

The initial unrelated-input fixture incorrectly required all three controls to
share one UndoManager because they shared an NSTextView field editor. Measured
values showed the same editor with distinct nonnil per-control managers. The
fixture now enables native undo for its plain unrelated field, logs the actual
relationship, exercises each real manager directly and verifies that old heading
manager notifications cannot publish another control's text. The real unrelated
undo/model-isolation assertions remain; the runtime does not substitute a shared
manager merely to satisfy the fixture.

The original full-page exit assertion passed in this local run. Its earlier
failure on unchanged v1.1 source is retained as baseline evidence; neither that
baseline failure nor this local pass establishes its cause or a production pane
fix. No pane behavior was changed on that hypothesis.

Diagnostic executable: **6,611,968 bytes**, SHA-256
`934328a14da79fd3d4f84ac5f2885c6549106102ab6c7e7aa85d68b201043be6`.
These are local diagnostic artifact bytes, not release installer or RAM
measurements. Evidence is
`/private/tmp/inotes-v1.2.1-native-heading-local-evidence.json`, with build/native
logs `inotes-v1.2.1-native-heading-build-3.log` and
`inotes-v1.2.1-native-heading-tests-3.log`, and core log
`inotes-v1.2.1-core-tests.log` in the same temporary directory.

This CLT result does not establish full-Xcode production packaging, adaptive icon
verification, iPad compilation, hosted Native success, Ed25519 release probes or
downloaded public assets. The fixture used isolated storage/preferences and
offscreen in-process windows, without external computer control or real notes.
No new manual QA, displayed system-cursor capture, physical IME/stylus/iPad,
older macOS, provider delivery or updater installation result is claimed.

## v1.2.1 heading-allocation investigation — 5 November 2026

The following pre-fix runs followed the unpublished 1.2.0/build 2018 failure.
The original `v1.2.0` tag and build 2018 remain reserved. Later owned native
heading controls and their verified results are recorded above. The user's
manual QA applies to the initial isolated 1.2.0 candidate, without a new manual
pass for these later native-input changes.

The investigation retained the original heading-height tolerance, sheet-switch
drift limit, minimum post-turn observations, sampling window and timeout. Added
heading repetitions process only the normal run loop; they do not force layout,
click the page or change unrelated preferences. Native allocation checks inspect
actual title/tag frames as well as the editor viewport. Healthy frame logging
does not query font/cell sizing metrics; failure snapshots capture all frames and
state before querying those metrics. A later recovery cannot convert an earlier
failed observation into a pass.

| Source / Native run | Observed result |
| --- | --- |
| `933bce66` / [42018290677](https://github.com/icode100/iNotes/actions/runs/42018290677) | Diagnostic run passed; baseline/restored viewport height 382 points, hidden 534, title 34. This did not establish a fix. |
| `3c7bcd46` / [42019767732](https://github.com/icode100/iNotes/actions/runs/42019767732) | Heading repetitions passed; later sheet switching retained a 21-point viewport drift with stable probe identity and no collapse events. |
| `dad48d47` / [42021928675](https://github.com/icode100/iNotes/actions/runs/42021928675) | Heading cycle 10 retained viewport height 361 instead of 382 through a passive one-second follow-up. |
| `30fd6c4e` / [42023202047](https://github.com/icode100/iNotes/actions/runs/42023202047) | All-field diagnostic run passed 802 editor / 664 workspace checks and iPad compilation; no runtime correction was present. |
| `1def2cbb` / [42025617036](https://github.com/icode100/iNotes/actions/runs/42025617036) | All 100 heading repetitions passed, then full-page exit failed its independently hidden heading/sheets assertion. |
| Unchanged v1.1 `7946a931` / [42027214828](https://github.com/icode100/iNotes/actions/runs/42027214828) | The same full-page exit assertion failed on macOS 26.7.2 (25G332), image `20261102.0473.1`. This establishes a baseline reproduction, not its cause. |
| `a7a76638` / [42027587653](https://github.com/icode100/iNotes/actions/runs/42027587653) | Tags had a native 34-point frame despite its 10-point font and 13-point cell height; title remained 34 and viewport became 361. |
| `09d460ee` / [42029638895](https://github.com/icode100/iNotes/actions/runs/42029638895) | Fixing only the outer Tags frame exposed the inverse: title native frame 13 despite its 28-point font and 34-point cell height; viewport became 403. |
| `14484535` / [42030903619](https://github.com/icode100/iNotes/actions/runs/42030903619) | Constraining both outer frames held viewport height at 382, but Tags still overflowed its 13-point wrapper with a native 34-point frame at cycle 22. The added allocation assertion correctly failed. |

The last mismatch also reproduced locally on macOS 27.2 (26B123): title had a
13-point frame at cycle 18 while the viewport remained stable. These observations
establish incorrect native allocations and show why outer frame constraints were
insufficient; they do not prove an internal SwiftUI/AppKit cache mechanism.
The replacement must pass field-local typing, Unicode/trailing-space title
handling, selection, direct UndoManager undo/redo, focus, read-only and composition
regressions as well as the existing workspace suite. In-process fixtures do not
establish physical IME, displayed system cursor or stylus behavior.

## v1.2.0 exact-source Native checks — 5 November 2026

Source [`ca051953`](https://github.com/icode100/iNotes/commit/ca051953ff5e89239ed1bbed51ac033e02df5e35)
passed [Native checks 42014303977](https://github.com/icode100/iNotes/actions/runs/42014303977).
The run used macOS **26.6.2 (25G83)**, `macos-26-arm64` image
`20261026.0455.2`, Swift **6.3.3** (`swiftlang-6.3.3.1.3 clang-2100.1.1.101`),
Xcode **26.6** and iPhoneSimulator SDK **26.5**.

- **126 XCTest tests, zero failures**, 8.975 seconds (9.002 seconds wall time).
- ARM64 optimized Mac packaging passed. Native diagnostics passed **802 editor**,
  **520 workspace**, **31 equation**, **12 ruled-text**, **8 shortcut** and
  **62 numbering/title/store** checks, plus store/updater, **16 updater
  configurations** and independent backup integration.
- Mounted-DMG verification passed checksum, strict ad hoc bundle/helper/framework
  signatures, ARM64, deployment target, Applications link, all twelve scenery
  hashes, math resources, adaptive icon/fallback and plain persistence smoke checks.
- iPad simulator compilation reported **BUILD SUCCEEDED**. The logged AppIntents
  metadata warning reported that no AppIntents.framework dependency was present;
  this compilation does not establish physical-device behavior.
- Six sheet-switch observations each retained **13 total / 12 post-turn samples**,
  stable probe identity, zero measured drift and no collapse events. The injected
  first-turn stall had a **0.871727625 s** maximum sample gap; late samples do
  not establish continuity during that unsampled interval.
- The 49,127-node hierarchy import measured **2.827 s**, with folder query
  **0.083 s**. Logged disk sizes were rounded `du` results: **40M app**, **33M
  DMG**, **1.5M Sparkle**; these are neither exact file-byte counts nor RAM.

These passing results apply to this source and this Native-check build, not the
separately built release attempt below. They do not establish actual displayed
cursor captures, physical stylus/Pencil, older macOS, real cloud delivery or an
updater installation. Temporary evidence is
`/private/tmp/inotes-v1.2-native-evidence.json` and
`/private/tmp/inotes-v1.2-native-logs.zip`.

## v1.2.0 / build 2018 signed release failed before publication — 5 November 2026

[Signed release run 42015405171](https://github.com/icode100/iNotes/actions/runs/42015405171)
used fresh counter **16**, build **2018**, tag `v1.2.0`, and exact source
`ca051953ff5e89239ed1bbed51ac033e02df5e35`. Its runner logged macOS
**26.6.2 (25G83)** and image `macos-26-arm64` `20261026.0455.2`.

The release repeated **126 XCTest tests, zero failures**, in **12.917 seconds**
(12.955 seconds wall time), built the ARM64 app/DMG and passed the build's plain
smoke checks, including **62 numbering/store** and **16 updater configuration**
checks plus independent backup integration. The hierarchy fixture measured
**3.545 s** import and **0.070 s** folder query. The build's disk-image checksum
verification passed.

The subsequent native verification exited **1** with the exact failure:
“Workspace diagnostic failed: restoring the heading restores its previous
layout height”. Before that failure, **802 native editor**, **31 equation**,
**8 shortcut** and **12 ruled-text** checks passed. No completed workspace-suite
pass is claimed for this release attempt. Ed25519 appcast preparation/signature
probes and publication did not run. No public 1.2.0 release assets were created,
so no independent public-asset result exists. Preserve the tag and build
reservation; do not rerun changed source with build 2018.

The earlier passing Native run and initial user QA do not establish the cause of
this release-only observation or a fix. Added logging is diagnostic evidence
only until the new exact source is validated. The concise failure record is
`/private/tmp/inotes-v1.2-release-summary.json`.

## v1.2.0 local QA and publication preparation — 5 November 2026

Source candidate based on `150d5466abcd8608f7a46ba07fa227585f50eb52`.
This is not yet a published release. The user authorized building/opening an
isolated QA app, with no computer control. On **5 November 2026**, the user
confirmed that the QA app works and explicitly requested GitHub publication.
That satisfied the manual-QA and publication-authorization gate for the initial
candidate. The later exact-source Native pass and release run 16 failure are
recorded separately above. This historical QA record does not claim that
**1.2.0 / build 2018** was published or that a later-source candidate passed.
The candidate changes paper/ink preferences, immediate blank-sheet creation,
inline titles, Mac keyboard zoom and default fit-to-width. No archive format,
dependency, pressure, pane policy or update-signing identity changes.

Host: macOS **27.2 (26B123)**, Apple silicon, Apple Swift **6.4.2**
(`swiftlang-6.4.2.1.9 clang-2100.4.1.1`), Command Line Tools selected at
`/Library/Developer/CommandLineTools`.

- `TMPDIR=/private/tmp bash scripts/test.sh` passed **126 tests, 0 failures**
  in **3.67 seconds**, using the CLT standalone runner's same XCTest methods.
  New coverage includes scenery/legacy preference resolution, fixed papers,
  neutral pitch guides, all-paper contrast and canonical ink preservation.
  The first sandboxed run could not create 25 temporary backup fixtures; the
  unchanged suite passed outside that restriction. No test guard was weakened.
- Shell syntax checks and the iPad project plist lint passed. These do not
  establish iPad compilation.
- `bash scripts/build-macos.sh` stopped before packaging because full Xcode's
  `actool` is unavailable. `bash scripts/verify-macos.sh` found no v1.2 installer.
  `xcodebuild ... -destination 'generic/platform=iOS Simulator'
  CODE_SIGNING_ALLOWED=NO build` could not run with CLT selected.
- Appcast preparation stopped because the release DMG was absent. Signature
  probes require that final DMG/feed and have not passed for this candidate.
  No private key was printed or regenerated, and nothing was uploaded.

After the final source freeze, an ARM64 optimized Mac build passed using SwiftPM
with `--build-system native --disable-sandbox --jobs 4 -c release --arch arm64`
and workspace-local caches/scratch. The existing SwiftMath resource-lookup patch
was applied only in the disposable dependency checkout, as in release packaging.
The build logged existing Swift 6.4 actor/Sendable warnings in navigation code
under the project's Swift 5 mode; it completed successfully in **24.48 seconds**.

The isolated QA binary passed `--smoke-test --editor-test`:

- **803 native editor**, **520 workspace**, **31 equation**, **12 ruled-text**,
  **8 tool-shortcut** and **62 numbering/title/store** checks; existing
  store/updater checks, including **16 updater configurations**, and independent
  backup integration also passed.
- New native coverage includes initial width fit, passive viewport resize,
  clipped backing width, explicit zoom retention and reset, keyboard zoom,
  editor/focus/caret/undo/content preservation, all 23 paper renderings, canonical
  custom colors, and in-gamut/extended/Display P3 picker conversion. Title-store
  checks cover blank defaults, repeated Unicode renames, clearing, numbering,
  complete image-bearing page preservation and save/reopen.
- The 49,127-node hierarchy import completed in **1.005 s**, with folder query
  **0.018 s**. These are this host's diagnostic measurements.
- Sheet-switch samples retained the minimum 12 post-turn observations and showed
  **zero measured frame drift/collapse changes** with stable probe identity.
  The injected first-turn stall produced a **0.743 s** first sample gap; late
  observations do not establish continuity through that unsampled interval.

These are in-process native fixture diagnostics with isolated storage/preferences,
not external computer control, actual displayed-hover captures, interactive
color-panel/menu testing or physical stylus validation. No pane diagnostic
threshold or production pressure behavior was weakened.

QA app: `dist/iNotes-QA-1.2.0.app`, version **1.2.0 / QA build 1**, separate
identity **`io.inotes.qa.v120.20261105`**, with no Sparkle configuration.
Its plist and launch environment point to
`/private/tmp/inotes-v1.2-qa-p6eobxe5`; creation of that isolated `Library.json`
was verified after launch. The app was opened for user QA without computer
control. The user confirmed that this QA app works on **5 November 2026** and
authorized publication. This is the user's aggregate manual result, without a
separate claim that physical stylus, cloud delivery or every supported OS was
tested. Production notes were not used by the automated checks.
ARM64 architecture and strict ad hoc app/framework/helper signatures passed.
The QA app uses the fallback ICNS; it does not verify the adaptive icon,
release DMG, Ed25519 release signatures or separately built public assets.

QA executable: **6,339,552 bytes**, SHA-256
`718a79abff20ca05e7f578d69000332fbff3961310de88b6bc25a2baa57aaa58`.
The app contains **39,807,789 regular-file bytes** excluding duplicate symlink
targets; these are file sizes, not RAM measurements. The source/manifests
fingerprint is
`f4f179a45ba578373ca04e200b950a990d9821837608615a982e176db4ddf1c3`
(SHA-256 over `git ls-files Sources Package.swift Package.resolved` entries,
each path, NUL, file bytes, NUL). No source file was newer than the QA executable.
Temporary logs are `/private/tmp/inotes-v1.2-core-tests.log`,
`/private/tmp/inotes-v1.2-qa-build.log`,
`/private/tmp/inotes-v1.2-native-tests.log` and
`/private/tmp/inotes-v1.2-qa-package.log`; artifact metadata is in ignored
`dist/qa-v1.2.json`.

The user-facing QA checklist for this candidate was:

| Area | Required check |
| --- | --- |
| Matching paper | Every scenery in light/dark; dark Ruby Hills is maroon-black; Forest preference resolves to Nature |
| Fixed paper | Vintage White/Black, Pitch White/Black and all five pastels; visible checked menu state; pitch dots/rules/grid stay grey |
| Ink | All presets and custom picker, change themes, draw, undo/redo and relaunch; original colors/content persist |
| Title | New sheet without a dialog, multiword/Unicode input in underlined title, clear to blank, 256-character paste, title-local Select All and tool-letter typing |
| Zoom | Initial fit to actual editor width, Command-Plus/Equals/Minus, pinch zoom, Fit Page Width, narrow/expanded panes, explicit zoom retained after theme/pane changes |
| Existing safeguards | Text/ink/images/objects together, whole-page Select All from all tools, cursor appearance, pane hide/show/sheet switches, numbering and persistence |

Do not infer visible cursor/menu correctness or physical stylus behavior solely
from callback/in-process checks. Physical tablet/Pencil, iPad, older macOS and
cloud delivery remain separate. The later exact-source Native pass and failed
release attempt are recorded above; no public 1.2.0 assets were published.
The user's publishing authorization does not establish hosted or public-asset
results for later source.

## Published v1.1.0 / build 2017 — 4 November 2026

Released source [`7946a931`](https://github.com/icode100/iNotes/commit/7946a931c8283e5fc0429fbd1d400f22d76312a5)
passed [exact-source Native checks 41830398706](https://github.com/icode100/iNotes/actions/runs/41830398706):
**122 XCTest tests, zero failures** (12.378 seconds), Mac release packaging,
**392 editor, 448 workspace, 31 equation, 12 ruled-text, 8 shortcut and 49
numbering/store checks**, plus 16 updater-configuration checks, store and
independent backup integration.
The mounted installer passed its signature, resource and persistence checks,
including all 12 original scenery hashes. iPad simulator compilation passed for
ARM64 and x86_64. Native-check tools were macOS 26.6.2 (25G83), Swift 6.3.3,
Xcode 26.6 and iPhoneSimulator SDK 26.5. Sheet-switch diagnostics retained their
minimum 12 post-turn samples and reported zero observed drift/collapse events;
logged sampling gaps, including the injected first-turn stall, do not establish
continuity across the unsampled intervals.

[Signed release run 41831928682](https://github.com/icode100/iNotes/actions/runs/41831928682)
**passed**, using fresh counter 15 and build `2002 + 15 = 2017`. It repeated
122 XCTest tests with zero failures (9.822 seconds), packaging, 392 editor/448
workspace/31 equation/12 ruled-text/8 shortcut/49 numbering checks, existing
store/updater and backup integrations, mounted verification and all five
update-signature probes before publishing the new v1.1.0 release. Its runner
logged macOS 26.6.2 (25G83), image `macos-26-arm64` version `20261026.0455.2`;
the release log did not print exact compiler/SDK versions. The tag points to
`7946a931c8283e5fc0429fbd1d400f22d76312a5`.

Independent downloaded-public-asset verification on macOS 27.2 (26B123) passed:

- The versioned and default latest feeds matched the release asset bytes on
  their first readback, advertised **1.1.0 / build 2017**, and enclosed the
  matching HTTPS installer with its exact byte length.
- The public installer matched its published SHA-256 checksum and GitHub asset
  digest. Feed/archive Ed25519 verification and all five valid, changed-feed,
  unsigned-feed, changed-archive and wrong-key probes passed against the
  committed public key.
- Read-only mounted verification passed strict ad hoc app/framework/helper
  signatures, ARM64 architecture, deployment target, Applications link, native
  adaptive icon, all 12 scenery hashes, math resources/licenses and plain
  store/backup smoke checks. Version **1.1.0**, build **2017** and identity
  `io.inotes.app` were explicitly verified. The downloaded binary's 49,127-node
  import took **1.116 s**, with indexed folder query **0.021 s**.
- The original v1.0.4 tag and all seven prior release assets retained their
  recorded identities, sizes and digests. The new release added separate
  assets; no old installer or signed feed was replaced.

Public installer `iNotes-1.1.0-arm64.dmg`: **34,410,451 bytes**, SHA-256
`61d36bfec975170f84eda29d8a1958499c2de359d303bd97335ed74237a8a117`.
The app contains **41,133,627 regular-file bytes**; its executable is
**6,166,608 bytes**, SHA-256
`17bf11650c76fde7c989b4d09ecd932f563b53e8fd00f7b0670226c7c3955353`.
The **1,268-byte** appcast SHA-256 is
`82e88cdaacac613b516465ebdc241749b8ed0d769054740103dedf7c1f489f73`.
These artifact sizes do not measure RAM. The verified public installer/checksum
were copied to `dist/iNotes-1.1.0-arm64.dmg` and its `.sha256` companion; this is
the downloaded public build, separate from the locally compiled QA apps.

Evidence is `/private/tmp/inotes-v110-ci-final-logs`,
`/private/tmp/inotes-v110-ci-final-verification.json` and
`/private/tmp/inotes-v110-release/{verification.json,hosted-complete-log.txt,signature-probes.log,mounted-dmg-verification.log}`.
The user passed the initial local candidate QA and then requested the Pen-only
Extra Broad increase to 1.5 mm. That numeric correction received compilation,
plain smoke and hosted native checks; no second manual pass is claimed. The
candidate and correction records below preserve their status at the time.
No local computer control, interactive UI automation, editor harness or simulator
launch was used. The installed app and real notes were not modified. Actual
updater installation, physical stylus/iPad, older macOS and real provider
delivery remain unverified for this build. Distribution remains ad hoc signed,
not Apple notarized. At that publication, the next fresh signed-release run was
**16**, targeting build **2018**; build 2017 remained reserved. The later run 16
failure is recorded above.

## v1.1.0 final Pen width correction — 4 November 2026

The user reported **all manual checks passed** in the isolated local candidate,
then requested only Pen Extra Broad increase from 1.3 to **1.5 mm**. Pencil and
Straight Line remain **1.3 mm**; Brush/Marker remains **2 mm**. The final numeric
mapping and the existing native width diagnostic were updated. The user's
manual result applies to the tested candidate before this final Pen correction;
it is not a claim of a second manual pass or physical-stylus validation.

The original QA app and its test notes remain intact. The corrected source
compiled incrementally in **2.32 s**. `dist/iNotes v1.1 QA 2.app` has isolated
identity `io.inotes.v110-qa2-20261104`, QA build **2**, disposable notes and no
updater. Its strict app/helper signatures, ARM64 architecture and 12 artwork
hashes passed, along with plain storage/backup smoke checks and 49 numbering
checks. The 49,127-node import took **1.520 s**, query **0.043 s**. The executable
is 10,104,512 bytes, SHA-256
`72ad1a6ef3d082b32572bc895cbe05796ff9e9077e8272614137349ed819988c`;
the app contains 43,572,662 regular-file bytes. These are Debug artifact sizes,
not RAM measurements. No local UI diagnostics or computer control ran.

Evidence is `/private/tmp/inotes-v110-final-build.log`,
`/private/tmp/inotes-v110-final-package.log`,
`/private/tmp/inotes-v110-final-smoke.log` and
`/private/tmp/inotes-v110-qa2-20261104/{verification,source-inputs}.json`.
Exact-source hosted checks and release publication remain pending. The release
build reservation is still 2017; Native checks do not advance the signed-release
workflow counter.

## v1.1.0 / planned build 2017 candidate — 4 November 2026

Candidate based on `ec903e4e3f57b07cb4d3697a6ded78e6fddc99d2`, with the compiled
source snapshot identified by `/private/tmp/inotes-v110-qa-20261104/source-inputs.json`.
Arctic, Open Skyscape, Ruby Hills and Nature replace Forest; Coast and Alpine
remain. A persisted Forest preference resolves to Nature throughout the scenery,
accent and checked-menu paths. Extra Broad follows Broad at 1.3 mm for
Pen/Pencil/Straight Line and 2 mm for Brush/Marker. Existing Fine defaults,
Highlighter choices, custom widths and stored strokes retain their prior paths.
No production storage, numbering, selection, undo, cursor/input or native pane
layout code changed. This scope review is not proof of absence of regressions.

Local results on macOS 27.2 (26B123), Swift 6.4.2 Command Line Tools:

- `bash scripts/test.sh`: **122 standalone tests, zero failures, 3.85 seconds**
  with native file access and temporary test directories. The first sandboxed
  attempt reported 25 backup-file-coordination failures; no test or safety
  assertion was weakened. Numbering, archive compatibility, mixed payloads,
  backup retention, bounded file reads and hierarchy-query regressions remain.
- Native SwiftPM Debug compilation of the frozen source passed in **34.44 s**,
  using `--disable-sandbox`, `--jobs 4` and the pinned SwiftMath resource lookup
  patch only in the disposable dependency checkout. Existing Sendable warnings
  in tool shortcuts/workspace restoration and the native-build-system
  deprecation warning remain. No dependencies or deployment targets changed.
- The signed isolated QA app passed plain `--smoke-test`: store/updater checks,
  **49 numbering/store checks**, independent backup integration, exact
  save/reopen and mixed-payload preservation. Its 49,127-node leaf-first import
  took **1.541 s** and indexed folder query **0.041 s**. No editor/UI harness ran.
- Strict ad hoc app/framework/helper signatures, ARM64 executable, QA bundle
  identity, temporary-library setting and absent updater keys passed. The
  artwork verifier passed all **12** bundled original PNG hashes/dimensions;
  the eight new images match the supplied files byte-for-byte. Scenery is
  **30,143,035 bytes**, an increase of **10,965,704 bytes** from the six old
  images. The bounded native image cache remains unchanged.
- Shell syntax, iPad project/Info plist syntax and `git diff --check` passed.
  Full `build-macos.sh` stopped at missing full-Xcode `actool`; the iPad build
  stopped because `xcodebuild` requires full Xcode. Local DMG verification and
  signed-appcast/signature regression checks are deferred until a full package
  exists. The QA icon needed native tool access after sandboxed `iconutil`
  rejected its otherwise valid iconset; final native packaging/signing passed.

The local app is `dist/iNotes v1.1 QA.app`, identity
`io.inotes.v110-qa-20261104`, version **1.1.0**, separate **QA build 1**. It has
a fresh mixed-content notebook in `/private/tmp/inotes-v110-qa-20261104/library`,
separate preferences and disconnected updater. The app was not opened for UI
testing. Launch and manual instructions are in `dist/Launch iNotes v1.1 QA.command`
and `dist/v1.1-QA.txt`. The executable is **10,104,512 bytes**, SHA-256
`13519627426d55cd3e36879de491d3ed829e01d77280c12cc7b16449a7e1bd61`;
the app has **43,572,656 regular-file bytes**. These Debug QA sizes do not measure
release installer size or RAM. The manifest is
`/private/tmp/inotes-v110-qa-20261104/verification.json`.

Evidence: `/private/tmp/inotes-v110-core-native.log`, `inotes-v110-build.log`,
`inotes-v110-qa-smoke.log`, `inotes-v110-package-qa-native.log`,
`inotes-v110-packaging.log` and `inotes-v110-ipad.log` in the same `/private/tmp`
directory. Mac/iPad scenery and nib diagnostics were extended and Mac diagnostics
compiled, but no local `--editor-test`, simulator launch, computer control or
interactive UI automation was used. Actual displayed cursor, menu checkmarks,
theme transitions, pane geometry, stylus/iPad, older macOS and provider delivery
remain unverified for this candidate.

User manual QA and exact-source hosted Native checks are pending; **v1.1.0 has
not been published**. Public-feed/workflow preflight on 4 November 2026 confirmed
1.0.4/build 2016 and release counter 14. Fresh run 15 reserves build 2017; recheck
before publication. Existing release tags, installers and signed feeds remain
unchanged.

## Published v1.0.4 / build 2016 — 3 November 2026

The user confirmed both fixes in the isolated QA app and authorized publication.
Released source [`c3e7069`](https://github.com/icode100/iNotes/commit/c3e7069e8b5f82455629d33c1b23e14c8515a9bd)
passed [Native checks 41655595986](https://github.com/icode100/iNotes/actions/runs/41655595986):
122 XCTest tests, Mac release packaging, **392 editor, 406 workspace, 31 equation,
12 ruled-text, 8 shortcut and 49 numbering/store checks**, existing store/updater
and backup integrations, mounted installer verification, and ARM64/x86_64 iPad
simulator compilation. Hosted tools were macOS 26.6.2 (25G83), Swift 6.3.3,
Xcode 26.6 and iPhoneSimulator SDK 26.5. The corrected Select All fixture checks
the actual offscreen window's responder chain without assuming global key-window
ownership; it retains the content, undo and unrelated-field assertions.

[Signed release run 41657334792](https://github.com/icode100/iNotes/actions/runs/41657334792)
was fresh counter 14, producing build `2002 + 14 = 2016`. It repeated 122 tests,
packaging, the complete native suite, mounted verification and all five
update-signature checks, then uploaded and verified the distinct installer and
checksum, recorded the source commit, and replaced the signed feed last.
**The workflow concluded failure:** its bounded 120-second readback continued
receiving cached feed bytes. No binary was rebuilt or reuploaded, no new release
run was started, and no signed feed was edited to work around that result.
Independent downloaded-public-asset checks subsequently established successful
publication:

- Both versioned and default latest feed URLs returned identical bytes matching
  GitHub's new asset digest and advertising **1.0.4 / build 2016** with the exact
  build-numbered HTTPS installer enclosure and byte length.
- The downloaded installer matched its SHA-256 file and API asset digest.
  Ed25519 feed/archive verification and all five valid, tampered, unsigned and
  wrong-key signature checks passed against the committed public key.
- Read-only mounted verification passed ARM64, strict ad hoc bundle/helper
  signatures, deployment target, Applications link, adaptive icon, scenery
  hashes, math resources/licenses and plain persistence/store/backup smoke
  checks. A separate metadata check explicitly asserted the app's version 1.0.4,
  build 2016 and `io.inotes.app` identity. The downloaded binary's 49,127-node
  import took 1.033 seconds and folder query took 0.020 seconds.
- Preservation checks confirmed the original annotated v1.0.4 tag object
  `3c1121e75bb1588127c48be7729333676631619b` still peels to
  `d7338419042a4512c569af992ab2384fc088762d`. All four previous build-2012 and
  build-2015 installer/checksum asset IDs, sizes and SHA-256 digests remained
  unchanged; only the new installer/checksum were added and the feed replaced.

Public installer `iNotes-1.0.4-build2016-arm64.dmg`: **24,648,457 bytes**, SHA-256
`fb6cb2bb73b3da2b43ec55f2681e8693eb765b213222eccc1babf708cd24f215`.
The app contains 30,164,149 regular-file bytes; its executable is 6,164,768 bytes,
SHA-256 `88064745ca56bebbfaf8fd556ceb28d30c477a108d1edad017b9addd6363ab8c`.
The 1,278-byte appcast SHA-256 is
`ecc78a7e9c0fec299d592721c25e1f3862b9f9408e07162f3b8b5725e2acf728`.
These are artifact sizes, not RAM measurements.

Independent verification used macOS 27.2 (26B123), Swift 6.4.2 and disposable
libraries. Evidence is under `/private/tmp/inotes-release2016`: hosted logs in
`logs-41655595986` and `logs-41657334792`, downloaded files in `public`, and
`public-signatures.log`, `public-installer.log`, `verification.json` and
`preservation.json`. No local interactive UI harness or computer control was
used; the installed app and real notes were not modified. Actual updater
installation, physical stylus/iPad, older macOS and real provider delivery remain
unverified for this build. Distribution remains ad hoc signed, not Apple
notarized. The next fresh signed-release run is 15 and must produce build 2017
or higher; build 2016 remains reserved despite its workflow's cache timeout.

## Build 2016 publication preparation — 3 November 2026

The user confirmed that both changes work in the isolated QA app and explicitly
authorized publication on 3 November 2026. This satisfies the combined manual-QA
gate recorded below; no local computer control or interactive UI automation was
used. Physical stylus/iPad, older macOS and real cloud-delivery coverage are not
established by that confirmation.

[Native checks 41653405478](https://github.com/icode100/iNotes/actions/runs/41653405478)
on `136353235a7a975960e07aba6ec28547159ffa88` passed 122 core tests, release
packaging and the plain store/backup smoke checks, including 49 numbering checks.
It stopped in the new Select All diagnostic at action dispatch from the Text
responder; installer verification and iPad compilation were skipped. Publication
has not started. The public feed still advertised 1.0.4/build 2015 and the latest
release workflow counter remained 13 when checked. The next fresh release run
14 is reserved for build 2016; exact-source checks must pass before dispatch.

The diagnostic-only correction resolves the actual offscreen fixture's first
responder and expected native action target, then uses AppKit responder-chain
dispatch. The fixture cannot assume that it owns the application's global key
window. Selection, payload, undo and unrelated-field assertions remain in place;
no production input behavior or user-confirmed QA binary was changed by this
correction. The local native Mac compilation passed; the interactive harness is
left to hosted checks under the user's no-computer-control instruction.

## Page numbering and tool-independent Select All candidate — 3 November 2026

Implementation commit `7a379f0c4f43ccc601fd4508fdc31bada83abc4e`, based on
published-build record `1f7cbd6`. This is an unpublished v1.0.4 / build 2016
candidate. Active sheets are numbered consecutively in saved page order within
their immediate chapter/topic. Deleting the middle page closes the gap; new
pages append, and native list drag reordering updates the numbers. Valid older
libraries with gaps normalize on load without changing IDs, titles, timestamps,
stored array order or page payloads. Trash retains unique archival numbers for
older-reader compatibility. Command-A from any page tool selects the whole mixed
page while keeping the selected tool; unrelated focused text fields keep native
Select All. Image-bearing iPad pages retain their existing read-only restriction.

Local results on macOS 27.2 (26B123), Swift 6.4.2 Command Line Tools, macOS SDK 27.2:

- `bash scripts/test.sh`: **122 standalone tests, zero failures, 3.60 seconds**.
  Numbering regressions cover deletion/reset, reorder/move/update, restore,
  duplication/import, formats 1/2/3, retained mixed payloads, invalid mutation
  rollback, date/number tampering, stale counters and cross-parent Trash
  collisions. The 10,000-sheet folder restore took 0.039 seconds; the 49,127-node
  subtree query took 0.020 seconds. The first sandboxed run hit the existing
  native file-coordination restriction in backup tests; the successful run used
  native access with temporary test folders only.
- The final native SwiftPM Debug Mac build passed with `--disable-sandbox`,
  `--jobs 4`, and caches/scratch under `.build`. The final incremental compilation
  took 3.71 seconds after the initial 32.39-second build. Existing workspace
  concurrency and deprecated build-system warnings remain. The pinned SwiftMath
  resource-lookup patch was applied only to the disposable dependency checkout.
- The final isolated QA app passed plain `--smoke-test`, including **49 new
  numbering/store checks** for delete/reset, native move offsets, folders/Trash,
  invalid or filtered moves, retained sheet selection/content, exact archive
  bytes and save/reopen. Existing store/updater and independent backup integration
  checks passed too. Its 49,127-node import took 1.547 seconds and folder query
  took 0.041 seconds. This command did not run the editor/UI harness.
- Strict ad hoc bundle signature, ARM64 architecture, isolated bundle identity,
  temporary library setting and absent updater keys were verified. Shell syntax,
  iPad project plist syntax and `git diff --check` passed.

The QA app is `/private/tmp/inotes-2016-qa-20261103/iNotes QA.app`, identity
`io.inotes.combined-qa-20261103`, marketing version 1.0.4 and separate QA build 1.
Its disposable library is `/private/tmp/inotes-2016-qa-20261103/library`; fresh
fixtures include three pages plus body text, ink, a movable text box, equation
and PNG image. It has separate preferences, no updater configuration and no
connected production backup folders. The executable is 10,101,520 bytes, SHA-256
`144250a5b241d086883bae067d577c599397c4150632e9e2edacd09eea79c3df`;
the app contains 38,044,783 regular-file bytes. These Debug QA artifact sizes
are not release-DMG or RAM measurements. QA instructions and a verification
manifest are beside the app in `TESTING.txt` and `verification.json`.

Evidence: `/private/tmp/inotes-sheet-number-core-final.log`,
`/private/tmp/inotes-sheet-number-build.log`,
`/private/tmp/inotes-combined-build-final.log`, and
`/private/tmp/inotes-combined-qa-smoke.log`.

`bash scripts/build-macos.sh` stopped at the missing full-Xcode `actool`
preflight; the documented iPad simulator build stopped because `xcodebuild`
requires full Xcode. DMG verification and local signed-appcast/signature
regressions therefore remain deferred. No new DMG, signed update or public asset
was published. Full Mac editor/responder diagnostics and opt-in iPad diagnostics
were extended and compiled where supported, but **not executed**: the user
requested manual UI testing and no computer control. No UI automation was used.
Live Cmd-A/menu/drag behavior, cursor display and physical stylus/iPad checks
remain unverified. Publication of build 2016 awaits the user's combined QA result,
full hosted Native checks on the final source, and the release preflight/feed
and workflow-counter recheck.

## Published v1.0.4 / build 2015 — 2 November 2026

Released source [`7c62227`](https://github.com/icode100/iNotes/commit/7c6222769b5aa44cd985454396cdd39024aad746)
passed [Native checks 41452230322](https://github.com/icode100/iNotes/actions/runs/41452230322):
111 XCTest tests, Mac release packaging, 300 editor/406 workspace/31 equation/
12 ruled-text/8 shortcut checks, store/backup checks, mounted installer verification
and iPad simulator compilation. The hosted environment was macOS 26.6.2 (25G83),
Xcode 26.6, Swift 6.3.3 and iPhoneSimulator SDK 26.5. Its injected-stall switch
collected 12 post-turn observations over 2.284 seconds, with a 0.973-second first
sample delay and zero observed drift. This records coverage gaps rather than
claiming uninterrupted observation.

[Release run 41454707559](https://github.com/icode100/iNotes/actions/runs/41454707559)
(counter 13, build `2002 + 13 = 2015`) passed 111 tests, packaging, the full native
suite, mounted verification and all five update-signature checks. It uploaded
and verified the distinct installer/checksum and replaced the signed feed last.
**The workflow nevertheless concluded failure:** its immediate post-upload
readback received different cached feed bytes. No new binary was generated or
reuploaded to work around this. Subsequent independent public checks below
established that publication had completed successfully. The publication helper's
follow-up change waits a bounded interval for exact signed-feed bytes; it does
not weaken byte/signature checks or alter the already published artifacts.

The follow-up publication helper passed 23 offline control-flow scenarios,
including stale-then-fresh responses at both feed URLs, transient HTTP failure,
bounded failure for persistently stale responses and immediate prepublication
mismatch rejection. Production polling shares a 120-second deadline across both
URLs, with 15-second request caps. Timeout tests shorten only temporary script
copies to one second; mocked network/signature calls establish neither actual
CDN timing nor cryptographic validity. Bash syntax and whitespace checks passed.
Log: `/private/tmp/inotes-publish-rebuild-mock-test.log`.

Independent downloaded-public-asset verification on macOS 27.2 (26B123) passed:

- Versioned and default latest feeds were byte-identical, advertised 1.0.4 build
  2015 and matched GitHub's new appcast asset digest. Ed25519 feed/archive
  verification and all five valid/tampered/unsigned/wrong-key checks passed.
- The public installer matched its checksum, had valid strict ad hoc signatures,
  contained the ARM64 app with version 1.0.4/build 2015, and passed the deployment,
  Applications link, adaptive icon, scenery hash, math-resource/license and
  persistence checks.
- The downloaded binary passed 300 editor, 406 workspace, 31 equation, 12 ruled-text,
  8 shortcut and 16 updater checks, plus store/hierarchy/backup integrations.
  Import of 49,127 nodes took 1.029 seconds; query took 0.021 seconds. Its deliberate
  stall lasted 0.651 seconds; 12 post-turn observations followed within 0.935 seconds,
  with zero observed drift and no pane-collapse events.
- Independent preservation review confirmed the original v1.0.4 tag still resolves
  to `d733841`, original installer/checksum asset IDs and original SHA-256 are
  unchanged, and release notes record the new source commit and build.

Public asset `iNotes-1.0.4-build2015-arm64.dmg`: 24,555,573 bytes, SHA-256
`442b037a0065ebbb15172c881ae8e374ba7ef8f94da258876ef5956ab100fb3f`.
The app contains 30,018,805 regular-file bytes; this is not a RAM measurement.
The 1,278-byte appcast SHA-256 is
`968a65952b278152e94557971f436806bcb0dca6e54a6ed2c4f58c99d113d2aa`.

Evidence: `/private/tmp/inotes-build2015-ci-hosted.log`,
`/private/tmp/inotes-build2015-release.log`,
`/private/tmp/inotes-public-104-build2015-verification.log`,
`/private/tmp/inotes-public-104-build2015/verification.json` and
`/private/tmp/inotes-preservation-report.json`. Checks used temporary libraries;
the installed app and real notes were not modified. Actual updater installation,
real provider upload/deletion propagation, older macOS and physical stylus/iPad
coverage remain unverified for this build. Distribution remains ad hoc signed,
not Apple notarized. The next new release run (14) must produce build 2016 or higher.

## Release run 12 stopped before publication; build 2015 preparation

Source [`9c1fee8`](https://github.com/icode100/iNotes/commit/9c1fee875719e7b69dbf38cfb156ec20fa3a374a)
passed [Native checks 41446989533](https://github.com/icode100/iNotes/actions/runs/41446989533):
111 XCTest tests, Mac packaging, 300 editor/399 workspace/31 equation/12 ruled-text/
8 shortcut checks, store/backup checks, mounted installer verification, and iPad
simulator compilation. Hosted log: `/private/tmp/inotes-backups-ci-hosted.log`.

The [signed release run 41448614734](https://github.com/icode100/iNotes/actions/runs/41448614734)
(counter 12, build 2014) passed core tests and packaging but stopped before any
asset publication. The existing workspace sheet-switch diagnostic got only one
sample in its 0.6-second wall-clock window. It recorded stable probe identity,
no pane-collapse changes and zero measured frame drift; the sample-count
requirement failed. This does not prove unobserved geometry was correct.
The signing seed was removed by the workflow cleanup step. Public build 2012,
its feed and original assets were unchanged. Failure log:
`/private/tmp/inotes-backups-release-run12.log`.

The diagnostic now samples immediately after the switch and then requires at
least 12 genuine post-run-loop geometry observations over at least 0.6 seconds,
with a 5-second timeout. Every early observation, drift measurement and KVO event
is retained. A controlled 0.65-second first-turn stall reproduces the missed-window
case; first-sample delay and sampling gaps are logged even on success. Geometry
tolerances, probe/pane/content/tool/undo checks and presentation-layer motion
tests are unchanged. No production navigation/layout behavior changed.

Local Debug build and the full native harness passed after this adjustment:
301 editor, 406 workspace, 31 equation, 12 ruled-text, 8 shortcut and 16 updater
checks, plus store/backup/hierarchy integrations. The injected stall lasted
0.651 seconds; its switch recorded 12 post-turn observations over 0.962 seconds,
with a 0.742-second initial gap, zero observed drift and no pane-collapse events.
These measurements are explicit about the unsampled gap. Logs:
`/private/tmp/inotes-backups-build2015.log` and
`/private/tmp/inotes-backups-native2015.log`. The 111 core tests had already passed
on the unchanged backup/core sources; full hosted checks will rerun them.

The new run must use build 2015 (counter 13), preserving the failed 2014 slot.
Offline publication-control tests passed 19 mocked scenarios, including build/
version/source-commit guards, collisions, public-byte verification ordering and
best-effort restoration after feed-upload failure. These mocked signature calls
do not establish cryptographic validity. Log:
`/private/tmp/inotes-publish-rebuild-mock-test.log`.

## Backup-retention release preparation, build 2014 — 2 November 2026

The user authorized publishing a same-version v1.0.4 rebuild. Public build 2012
and release-workflow counter 11 were rechecked; QA build 2013 is also reserved.
Defaults now use 2014 and the release offset is `2002 + GITHUB_RUN_NUMBER`, so
the next new workflow run (12) produces 2014 and run 13 produces 2015.

A prepublication source review found a historical-recovery edge case: an
unverified corrupt daily/weekly representative could displace a valid older
copy. Retention now verifies all selected recovery representatives before
deleting alternatives, replans around corrupt files, and stops cleanup if its
verification budget is exhausted. All retained identities are rechecked during
cleanup. Legacy cleanup also stops if a protected older copy changes mid-run.
Three regressions cover these cases, including actual partial-removal reporting.

Final local verification on the same CLT/macOS environment as below:

- `bash scripts/test.sh` with native coordination access: **111 tests, zero
  failures, 2.99 seconds**. Log: `/private/tmp/inotes-backups-core-final.log`.
- SwiftPM Debug Mac build passed. Log:
  `/private/tmp/inotes-backups-build-final.log`.
- A separate temporary release-check app passed the store/hierarchy/backup
  `--smoke-test`, including 16 updater configuration checks. Import of 49,127
  nodes took 1.433 seconds; folder query took 0.044 seconds. Log:
  `/private/tmp/inotes-backups-native-final.log`.
- Release workflow YAML parsed using Ruby; rebuild shell syntax and
  `git diff --check` passed.

The rebuild workflow requires the full reviewed source SHA and refuses moved
branches or reused installer names. It preserves the original tag/installer,
uploads and verifies public installer bytes before replacing the signed feed
last, and attempts to restore original feed bytes if replacement fails.
Hosted and public-asset results will be recorded separately. No additional
manual QA, cloud-delivery or physical-device pass is claimed from publication
authorization alone. The previously opened QA app was left unchanged.

## Bounded backup retention candidate — 2 November 2026

Working tree based on `f997376`; this is an unpublished v1.0.4 rebuild candidate.
Automatic backups and Back up now now share owner-isolated history with the
latest 5, up to 7 UTC daily and 4 UTC weekly recovery points, capped at 500 MiB
where files can be safely removed. The current archive is read back and verified
before pruning; the newest two valid copies remain. Identical snapshots are
skipped. Legacy backups are reviewed and explicitly selected in bounded batches,
with directory/file identity and content revalidation before deletion. Independent
exports, other owners and unknown/corrupt files are preserved. No portable archive
schema, local save cadence, editor/input behavior or dependencies changed.

Verified with Swift 6.4.2 Command Line Tools on macOS 27.2 (26B123):

- `bash scripts/test.sh`: 108 standalone tests, zero failures, 2.76 seconds.
  The 24 new tests cover retention calendars and byte budgets, ownership,
  duplicates, rapid writes and clock rollback, failed verification, corruption,
  cleanup failure/retry, changed files/directories, symbolic links, multibyte
  filenames, protected legacy recovery copies and repeatable bounded cleanup.
  Native file-coordination access is required on this host; the sandboxed run
  encountered the existing NSFileCoordinator restriction. The first native run
  exposed a test-only `/var` versus `/private/var` URL equality issue; the assertion
  now compares canonical paths while still checking exact directory contents
  and unchanged bytes. Log: `/private/tmp/inotes-backups-core-canonical.log`.
- SwiftPM Debug Mac build passed with module caches under `.build`, the native
  build system and `--disable-sandbox --jobs 4`. Existing workspace concurrency
  and deprecated build-system warnings remain. Log:
  `/private/tmp/inotes-backups-build.log`.
- The isolated, ad hoc signed Backup QA app passed `--smoke-test`: store/autosave,
  reopen/import, quit and failed-save protection, 16 updater configuration checks,
  hierarchy regressions, independent backup destinations, persistent owner identity,
  duplicate suppression, bounded rotation, latest content, failure/retry and
  disconnect. The 49,127-node import took 1.438 seconds; query took 0.043 seconds.
  Log: `/private/tmp/inotes-backups-native.log`.
- Strict ad hoc bundle signature verification and `git diff --check` passed.
  QA setup created only disposable data: 24 legacy copies, five managed copies
  after 12 distinct writes, and one permanent example export. The QA app was
  opened for user testing; visual/manual cleanup confirmation is still pending.

The QA app is `/private/tmp/inotes-backup-rotation-qa/iNotes Backup QA.app`, with
separate identity `io.inotes.backup-qa-20261102`, marketing version 1.0.4 and QA
build 2013. It uses a temporary library and a local sample backup folder, not
production notes or connected cloud destinations. Its executable is 9,875,440
bytes, SHA-256 `23ebd809d3aec3fbb05e2c21febd4cc751ae1825be6c79bbc68b66191b04d328`;
the app contains 39,333,783 regular-file bytes. These are Debug QA sizes, not
release-installer size or RAM usage.

`bash scripts/build-macos.sh` stopped at the missing Xcode `actool` preflight.
The documented iPad simulator command also stopped because `xcodebuild` requires
full Xcode. No new release DMG, signed appcast, public asset or iPad SDK result is
claimed. Native editor/cursor checks were not repeated for this backup-only patch;
no UI automation was used. Real provider upload/deletion propagation is untested.
Recheck the public feed and release counter before assigning/publishing the new
build; preserve the existing v1.0.4 tag and build-2012 installer.

## Published v1.0.4 / build 2012 — 2 November 2026

Released source [`d733841`](https://github.com/icode100/iNotes/commit/d7338419042a4512c569af992ab2384fc088762d)
passed [Native checks run 41432882320](https://github.com/icode100/iNotes/actions/runs/41432882320):
unit/integration tests, release Mac packaging, native editor/cursor regressions,
mounted DMG verification and iPad simulator compilation. The
[signed release run 41434302469](https://github.com/icode100/iNotes/actions/runs/41434302469)
(release counter 11) independently passed its build, runtime and signature gates
and published [v1.0.4](https://github.com/icode100/iNotes/releases/tag/v1.0.4) using
the existing signing identity. Its build is `2001 + 11 = 2012`; the next new
release run must use build 2013 or higher, never rerun 11 for a changed binary.

Independent public-asset verification on macOS 27.2 (26B123) passed:

- Downloaded DMG matched the published checksum. CryptoKit verified the appcast
  and DMG against the committed Ed25519 public key. All five valid/tampered/
  unsigned/wrong-key signature checks passed. The default latest-update feed was
  byte-identical to the versioned v1.0.4 feed.
- The mounted public installer passed strict ad hoc signatures, ARM64 and
  version/build checks, Applications link, adaptive icons, exact scenery hashes,
  math resource/license checks and persistence smoke tests.
- The downloaded app passed 300 editor, 399 workspace, 31 equation, 12 ruled-text,
  8 shortcut and 16 updater configuration checks, plus store/backup integration.
  The compiler/SDK-dependent editor count differs from the local QA build's 301.
  Its 49,127-node import took 1.008 seconds; folder query took 0.021 seconds.
- The user reported installing this release through the built-in updater and
  confirmed the updated app looks correct. This is user-reported end-to-end
  upgrade evidence, distinct from automated artifact verification.

The public DMG is 24,378,549 bytes, SHA-256
`8eda79d38634d9cfa95dc430d2668e6dd61587dc2235091fc3333a342b2dd558`.
The app has 29,546,789 regular-file bytes; neither size measures RAM. Public
appcast SHA-256:
`8dd628e8f5605f055f26f58f7b658b98e199b3659464a436d7a0e7d8f6e92e03`.
Verification log: `/private/tmp/inotes-public-104-verification.log`; measurements:
`/private/tmp/inotes-public-104/verification.json`. Tests used temporary libraries
and did not replace the installed app. No new physical stylus/iPad, cloud-delivery,
older-macOS, dependency-CVE, Developer ID or notarization result is claimed.

## Mac pasted images and annotations — 2 November 2026

Working-tree feature based on `e7955c0`, including the sidebar contrast fix below.
Mac sheets accept raster clipboard images and copied image files with Cmd-V in
Text or ink modes. Canonical PNG objects render behind text/ink; Select supports
movement, mixed selections, copy/cut/duplicate/delete and proportional single-image
resizing. PNG/PDF exports include images and annotations. Full-library validation
runs before page transactions; rejected undo/redo retains a retryable history
action, including partially executed groups. Format 3 protects image-bearing
libraries from older apps; image-free libraries remain compatible with format 2.

Verified with Swift 6.4.2 Command Line Tools on macOS 27.2 (26B123), without Xcode:

- `bash scripts/test.sh`: 84 standalone tests, zero failures (2.42 seconds),
  including six new image persistence, legacy, import/duplication, atomic rejection,
  byte/geometry/pixel and clipboard/page-budget tests. Native macOS access was
  needed for the existing coordinated-backup tests.
- SwiftPM Debug Mac build passed using the command/cache configuration recorded
  in the sidebar section below. No dependencies were added; the existing
  SwiftMath resource-location patch was applied to its disposable checkout.
- The final isolated ad hoc signed QA app passed `--smoke-test --editor-test`:
  301 editor, 399 workspace, 31 equation, 12 ruled-text, 8 shortcut and 16 updater
  configuration checks, plus store/hierarchy/backup integrations. The 41 new
  editor checks include private-pasteboard PNG/TIFF insertion, Text menu and Pen
  responder-chain handling, layer/input routing, mixed movement, proportional
  resizing, undo/redo and rejected-history retry. Pixel checks confirm both the
  image and ink in exported PNG and rasterized PDF.
- `git diff --check` passed. iOS-target syntax parsing passed; this is not an
  iPad SDK compilation. Shared iPad source preserves image payloads and makes
  image-bearing sheets read-only with an explicit Mac-only notice.

The final QA executable SHA-256 is
`9b42f84318fccb6963b813b7bcc6035c50fa8f0601886d8dfac608f7b952e9f7`.
The Debug QA app contains 38,687,090 regular-file bytes, including the untrimmed
test resources/framework; its executable is 9,228,736 bytes. These are test-bundle
sizes, not release-installer size or RAM measurements. Logs:
`/private/tmp/inotes-images-core.log`, `/private/tmp/inotes-images-build.log`,
`/private/tmp/inotes-images-native-final.log`. The image export artifact is
`/private/tmp/inotes-images-export.png`. Initial pixel tests exposed an invalid
AppKit bitmap fixture; it was replaced by an explicit sRGB fixture, with separate
checks that normalization preserves its pixels. The final run passed without
the temporary PDF-document-lifetime warning from the earlier test iteration.

The user tested the final QA application and confirmed image pasting and annotation work on 2 November 2026.
The harness does not take application focus or replace the user's clipboard;
native responder-chain checks are not proof of global keyboard dispatch in an
active app. Physical stylus, iPad SDK/runtime, release packaging/DMG, signed-update
artifacts and public-release checks remain unverified/deferred for this patch.

## Mac scenic sidebar contrast — 2 November 2026

Working-tree change based on `e7955c0`: scenic Mac sidebars use opaque secondary
labels and a stronger theme-colored surface over the photograph. This covers
hierarchy headers, folder kinds, add controls and footer statuses. Classic and
iPad retain hierarchical secondary styling. Navigation geometry and editor code
are unchanged.

Verified on macOS 27.2 (26B123), Command Line Tools Swift 6.4.2, without full Xcode:

- `bash scripts/test.sh`: 78 standalone core tests, zero failures. The restricted
  run encountered the two existing coordinated-backup access failures; rerunning
  with native macOS access passed without changing tests.
- `swift build --build-system native --disable-sandbox --cache-path "$PWD/.build/cache" --jobs 4 --product iNotes`
  (module caches set under `.build`): passed. Existing Swift concurrency and
  deprecated build-system warnings remain. The existing SwiftMath resource patch
  was applied only to the disposable dependency checkout.
- An ad hoc signed Debug QA app with a separate bundle ID and temporary library
  passed `--smoke-test --editor-test`: 260 editor, 399 workspace, 31 equation,
  12 ruled-text, 8 shortcut and 16 updater configuration checks, plus store,
  hierarchy and backup integration checks.
- `git diff --check`: passed.

The temporary QA executable SHA-256 is
`1b316ccdadce41784cefa5a40a37d3dd2349414b366eb77348b24d47d50585fa`.
Logs: `/private/tmp/inotes-sidebar-tests.log`,
`/private/tmp/inotes-sidebar-build.log`, `/private/tmp/inotes-sidebar-native.log`.
These are local Debug results, not release/DMG verification. Installer packaging,
signed update artifacts and iPad compilation were deferred while full Xcode is
absent. Live visual contrast review is left to the user; Computer Use permission
was unavailable. The native harness checks do not establish rendered label
contrast or physical stylus behavior.
The user subsequently tested this QA app and confirmed the sidebar fix works.

## Security fixes following v1.0.3 — 1 November 2026

Base revision `00092ba27e1da89fec5aad861f35962bc49afd29`. Codex Security's
standard scan `c3e91e99-3be2-492a-b271-db0eaeb986c3` covered all 78 tracked
text/source/configuration files; 10 PNG assets were inventoried only. It reported
two Low findings: `resource-exhaustion.import-hierarchy` (CWE-407) and
`resource-exhaustion.attachment-unbounded-read` (CWE-367). The original scan was
static; the follow-up fix-finding workflow used a fresh pre-patch investigator,
parent source tracing, and one independent read-only candidate reviewer. The
reviewer reported no concrete surviving bypass or compatibility regression.

Folder queries now build a parent-to-children index and traverse each subtree
once. Import no longer repeats the same sheet query. Attachment and archive
reads share `BoundedFileReader`: one nonblocking descriptor, regular-file/size
checks on that descriptor, 64 KiB chunks, and at most one byte beyond the caller's
limit. The picker stays at 10 MiB; archives stay at 64 MiB and still accept
individual embedded attachments larger than the picker limit. No archive schema,
editor/cursor, pressure, navigation-animation, or dependency change was made.

The source-frozen local candidate was tested in a disposable repository with
temporary libraries on macOS 27.2 (26B123), Xcode 27.2 (27B52):

| Gate / command | Observed result |
| --- | --- |
| `git diff --check`; Swift compilation in `bash scripts/test.sh` | Passed |
| Security-trigger and compatibility tests within `scripts/test.sh` | 78 XCTest tests passed. Ten new methods cover near-limit leaf-first archives, subtree semantics, exact/empty files, dense/sparse oversize, growth after metadata, short reads, pathname replacement, FIFO/directory rejection, symlinks, and archived attachments above 10 MiB |
| Command-line-tools standalone runner, compiled with `INOTES_STANDALONE_TESTS` | Same 78 methods passed, zero failures |
| `bash scripts/build-macos.sh`; `bash scripts/verify-macos.sh` | Passed ARM64 packaging, strict ad hoc signatures, mounted-DMG checks, resource hashes and store/backup integration |
| `dist/iNotes.app/Contents/MacOS/iNotes --smoke-test --editor-test` | Passed 260 editor, 399 workspace, 31 equation, 12 ruled-text and 8 shortcut checks, plus store/backup and 16 updater configuration checks |
| `xcodebuild -project iNotes.xcodeproj -scheme iNotes-iPad -destination 'generic/platform=iOS Simulator' -derivedDataPath ../ipad-derived CODE_SIGNING_ALLOWED=NO build` | Passed shared-source iPad simulator compilation |
| `bash scripts/generate-appcast.sh`; `bash scripts/test-update-signatures.sh` | Passed local feed/archive signature verification and all five valid/tampered/wrong-key cases |

The new actual-store regression imported a valid 49,127-node archive (49,000
leaf-first sheets and 127 ancestors) in 1.065 seconds and queried its folder in
0.019 seconds in the packaged native harness. It checked preserved pre-existing
notes, untitled numbering/order, text/ink, search, Favorites, Trash, moves and
saving. The helper-only debug query took 0.021 seconds. These are observed local
measurements, not a guarantee for every notebook or device. Growth tests change
real files after the descriptor check and assert exactly 10 MiB + 1 bytes consumed
before rejection; sparse growth to 1,000 MiB does not load the whole file.

The initial restricted test run passed the new regressions but failed two existing
backup tests because native `NSFileCoordinator` access was blocked. The complete
suite passed with native macOS access; no assertion or backup code was weakened.
Existing Swift concurrency/deprecated build-system warnings remain. The local
navigation harness passed, but this does not resolve the separately reported
hosted v1.0.3 CI navigation failure. No new physical tablet/Pencil, actual displayed
system-cursor capture, older-OS, cloud-upload, dependency-CVE or notarization result
is claimed. The original scan remains sealed; fix evidence is retained separately.

Initial local QA artifact (version 1.0.3 / build 2010): 29,603,237 regular app-file
bytes; DMG 24,628,282 bytes; SHA-256
`3c7a399bebe5cc276773ee1682a9e0e488ce1aaea5661cef047e617f81513184`.
This identifies the pre-publication test artifact, not the later higher-build
same-version update requested by the user. Do not publish this build 2010 over
an existing build 2010 or edit a signed feed to change its version.

### Final same-version build 2011

The final build keeps marketing version 1.0.3 and increases `CFBundleVersion` to
2011. Its freshly built installer passed `verify-macos.sh`, the full native
`--smoke-test --editor-test` suite (same counts above), iPad compilation, regenerated
feed signing, and all five signature probes. Its actual-store near-limit import
took 0.921 seconds and folder query 0.018 seconds. The build-numbered DMG is
`iNotes-1.0.3-build2011-arm64.dmg`, 24,631,093 bytes, SHA-256
`f7b77a9e42c3a9f253d7cc3dcdbbab1e1b56b7aba73ed8212f9fc00c6e342dfd`.
This local binary is the publication candidate; verification of downloaded public
assets is recorded separately after upload. Publication keeps the original tag
and installer, with the signed appcast switched only after the new installer is
publicly verified. The next hosted release run reserves build 2012.

### Published build 2011 verification

The [existing v1.0.3 release](https://github.com/icode100/iNotes/releases/tag/v1.0.3)
now includes build 2011 from source
[`a70be63`](https://github.com/icode100/iNotes/commit/a70be63bdba60a52b50f68513293571d28fc9a93).
The uploaded DMG and checksum were downloaded independently and matched the
local bytes. The downloaded DMG passed mounted signature/resource/ARM64 and
store/backup checks before the feed was switched. The versioned feed and default
latest-update URL then matched the signed local feed exactly; CryptoKit verified
both public feed and archive against the committed key. Public feed SHA-256:
`2f1074130addcae9ffde15eae777931ae5f36793add72f390e29b51f1eb4fee6`.
The original tag and build2010 DMG remain intact so cached older feeds still work.

Both exact-source hosted Native checks passed fully:
[main run 41319483349](https://github.com/icode100/iNotes/actions/runs/41319483349)
and [development run 41319483118](https://github.com/icode100/iNotes/actions/runs/41319483118).
Each passed unit/integration tests, Mac packaging, native editor/cursor regressions,
DMG verification, and iPad simulator compilation. This records this commit's
success without rewriting the earlier v1.0.3 CI history. The installed local
1.0.3/build2010 app was left intact for the user's own updater test; no new
end-to-end installation result is claimed.

## Millimetre nibs and navigation — local 1.0.3 candidate

This candidate retains the navigation fixes, restores pre-experiment writing
behavior, and makes Fine the default for each writing-tool selection. Requested
nominal presets (Extra Fine/Fine/Medium/Broad) are 0.3/0.45/0.7/1 mm for Pen,
Pencil, and Straight line, and 0.5/0.7/1/1.5 mm for Brush/Marker. Highlighter retains
its earlier choices. Conversion uses 72/25.4 points per millimetre and compensates
for existing style multipliers before storage; existing stroke archives are unchanged.
Native PencilKit and earlier tablet handling remain as before. The canceled pressure
boost, completed-stroke floor, native-width model fields, and pressure-sized cursor
are absent. This is not a promise of pressure-free native PencilKit drawing.

Nib, paper, line style, template, template-line style, appearance, page-color,
and scenery menus show explicit checkmarks and selected accessibility values.
Previously saved non-preset nib widths are preserved as checked Custom values.

Final local build `1.0.3` / `1012` on macOS 27.2 (26B123) passed:

- 68 XCTest unit/integration tests, zero failures.
- 260 native editor, 399 workspace, 31 equation, 12 ruled-text, and 8 shortcut checks.
  Workspace coverage includes each requested nib's actual nominal rendered width,
  Fine on tool selection, custom-width preservation, and the navigation cases below.
- Store/backup integration and 16 signed-updater configuration checks.
- ARM64 iPad simulator compilation and all 164 existing native checks, using fresh
  isolated notes. The dedicated simulator was shut down afterward.
- Read-only DMG verification, strict nested ad hoc signatures, ARM64/resources,
  original theme-image hashes, and mounted-app persistence checks.
- Local appcast generation and five valid/tampered update-signature cases.

Live Mac QA used a separate `io.inotes.nibqa` identity and temporary notes. The
first menu implementation used checkmark images in `Label`; macOS omitted them
from the rendered menu despite successful compilation. The final helper uses
native `Toggle` menu state, and screenshots confirmed visible checks for Fine,
Extra Fine after selection, dotted paper, solid line style, no template, solid
template line, system appearance, matching page colors, and Classic scenery.
Pen/Pencil menus showed 0.3/0.45/0.7/1 mm, and Brush showed 0.5/0.7/1/1.5 mm;
switching tools restored their respective checked Fine preset. `AGENTS.md` records
the native-menu trap. Native cursor regressions passed; this final pass does not
claim a new physical Pencil/tablet test or a displayed-system-cursor capture.

Reproduce packaging with
`VERSION=1.0.3 BUILD_NUMBER=1012 bash scripts/build-macos.sh`.
The app contains 29,583,429 regular-file bytes; the DMG contains 24,618,283 bytes
(23.48 MiB), SHA-256
`e3798d9ec557f91a610b5f6104159505f1bd35895911538542a9bc6bf2be5151`.
Temporary logs and the source hash manifest are under
`/private/tmp/inotes-nib-validation/`. This is a local candidate on the development
branch; version defaults and the public release remain 1.0.2. No new security scan,
Apple notarization, or public updater publication is claimed for this candidate.

### Navigation regression method

The stable outer detail container now owns the navigation probe; changing the
sheet-keyed editor no longer dismantles that probe or restores old open-pane state.
The editor's separate sheet identity remains necessary for undo isolation.
Regression sequences switch A → B → A with the sidebar hidden, both panes hidden,
and full-page mode. They sample frame positions and native collapse changes
throughout each transition, rather than checking only final state.

Native pane animations own their geometry. The tests sample presentation layers
for normal sheets-pane hide/show and require intermediate positions without
backtracking. Saved pane widths are restored after completion only when necessary.
Native full-page, rapid reversal, nil selection, teardown, and replacement-owner
cases are also covered. Passive waits must not force layout or click the page.
An earlier fixture's forced layout during animation startup made a hide assertion
unreliable; bounded passive geometry waits replaced that narrow wait.

The optimized full-app fixture exposed queued AppKit collapse work executing after
probe removal. Direct restoration, zero-duration animation, and disabling an item's
default collapse animation were insufficient alone, despite an isolated probe
passing. The fix keeps restoration owned by the controller through outstanding
native completions, then releases it. Successor probes wait for that restoration
before claiming the controller. `AGENTS.md` records the ownership and fixture traps.

## Withdrawn pressure trial — commit `085aab6`

This was a local experiment, not the current implementation or a public release.
It added Mac pressure boosting, iPad completed-stroke width floors, and portable
native-width metadata. Its 79 core, 279 editor, 351 workspace, and 197 iPad checks
passed, as did [hosted Native checks](https://github.com/icode100/iNotes/actions/runs/41307360271).
The user physically confirmed thickness changes and a dot cursor on the Deco 640,
then explicitly withdrew the pressure feature and requested the previous writing
behavior. The pressure implementation and its tests were reverted; navigation
fixes were retained. Later requests reintroduced Extra Fine with exact millimetre
presets, without restoring the pressure experiment. Do not reuse the withdrawn
trial's counts or artifact checksum as current validation.

A temporary hover probe initially produced misleading cursor captures: it used
the wrong hit-test coordinate space and the chat window was above the QA app at
the pointer. Those images did not establish a cursor regression. `AGENTS.md`
retains this lesson alongside the v0.2.2 cursor invariants.

## Earlier sidebar reflow candidate — 1.0.3 at `f1ae7ef`

On 1 November 2026, live QA reproduced the reported v1.0.2 sidebar bug:
with sheets hidden, closing the notebook sidebar left a 190-point blank gutter
until another interaction triggered layout. The background probe did not reliably
receive layout when its ancestor's native sidebar animated. The fix observes
the split's resize notifications and sidebar collapse state, then coalesces a
geometry-only inset refresh without forcing layout or replacing the editor.

The new regression uses the native animated `toggleSidebar` action followed by
passive run-loop waits. It neither forces layout nor clicks the page before
asserting geometry. Against the old production code, it failed with the editor
still at x=190 after both navigation panes closed. Against the fix, all eight
hide/show transitions passed: sheets visible/hidden in Text/Pen modes, retaining
editor identity, caret, page content, undo history, magnification, and cursor/input
ownership. The earlier fixture's repeated `layoutSubtreeIfNeeded()` calls had
masked the bug; `AGENTS.md` records this pitfall and the required regression method.

The final ARM64 candidate (`VERSION=1.0.3 BUILD_NUMBER=1010`) passed:

- 68 XCTest unit/integration tests, zero failures.
- 260 editor, 251 workspace, 31 equation, 12 ruled-text, and 8 shortcut checks.
- Storage/backup integration and 16 signed-updater configuration checks.
- Read-only DMG verification, strict nested ad hoc signatures, ARM64/resources,
  checksum, and mounted-app persistence smoke tests; the mount was removed.

Live checks used a separate `io.inotes.layoutqa` app identity, the packaged
production binary, temporary notes, Forest dark scenery, and Pen selected.
Screenshots taken immediately after toolbar sidebar hide/show showed aligned
heading/tools/page edges with sheets both hidden and visible, without any page
click between the action and observation. Production notes and the installed app
were untouched. Native cursor regressions passed; this pass did not repeat
physical tablet/Pencil testing or actual system-cursor image capture. Production
editor/input code is unchanged. All runtime checks ran on macOS 27.2 (26B123).

This is a local candidate, not a published GitHub release. Build defaults remain
at the last published version. Reproduce it with
`VERSION=1.0.3 BUILD_NUMBER=1010 bash scripts/build-macos.sh`.
The app contains 29,409,093 regular-file bytes; the DMG contains 24,614,139 bytes
(23.47 MiB), SHA-256
`4d4e779d2dd0f8b2cf76ac9ba37e4fe3af79e5c11517a6a8b12f1467721af601`.
Temporary logs are under `/private/tmp/inotes-sidebar-validation/`, including
`baseline-native.log`, `fixed-native.log`, `core-tests.log`, `release-build.log`,
`dmg-verification.log`, and `packaged-native-checks.log`. No new security scan,
notarization, iPad runtime test, or public updater publication is claimed.

## Version 1.0.2 sheet navigation validation

The local ARM64 build 1009 passed all 68 core tests with both XCTest and the
standalone runner. The final packaged app passed 260 editor, 187 workspace,
31 equation, 12 ruled-text, and 8 shortcut checks, plus storage/backup and
16 signed-update configuration checks on macOS 27.2. The iPad ARM64 simulator
target compiled with the final shared UI and passed 164 native checks using
fresh isolated notes. These counts describe executed tests, not physical stylus coverage.

New core cases cover optional sheet titles, stable numbering per chapter/topic,
legacy migration, invalid dates, Trash/deletion, cross-parent moves, duplication,
imports, overflow, and rejection of numbering/creation-date tampering. Workspace
checks cover independent heading/sheets controls, native collapse observation,
retained editor identity/caret/undo/zoom/cursor, and restored pane widths. Live QA
found a macOS underlay bug when the middle pane closed; the regression test now
checks the actual editor viewport stays beside the visible sidebar. Four badge
checks hit-test the real view hierarchy and confirm ink receives pointer events
through the sheet-number badge with tools shown or hidden.

Live isolated Mac checks created an untitled Sheet 3, typed literal `Typing check pbh`,
switched back to Pen, hid the heading/sheets independently, and inspected the
final full-page badge. Alpine dark and Forest light/dark cards and themed tool
selection were visually inspected. Native fixtures also retained a 170-point
pane across sheet selection and three hide/show cycles. CUA drag attempts did
not yield a reliable resize result; divider sizing/collapse was verified through
native APIs, accessibility width adjustment, and toolbar buttons. This pass did
not repeat physical tablet/Pencil pressure, tilt, hover, or a system-cursor capture;
the existing cursor behavior and native cursor regression checks are retained.

The mounted DMG passed strict nested signatures, ARM64/resource/icon checks,
and persistence smoke tests. Local feed/archive Ed25519 verification and all
five update-signature cases passed. The app contains 29,404,773 regular-file
bytes (28.04 MiB); the DMG is 24,607,259 bytes (23.47 MiB).
Evidence is under `/private/tmp/inotes-102-validation/` and
`/private/tmp/inotes-102-geometry/`; core logs are
`/private/tmp/inotes-v102-core-tests.log` and `/private/tmp/inotes-v102-standalone.log`.
The security scan described under v1.0.0 remains the historical scan record;
these v1.0.2 tests are not a new repository security scan or dependency CVE audit.

### 1.0.2 published release verification

Published [v1.0.2](https://github.com/icode100/iNotes/releases/tag/v1.0.2) is build
1009 from source commit `0522a3f2f2e34c809f405ad862fdfeda09cd1d28`. Both
[Native checks](https://github.com/icode100/iNotes/actions/runs/41291512021) and
[Signed macOS release](https://github.com/icode100/iNotes/actions/runs/41291897346)
passed, including hosted iPad compilation and release signing-key cleanup.

The independently downloaded public DMG matched its published SHA-256 checksum.
CryptoKit verified the feed and archive Ed25519 signatures against the committed
public key. At verification, the latest-release feed was byte-identical to the
versioned feed and identified version 1.0.2/build 1009 with the correct DMG URL.
Read-only mounted verification passed strict nested app signatures, ARM64
architecture, all six original scenery image hashes, adaptive icons, math
fonts/licenses, updater configuration, and persistence smoke checks.

The published app passed 259 editor, 187 workspace, 31 equation, 8 shortcut,
and 12 ruled-text checks on macOS 27.2 (26B123), plus storage/backup integration
and 16 signed-update configuration checks. These are the public binary's actual
counts; the local SDK build above ran 260 editor checks. The 187 workspace checks
include editor/cursor retention and pointer pass-through at the sheet-number badge.
This does not add physical stylus or system-cursor-capture coverage beyond the
limitations recorded above. The app remains ad hoc signed and is not Apple notarized.

The public DMG is 24,301,018 bytes (23.18 MiB), with SHA-256
`1c6c966ff35660bc35e162eafb89ae77dfca9a3e8c8540a5c89b44aeb9788bad`.
Its app contains 29,129,477 regular-file bytes (27.78 MiB). Evidence is under
`/private/tmp/inotes-102-release/`, including `public-native-checks.log`,
`public-runtime-verification.log`, `public-signatures.log`, and
`public-bundle-metadata.json`. Both read-only mounts were cleanly removed;
verification used isolated temporary libraries and left the installed app and
production notes unchanged. Temporary evidence files are not release assets.

## Version 1.0.1 photographic themes validation

The local ARM64 build 1008 passed all 63 XCTest unit/integration tests, 260 native
editor checks, 74 workspace checks, 31 equation checks, 12 ruled-text checks,
8 shortcut checks, and storage/backup/updater integration diagnostics. The new
workspace checks decode all six photographs and switch between every scenery
and appearance while retaining page content, native editor identity, zoom, and
pen cursor ownership. Production cursor/event handling is unchanged.

The iPad ARM64 simulator build passed 164 native checks on an isolated iPad Pro
M5 simulator. All six bundled PNGs matched the supplied originals byte for byte
in both the iPad app and mounted Mac DMG. The DMG also passed strict signatures,
architecture, resources, smoke tests, signed-feed/archive verification, and all
five update-signature cases.

Live Mac UI inspection switched Coast, Forest, and Alpine through both Light
and Dark using the Appearance menu in an isolated QA copy of the final app.
Each supplied photograph appeared in the navigation panes and heading, with
legible foreground text and unchanged vintage paper and note content. This
pass did not repeat physical tablet/Pencil testing or the system-cursor capture
probe; the native cursor regression checks passed.

The app contains 29,101,205 file bytes (27.75 MiB); the DMG is 24,482,447 bytes
(23.35 MiB). Build, native, simulator, package, and signature logs are under
`/private/tmp/inotes-photo-validation/`. These results describe the local build;
the separately built public release was verified as follows.

### 1.0.1 published release verification

Published [v1.0.1](https://github.com/icode100/iNotes/releases/tag/v1.0.1) is build
1008 from source commit `167cbfedc2ddcb870486bde5a88b0c0cc7ed11fc`. Both
[Native checks](https://github.com/icode100/iNotes/actions/runs/41283315422) and
[Signed macOS release](https://github.com/icode100/iNotes/actions/runs/41283724610)
passed, including hosted iPad compilation and release signing-key cleanup.

The independently downloaded public DMG matched its published SHA-256 checksum.
CryptoKit verified the feed and archive Ed25519 signatures against the committed
public key. The latest-release feed was byte-identical to the versioned feed and
identified version 1.0.1/build 1008 with the correct download URL. Read-only
mounted verification passed strict nested app signatures, ARM64 architecture,
all six original image hashes, icon variants, resources, and store/backup checks.
The public app passed 259 editor, 31 equation, 8 shortcut, 12 ruled-text, and
74 workspace checks. The hosted SDK runs one fewer editor check than the local
SDK. The app remains ad hoc signed and is not Apple notarized.

The public DMG is 24,208,570 bytes (23.09 MiB), with SHA-256
`8d56a6a3c5584f548d54d69ff3509562789e47e9a799f398ce9022b6d41c50c1`.
Its app contains 28,811,269 regular-file bytes (27.48 MiB). Evidence is under
`/private/tmp/inotes-photo-release/`; verification used temporary diagnostic
libraries and did not modify the installed app or production notes.

## Version 1.0.0 validation

The local ARM64 release candidate passed 63 XCTest unit/integration tests and
260 packaged native editor checks, 31 equation checks, 12 ruled-text checks,
8 tool-shortcut checks, and 46 full-workspace checks. The workspace suite mounts
the actual three-column UI and verifies full-page/toolbar restoration, native
editor identity, typing undo/redo, caret and zoom preservation, pen cursor
ownership, read-only Trash controls, and empty-selection recovery. Storage,
backup, and signed-updater configuration diagnostics also passed.

The iPad ARM64 simulator target compiled on the installed iOS 27.2 SDK and passed
148 native checks on an isolated iPad Pro M5 simulator. New checks cover centered
zoom, patterned lines and native round trips, templates, vintage paper, geometry
rejection, and bounded paper rendering. Physical Apple Pencil/tablet pressure,
tilt, and palm rejection still require hardware testing.

Live Mac UI checks exercised full-page hiding of both navigation panes, centered
25% zoom, global vintage paper, Alpine scenery, persisted dashed lines and
center-divider templates, and literal typing of `pbh` in Text mode. Native
diagnostics use temporary libraries; live QA uses separate app identities and
temporary note folders. No production notes are used as test fixtures.

Actual system-cursor captures from the user-authorized native hover probe showed
Pen (9×9), Pencil (8×8), and Marker (14×14) dot tips and a Highlighter (24×24)
slanted tip. Text mode showed the I-beam and accepted literal `pbh` typing.
Pen retained its dot after full-page and toolbar hide/restore, including at 25%
zoom. These sizes are logical image dimensions; Retina images have larger pixel
dimensions. Evidence is in `/private/tmp/inotes-v1-hover/request-202` through
`request-210` JSON/PNG captures (206 was superseded, not counted). The probe is
temporary QA code and is not included in the production application.

The Codex Security standard scan reviewed all 78 tracked files at `965306f` and
reported one low-severity patterned-ink rendering exhaustion issue. The release
fix adds a shared aggregate rendering budget and a defensive Mac renderer check.
Regression cases reject compact malicious dotted paths through archive,
clipboard, and atomic model updates while accepting ordinary patterned tables.
The final 63-test suite and native bitmap rejection check passed after this fix.
This is static source review plus regression testing, not a dependency CVE scan
or proof that all possible vulnerabilities are absent.

Local build and check logs are under `/private/tmp/inotes-v1-validation/`.

## Automated checks

Run from the repository root:

```sh
bash scripts/test.sh
bash scripts/build-macos.sh
bash scripts/verify-macos.sh
```

Tests belong to `Tests/NotesCoreTests`. `scripts/test.sh` probes for XCTest. With
full Xcode it uses SwiftPM XCTest; with Apple's Command Line Tools it compiles the
same test methods with a small dependency-free assertion adapter and prints
each result plus test/failure counts. Unexpected probe failures stop the script.
Both backends return a failure status when assertions fail. They exercise the
shared model and local persistence without requiring UI automation or a signed-in
cloud account. The GitHub workflow repeats tests, packages the app, verifies its
mounted DMG, and compiles the iPad simulator target. A workflow file is not
evidence that a hosted run has occurred.

The packaged app's `--smoke-test` checks the shared model and store integration,
including versioned backup writes, final save on quit, failed-save restart
protection and retry, and 16 signed-update configuration checks. Both packaging
scripts run this check. To additionally exercise native editor layout,
formatting, undo, ink rendering, and export with access to the Mac window server,
use:

```sh
dist/iNotes.app/Contents/MacOS/iNotes --smoke-test --editor-test
```

Editor diagnostics need a logged-in graphical Mac session and may require approval
when run from a restricted tool environment. Keep these opt-in so the normal
packaging smoke test can run without GUI access.

After building a DMG, prepare its signed appcast with the project's existing
signing identity and run the update-signature checks:

```sh
bash scripts/generate-appcast.sh
bash scripts/test-update-signatures.sh
```

These commands prepare and verify local artifacts; they do not publish a release.
The signature checks use CryptoKit independently of Sparkle to accept the valid
feed/archive pair and reject a changed feed, unsigned feed, changed archive, and
wrong public key. See [update setup](UPDATES.md) for signing and publishing.

The app's native text view uses platform undo and editing behavior. Canvas
gestures, tablet pressure, Apple Pencil, accessibility, cloud provider delivery,
and installer interaction need the device checks below; model tests cannot prove
those behaviors.

## Recorded results — 31 October 2026

Local host: Apple silicon ARM64, macOS 27.2 (26B123), Apple Swift 6.4.2, full
Xcode 27.2 (27B52). Hosted workflows use the `macos-26` runner; the recorded
0.1.x hosted runs used Xcode 26.6.

### 0.2.2 local cursor and production validation

The second live candidate fixes the observed ink-tool hover cursor by disabling
native body/textbox editing and selection while an ink tool is selected. Text
mode restores native editing; double-clicking a movable text box selects Text.
The preceding page/clip-only candidate still showed the I-beam.

- Actual toolbar clicks selected Pen, Pencil, Marker, and Highlighter. A
  user-approved native hover probe moved the pointer with `CGWarpMouseCursorPosition`
  and queued mouse-moved events in the app's own `NSApp` event queue. It did not
  change system permissions; external event posting was denied by TCC.
- The trace recorded the actual `NSCursor.currentSystem` tip for each tool:
  Pen 9×9, Pencil 8×8, Marker 14×14, and Highlighter 24×24 pixels. Captures of the
  system cursor were visually checked as three dot tips and a chisel tip.
- Selecting Text and sending real keyboard input `pbh` produced the literal
  text `Cursor typing check: pbh`.

Evidence: `/private/tmp/inotes-cursor-live/candidate2-trace.log` and the
`system-pen`, `system-pencil`, `system-marker`, and `system-highlighter` cursor
captures in the same directory. Clean production validation follows. Physical
tablet pressure/tilt and physical stylus hover remain unverified.

The final clean production build, 0.2.2 build 6, passed all 50 XCTest tests with
zero failures (0.709 seconds). Its app bundle passed 195 native editor checks,
31 equation checks, 8 shortcut checks, 12 ruled-layout checks, 16 updater
configuration checks, and store/backup integration checks. The mounted DMG
passed strict signatures, ARM64 architecture, and resource verification. The
production source and app contain no temporary diagnostic probes.

A clean QA app used the same compiled production code in an isolated app copy
with a separate bundle ID and test-library configuration. Actual keyboard input
typed `z` in Text, selected Pen, then used Command-Z to remove `z`, Command-Shift-Z to
restore it, and Command-Z to remove it again. A user-approved native pointer
warp over this app, followed by actual keyboard undo, retained the 9×9 system
Pen cursor; its captured dot was visually verified in
`/private/tmp/inotes-cursor-release/final-system-cursor.png`.

The first edit of the loaded fixture normalized a Core Text font fallback for
the `⌘` glyph from Helvetica Neue to Lucida Grande; the body text and ink stayed
unchanged. Repeated undo from that normalized baseline restored exact page
content and RTF, verified by comparing `ui-before-normalized.json` with the QA
library's saved `Library.json`. This does not establish byte-identical imported
RTF after the first edit.

Final local evidence: `/private/tmp/inotes-cursor-release/build.log`,
`/private/tmp/inotes-cursor-release/tests.log`,
`/private/tmp/inotes-cursor-release/native.log`, and
`/private/tmp/inotes-cursor-release/verify.log`.

### 0.2.2 hosted release verification

| Check | Result |
| --- | --- |
| Hosted Native checks | Passed [run 41223696128](https://github.com/icode100/iNotes/actions/runs/41223696128) at source revision [`2b3a354`](https://github.com/icode100/iNotes/commit/2b3a3543b15c072b67efd6eaf9a2d001ed91c80b), including iPad simulator compilation |
| Signed release workflow | Passed [run 41223698546](https://github.com/icode100/iNotes/actions/runs/41223698546) for [v0.2.2](https://github.com/icode100/iNotes/releases/tag/v0.2.2) |
| Public feed and archive | Independently downloaded v0.2.2 build 1006; CryptoKit verified both Ed25519 signatures against the committed public key, and the DMG SHA-256 matched the published checksum. At verification time, the latest-release appcast was byte-identical to the versioned feed and identified 0.2.2 / 1006 |
| Public installer | Passed strict app/framework signatures, ARM64 architecture, resources, read-only DMG mounting, and store/backup checks using `verify-macos.sh` |
| Published native app | Passed `--smoke-test --editor-test` from the mounted public app: 194 native editor checks, 31 equation checks, 8 shortcut checks, 12 ruled-layout checks, 16 updater-configuration checks, and store/backup integration checks. The published SDK 26 build runs 194 editor checks; the local SDK 27 build runs 195 because one existing check is SDK-conditional |

The public **0.2.2 build 1006** DMG is **5,073,284 bytes** (about 4.84 MiB),
with SHA-256
`712d918248a922265b86b7cf24a9f8ac719454cf44cc6ed6066b77454b7d4716`.
These are public artifact measurements, separate from local build 6.
Evidence: `/private/tmp/inotes-published-022/signature.log`,
`/private/tmp/inotes-published-022/verify.log`, and
`/private/tmp/inotes-published-022/native.log`. Physical tablet pressure/tilt
and physical stylus hover remain unverified.

### 0.2.1 cursor regression validation

**Failed cursor fix in 0.2.1:** after testing the new local 0.2.1 build,
the user confirmed that both mouse and tablet still showed an I-beam with an
ink tool selected. The native callback checks below passed, but they did not
establish the cursor shown during actual use. Live evidence for the subsequent
0.2.2 candidate is recorded above.

The native body and movable text boxes could restore an I-beam after selecting
an ink tool. This build added selected-tool cursor providers, ink tracking, and
same-tool refresh intended to address that behavior. Clipped/offscreen cursor
handling and Text-mode behavior were covered by the direct callback fixtures;
these fixtures did not catch the remaining live cursor failure in 0.2.1.

- Local build 5 passed all 50 XCTest tests with zero failures (0.738 seconds).
- The packaged Mac app passed 159 native editor checks, including 31 new cursor
  regressions: late body/textbox updates, all ink tools, canvas entry, stationary
  reselection, width/zoom changes, viewport clipping, and return to Text. It also
  passed 31 equation, 8 shortcut, 12 ruled-layout, 16 updater-configuration checks,
  and store/backup integration checks.
- Cursor tests inspect `NSCursor.current` after native view callbacks. The
  offscreen-window fixture supplies a key-window/pointer position for stationary
  checks without activating the app or moving the physical pointer. This is
  native regression coverage, not a physical stylus hover test.
- CI and release workflows now run the native editor suite after packaging, so
  these cursor regressions must pass before a release is published.
- The local ARM64 DMG passed read-only mounting, strict signatures, resource
  checks, checksum validation, and mounted-app persistence/backup checks.

Evidence: `/private/tmp/inotes-cursor-tests.log` and
`/private/tmp/inotes-cursor-native.log`.

### 0.2.1 hosted release verification

| Check | Result |
| --- | --- |
| Hosted Native checks | Passed [run 41200356265](https://github.com/icode100/iNotes/actions/runs/41200356265) at source revision [`f159330`](https://github.com/icode100/iNotes/commit/f159330926aa3ca6a3830812e67e47326757e0c9): shared tests, Mac packaging, native cursor/editor checks, mounted-DMG verification, and iPad simulator compilation |
| Signed release workflow | Passed [run 41200686415](https://github.com/icode100/iNotes/actions/runs/41200686415). Workflow success does not resolve the user-reported cursor issue above |
| Public assets | Independent public-asset verification has not been recorded |

### 0.2.0 local feature validation

| Check | Result |
| --- | --- |
| Shared model and persistence XCTest | Passed: 50 tests, 0 failures, 0.699 seconds. Coverage includes legacy archives and format 2 page objects, Unicode/equation search, mixed-selection geometry, validated clipboard payloads, independent folder backups, versioning, recovery, and size limits |
| iPad native editor integration | Passed: 98 checks in a fresh source-snapshot build on the iPad Pro 11-inch (M5), iPadOS 27.2 ARM64 simulator, using native `PKCanvasView`, `UITextView`, glyph layout, first responders, and undo managers. Coverage includes mixed text/ink/equation selection, rectangle/lasso geometry, body-text promotion, group movement and atomic undo/redo, native masks/colors/identities, clipboard bounds and sample budgets, fixed-width page reach, ruled baselines, and light/dark preservation |
| iPad input routing and shortcuts | Passed within the 98 native checks: Text routes finger/pointer and Pencil-typed input to native text, including blank margins and movable text boxes; it retains keyboard focus and hides the ink picker. Pen routes Pencil-typed input to the canvas. Re-selecting Text recovers focus, ordinary letters remain text in Text mode, and modified tool shortcuts remain available. The route tests supply the public helper's input-type parameter; they do not generate physical Pencil touches |
| iPad native typing undo/redo | Passed in light and dark modes: a real first-responder `UITextView` received Unicode through `insertText` and the persistence delegate; native undo/redo preserved typing history and restored exact canonical RTF. Isolated typing fixtures left the original page text/RTF unchanged |
| Independent automatic backups | Passed disposable-folder integration: both destinations write complete archives, restore folder bookmarks, back up on normal quit, retry a repaired target, and disconnect independently. Google Drive backup continues while the iCloud target is unavailable. Four shared backup tests also preserve handwriting, movable text, and equations |
| Bookmark fallback and relaunch | Passed using the production access helper in an isolated signed app: forced scoped-bookmark failure selects a marked ordinary bookmark only for a verified non-sandboxed Mac process; a separate fresh process restores it and writes the fixture folder. Legacy raw scoped bookmarks also restore. Sandboxed/error-unknown processes retain the strict scoped path |
| Live Mac Text/Pen routing | Passed with a Deco640 tablet connected: all alphabetic letters entered native text in Text mode, Command-Option-P selected Pen, and mouse input produced ink. Physical stylus pressure/tilt was not exercised by this check |
| Live ruled-paper appearance | Passed visual checks of text baselines against 28-point rules in light and dark appearances, alongside handwriting and rendered equations. Native iPad checks also verify wrapped Unicode, heading metrics, movable-box origins, empty typing, and unchanged canonical RTF |
| Native Mac app suites | Passed in the app bundle: 128 editor checks, 31 equation checks, 8 shortcut checks, 12 ruled-layout checks, store/backup checks, and 16 signed-update configuration checks |
| Live Mac typing undo/redo | Passed actual keyboard input: typing `z`, Command-Z, and Command-Shift-Z restored the expected text and exact canonical RTF/page-content fields. This covers real menu/key dispatch in addition to direct native-manager operations |
| Final Mac candidate UI | Passed in the proper candidate app: Search followed by re-selecting Text restored keyboard entry; `vlpbhet` typed literally with the Deco640 connected. Command-Option-P selected Pen and the plain `H` shortcut selected Highlighter. Light/dark ruled pages were visually checked, and a dark-page highlighter stroke retained canonical gold ink with the existing body intact. Actual `z` → Command-Z → Command-Shift-Z preserved exact page content/RTF |
| Final 0.2.0 installer and signatures | Passed ARM64 packaging, strict app/framework/helper signatures, read-only mounted DMG, Applications link, and mounted-app smoke checks. All five signature probes passed: valid signed feed/archive accepted; changed feed, unsigned feed, changed archive, and wrong public key rejected |

Current evidence is recorded in `/private/tmp/inotes-features-xctest.log`,
`/private/tmp/inotes-features-ipad-build.log`,
`/private/tmp/inotes-features-ipad-diagnostics.json`, and
`/private/tmp/inotes-bookmark-fallback-proof.log`. Final Mac package evidence is
in `/private/tmp/inotes-features-release-final-native.log`,
`/private/tmp/inotes-features-release-final-verify.log`, and
`/private/tmp/inotes-features-release-final-signatures.log`.

The verified **local 0.2.0 build 4** app contains 9,347,377 bytes of files
(8.91 MiB). Its DMG is 5,367,174 bytes (5.12 MiB), with SHA-256
`af227bdf6c94cf5b8e8ef205036fd39a10704b9b7675186e63df8ed6211d1986`.
These are local candidate measurements. Folder writes were tested locally;
actual iCloud Drive and Google Drive upload completion has not been verified.
Artifact sizes do not measure RAM.

### 0.2.0 hosted release verification

| Check | Result |
| --- | --- |
| Signed macOS release workflow | Passed [run 41198905582](https://github.com/icode100/iNotes/actions/runs/41198905582) at source revision [`608ebb7`](https://github.com/icode100/iNotes/commit/608ebb732f518a7a1b2d962492863754055958dc), publishing [v0.2.0](https://github.com/icode100/iNotes/releases/tag/v0.2.0) |
| Hosted Native checks | Passed [run 41198904250](https://github.com/icode100/iNotes/actions/runs/41198904250) at source revision `608ebb7`: shared tests, ARM64 packaging, mounted-DMG verification, and iPad simulator compilation |
| Public release assets | Passed independent download of [v0.2.0 assets](https://github.com/icode100/iNotes/releases/tag/v0.2.0): CryptoKit verified the build 1004 appcast and DMG Ed25519 signatures against the committed public key; the DMG matched its published SHA-256 checksum. At that verification time, the default `/releases/latest/download/appcast.xml` was byte-identical to the verified v0.2.0 feed |
| Mounted public installer | Passed independent public-DMG mount, checksum, strict app/framework/helper signatures, ARM64 verification, native icon/font resources, and store/backup smoke checks |
| Published Mac app runtime | Passed the published SDK 26 app on macOS 27.2: 127 editor checks, 31 equation checks, 8 shortcut checks, 12 ruled-layout checks, 16 updater configuration checks, and store/backup integration. The local SDK 27 app passed 128 editor checks; SDK-specific coverage accounts for the count difference |

The independently downloaded **published 0.2.0 build 1004** DMG is 5,048,113 bytes
(4.81 MiB), with SHA-256
`43143c6321eb5ae3dd54588ac36ccf18d0c35adc9e84f18d9c9d3bb112c03e65`.
The verified public appcast SHA-256 is
`44d1386b5b4b0a1863870a65e3a881099cc2d402099fd5f0a7784ee5568da927`.
The published app's native runtime log is
`/private/tmp/inotes-published-020/native-editor.log`.

### 0.1.x release validation history

| Check | Result |
| --- | --- |
| Shared model and persistence XCTest | Passed through `scripts/test.sh`: 34 tests, 0 failures, including legacy archives, instrument/paper persistence, size limits, recovery, conflict checks, theme contrast, palette conversion, custom-color handling, and unchanged archived ink |
| Native macOS debug compilation | Passed using SwiftPM's native build system and isolated scratch directory |
| App `--smoke-test` | Passed: save, reopen, archive import, versioned folder backup, oversized-update rejection, final save on quit, 16 signed-update configuration checks, and failed-save restart protection/retry after repairing storage |
| iPad project metadata | Passed plist/XML checks; shared app/editor sources are registered in the target |
| Native AppKit editor integration | Passed: 87 checks covering the shared text/ink page, straight lines and axis snapping, instruments, long pages, RTF/Unicode/formatting, undo/redo, pressure, eraser, combined PNG/PDF export, PencilKit interchange, light/dark rendering, canonical rich-text colors, theme-only changes without saves, and bounded dirty-rectangle drawing |
| Local app and DMG | Passed for local 0.1.0 build 2 and 0.1.2 build 3 ARM64 artifacts: local signature, property list, checksum, read-only mounted image, Applications link, and mounted-app smoke checks. Local 0.1.2 Mac and iPad compilation also passed |
| iPad simulator compilation | Passed with full Xcode: `iNotes-iPad` scheme, iPadOS simulator SDK, signing disabled; no source compile errors |
| iPad simulator launch, themes, and persistence | Passed on a fresh iPad Pro 11-inch (M5), iPadOS 27.2 ARM64 simulator: install, launch, relaunch, unchanged saved library, and live switches in both light/dark directions with the shared page and native tool palette |
| iPad native editor integration | Passed: 32 opt-in DEBUG checks against a real simulator `PKCanvasView` and native `UndoManager`, covering straight lines, snapping, pressure, per-gesture undo/redo, portable pen conversion, stronger paper guides, adaptive ink, custom-color restoration, theme changes without persistence, and canonical storage of new dark-page strokes |
| Adaptive app icons | Passed: native Aqua and Dark Aqua icon stacks are present in packaged assets, light/dark pencil icons were visually inspected, and the ICNS fallback is bundled for older macOS versions |
| Sparkle security and signature probes | Passed review of macOS-only pinned Sparkle, embedded ARM64 helpers/framework signatures and RPATH, HTTPS/public-key configuration, signed-feed enforcement, verification before extraction, disabled unsigned-feed expiry fallback, and ignored private-key permissions. All five final signature probes passed: valid feed/archive accepted; changed feed, unsigned feed, changed archive, and wrong public key rejected |
| HID metadata and false positives | Read-only enumeration worked without opening devices; the built-in trackpad's digitizer usage 5 is excluded from pen-tablet detection |
| Live Mac unified-page walkthrough | Passed: new sheet, Unicode rich text, pencil underline while text stayed visible, persisted grid paper, translucent highlighter, ink undo preserving text/paper, and truthful mouse/pen status; persisted JSON was checked |
| Live Mac paper and ink themes | Passed all six combinations of light/dark with grid, ruled, and dotted paper. Guides remained visible, existing text/ink adapted, theme-only switches left saved archive bytes unchanged, and newly drawn dark-page strokes retained canonical stored colors |
| Tracking/menu/export live regression | Passed in the corrected release: More menu opened and tracked safely, plain-text export opened the native save panel, UTF-8 bullets/keyboard symbols saved to the correct `.txt` file, and the app remained running with no new crash report |
| Straight-line live Mac check | Passed: horizontal and vertical lines persisted as exact two-endpoint strokes alongside unchanged typed text and grid paper |
| Local header alignment | Passed in local 0.1.2 build 3 in light and dark appearances: star and More icons share a centerline, the redundant menu chevron is hidden, and spacing is comfortable. Favorite toggling updates the filled star and list marker; the complete More menu remains functional |
| Hosted GitHub CI | Passed final [Native checks run 41189630063](https://github.com/icode100/iNotes/actions/runs/41189630063) at source revision `924508c`: unit/integration tests, ARM64 packaging, mounted-DMG verification, and iPad simulator compilation. Earlier [run 41189297677](https://github.com/icode100/iNotes/actions/runs/41189297677) at `559eeea` also passed |
| Hosted signed release | Passed final [release run 41189632342](https://github.com/icode100/iNotes/actions/runs/41189632342) at source revision `924508c`, publishing [v0.1.2 build 1003](https://github.com/icode100/iNotes/releases/tag/v0.1.2) after package and signature checks. Earlier [v0.1.1 release run 41189300121](https://github.com/icode100/iNotes/actions/runs/41189300121) at `559eeea` also passed |
| Public release download verification | Passed after independently downloading [v0.1.1](https://github.com/icode100/iNotes/releases/tag/v0.1.1) and [v0.1.2 assets](https://github.com/icode100/iNotes/releases/tag/v0.1.2): CryptoKit validated both public appcast/DMG signature pairs against the committed public key, and both DMGs matched their published SHA-256 checksums. At that verification time, the default `/releases/latest/download/appcast.xml` feed was byte-identical to the verified v0.1.2 feed |
| Native public-feed update check | Passed using an isolated, unchanged local 0.1.0 build 2: Sparkle contacted the public GitHub feed and displayed that iNotes 0.1.1 was available for the installed 0.1.0. The dialog was closed through Close/Dismiss; no update was downloaded or installed |

The historical **local 0.1.0 build 2** app contains 6,675,198 bytes of files
(6.37 MiB), including
1,378,628 bytes (1.31 MiB) for Sparkle. These logical file counts exclude duplicate
symlink targets. Its compressed DMG is 4,225,365 bytes (4.03 MiB), with SHA-256
`4c20db3e9715b14de5d8125dbe14aef205dd3260fcaebcdc8ec7f1a3f0b538b3`.

The **local 0.1.2 build 3** app contains 6,729,790 bytes of files (6.42 MiB), and
its compressed DMG is 4,235,934 bytes (4.04 MiB), with SHA-256
`bafcc7bf5bbdf823c09eccbd7c993368f5adbdbf8f7f6468494612ee55b3871b`.
These measurements identify local artifacts; use the checksum asset attached to
each published release for that download. Artifact sizes do not measure RAM.

The independently downloaded **published 0.1.2 build 1003** DMG is 4,054,708 bytes
(3.87 MiB), with SHA-256
`f31bd94e2eac5389f01cf8aa09bfc83cb2ab99290f470378c403212887e44f40`.

The backup smoke test used a temporary local folder to validate archive creation
and contents. It did not upload through a Google account. iPadOS compilation,
simulator launch/relaunch, native editor diagnostics, and visual rendering were
verified. Gesture diagnostics commit strokes through the app's pipeline
programmatically; they do not generate physical Pencil touches. Manual simulator
gesture and physical Apple Pencil tests remain outstanding.

Theme-suite output is recorded in `/private/tmp/inotes-theme-tests.log` and
`/private/tmp/inotes-theme-core-tests.log`. iPad theme build/runtime results are
recorded in `/private/tmp/inotes-ipad-theme-build.log`,
`/private/tmp/inotes-ipad-theme-validation.log`, and
`/private/tmp/inotes-ipad-theme-diagnostics.json`; screenshots of both appearances
are `/private/tmp/inotes-ipad-light-page.png` and
`/private/tmp/inotes-ipad-dark-page.png`. These session files are temporary and
are not included in the release.

To repeat the iPad native diagnostics on a temporary simulator, launch the
Debug build with `SIMCTL_CHILD_INOTES_IOS_EDITOR_DIAGNOSTICS=1`; the app writes
`Library/Caches/iNotesEditorDiagnostics.json` in its data container, then restores
the original drawing. The diagnostic is absent from release builds.

The same page keeps text, handwriting, movable text boxes, equations, and its
paper background together. In 0.2.0, Text routes pointer/finger/stylus input to
native text and caret entry, including native Scribble where enabled by iPadOS;
the drawing tools route stylus input to ink. The layers stay visible on one
zoomed document. Physical pen pressure, palm rejection, and Apple Pencil/Scribble
hardware have not been validated on this host.

## Required manual checks before public release

Record device model, OS version, app commit, result, and any issue for every run.

| Area | Procedure | Acceptance |
| --- | --- | --- |
| Installer | Open the DMG, drag to Applications, eject, launch the copied app | Launches from Applications without requiring mounted DMG |
| Upgrade | Create notes, quit, replace app with newer version, relaunch | Existing notes and hierarchy remain available |
| Hierarchy | Create workbook, chapter, nested topic, sheets; rename and move | Selection and hierarchy persist across relaunch |
| Editing | Type Unicode, paste styled text, format, undo and redo; switch sheets | Saved text and formatting survive relaunch |
| Ink | Draw curves and straight lines; change instrument/width/color; erase and undo | No dropped strokes or edits leaking to another sheet |
| Straight Line tool | Draw horizontal/vertical table borders and arbitrary-angle lines; undo and redo each gesture | One two-endpoint line per gesture; directions within 8° snap to exact axes; one undo removes one line and redo restores it |
| Page themes | Switch both appearances with grid, ruled, and dotted paper; draw, type, edit, undo, and relaunch | Paper guides and ink remain legible; appearance alone does not alter saved content; new edits keep their intended colors |
| Signed updates | Install an older test build, serve a valid newer signed feed/DMG, and complete an update with saved and deliberately unsavable test notes | Valid updates preserve notes; failed saves keep the app open; unsigned/tampered feeds or archives are rejected; a repaired save can retry |
| Tablet | Use physical pressure-sensitive tablet on Mac | Strokes track pen and pressure; normal clicks remain usable |
| iPad | Build with Xcode and test on physical Apple silicon iPad | Navigation, rotation, split view, keyboard and persistence work |
| Apple Pencil | Draw with palm resting on iPad; use tool picker and undo | Pencil input remains smooth and palm does not add marks |
| Backup | Export archive, import into a fresh test library | Content, hierarchy, attachments and drawings match |
| Recovery | Preserve a test copy, corrupt its JSON, relaunch | Error is visible and original corrupt data is not overwritten |
| Drive | Save backup into a user-selected Google Drive folder; inspect another device | Archive arrives intact and imports successfully |
| Offline | Disconnect network, edit, back up, reconnect Drive | Local editing continues and provider eventually uploads backup |
| Accessibility | VoiceOver, keyboard navigation, Increase Contrast, text selection | Controls have useful labels and no keyboard traps |
| Performance | Time launch and profile memory with small and large libraries | Record measurements, not unverified claims |
| Older OS | Repeat core workflow on macOS 14 and later supported OS versions | No missing API crash or document damage |

## Compatibility status

Build and device results are recorded in the root README or the change report.
Deployment targets declare intended minimums; they do not establish compatibility
with every intermediate OS version. Unless explicitly recorded as passed, assume
physical stylus pressure/tilt, palm rejection, physical iPad/Apple Pencil, cloud
upload completion, Gatekeeper on a second Mac, and older macOS checks remain
unverified. Deco640 connection and keyboard/mouse routing were checked as
recorded above. Hosted CI and release verification are recorded by version
above, including the independently verified public v0.2.2 artifacts. The native
public-feed check stopped at the available-update
dialog. Update download, installation, and relaunch from an older installed app
remain unverified.

Use temporary test libraries for destructive recovery tests. Keep independent
exports of real notes. The separate iCloud Drive and Google Drive targets write
versioned archives through the selected Finder/Files folder. Their providers
handle uploading; importing an archive transfers its notes. Folder backups do
not merge concurrent edits between devices.
