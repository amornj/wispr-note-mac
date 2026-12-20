# Signing, updates, and DMG releases

## Preserve privacy approvals across updates

macOS tracks the app's certificate-based designated requirement. Ad hoc signatures are tied to the exact compiled code and change on every code update. Normal builds now use an Apple-issued signing identity and retain its generated requirement; the scripts do not replace it with a permissive custom requirement or alter the privacy database.

```bash
bash scripts/build.sh
```

The first build selects one available Developer ID Application or Apple Development identity and stores public signing metadata in ignored `Local.signing.json` and `Local.signing.xcconfig`. No private key is exported. Subsequent builds fail if that identity is unavailable. They verify that both frameworks use the same team and that the app satisfies the preceding build's designated requirement. Xcode reads the generated local signing configuration too.

Switch identities only intentionally:

```bash
bash scripts/build.sh --identity 'Developer ID Application: Your Name (TEAMID)' --distribution
```

Keep the bundle ID `com.amornj.wisper-note`, use the same signer, and update the installed copy at `/Applications/wisper-note.app`. Moving from the previous ad hoc version to certificate signing needs a fresh approval once. Each new Mac needs its own initial permission grant. The scripts cannot migrate an ad hoc permission record into a certificate-based identity.

To check two built versions without changing any permission:

```bash
python3 scripts/verify_update.py /path/to/old/wisper-note.app /path/to/new/wisper-note.app
```

The check uses Apple's `codesign` tool in both directions. See [TN3127](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements/).

## Use a Developer ID from another Mac

On the Mac holding the identity, open Keychain Access → My Certificates. Find **Developer ID Application**, expand it, and confirm its private key is present. Export the identity, including its private key, as a password-protected `.p12`. Transfer it privately and import it using Keychain Access on the build Mac. Enter its password locally. A `.cer` file alone contains no private key and cannot sign an app.

Do not commit a `.p12`, private key, certificate password, Apple app-specific password, or notary API key. Signing archives and local configuration are excluded from Git. Verify that the identity is available with:

```bash
security find-identity -v -p codesigning
```

## Notarized distribution

Requirements: a valid Developer ID Application identity with its private key, and notarization access for its team. Set up an existing-account Keychain profile interactively; do not put passwords in command arguments or source files:

```bash
xcrun notarytool store-credentials wisper-note-notary
bash scripts/build.sh --identity 'Developer ID Application: Your Name (TEAMID)' --distribution
python3 scripts/package.py --notary-profile wisper-note-notary
```

Packaging notarizes and staples the app, creates a compressed read-only DMG containing the app plus an Applications link and installation instructions, signs the DMG, then notarizes and staples it. Both models and all licenses are bundled. A SHA-256 file accompanies the DMG. The script refuses to overwrite an existing release asset.

For a development-signed test build before Developer ID is available:

```bash
bash scripts/build.sh
python3 scripts/package.py --preview
```

This produces an explicitly marked, **unnotarized Preview**. It is not equivalent to a Gatekeeper-approved distribution build; another Mac may block first launch. Never describe a Preview as notarized. Apple Development is suitable for preserving the local build identity, but cannot be used for Apple notarization. See [Apple's notarization requirements](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution).

## Publish to GitHub

Commit and push source code to `amornj/wispr-note-mac`. Publish the DMG and its `.sha256` as GitHub Release assets, keeping binaries and multi-GB models out of Git history. GitHub allows each asset to be under 2 GiB. Mark unnotarized builds as prereleases and state their signing status in the release notes.

For example, using an authenticated GitHub CLI:

```bash
gh release create v1.0.0-preview.1 \
  dist/wisper-note-1.0.0-preview-arm64.dmg \
  dist/wisper-note-1.0.0-preview-arm64.dmg.sha256 \
  --repo amornj/wispr-note-mac --target main --prerelease \
  --title 'wisper-note 1.0.0 Preview 1' --notes-file docs/RELEASE-NOTES-1.0.0-preview.1.md
```

After publishing, check the release's asset names, file sizes, checksum, and linked source commit. Signed update validation checks code identity; it does not replace live permission and microphone tests on each supported macOS version.
