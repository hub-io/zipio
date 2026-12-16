# ZIPio pre Mac

English version: [`README.md`](README.md).

Pre počítače Mac s procesorom Intel alebo Apple Silicon a macOS 12 alebo novším. Inštalácia platí len pre váš účet.

## Inštalácia

1. Dvakrát kliknite na **ZIPio.pkg**.
2. Prejdite kroky inštalátora macOS a zadajte heslo správcu, ak si ho systém vyžiada.
3. Otvorte **Applications → ZIPio**. Akcia Finderu sa zobrazí po odhlásení a opätovnom prihlásení.

Aplikácia ani inštalátor nemajú Apple Developer ID podpis a notarizáciu. Gatekeeper môže zobraziť upozornenie alebo inštaláciu zablokovať. Pre hladkú distribúciu mimo App Store treba balík podpísať Developer ID Installer certifikátom a notarizovať.

### Ručná inštalácia bez skriptu

Ak nechcete použiť inštalátor, vo Finderi cez **Shift + Command + G** skopírujte aplikáciu do `/Applications/` a Finder akciu do `~/Library/Services/`. Vytvorte priečinok, ak chýba.

## Použitie

1. Vo Finderi vyberte jeden alebo viac súborov či priečinkov.
2. Kliknite pravým tlačidlom a vyberte **Rýchle akcie → ZIP s heslom** alebo **Služby → ZIP s heslom**.
3. Zadajte dvakrát rovnaké heslo bez diakritiky a kliknite na **Vytvoriť ZIP**.
4. Finder označí nový ZIP. Pre viac položiek vznikne jeden spoločný archív. Pri zhodnom názve pribudne číslo. Pôvodné súbory zostanú na mieste.

Aplikáciu môžete otvoriť aj samostatne a vybrať položky v okne. Symbolické odkazy a názvy nepodporované Windowsom môžu vytvorenie zastaviť. Pred balením zatvorte dokumenty vo Worde, aby sa nepribalili aj dočasné súbory.

## Odinštalovanie

Vo Finderi cez **Shift + Command + G** vyhľadajte a presuňte do Koša iba tieto dve položky. Rovnaký postup použite pred novou inštaláciou.

- `/Applications/ZIPio.app`
- `~/Library/Services/ZIPio.workflow`

## Otvorenie archívu a ochrana údajov

Vo Windows 11 kliknite pravým tlačidlom na vytvorený ZIP, vyberte **Extrahovať všetko**, zvoľte nový priečinok a po výzve zadajte heslo. Na Macu otvorte ZIP dvojklikom. Ak Prieskumník šifrovaný ZIP nepodporuje, použite 7-Zip.

**Názvy súborov sú viditeľné aj bez hesla.** Heslo sa vyžaduje pri čítaní obsahu. Prieskumník si ho môže dočasne zapamätať. Rozbalené kópie už nemajú ochranu ZIP.

Pre kompatibilitu s Prieskumníkom používa aplikácia staršie šifrovanie ZipCrypto. Poskytuje slabú ochranu a nehodí sa na citlivé osobné údaje. Heslo pošlite iným kanálom ako archív. Pred prvým použitím si vytvorenie a rozbalenie vyskúšajte na obyčajnom textovom súbore.
