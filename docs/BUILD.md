# Build and distribution

iNotes uses Apple's native UI frameworks and Swift standard libraries. The pinned
open-source dependencies are Sparkle 2.10.1 for signed Mac updates and SwiftMath
1.7.3 for native offline LaTeX math. Both versions are recorded in `Package.swift`
and `Package.resolved`. [SwiftMath](https://github.com/mgriebling/SwiftMath/tree/1.7.3) is compiled from Swift source; it does not add a
web view, JavaScript engine, TeX installation, or dynamic rendering framework.
macOS is the primary shipping target.

## Mac development

Requirements:

- Apple silicon Mac with macOS 14 or later.
- Full Xcode 26 or later, including its command line tools.
- A Swift toolchain compatible with the version in `Package.swift`.

From the repository root:

```sh
bash scripts/test.sh
bash scripts/build-macos.sh
open dist/iNotes.app
```

Command line tools can compile the Swift sources. Installer packaging requires
Xcode's `actool` to compile `Resources/AppIcon.icon`, which contains genuine light
and dark appearances. The icon has a light-blue pencil with one reflection
that follows its taper. The ink is black on the pearly Aqua tile and silver
on the near-black Dark Aqua tile. The native generator supplies the icon
artwork and the light ICNS fallback. Installer verification requires both
compiled Appearance stacks. Full Xcode also provides the iPad SDK and simulator.

## Build an app and drag-to-install DMG

```sh
bash scripts/build-macos.sh
bash scripts/verify-macos.sh
```

The build creates:

- `dist/iNotes.app`: native ARM64 app bundle.
- `dist/iNotes-2.0.1-arm64.dmg`: compressed disk image containing the app, an
  Applications shortcut, and installation instructions.
- `dist/iNotes-2.0.1-arm64.dmg.sha256`: SHA-256 checksum.

Open the disk image and drag iNotes to Applications. The DMG does not install
background services, kernel extensions, browser runtimes, or privileged helpers.
The build script validates the property list, architecture, app signature, and DMG
before publishing outputs. The verification script mounts it read-only and checks
the packaged app and Applications shortcut.

Build **2.0.1 / 2047** adds side and corner handles to selected text
boxes. Text wraps as the width changes, and the height fits the contents.
[Mac installer](https://github.com/icode100/iNotes/releases/download/v2.0.1/iNotes-2.0.1-build2047-arm64.dmg) ·
[Update summary](releases/2.0.1-build2047.txt) ·
[Build 2047 verification](TESTING.md#inotes-201-build-2047-25-december-2026)

Build **2.0.1 / 2046** adds font choices, Markdown, Menlo code blocks
and in-place math. The signed update includes a build-specific summary.
[Mac installer](https://github.com/icode100/iNotes/releases/download/v2.0.1/iNotes-2.0.1-arm64.dmg) ·
[Release notes](releases/2.0.1.md) ·
[Build 2046 verification](TESTING.md#inotes-201-build-2046-19-december-2026)

Build **2.0.0 / 2045** stores workbooks independently and preserves
pre-upgrade notes and history. Save and quit older copies before updating.
[Mac installer](https://github.com/icode100/iNotes/releases/download/v2.0.0/iNotes-2.0.0-build2045-arm64.dmg) ·
[Build 2045 verification](TESTING.md#inotes-200-build-2045-19-december-2026)

Build **2.0.0 / 2041** introduced the light-blue icon.
[Apple silicon installer](https://github.com/icode100/iNotes/releases/download/v2.0.0/iNotes-2.0.0-build2041-arm64.dmg) ·
[Release notes](releases/2.0.0.md) · [Public verification](TESTING.md#light-blue-icon-rebuild--build-2041)

Build 2040 introduced workbook windows and workbook history.
[Original 2.0.0 installer](https://github.com/icode100/iNotes/releases/download/v2.0.0/iNotes-2.0.0-arm64.dmg)

The v1.6.1 build 2039 installer added last-page restoration and text box placement. [Native run 91](https://github.com/icode100/iNotes/actions/runs/48497742961) · [Signed release run 37](https://github.com/icode100/iNotes/actions/runs/48499678851)

Build 2038 cleared the selection when switching page tools.
Run 36 published the rebuild, then timed out reading back the latest feed.
Independent downloads verified matching signed feeds and the installer.
[Build 2038 installer](https://github.com/icode100/iNotes/releases/download/v1.6.1/iNotes-1.6.1-build2038-arm64.dmg) ·
[Native run 88](https://github.com/icode100/iNotes/actions/runs/48477455888) ·
[Signed release run 36](https://github.com/icode100/iNotes/actions/runs/48485911364) ·
[Build 2038 verification](TESTING.md#inotes-161--build-2038--tool-changes-and-object-selection)

The original v1.6.1 tag identifies the source for the [build 2037 installer](https://github.com/icode100/iNotes/releases/download/v1.6.1/iNotes-1.6.1-arm64.dmg).
[Native run 84, attempt 3](https://github.com/icode100/iNotes/actions/runs/48091636872/attempts/3) ·
[Signed release run 35](https://github.com/icode100/iNotes/actions/runs/48246042322) ·
[Verification](TESTING.md#inotes-161--page-and-chapter-reordering)

The user approved the Mac clipboard buttons after testing Clipboard
QA 1. Native run 82 checked the rebuild source. Signed run 34 published
the update on the existing v1.6.0 release, then timed out reading back the
versioned feed. The independent downloads returned the expected signed bytes
from both feed URLs.
[Build 2036 installer](https://github.com/icode100/iNotes/releases/download/v1.6.0/iNotes-1.6.0-build2036-arm64.dmg) ·
[Rebuild source](https://github.com/icode100/iNotes/commit/25a65c770af95a18b1d8b5df5e60990da01cfd2b) ·
[Native run 82](https://github.com/icode100/iNotes/actions/runs/47991342090) ·
[Signed release run 34](https://github.com/icode100/iNotes/actions/runs/47993495980) ·
[Validation](TESTING.md#inotes-160--build-2036--mac-clipboard-toolbar)

Build 2035 introduced Mac image and diagram locks.
Native run 80 verified the Mac build and compiled the iPad simulator app.
Signed release run 33 published build 2035 on the existing v1.6.0 release.
[Build 2035 installer](https://github.com/icode100/iNotes/releases/download/v1.6.0/iNotes-1.6.0-build2035-arm64.dmg) ·
[Rebuild source](https://github.com/icode100/iNotes/commit/61e5009726f63c6f98308bd2258edd9beab47c46) ·
[Native run 80](https://github.com/icode100/iNotes/actions/runs/47658776890) ·
[Signed release run 33](https://github.com/icode100/iNotes/actions/runs/47660365051) ·
[Validation](TESTING.md#inotes-160--build-2035--object-locks)

Build 2034 added unsaved indicators.
Native run 78 passed the Mac checks and compiled the iPad simulator app.
Signed release run 32 published the build-specific installer, checksum and
signed feed on 6 December 2026.
[Build 2034 installer](https://github.com/icode100/iNotes/releases/download/v1.6.0/iNotes-1.6.0-build2034-arm64.dmg) ·
[Rebuild source](https://github.com/icode100/iNotes/commit/a4f0cc121688140ff82e6f4fcd27ff139391741e) ·
[Native run 78](https://github.com/icode100/iNotes/actions/runs/47636827031) ·
[Signed release run 32](https://github.com/icode100/iNotes/actions/runs/47639228053)

The original v1.6.0 tag identifies build 2033.
Native run 76 passed the Mac checks and compiled the iPad simulator app.
Signed release run 31 verified the mounted ARM64 app and published the installer,
checksum and signed update feed on 6 December 2026.
[Build 2033 installer](https://github.com/icode100/iNotes/releases/download/v1.6.0/iNotes-1.6.0-arm64.dmg) ·
[Release source](https://github.com/icode100/iNotes/commit/9f8073cf336b38df9f56453566450cb0bd37b926) ·
[Native run 76](https://github.com/icode100/iNotes/actions/runs/47621422475) ·
[Signed release run 31](https://github.com/icode100/iNotes/actions/runs/47624359106)

The release workflow gives each same-version rebuild a build-specific filename
so earlier installers keep their addresses.

Build 2032 was published from `50e0d907b03a0092e84496517fbe623ba953961e`.
Native run 74 passed the Mac checks and compiled the iPad simulator app. The
downloaded CI installer passed the same-day rotation check on macOS 27.2.1
before signed release run 30. Independent public downloads passed checksum,
signature and mounted-app verification.
[Download build 2032](https://github.com/icode100/iNotes/releases/download/v1.5.1/iNotes-1.5.1-build2032-arm64.dmg) ·
[Native run 74](https://github.com/icode100/iNotes/actions/runs/47489262560) ·
[Signed release run 30](https://github.com/icode100/iNotes/actions/runs/47492002812)

Build 2031 was published from `c02410a5225d3e48f101df66098b939746a5794d`.
Native run 72 verified the Mac package and compiled the iPad simulator app.
GitHub marked the run failed after a development artifact upload timeout.
Signed release run 29 succeeded. Independently downloaded assets passed
checksum and signature verification. The public mount's same-day backup
rotation smoke check failed on macOS 27.2.1. See the
[verification record](TESTING.md#inotes-151--build-2031--5-december-2026).
[Download build 2031](https://github.com/icode100/iNotes/releases/download/v1.5.1/iNotes-1.5.1-build2031-arm64.dmg) ·
[Native run 72](https://github.com/icode100/iNotes/actions/runs/47485461623) ·
[Signed release run 29](https://github.com/icode100/iNotes/actions/runs/47487862173)

Build 2030 was published from `2ec83dd28c1d6d3906af16ad4ba540230a95dd00`.
Native run 70 passed the Mac checks and compiled the iPad simulator app.
Signed release run 28 published the Mac installer, checksum and update feed.
The final latest-feed readback timed out. Independent downloads subsequently
returned identical signed feed bytes from both public URLs.
[Download build 2030](https://github.com/icode100/iNotes/releases/download/v1.5.1/iNotes-1.5.1-build2030-arm64.dmg) ·
[Native run 70](https://github.com/icode100/iNotes/actions/runs/46122568203) ·
[Signed release run 28](https://github.com/icode100/iNotes/actions/runs/46124611496)

Build 2029 was published from `9e0337d69fae6139d965de23e4776be2cd420b22`.
Native run 68 passed the Mac checks and compiled the iPad simulator app.
Signed release run 27 published the build-numbered Mac installer, checksum
and signed update feed. Its final public readback timed out after 120 seconds
waiting for the versioned feed. Independent downloads passed checksum, signature
and mounted-app verification.
[Download build 2029](https://github.com/icode100/iNotes/releases/download/v1.5.1/iNotes-1.5.1-build2029-arm64.dmg) ·
[Native run 68](https://github.com/icode100/iNotes/actions/runs/46108532632) ·
[Signed release run 27](https://github.com/icode100/iNotes/actions/runs/46109418594)

The v1.5.1 tag identifies build 2028 at `f40ed27b4463c06c11494f7332c2ac8777a56fb8`.
Native run 65 passed the Mac checks and compiled the iPad simulator app.
Signed release run 26 published the Apple silicon installer. Independent
verification covered the public disk image, signed update feed and mounted app.
[Download build 2028](https://github.com/icode100/iNotes/releases/download/v1.5.1/iNotes-1.5.1-arm64.dmg) ·
[Native run 65](https://github.com/icode100/iNotes/actions/runs/46033541976) ·
[Signed release run 26](https://github.com/icode100/iNotes/actions/runs/46036254033)

Build 2027 was published from `af0e168d6af21cfc692ff3aa626924b08858cea3`.
Native run 63 compiled the iPad simulator app and verified the Mac build.
Signed release run 25 published the ARM64 installer. Independent downloads
passed checksum, Ed25519, mounted app and PDF/ZIP checks.
[Download build 2027](https://github.com/icode100/iNotes/releases/download/v1.5.0/iNotes-1.5.0-build2027-arm64.dmg) ·
[Native run 63](https://github.com/icode100/iNotes/actions/runs/46026018264) ·
[Signed release run 25](https://github.com/icode100/iNotes/actions/runs/46028849332)

Build 2026, the zoom slider rebuild, used source
`dbc5704e008dd051484076c34565157bb10d56cc`. Native run 59 passed the
Mac checks and compiled the iPad simulator target. Signed release run 24
published the rebuild, and its public DMG passed checksum, Ed25519 and
mounted app verification.
[Download build 2026](https://github.com/icode100/iNotes/releases/download/v1.5.0/iNotes-1.5.0-build2026-arm64.dmg) ·
[Native run 59](https://github.com/icode100/iNotes/actions/runs/45965423493) ·
[Signed release run 24](https://github.com/icode100/iNotes/actions/runs/45969254520)

The original **v1.5.0 / build 2025** was built from source
`795513689e7d759a56dc141ddbdd87368461bdab`. The Mac app adds per-page zoom,
Full Page controls and single-PDF workbook export. Native run 57 passed the
Mac checks and compiled the iPad simulator target. Signed release run 23
published the installer, checksum and update feed on 27 November 2026.
The independently downloaded 35,925,649-byte installer passed checksum,
signature and mounted-app checks.
[GitHub release](https://github.com/icode100/iNotes/releases/tag/v1.5.0) ·
[Native run 57](https://github.com/icode100/iNotes/actions/runs/45955599647) ·
[Signed release run 23](https://github.com/icode100/iNotes/actions/runs/45957266875) ·
[Validation](TESTING.md)

The preceding release was **v1.4.2 / build 2024**, published on 26 November
2026 from `f21afe8db77b4df8ee3e3aaabd19afebaf0c8a93`. Native run 55 passed the
Mac checks and iPad simulator build. Signed release run 22 published the Mac
installer and update feed. Independent downloads passed checksum, signature and
mounted bundle verification.
[GitHub release](https://github.com/icode100/iNotes/releases/tag/v1.4.2) ·
[Native run 55](https://github.com/icode100/iNotes/actions/runs/45808324178) ·
[Signed release run 22](https://github.com/icode100/iNotes/actions/runs/45810819768) ·
[Validation](TESTING.md)

The original isolated QA app used version 1.4.1, QA build 1. Signed release
run 21 stopped at the pinned footer viewport-height check, reserving
`v1.4.1` and production build 2023.

The preceding release was **v1.4.0 / build 2022**, published on 26 November
2026 from `d2f3a180df370d72ba69c0f734e3410adac67238`. Native run 51 passed,
including the iPad simulator build, and signed release run 20 published the Mac
installer. Independent public-download verification passed. The DMG contains
35,758,722 bytes and the installed app contains 45,512,731 regular-file bytes.
The validation record distinguishes the earlier run 50 toolbar
fixture failure, isolated QA build 5, hosted checks and public asset checks.
[GitHub release](https://github.com/icode100/iNotes/releases/tag/v1.4.0) ·
[Native run 51](https://github.com/icode100/iNotes/actions/runs/45776994590) ·
[Signed release run 20](https://github.com/icode100/iNotes/actions/runs/45784645826) ·
[Validation](TESTING.md)

The previous published **1.3.0 / build 2021** came from source
`4c9ea4fc29af53b6bf08ee4e0e2822b30db96e28`, released on 6 November 2026.
[Branch Native run 47](https://github.com/icode100/iNotes/actions/runs/42252454734)
and [main Native run 48](https://github.com/icode100/iNotes/actions/runs/42256653087)
passed, including iPad compilation. [Signed release run 19](https://github.com/icode100/iNotes/actions/runs/42256653390)
and independent public-download checks passed. The installer is **34,888,223
bytes** and the app has **42,500,907 regular-file bytes** (file sizes, not RAM).
Public identity is `io.inotes.app`, with the established updater key and no QA
overrides. Local QA uses separate identities, temporary notes and no updater.
The user approved QA build 2 and later reported the public update works. Preserve
the local failed traces separately from hosted/public passes; see [validation](TESTING.md).

The preceding verified public release was **v1.2.2 / build 2020**, released on 5 November 2026
from source `aa392994ed290e38819a74e0a21f5dad520642a3`.
[Branch Native checks 42041114016](https://github.com/icode100/iNotes/actions/runs/42041114016)
and [main Native checks 42046399201](https://github.com/icode100/iNotes/actions/runs/42046399201)
passed, including iPad compilation.
[Signed release run 18](https://github.com/icode100/iNotes/actions/runs/42046511381)
passed, followed by independent downloaded-public-asset verification: API digests,
checksum, exact latest-feed bytes, Ed25519 signatures and all five tamper probes,
plus read-only mounted bundle/resource/signature and persistence checks.
The verified production bundle is `io.inotes.app`, version 1.2.2/build 2020, with
the existing updater key/configuration and no QA environment overrides.
The public DMG is **34,632,864 bytes**; the app has **41,809,499 regular-file
bytes**. These are file sizes, not RAM measurements. See [validation](TESTING.md)
for checksums, logs and limits; metadata is in `dist/public-v1.2.2/verification.json`.

The user confirmed the initial isolated 1.2.0 QA app works and authorized
publication. Source `ca051953` passed hosted Native checks, but release run 16
failed a heading-restoration assertion before publication. Diagnostics captured
title/tag native height mismatches that outer SwiftUI frames did not resolve.
The owned-input replacement at `adf533e4f4ad190422111e531c8c038e72bbfbb6`
passed [branch Native checks 42035913994](https://github.com/icode100/iNotes/actions/runs/42035913994)
and [main Native checks 42037619009](https://github.com/icode100/iNotes/actions/runs/42037619009),
including iPad compilation. [Release run 17](https://github.com/icode100/iNotes/actions/runs/42037656071),
build **2019**, failed a pane-width assertion before publication while navigation
generation 12 still had one pending completion; its 100 heading cycles retained
the correct native allocations. Preserve the unpublished `v1.2.1` tag and build
2019 as well as `v1.2.0`/2018.

The released 1.2.2 diagnostic correction replaces a fixed 0.4-second settling assumption
with a passive wait for native completion callbacks, bounded at five seconds.
The original pane and geometry assertions remain. This is a harness correction,
without a runtime pane-policy change or a proven native pane fix. No additional
manual QA is implied by the later automated or public-asset checks.

The local QA app uses a separate bundle identity, QA build 1, a temporary library
and no updater. Full installer packaging requires Xcode's adaptive-icon compiler;
a CLT-built QA app is not verification of the public release package.

Published v1.1 (version 1.1.0), build 2017, added four new
scenery themes replacing Forest and an Extra Broad nib preset. Source
`7946a931c8283e5fc0429fbd1d400f22d76312a5` passed exact-source Native checks and
signed release run 15. Independently downloaded public assets passed signatures,
checksum, bundle and plain persistence checks; see [validation](TESTING.md).
The public feed advertised 1.1.0/build 2017 on 4 November 2026. For every later
update, recheck the actual public appcast and choose a greater `CFBundleVersion`;
Sparkle compares build numbers, not just the displayed version.
The release workflow uses `2002 + GITHUB_RUN_NUMBER`: run 12 built 2014 but failed
before publishing; runs 13/14/15 published 2015/2016/2017. Runs 16 and 17 built
2018 and 2019 but failed before publication; run 18 published 2020 and run 19
published 2021. Run 20 published 2022. Run 21 reserved 2023 before publication. Run 22
published 2024, and run 23 published 2025. Run 24 published build 2026 and run 25 published build 2027.
Runs 26 through 30 published v1.5.1 builds 2028 through 2032. Run 31 published
v1.6.0 build 2033. Runs 32 through 34 published same-version builds 2034 through 2036.
Run 35 published v1.6.1 build 2037. Run 36 published build 2038 on the same release.
Recheck the public feed and workflow counter before tagging. A rerun does not
increase its build number. The local v1.1.0 QA apps use separate
identities, QA builds 1 and 2, temporary libraries and
disconnected updaters. User QA passed the initial candidate; the final Pen-only
1.5 mm correction received compilation, plain smoke and hosted native checks.

The 3 November 2026 changes keep active sheets numbered consecutively in page
order, including after deletion and drag reordering, and make Command-A select
all page content from every tool. User QA and exact-source Native checks passed.
The release workflow failed at its cached-feed readback after publication;
independent downloaded-asset verification confirmed build 2016. See
[validation](TESTING.md) for the measured results and limits. The local QA app
uses a separate bundle identity with QA build 1,
a temporary library through `INOTES_DATA_DIR`, and no configured updater.
Record local results separately from later hosted packaging and public assets.

Build products stay under `dist`, module/package caches under `.build`, and the
temporary native build scratch directory under `/private/tmp`. The scratch
directory is removed after packaging. The script explicitly selects SwiftPM's
native build system and disables SwiftPM's additional subprocess sandbox for
compatibility with this host's command line tools and managed workspace.

## Signing for distribution

By default the script applies a local ad hoc signature. This permits local
development on Apple silicon but is **not** an Apple Developer ID signature or
notarization. Current downloaded public builds use this ad hoc signature too;
Gatekeeper may block their first launch because Apple has not checked them for
malicious software. Install the app into Applications, attempt to open it, then,
if you trust its source, use the per-app **Open Anyway** option in **System
Settings → Privacy & Security**. The [README first-open steps](../README.md#run-on-mac)
follow [Apple's guidance](https://support.apple.com/en-us/102445).

Sparkle's Ed25519 feed/archive signatures establish release authenticity and
integrity, independently of Gatekeeper. They do not confer Developer ID signing
or Apple notarization. Developer ID signing, notarization, and Gatekeeper
acceptance must be configured and verified separately.

A maintainer with an Apple Developer ID certificate can build with:

```sh
SIGNING_IDENTITY='Developer ID Application: Your Name (TEAMID)' bash scripts/build-macos.sh
```

To submit to Apple, first configure a `notarytool` keychain profile using Apple's
documentation. Then explicitly provide its name:

```sh
SIGNING_IDENTITY='Developer ID Application: Your Name (TEAMID)' \
NOTARY_PROFILE='your-existing-keychain-profile' bash scripts/build-macos.sh
```

Supplying `NOTARY_PROFILE` uploads the DMG to Apple's notary service. No upload is
performed by default. The script waits for acceptance, staples the ticket, and
validates it. Apple Developer enrollment and credentials are not included.

The script embeds the ARM64 Sparkle framework and its updater/installer helpers,
preserves framework symlinks, and signs each helper before signing the framework
and app. Unused sandbox XPC services are removed following Sparkle's documented
procedure. The complete upstream license, including its notices, is bundled as
`Contents/Resources/Sparkle-LICENSE`. See [update releases](UPDATES.md) for feed
configuration, the project signing seed, and the version-tag publishing workflow.

## Native equations and font resources

SwiftMath supports common math-mode expressions, including fractions, roots,
powers, Greek symbols, sums, integrals, and matrices. The equation editor retains
LaTeX source and uses native views for its live preview and page display. Mac
combined-page PNG/PDF export includes the rendered equations and positioned text
alongside handwriting. Full TeX documents, document packages, and arbitrary
macros are outside this renderer's scope. Source length and nesting/command
limits bound parsing before the native renderer is called.

The Mac packaging script snapshots the source and manifests into its disposable
build scratch directory, then resolves the exact dependency versions there. It applies the committed
`patches/SwiftMath-1.7.3-resource-bundle.patch` there so the native font loader finds
`Contents/Resources/SwiftMath_SwiftMath.bundle`. This accommodates SwiftPM's CLI
executable resource accessor while preserving normal signed Mac app structure.
The original dependency checkout and its version pin stay unchanged.

Only the complete Latin Modern math font and its layout tables are needed by
iNotes. `scripts/trim-math-fonts.sh` removes unused fonts from the Mac bundle copy,
reducing the resource payload from approximately 7.1 MiB to 0.8 MiB. It preserves
every glyph of the selected font and all supplied license notices. The SwiftMath
MIT license is also copied to `Contents/Resources/SwiftMath-LICENSE`; the font
bundle retains its GUST/font license files.

The iPad target uses Xcode's normal package-resource integration and includes the
official approximately 7.1 MiB font bundle. Xcode script-sandbox defaults remain
enabled. No runtime download is needed for mathematical fonts on either platform.

## Local text box resize QA

The resize app has its own bundle ID `io.inotes.qa.textboxresize1` and
stores test notes in `~/Library/Application Support/iNotes Text Box Resize QA 1`.
It uses the same toolchain as the Markdown QA app and omits the updater.

```sh
bash scripts/build-storage-qa.sh release resize
"dist/iNotes Text Box Resize QA 1.app/Contents/MacOS/iNotes" --smoke-test --editor-test
"dist/iNotes Text Box Resize QA 1.app/Contents/MacOS/iNotes" --smoke-test --markdown-test
```

## Local Markdown QA

Use the same SwiftMath cache and Mac toolchain as the storage QA below.
The following commands create and test a separate 2.0.1 app with bundle ID
`io.inotes.qa.markdown201b3`, a library in
`~/Library/Application Support/iNotes Markdown QA 3` and no updater.

```sh
bash scripts/build-storage-qa.sh release markdown
"dist/iNotes Markdown QA 3.app/Contents/MacOS/iNotes" --smoke-test --markdown-test
"dist/iNotes Markdown QA 3.app/Contents/MacOS/iNotes" --smoke-test --editor-test
"dist/iNotes Markdown QA 3.app/Contents/MacOS/iNotes" --smoke-test --storage-test
```

Mounted Mac verification also exercises font changes, code typing, equation
rendering, PDF output and preservation of Markdown source.

## Local workbook storage QA

Use `bash scripts/build-storage-qa.sh` on an Apple silicon Mac with Command
Line Tools and a local Git cache of the pinned SwiftMath revision. Set
`SWIFTMATH_REPOSITORY` to that checkout if needed. The script builds
`dist/iNotes Storage QA 1.app` as version 2.0.0, QA build 1, with a separate
bundle identifier, the Swift history planner, the ICNS fallback and no
Sparkle updater or document ownership. It checks signing and resources.
The app uses `~/Library/Application Support/iNotes Storage QA 1` and has
no production fallback. A clean build does not automatically copy notes.
For a migration rehearsal, seed only a new isolated folder with independent
copies. Never point QA at the installed app’s data directory.

Run the app executable with `--smoke-test --storage-test` for the disposable
large-workbook paste and recovery fixture. The QA-only option
`--smoke-test --verify-storage-qa-copy` checks an independently seeded
copy before manual testing. It requires the legacy primary and a 36-byte
`QAHistoryOwner` UUID naming the QA copy’s own history. It compares the
migrated contents with the original. Run this comparison before QA edits.

## Backup folders and archive compatibility

iCloud Drive and Google Drive connect to independently chosen folders. Bookmarks
retain folder access where supported, and each destination has its own automatic
backup schedule, last-success time, retry state, and disconnect action. Google
backups continue when the iCloud folder is unavailable. The selected provider
handles uploading the version store. Use **Export Library Backup…** for a
portable `.inotes` archive. Provider uploads and physical-device folder permissions
require separate verification.

Managed folder backups use a local-library owner ID persisted in preferences,
separate workbook histories, and bounded recent, daily, and monthly retention.
Each owner shares a 500 MiB storage target across workbooks at a destination.
History protects the two newest verified recovery points per workbook. Files
from earlier releases remain in `iNotes Backups`. Legacy cleanup uses explicit
review and selection, checks file identity and content, and bounds the size of
each review. See the [workbook history design](V2.md#workbook-preview-implementation).

Archive format 2 preserves positioned rich-text boxes and editable equations.
The app reads format 1 libraries with empty object arrays and promotes them to
format 2 when new page objects are added. Old app versions reject format 2 instead
of saving a copy that discards those objects. Moving or pasting a selected text
range creates a positioned rich-text box. Rectangular Select and freehand Lasso
can operate on typed text, handwriting, text boxes, and equations in one atomic
page transaction and undo snapshot.

Version 1.3 also reads format 3 (page images) and introduced format 4 for
editable diagrams. It promotes a library only when newer objects are present
and never downgrades after removal. Diagram snapshots, attachment references
and table cells survive archives, copies and mixed page undo. Mac PDF/PNG export
renders them with other page content; iPad displays them read-only. Older apps
reject format 4 rather than saving a copy without its diagrams.

Version 1.4 reads formats 1 through 5. Customized table row/column sizing,
explicit arrowhead styling, automatic attachment sides and arrows attached to
images, positioned text or equations promote a library to format 5. Removing
those objects preserves the stored format. Older readers refuse format 5.

Version 1.5.1 reads formats 1 through 6. Explicit image tint, equation color,
diagram label color/size and deliberately near-white rich text require format 6.
The selection clipboard uses the same content checks to advertise a compatible type.

Version 1.6 reads formats 1 through 7. Saving a custom page template promotes
the library to format 7. Library exports preserve the template catalog and
workbook defaults. Importing an archive remaps its template references.

Ruled-page alignment uses native text-layout delegates and per-view geometry.
Body lines and wrapped Unicode follow 28pt ruled rows; larger fonts use whole
row increments. The helper also aligns empty typing and moved text boxes, then
restores natural native layout for blank, grid, or dotted paper. It does not
rewrite stored paragraph attributes or RTF to enforce the display grid.

## iPad

Open `iNotes.xcodeproj` in Xcode 26 or later and select the
shared `iNotes-iPad` scheme.
The target uses the same app sources and the local `NotesCore` package, supports
iPadOS 17 or later, and targets iPad only. Select your development team in Signing
& Capabilities and use a unique bundle identifier when deploying to a device.
No development team or certificate is committed. Choose an iPad simulator or your
connected iPad and run.

For a simulator compilation without signing:

```sh
xcodebuild -project iNotes.xcodeproj -scheme iNotes-iPad \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

The base `Resources/iPad-Info.plist` supplies archive type registration; Xcode
generates the remaining application metadata. Opening an `.inotes` archive
imports a copy, rather than editing the provider's file in place. The shared scheme
contains an app build but no separate iPad UI test target; run model tests using
`bash scripts/test.sh` on Mac.

Consult `docs/TESTING.md` for current compiler and device results. A successful
macOS build does not validate iPadOS compilation, signing, or Apple Pencil behavior.
These need full Xcode and physical-device verification. Do not use the Mac DMG on
an iPad.

## Open-source distribution

The source is MIT licensed; preserve the license when redistributing. iNotes is an
independent app, not affiliated with Microsoft, Apple, or Google. Native OneNote
`.one`/`.onepkg` compatibility, Microsoft account integration, and real-time
collaboration are outside the present format.
