"""Check the build-specific description in the final Sparkle feed without rewriting it."""

import sys
import xml.etree.ElementTree as ET
from pathlib import Path

SPARKLE = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"


def verify(feed: Path, notes: Path, version: str, build: str) -> None:
    expected = notes.read_text(encoding="utf-8").strip()
    if not expected or not expected.startswith(f"What’s new in iNotes {version} (build {build})\n"):
        raise ValueError("The short summary must name this version and build.")
    if not expected.split("\n", 1)[1].strip() or "]]>" in expected:
        raise ValueError("Missing or invalid change summary.")
    item = ET.parse(feed).find("./channel/item")
    if item is None or item.findtext(SPARKLE + "version") != build or item.findtext(SPARKLE + "shortVersionString") != version:
        raise ValueError("The update summary does not match the installer version and build.")
    descriptions = item.findall("description")
    if len(descriptions) != 1 or item.find(SPARKLE + "releaseNotesLink") is not None:
        raise ValueError("Expected one embedded update summary with no external override.")
    description = descriptions[0]
    if (description.get(SPARKLE + "format") != "plain-text" or len(description) != 0
            or (description.text or "").strip() != expected):
        raise ValueError("The embedded summary does not match the release text.")
    if item.findtext(SPARKLE + "fullReleaseNotesLink") != f"https://github.com/icode100/iNotes/releases/tag/v{version}":
        raise ValueError("Unexpected full release notes link.")


if __name__ == "__main__":
    if len(sys.argv) != 5:
        raise SystemExit("Usage: verify-update-notes.py appcast.xml notes.txt version build")
    try:
        verify(Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3], sys.argv[4])
    except (OSError, ValueError, ET.ParseError) as error:
        raise SystemExit(str(error)) from error
    print(f"Verified embedded update summary and full notes for {sys.argv[3]} build {sys.argv[4]}.")
