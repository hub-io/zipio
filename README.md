# ZIPio

**Publisher:** Hubio s.r.o. · **License:** MIT (see [`LICENSE`](LICENSE)).

Slovenská verzia: [`README.sk.md`](README.sk.md).

Right-click files or folders → **ZIP with password** (English) or **ZIP s heslom** (Slovak) → enter a password → get one `.zip` archive. App name: **ZIPio**. It uses legacy **ZipCrypto**, compatible with Windows 11 File Explorer (*Extract all*) and macOS Finder.

| Platform | Install | Source |
|---|---|---|
| macOS 12+ (Intel and Apple Silicon) | Double-click the `.pkg` installer | [`macos/`](macos) |
| Windows 11 x64 | Double-click `Instalovat.exe` | [`windows/`](windows) |

Archive behavior is consistent across platforms:

- One item → `<name without extension>.zip`; multiple items → `Archív.zip`.
- Archive is created next to first selected item. Existing files are never overwritten; a number is added.
- Password must use ASCII characters (no accents or emoji), because ZIP does not define password encoding.
- Symbolic links and names unsupported by Windows are rejected; `.DS_Store` is skipped.
- Original files remain unchanged.

> **Security:** ZipCrypto is weak, and archive file names remain visible without the password. This compatibility choice supports Windows File Explorer. Use AES (for example, 7-Zip) for sensitive data.

## Release

Create and push a `vX.Y.Z` tag (or `vX.Y.Z-rc1` for a pre-release):

```sh
git tag v1.0.0
git push origin v1.0.0
```

The [`release.yml`](.github/workflows/release.yml) workflow runs checks, builds both packages, and publishes them with `SHA256SUMS.txt`:

- `ZIPio.pkg` — double-click macOS installer; English and Slovak macOS guides included alongside it.
- `ZIPio-Windows-11-vX.Y.Z.zip` — contains `Instalovat.exe` and `NAVOD.md`.

CI checks run on each push and pull request ([`ci.yml`](.github/workflows/ci.yml)).

## Local build

```sh
# macOS; requires Xcode Command Line Tools
macos/tests/run.sh
macos/build.sh 1.0.0 build
macos/build-pkg.sh 1.0.0 build

# Windows build from any OS with Go 1.22+
cd windows
go test ./...
GOOS=windows GOARCH=amd64 go build -ldflags "-s -w -H=windowsgui -X main.version=1.0.0" -o Instalovat.exe .
```

On non-Windows systems, `windows/` builds a CLI utility: `zipsheslom -p PASSWORD file…`.

## Notes

- Windows 11 does not offer classic apps a way to add items to the main modern context menu without a signed MSIX package. The app uses **Send to**, which supports multiple selected items.
- Windows and macOS binaries are not signed with commercial certificates or notarized. SmartScreen or Gatekeeper may show warnings or block launch. See platform instructions.
- Windows installer works for current user without administrator rights. macOS package installs to `/Applications` and may request administrator credentials.
