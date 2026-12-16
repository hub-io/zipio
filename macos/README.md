# ZIPio for macOS

For Intel and Apple Silicon Macs running macOS 12 or later.

## Install

1. Double-click **ZIPio.pkg**.
2. Follow macOS Installer steps. Enter administrator password if requested.
3. Open **Applications → ZIPio**. Finder Quick Action appears after next login.

The app and installer do not have an Apple Developer ID signature or notarization. Gatekeeper may show a warning or block installation. Distribution outside the App Store without warnings requires signing with a Developer ID Installer certificate and notarization.

### Manual install

In Finder, press **Shift + Command + G**. Copy the app to `/Applications/` and the Finder workflow to `~/Library/Services/`. Create the folder if needed.

## Use

1. In Finder, select one or more files or folders.
2. Right-click and choose **Quick Actions → ZIP with password** or **Services → ZIP with password**. Slovak macOS displays **ZIP s heslom**.
3. Enter the same password twice. Use ASCII characters without accents or emoji. Click **Create ZIP**.
4. Finder selects the new ZIP. Multiple items go into one archive. A number is added if the name already exists. Originals stay unchanged.

You can also open the app and select items in its window. Symbolic links and names unsupported by Windows may stop archive creation. Close documents before archiving to avoid including temporary files.

## Uninstall

In Finder, press **Shift + Command + G** and move these items to Trash. Do this before reinstalling:

- `/Applications/ZIPio.app`
- `~/Library/Services/ZIPio.workflow`

## Open archives and protect data

In Windows 11, right-click the ZIP, choose **Extract all**, select a destination, and enter the password. On Mac, double-click the ZIP. Use 7-Zip if File Explorer cannot open the encrypted archive.

**File names are visible without the password.** The password is required to read file contents. File Explorer may temporarily remember it. Extracted copies are no longer protected by ZIP encryption.

The app uses legacy ZipCrypto for File Explorer compatibility. It provides weak protection and is unsuitable for sensitive personal data. Send the password through a separate channel. Test archiving and extraction with a plain text file before first use.
