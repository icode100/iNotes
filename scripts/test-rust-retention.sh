#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CRATE="$ROOT/rust/inotes-retention"
SCRATCH="$(mktemp -d /private/tmp/inotes-rust-tests.XXXXXX)"
trap 'rm -rf "$SCRATCH"' EXIT

case "$(uname -m)" in
  arm64) RUST_TARGET=aarch64-apple-darwin; SWIFT_TARGET=arm64-apple-macosx14.0 ;;
  x86_64) RUST_TARGET=x86_64-apple-darwin; SWIFT_TARGET=x86_64-apple-macosx14.0 ;;
  *) echo "Unsupported Mac architecture." >&2; exit 2 ;;
esac

cargo test --manifest-path "$CRATE/Cargo.toml" --target-dir "$SCRATCH/cargo" --locked --offline
MACOSX_DEPLOYMENT_TARGET=14.0 cargo build --manifest-path "$CRATE/Cargo.toml" --target-dir "$SCRATCH/cargo" \
  --locked --offline --release --target "$RUST_TARGET"
swiftc -swift-version 5 -target "$SWIFT_TARGET" -D INOTES_RUST_RETENTION -I "$CRATE/include" \
  -module-cache-path "$SCRATCH/module-cache" "$ROOT"/Sources/NotesCore/*.swift "$CRATE/tests/VersionStoreLinkCheck.swift" \
  "$SCRATCH/cargo/$RUST_TARGET/release/libinotes_retention.a" -o "$SCRATCH/version-store-check"
mkdir "$SCRATCH/fixture"
"$SCRATCH/version-store-check" "$SCRATCH/fixture"
