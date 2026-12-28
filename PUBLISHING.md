# Publishing HyperTray

GitHub Actions builds and signs releases on a macOS runner. The runner sends the app to Apple for notarization, attaches the ticket, signs the update archive with Sparkle, and uploads the release files to GitHub.

## Release a version

1. Update `VERSION` and add matching notes in `release-notes/<version>.md`.
2. Merge the changes into `main` and make sure the Build workflow passes.
3. In GitHub, open **Actions → Release HyperTray → Run workflow** and select `main`. Enable **Publish immediately** to publish in the same run. Leave it off to create a draft for review.
4. Check the release includes the signed and notarized DMG, the Sparkle ZIP, release notes, and `appcast.xml`. For a public release, download the DMG on a fresh macOS account and check that the app opens and **Check for Updates…** can reach the feed.

The repository needs to be public for the feed at `https://github.com/HyperTray/hypertray/releases/latest/download/appcast.xml` to work for users. A private repository can still create a draft. Before making the repository public, review the MIT license and third-party notices and scan the full Git history with `gitleaks git . --redact=100`.

With GitHub CLI, start a draft with `gh workflow run release.yml --ref main`. Add `-f publish=true` to publish a new release. If a draft for that version already exists, publish it from its release page.

## GitHub Actions secrets

| Secret | Value |
| --- | --- |
| `DEVELOPER_ID_P12` | Base64 encoded PKCS#12 containing the Apple Developer ID Application certificate and its private key |
| `DEVELOPER_ID_P12_PASSWORD` | Password for the PKCS#12 file |
| `APPLE_NOTARY_ID` | Apple Account email for notarization |
| `APPLE_NOTARY_PASSWORD` | App-specific password for that Apple Account |
| `SPARKLE_ED25519_KEY` | Private Sparkle key matching `SUPublicEDKey` in the app's Info.plist |

The runner imports the signing identity into a temporary Keychain and uses the workflow's built-in GitHub token to create the release. Set secret values through GitHub Actions settings or `gh secret set`. When renewing the Apple certificate, update both PKCS#12 secrets. Keep using the same Sparkle key for updates.

For a local release build, install `uv` for DMG packaging, then set `HYPERTRAY_SIGN_IDENTITY` and `HYPERTRAY_NOTARY_PROFILE` to a Developer ID signing identity and a notarytool profile on that Mac. Run `scripts/publish-release.sh VERSION release-notes/VERSION.md` with the actual version in both arguments.
