#!/bin/zsh
set -eu
cd "${0:A:h}"
app="ZIPio.app"
action="ZIPio.workflow"
target="$HOME/Applications/$app"
service="$HOME/Library/Services/$action"
if [[ -e "$target" || -e "$service" ]]; then
  echo "Aplikácia alebo akcia už existuje. Nič som neprepísal. Pozrite NAVOD.md."
  exit 1
fi
/usr/bin/codesign --verify --strict "$app"
/usr/bin/plutil -lint "$action/Contents/Info.plist" "$action/Contents/document.wflow"
/bin/mkdir -p "$HOME/Applications" "$HOME/Library/Services"
/usr/bin/ditto "$app" "$target"
/usr/bin/ditto "$action" "$service"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$target" || true
/System/Library/CoreServices/pbs -update || true
echo "Hotovo. Vo Finderi vyberte položky a kliknite pravým tlačidlom → Rýchle akcie alebo Služby → ZIP s heslom. Okno môžete zavrieť."
