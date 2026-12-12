# Release packaging

From the repository root, run:

```sh
scripts/release.sh
```

The script generates the project, builds Release for `arm64` and `x86_64`, verifies the app signature, and writes a ZIP and SHA-256 checksum to `dist/`. Verify the checksum from that folder with `shasum -a 256 -c Midair-VERSION-Universal-AdHoc.zip.sha256`, replacing `VERSION` with the package version.

The default output is ad-hoc signed for local verification. For a distribution build, configure a Developer ID Application identity and store the notarization credentials in the Keychain using Xcode’s notarization tools. Keep credentials out of Git. Then run:

```sh
DEVELOPER_ID_APPLICATION="Developer ID Application: YOUR NAME (TEAMID)" \
NOTARYTOOL_PROFILE="YOUR_KEYCHAIN_PROFILE" \
scripts/release.sh
```

The script submits the signed package, staples and validates the ticket, and generates a ZIP labeled **Notarized**. Install the exact published ZIP on a clean Mac, verify Gatekeeper assessment, and test first-run permissions. Test on both architectures when hardware is available. Publish source previews as GitHub prereleases. Attach the notarized ZIP and checksum for a binary release.
