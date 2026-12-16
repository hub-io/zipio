# ZIPio

**Vydavateľ:** Hubio s.r.o. · **Licencia:** MIT (pozri [`LICENSE`](LICENSE)).

English version: [`README.md`](README.md).

Pravý klik na súbory alebo priečinky → **ZIP s heslom** (slovensky) alebo **ZIP with password** (anglicky) → zadáte heslo → vznikne jeden `.zip` archív. Názov aplikácie je **ZIPio**.
Šifrovanie je staršie **ZipCrypto**, ktoré vie otvoriť Prieskumník vo Windows 11 (*Extrahovať všetko*) aj Finder na macOS.

| Platforma | Kde sa akcia zobrazí | Zdroje |
|---|---|---|
| macOS 12+ (Intel aj Apple Silicon) | Dvojklik na `.pkg` inštalátor | [`macos/`](macos) |
| Windows 11 x64 | Dvojklik na `Instalovat.exe` | [`windows/`](windows) |

Pravidlá výsledného archívu sú na oboch platformách rovnaké:

- jedna položka → `<názov bez prípony>.zip`, viac položiek → `Archív.zip`,
- archív vznikne vedľa prvej vybranej položky, existujúci súbor sa nikdy neprepíše (`názov 2.zip`, …),
- heslo musí byť ASCII (bez diakritiky a emoji), pretože ZIP nedefinuje kódovanie hesla,
- symbolické odkazy a názvy, ktoré Windows nepodporuje, sa odmietnu; `.DS_Store` sa preskočí,
- originály zostanú nezmenené.

> **Bezpečnosť:** ZipCrypto je slabé šifrovanie a názvy súborov v archíve sú viditeľné bez hesla.
> Je to vedomý kompromis kvôli kompatibilite s Windows. Na citlivé údaje použite AES (napr. 7-Zip).

## Vydanie (release)

Release sa vytvorí automaticky pri vytvorení tagu `vX.Y.Z` (alebo `vX.Y.Z-rc1` ako pre-release):

```sh
git tag v1.0.0
git push origin v1.0.0
```

Workflow [`release.yml`](.github/workflows/release.yml) spustí testy, zostaví oba balíky a nahrá ich do GitHub Release spolu so `SHA256SUMS.txt`:

- `ZIPio.pkg` – dvojklikový inštalátor pre macOS, plus `NAVOD-Mac.md`
- `ZIPio-Windows-11-vX.Y.Z.zip` – `Instalovat.exe`, `NAVOD.md`

Priebežné kontroly (testy, build) beží pri každom pushi a pull requeste ([`ci.yml`](.github/workflows/ci.yml)).

## Lokálny build a testy

```sh
# macOS (stačia Xcode command line tools)
macos/tests/run.sh                 # testy archivovania (overuje unzip)
macos/build.sh 1.0.0 build         # build/ZIPio.app + .workflow
macos/build-pkg.sh 1.0.0 build     # dvojklikový .pkg inštalátor

# Windows / ľubovoľný OS s Go 1.22+
cd windows
go test ./...                      # ZipCrypto + archivátor (overenie cez unzip/7-Zip)
GOOS=windows GOARCH=amd64 go build -ldflags "-s -w -H=windowsgui -X main.version=1.0.0" -o Instalovat.exe .
```

Na iných systémoch ako Windows sa `windows/` zostaví ako malý CLI nástroj: `zipsheslom -p HESLO súbor…`.

## Štruktúra

```
macos/
  src/main.m          UI (Cocoa), zber súborov, kontrola názvov
  src/zipwriter.c     ZIP writer + ZipCrypto (zlib)
  workflow/           Finder Quick Action (Automator, spúšťa aplikáciu s --zip)
  build-pkg.sh        zostavenie dvojklikového macOS .pkg inštalátora
  build.sh, tests/
windows/
  main_windows.go     vstup, inštalácia do priečinka SendTo
  ui_windows.go       okno na zadanie hesla (čisté Win32 cez syscall)
  internal/zipcrypto  šifra PKWARE
  internal/archiver   zber súborov + zápis ZIP (prenosné, testovateľné všade)
  winres/             manifest (DPI, vizuálne štýly), ikona, verzia
```

## Poznámky

- Windows 11 nemá pre klasické aplikácie spôsob, ako pridať položku do **hlavnej** (novej) kontextovej ponuky bez podpísaného MSIX balíka. Preto sa používa *Odoslať kam*, ktoré dostane všetky vybrané položky naraz.
- Binárky nie sú podpísané komerčným certifikátom ani notarizované, takže Windows SmartScreen / macOS Gatekeeper môžu zobraziť upozornenie (postup je v `NAVOD.md` každého balíka).
- Inštalácia Windows je určená pre aktuálny účet a nevyžaduje práva správcu. macOS `.pkg` inštaluje aplikáciu do `/Applications` a môže vyžiadať heslo správcu.
