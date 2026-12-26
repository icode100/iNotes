# Native Mac updates

iNotes uses [Sparkle 2.10.1](https://github.com/sparkle-project/Sparkle/releases/tag/2.10.1),
an open-source native Mac updater. It checks daily, downloads verified updates in
the background, and installs on normal quit. **iNotes → Check for Updates…** runs
a manual check. With Auto Save on, the app saves its notes before an
updater-requested restart. With Auto Save off, an update waits for the user
to save pending edits. If saving fails, the app stays open. After a successful
save, Check for Updates retries a postponed installation.

The release feed is public and requires no account:
`https://github.com/icode100/iNotes/releases/latest/download/appcast.xml`.
Pushing a source commit runs checks. A release tag requests a new version
through the approval process below.

Both the appcast and DMG must have valid Ed25519 signatures from the project's
public key in `Resources/UpdatePublicEDKey.txt`. Sparkle verifies the archive before
extraction. Feed-signature failures never expire into an unsigned fallback.
Profiling is disabled. A build without a public key keeps the updater dormant;
the menu explains that its release channel has not been configured.

## What's new in the update window

Each release and same-version rebuild has a short, plain-text summary in
`docs/releases/<version>-build<build>.txt`. Start it with
`What’s new in iNotes 2.0.1 (build 2047)`, substituting the actual version
and build. Follow it with a few short changes people can try. Keep the full
release notes in the version's Markdown file. The build-specific summary
lets one version have several installers with different change lists.

The [Sparkle embedded notes format](https://sparkle-project.org/documentation/publishing/#embedded-release-notes)
lets the standard update window show the summary before installation without
a second download. The appcast links to the full GitHub release for version
history. Automatic background installations can still complete on quit
without displaying an update window.

`scripts/generate-appcast.sh` stages a matching text sidecar before Sparkle
generates and signs the feed. `scripts/verify-update-notes.py` checks the
final description, format, version, build and full notes link. Signature
checks also reject edited summary text. For a public readback, run the same
check on the downloaded feed alongside the signature and installer checks.

```sh
python3 scripts/verify-update-notes.py dist/update/appcast.xml docs/releases/2.0.1-build2047.txt 2.0.1 2047
```

## Project signing identity

For local signing, the existing project seed belongs at
`.private/updates/ed25519.key`, mode 600, inside a private directory excluded by
Git. Hosted releases use the configured `SPARKLE_PRIVATE_KEY` secret and do not
require a local seed copy. It is never bundled with the app. Keep an independent
secure backup. Do not regenerate the identity for each release: previously
installed apps trust the existing public key.

For a new project identity only, `swift scripts/generate-update-keys.swift`
creates an Apple CryptoKit Ed25519 seed in the 32-byte base64 format supported by
Sparkle's `--ed-key-file` option. It does not modify the login Keychain. It refuses
to replace an existing public identity if the private seed is missing or mismatched.
The project validated this format using Sparkle's official signing tool.

For new setups, configure **SPARKLE_PRIVATE_KEY** as an Actions secret on
the protected `release` environment using that existing file. Use GitHub's
secret settings or an authenticated GitHub CLI with input redirection.
Never paste the seed into an issue, commit, build command argument or
release note. The workflow keeps its
temporary key file private and removes it when the signing step exits. When
migrating a repository secret, verify a secure copy against the committed
public key and confirm the environment secret before removing the original.
The environment approval rule alone cannot restrict a repository secret
referenced by a different workflow or an older revision.

## Build and sign a local update

**2.0.1 / build 2047** was published on 25 December 2026 on the existing
v2.0.1 release. Automatic checks and **iNotes → Check for Updates…** use
the same signed feed. The [update summary](releases/2.0.1-build2047.txt)
explains how to resize a box, move it and undo the change.
[Signed run 45](https://github.com/icode100/iNotes/actions/runs/51794179118) ·
[Verification](TESTING.md#inotes-201-build-2047-25-december-2026)

**2.0.1 / build 2046** was published on 19 December 2026. This is the
first signed feed with an embedded [build summary](releases/2.0.1-build2046.txt).
A temporary host on build 2045 showed the summary using Sparkle 2.10.1.
[Mac installer](https://github.com/icode100/iNotes/releases/download/v2.0.1/iNotes-2.0.1-arm64.dmg) ·
[Signed run 44](https://github.com/icode100/iNotes/actions/runs/50461448876) ·
[Verification](TESTING.md#inotes-201-build-2046-19-december-2026)

**2.0.0 / build 2045** removed the shared 64 MiB save limit on 19 December
2026 and added independent workbook storage. Save and quit older copies
first. The original tag and five earlier installers remain available.
[Mac installer](https://github.com/icode100/iNotes/releases/download/v2.0.0/iNotes-2.0.0-build2045-arm64.dmg) ·
[Signed run 43](https://github.com/icode100/iNotes/actions/runs/50434507864) ·
[Verification](TESTING.md#inotes-200-build-2045-19-december-2026)

**2.0.0 / build 2041** was the light-blue icon rebuild.
Run 39 timed out during the post-publication feed readback. Independent
downloads verified both public feeds and the new installer.
[Mac installer](https://github.com/icode100/iNotes/releases/download/v2.0.0/iNotes-2.0.0-build2041-arm64.dmg) ·
[Release run 39](https://github.com/icode100/iNotes/actions/runs/48955236913) ·
[Verification](TESTING.md#light-blue-icon-rebuild--build-2041)

**2.0.0 / build 2040** was published on 12 December 2026. The existing signed
Sparkle channel offers the new Mac version. Independent downloads verified
the DMG, checksum, both feed URLs, and the mounted app.
[Mac installer](https://github.com/icode100/iNotes/releases/download/v2.0.0/iNotes-2.0.0-arm64.dmg) ·
[Release run 38](https://github.com/icode100/iNotes/actions/runs/48947770674) ·
[Verification](TESTING.md#hosted-and-public-build-2040)

**1.6.1 / build 2038** clears the selection when the user switches tools.
The approved source passed the hosted Native checks. Signed run 36 published the
build-specific installer and checksum and updated the feed on the v1.6.1 release.
Its final latest-feed readback timed out. Both public feed URLs subsequently
returned identical signed bytes for build 2038.
[Build 2038 installer](https://github.com/icode100/iNotes/releases/download/v1.6.1/iNotes-1.6.1-build2038-arm64.dmg) ·
[Signed release run 36](https://github.com/icode100/iNotes/actions/runs/48485911364) ·
[Build 2038 verification](TESTING.md#inotes-161--build-2038--tool-changes-and-object-selection)

**1.6.1 / build 2037** was published on 9 December 2026. It adds page and chapter
reordering on Mac. The annotated tag identifies the approved source at `2cbd7872`.
[Native run 84, attempt 3](https://github.com/icode100/iNotes/actions/runs/48091636872/attempts/3) ·
[Signed release run 35](https://github.com/icode100/iNotes/actions/runs/48246042322) ·
[Verification](TESTING.md#inotes-161--page-and-chapter-reordering)

**1.6.0 / build 2036** was published on 8 December 2026 after the user
confirmed screenshot paste in Clipboard QA 1. The drawing and floating
toolbars now use the macOS clipboard for Copy and Paste. Signed release run
34 published all three assets before its 120-second versioned-feed readback
timed out. Both public feed URLs subsequently returned the same signed build
2036 bytes. The original v1.6.0 tag continues to identify build 2033.
[Build 2036 installer](https://github.com/icode100/iNotes/releases/download/v1.6.0/iNotes-1.6.0-build2036-arm64.dmg) ·
[Rebuild source](https://github.com/icode100/iNotes/commit/25a65c770af95a18b1d8b5df5e60990da01cfd2b) ·
[Native run 82](https://github.com/icode100/iNotes/actions/runs/47991342090) ·
[Signed release run 34](https://github.com/icode100/iNotes/actions/runs/47993495980) ·
[Validation](TESTING.md#inotes-160--build-2036--mac-clipboard-toolbar)

**1.6.0 / build 2035** was published on 6 December 2026. It adds individual
locks for images, shapes, tables and arrows on Mac. Native run 80 passed
on the rebuild source. Signed release run 33 published the DMG, checksum
and signed feed. The original tag and both earlier installers keep their
existing addresses.
[Build 2035 installer](https://github.com/icode100/iNotes/releases/download/v1.6.0/iNotes-1.6.0-build2035-arm64.dmg) ·
[Rebuild source](https://github.com/icode100/iNotes/commit/61e5009726f63c6f98308bd2258edd9beab47c46) ·
[Native run 80](https://github.com/icode100/iNotes/actions/runs/47658776890) ·
[Signed release run 33](https://github.com/icode100/iNotes/actions/runs/47660365051) ·
[Validation](TESTING.md#inotes-160--build-2035--object-locks)

**1.6.0 / build 2034** was published on 6 December 2026. With Auto Save off,
a dot marks an unsaved page and its containing folders. Native run 78 passed
the Mac checks and compiled the iPad simulator app. Signed release run 32
published the build-specific installer, checksum and signed feed on the
existing v1.6.0 release.
[Build 2034 installer](https://github.com/icode100/iNotes/releases/download/v1.6.0/iNotes-1.6.0-build2034-arm64.dmg) ·
[Rebuild source](https://github.com/icode100/iNotes/commit/a4f0cc121688140ff82e6f4fcd27ff139391741e) ·
[Native run 78](https://github.com/icode100/iNotes/actions/runs/47636827031) ·
[Signed release run 32](https://github.com/icode100/iNotes/actions/runs/47639228053) ·
[Validation](TESTING.md#inotes-160--build-2034--unsaved-page-indicators)

**1.6.0 / build 2033** was published on 6 December 2026. Native run 76 passed
the Mac checks and compiled the iPad simulator app. Signed release run 31
verified the mounted app and both Ed25519 signatures, passed all five
update-signature checks and published the installer, checksum and feed.
[Build 2033 installer](https://github.com/icode100/iNotes/releases/download/v1.6.0/iNotes-1.6.0-arm64.dmg) ·
[Release source](https://github.com/icode100/iNotes/commit/9f8073cf336b38df9f56453566450cb0bd37b926) ·
[Native run 76](https://github.com/icode100/iNotes/actions/runs/47621422475) ·
[Signed release run 31](https://github.com/icode100/iNotes/actions/runs/47624359106) ·
[Validation](TESTING.md#inotes-160--build-2033--6-december-2026)

**1.5.1 / build 2032** was published from rebuild source
`50e0d907b03a0092e84496517fbe623ba953961e`. The correction restores the five-copy
limit for rapid same-day backups. Native run 74 passed, including the iPad
simulator build. The downloaded CI installer passed backup rotation and
PDF/ZIP checks on macOS 27.2.1 before signed release run 30. Independent
public downloads verified the checksum, matching appcasts, signatures and
mounted app.
[Build 2032 installer](https://github.com/icode100/iNotes/releases/download/v1.5.1/iNotes-1.5.1-build2032-arm64.dmg) ·
[Native run 74](https://github.com/icode100/iNotes/actions/runs/47489262560) ·
[Signed release run 30](https://github.com/icode100/iNotes/actions/runs/47492002812) ·
[Validation](TESTING.md#inotes-151--build-2032--5-december-2026)

**1.5.1 / build 2031** was published from rebuild source
`c02410a5225d3e48f101df66098b939746a5794d`. The backup-retention update protects
daily and weekly recovery points from unusually future-dated files. Native
run 72 passed the Mac and iPad build and verification steps before GitHub's
development artifact upload timed out. Signed release run 29 published and
verified the installer, checksum and both public feeds. Independent downloads
confirmed the checksum, signatures and matching feeds. The mounted public app
failed its rapid same-day backup rotation smoke check on macOS 27.2.1.
[Build 2031 installer](https://github.com/icode100/iNotes/releases/download/v1.5.1/iNotes-1.5.1-build2031-arm64.dmg) ·
[Native run 72](https://github.com/icode100/iNotes/actions/runs/47485461623) ·
[Signed release run 29](https://github.com/icode100/iNotes/actions/runs/47487862173) ·
[Validation](TESTING.md#inotes-151--build-2031--5-december-2026)

**1.5.1 / build 2030** was published from rebuild source
`2ec83dd28c1d6d3906af16ad4ba540230a95dd00`. The Mac handwriting update retains
the final movement at pen lift and reduces pauses on ink-heavy pages. Native
run 70 passed before signed release run 28 published the installer, checksum
and signed feed on the existing release. The final latest-feed readback timed
out after 120 seconds. Independent downloads from the versioned and latest
URLs subsequently returned the same signed feed for build 2030.
[Build 2030 installer](https://github.com/icode100/iNotes/releases/download/v1.5.1/iNotes-1.5.1-build2030-arm64.dmg) ·
[Native run 70](https://github.com/icode100/iNotes/actions/runs/46122568203) ·
[Signed release run 28](https://github.com/icode100/iNotes/actions/runs/46124611496) ·
[Validation](TESTING.md)

**1.5.1 / build 2029** was published on 28 November 2026 from rebuild source
`9e0337d69fae6139d965de23e4776be2cd420b22`. Native run 68 passed on that commit
before signed release run 27 published the rebuild to the existing release.
Its final public check timed out after 120 seconds waiting for the versioned
feed to match the uploaded bytes. Independent checks subsequently verified
that the latest and versioned feeds served the same signed update for build 2029.
The original v1.5.1 tag and build 2028 installer retain their addresses.
[Build 2029 installer](https://github.com/icode100/iNotes/releases/download/v1.5.1/iNotes-1.5.1-build2029-arm64.dmg) ·
[Native run 68](https://github.com/icode100/iNotes/actions/runs/46108532632) ·
[Signed release run 27](https://github.com/icode100/iNotes/actions/runs/46109418594) ·
[Validation](TESTING.md)

**1.5.1 / build 2028** was published from `f40ed27b4463c06c11494f7332c2ac8777a56fb8` on
27 November 2026. Native run 65 passed before the v1.5.1 tag was pushed.
Signed release run 26 published the DMG, checksum and Sparkle feed.
The latest and versioned feed URLs served the verified build 2028 enclosure.
[Build 2028 installer](https://github.com/icode100/iNotes/releases/download/v1.5.1/iNotes-1.5.1-arm64.dmg) ·
[Signed release run 26](https://github.com/icode100/iNotes/actions/runs/46036254033) ·
[Validation](TESTING.md)

**1.5.0 / build 2027** was the final 1.5.0 rebuild. The user approved
the Page Strip QA app before publication. Native run 63 passed on source
`af0e168d6af21cfc692ff3aa626924b08858cea3`. Signed release run 25
published the build-numbered installer and signed feed. Both public feed
addresses served build 2027 after publication. The original tag identifies build 2025, and
the build 2025 and 2026 installers retain their original addresses.
[Build 2027 installer](https://github.com/icode100/iNotes/releases/download/v1.5.0/iNotes-1.5.0-build2027-arm64.dmg) ·
[Signed release run 25](https://github.com/icode100/iNotes/actions/runs/46028849332) ·
[Validation](TESTING.md)

**1.5.0 / build 2026** fixed the zoom slider tick marks.
Its source is `dbc5704e008dd051484076c34565157bb10d56cc`. The user approved
the rebuild after testing isolated Zoom Slider QA build 1. The release page
lists the new build-numbered DMG alongside the original build 2025 installer.
Signed release run 24 published the rebuild. Both public feed URLs served the
verified build 2026 enclosure on the first read.
[Build 2026 installer](https://github.com/icode100/iNotes/releases/download/v1.5.0/iNotes-1.5.0-build2026-arm64.dmg) ·
[Signed release run 24](https://github.com/icode100/iNotes/actions/runs/45969254520) ·
[Validation](TESTING.md)

The original **1.5.0 / build 2025** update adds per-page zoom, direct Full Page
controls and single-PDF workbook export. The user approved the isolated QA
app on 27 November 2026. Native run 57 passed the Mac checks and iPad
simulator build on `795513689e7d759a56dc141ddbdd87368461bdab`. Signed
release run 23 published the installer, checksum and signed update feed.
Independent downloads passed checksum and Ed25519 verification. The latest
feed served the versioned feed’s signed bytes on the first read.
[GitHub release](https://github.com/icode100/iNotes/releases/tag/v1.5.0) ·
[Native run 57](https://github.com/icode100/iNotes/actions/runs/45955599647) ·
[Signed release run 23](https://github.com/icode100/iNotes/actions/runs/45957266875) ·
[Validation](TESTING.md)

The preceding public release was **1.4.2 / build 2024**, published on 26 November
2026 from `f21afe8db77b4df8ee3e3aaabd19afebaf0c8a93`. Signed release run 22 published the
installer, checksum and update feed. The downloaded installer and feed passed
independent Ed25519 verification.
[GitHub release](https://github.com/icode100/iNotes/releases/tag/v1.4.2) ·
[Signed release run 22](https://github.com/icode100/iNotes/actions/runs/45810819768) ·
[Validation](TESTING.md)

The preceding published release was **1.4.0 / build 2022**, published on 26 November
2026 from source `d2f3a180df370d72ba69c0f734e3410adac67238`. The user
authorized publication after isolated floating-toolbar QA build 5. Native run
51 passed, including iPad compilation, and signed release run 20 published
the Mac installer and Sparkle feed. Independent public-download verification passed.
[GitHub release](https://github.com/icode100/iNotes/releases/tag/v1.4.0) ·
[Native run 51](https://github.com/icode100/iNotes/actions/runs/45776994590) ·
[Signed release run 20](https://github.com/icode100/iNotes/actions/runs/45784645826) ·
[Validation](TESTING.md)

The preceding published release was **v1.3.0 / build 2021**, from source
`4c9ea4fc29af53b6bf08ee4e0e2822b30db96e28`, published on 6 November 2026.
Exact-source branch/main Native checks, including iPad compilation, signed
release run 19 and independent public-download verification passed. The public
installer, checksum and signed latest/versioned feeds match the verified bytes.
User QA build 2 approval and a later successful public-update report are recorded
in [validation](TESTING.md), alongside the preserved local fixture failure.

The preceding release was **v1.2.2 / build 2020**, from source
`aa392994ed290e38819a74e0a21f5dad520642a3`, published on 5 November 2026.
[Branch Native checks 42041114016](https://github.com/icode100/iNotes/actions/runs/42041114016)
and [main Native checks 42046399201](https://github.com/icode100/iNotes/actions/runs/42046399201)
passed, including iPad compilation. [Signed release run 18](https://github.com/icode100/iNotes/actions/runs/42046511381)
passed. Independent downloads then matched the API digests and checksum; latest
and versioned feeds matched exact signed bytes, Ed25519 verification and all five
signature probes passed, and read-only mounted bundle checks confirmed production
identity/version/build, the existing update key and no QA overrides. See
[validation](TESTING.md) for measured artifacts and limits.

The user passed the isolated 1.2.0 QA app and authorized v1.2 publication on
5 November 2026. Source `ca051953` passed hosted Native checks, but signed release
run **16** failed “restoring the heading restores its previous layout height”
before publication. Its v1.2.0 tag and build **2018** remain reserved. Ed25519
release signature probes did not run and no public 1.2.0 assets were published.
The owned Mac heading-input replacement at
`adf533e4f4ad190422111e531c8c038e72bbfbb6` passed both
[branch Native checks 42035913994](https://github.com/icode100/iNotes/actions/runs/42035913994)
and [main Native checks 42037619009](https://github.com/icode100/iNotes/actions/runs/42037619009),
including iPad compilation. Its [signed release run 17](https://github.com/icode100/iNotes/actions/runs/42037656071),
build **2019**, stopped before publication at a pane-width assertion while
navigation generation 12 had one pending native completion. All 100 heading
cycles retained correct native allocations. No public 1.2.1 assets were created;
preserve its tag and build 2019 too.

The released 1.2.2 harness correction waits passively for native completion callbacks,
bounded at five seconds, rather than assuming 0.4 seconds completes an animation.
It retains the original pane/geometry limits and makes no runtime pane-policy
change or claim of a proven native pane fix. Every later source update still
requires exact-source Native checks before tagging, a fresh feed/counter check,
signed release checks and independently downloaded-public-asset verification.

The published v1.1 update uses version **1.1.0** and build **2017**, from source
`7946a931c8283e5fc0429fbd1d400f22d76312a5`. The user passed local manual QA and
requested the final Pen-only 1.5 mm correction. Exact-source
[Native checks](https://github.com/icode100/iNotes/actions/runs/41830398706),
[release run 15](https://github.com/icode100/iNotes/actions/runs/41831928682) and
independent public-asset verification passed; see [validation](TESTING.md).
Local QA apps have separate notes/preferences, QA builds 1 and 2 and no updater.
No local computer control or interactive UI automation is permitted.

The 3 November 2026 release uses build 2016, keeps page numbers consecutive
after deletion and reordering, and supports Command-A for the whole page from
every tool. User QA and exact-source Native checks passed. Release run 14
published the installer and signed feed, then failed its cached-feed readback.
Independent downloaded-asset verification confirmed the published bytes and
signatures; see [validation](TESTING.md). The isolated QA app uses a separate
identity, QA build 1, temporary library, and disconnected updater. Recheck the
public feed and workflow counter before any later publication.

```sh
VERSION=2.0.1 BUILD_NUMBER=2047 bash scripts/build-macos.sh
VERSION=2.0.1 BUILD_NUMBER=2047 bash scripts/verify-macos.sh
VERSION=2.0.1 BUILD_NUMBER=2047 bash scripts/generate-appcast.sh
VERSION=2.0.1 BUILD_NUMBER=2047 bash scripts/test-update-signatures.sh
```

The appcast command prepares `dist/update/appcast.xml`. It uses Sparkle's official
`generate_appcast` and `sign_update`, then independently verifies both signatures
using Apple CryptoKit and the committed public key. It does not upload anything.
For v1.0.3, the security rebuild 2011 exceeds the initial public build 2010 and
shared local builds 1010–1012. Check both published and shared `CFBundleVersion`
values and use a larger number for every update, including same-version rebuilds.
Signed run 37 published v1.6.1 build 2039. Signed run 38 published v2.0.0 build
2040. Signed run 43 published build 2045. Signed run 44 published 2.0.1
build 2046. Signed run 45 published build 2047, the local packaging default.
Hosted releases use the workflow's
`2002 + GITHUB_RUN_NUMBER`. Run 11 published v1.0.4 build 2012; isolated backup QA
used build 2013. Run 12 built 2014 but stopped at native diagnostic verification before publication.
Runs 13, 14 and 15 published 2015, 2016 and 2017. Runs 16 and 17 built 2018 and
2019 but failed before publication. Run 18 published 2020 and run 19 published
2021. Run 20 published 2022. Run 21 stopped before publication at the pinned footer
viewport-height assertion and reserved v1.4.1/build 2023.
Run 22 published 2024 and run 23 published 2025. Run 24 published build 2026 and run 25 published build 2027.
Runs 26 through 30 published v1.5.1 builds 2028 through 2032. Run 31 published
v1.6.0 build 2033. Runs 32 through 34 published builds 2034 through 2036 on the same release.
Run 35 published v1.6.1 build 2037. Run 36 published build 2038 on the same release.
Recheck the public feed and workflow counter before tagging. Failed builds
2014, 2018, 2019 and 2023 remain reserved alongside
original installers and QA slots.
Each public feed points to its matching versioned release DMG. Never edit a signed appcast
after generation. Re-run the script if its contents change. The last command
checks valid signatures and rejects changed feeds, unsigned feeds, changed
archives, and a different public key.

Overrides for maintainers:

- `UPDATE_FEED_URL`: HTTPS URL embedded into the app.
- `UPDATE_PUBLIC_ED_KEY`: public key embedded into the app; defaults to the public key file.
- `UPDATE_PRIVATE_KEY_FILE`: local signing seed file used only by the appcast script.
- `UPDATE_DOWNLOAD_URL_PREFIX`: HTTPS release-download prefix for generated enclosures.
- `SPARKLE_TOOLS`: directory containing the pinned distribution's signing tools.

For an explicitly disconnected development build, set `UPDATE_PUBLIC_ED_KEY=''`.
A missing public key keeps the updater dormant. A supplied key requires a valid
HTTPS feed; malformed configured channels are rejected before packaging.

## Release protections

The following controls live in the GitHub settings for `icode100/iNotes`.
Forks need their own configuration.

- Target `main` with two active branch rulesets. One requires a pull
  request, resolved conversations and an up-to-date branch with successful
  `macos`, `portable-retention (ubuntu-latest)` and
  `portable-retention (windows-latest)` checks from GitHub Actions. It
  also blocks deletion and force pushes, with no bypass. Leave required
  approvals at zero so a solo owner can merge their own PR. The second
  restricts updates to `icode100` through pull requests only. Do not use
  `[skip ci]` on changes requiring checks.
- For `v*` tags, restrict creation to `icode100`. A separate rule blocks
  updates and deletion for everyone, including the owner.
- The `release` environment accepts only branch `main` and tags matching
  `v*`. Its sole required reviewer is `icode100`, with administrator
  bypass disabled. Allow the owner to review their own deployment.

Review the complete diff before merging, especially workflows, dependencies
and release scripts. Wait for **Native checks** to pass again on the merged
`main` commit. The workflow checks the owner, event, ref and successful
run for that exact commit before requesting a deployment. To authorize it,
open **Actions → Signed macOS release** and select the run. Check the commit
and requested version, choose **Review deployments**, select **release**
and choose **Approve and deploy**. Reject an unexpected request. Never
rerun an earlier release to test these controls.

## Publish a version

After reviewing the next source and configuring the secret, push a new
`vX.Y.Z` tag only after publication approval and exact-source Native checks. The user
authorized v1.4 publication after isolated QA build 5 on 26 November 2026 and
v1.3 publication after passing QA build 2 on 6 November 2026;
the earlier v1.2 authorization was on 5 November. Preserve the failed unpublished
`v1.2.0` tag at `ca051953` and `v1.2.1` tag at `adf533e4`; do not move either to
changed source or reuse builds 2018/2019. Published `v1.2.2` identifies
`aa392994`; preserve its build 2020. Published `v1.3.0` identifies `4c9ea4fc` and
build 2021. Published `v1.4.0` identifies `d2f3a180` and build 2022.
Keep unpublished `v1.4.1` at `164868ff` with build 2023 reserved. Published
`v1.4.2` identifies `f21afe8d` and build 2024. The `v1.5.0` tag identifies
`79551368` and build 2025. Builds 2026 and 2027 use rebuild sources `dbc5704e` and `af0e168d`. The `v1.5.1` tag identifies `f40ed27b` and build 2028.
Its rebuilds use `9e0337d6` for build 2029, `2ec83dd2` for build 2030,
`c02410a5` for build 2031 and `50e0d907` for build 2032. The `v1.6.0` tag
identifies `9f8073cf` and build 2033. Build 2034 came from rebuild source
`a4f0cc12`, build 2035 from `61e50097` and build 2036 from `25a65c77`. Preserve each release
tag and installer, and use a higher build number for a new binary.
`.github/workflows/release.yml` runs unit/integration tests, builds the
ARM64 DMG, verifies the mounted bundle, signs and independently verifies the
appcast, then publishes the DMG, SHA-256 checksum, and `appcast.xml` as GitHub
Release assets. Its token has repository-contents write permission only in the
release job. Build numbers use `2002 + GITHUB_RUN_NUMBER`; keep this workflow's
counter and publish versions in ascending order. A missing key fails the workflow
before publication. The normal CI workflow does not publish releases.

### Rebuild an existing visible version

The tag-triggered workflow creates new releases. For an explicitly authorized
same-version rebuild, dispatch **Signed macOS release** on `main`
with the current published version and the reviewed commit's full
SHA. The workflow refuses a branch that moved after review. It preserves the original
tag and installers and publishes a distinct build-numbered DMG/checksum. Do not
delete or force-move a published tag. Start a new workflow dispatch instead of
rerunning an attempt; the counter must advance for a changed binary.

The workflow checks that this is the current stable release and that its new
build number exceeds the public appcast. It runs the build, runtime and signature
checks, uploads the distinct installer/checksum without replacing old assets,
and verifies their downloaded public bytes. It records the new source commit
and build in the release notes, then replaces the signed appcast last and verifies
both versioned and latest public feeds, allowing a bounded wait for GitHub's
post-replacement cache to serve the exact signed bytes. A changed live feed before
publication or an existing installer
name stops publication. Failed feed replacement attempts to restore the original
signed feed bytes. All checks must still be independently confirmed after release.

Full iPad compilation runs in Native checks on source pushes; wait for that exact
commit to pass before dispatching publication. Recheck the public feed and release
counter immediately before publishing. Retain earlier installers so cached feeds
can finish safely. The original version tag continues to identify the original
build, while the rebuild's source commit is recorded in the release notes.

The workflow currently uses ad hoc Apple code signing. Ed25519 establishes update
authenticity; Developer ID signing and notarization are separate requirements for
the normal Gatekeeper install experience on other Macs. For those releases, use
the Developer ID/notarization build options in [BUILD.md](BUILD.md), generate the
feed from that final stapled DMG, and publish those verified assets. No Developer
ID certificate or Apple credentials are committed or fabricated.

The iPad app uses Apple's app distribution/update system; Sparkle is linked only
on macOS. No updater daemon is installed. On the development Mac, the trimmed
ARM64 framework occupies approximately 1.5 MiB on disk; runtime memory has not
been separately benchmarked.

Reference: [Sparkle setup and security](https://sparkle-project.org/documentation/),
[programmatic setup](https://sparkle-project.org/documentation/programmatic-setup/),
[signing and optional XPC removal](https://sparkle-project.org/documentation/sandboxing/),
[publishing updates](https://sparkle-project.org/documentation/publishing/).
