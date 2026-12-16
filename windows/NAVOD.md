# ZIPio pre Windows 11

English overview: [`README.md`](../README.md).

Pre Windows 11 x64. Aplikácia funguje bez 7-Zipu, bez pripojenia na internet a bez práv správcu.

## Inštalácia

1. Kliknite pravým tlačidlom na stiahnutý ZIP a vyberte **Extrahovať všetko**.
2. V rozbalenom priečinku spustite **Instalovat.exe**. Skontrolujte, či balík pochádza od človeka, ktorému dôverujete. Aplikácia nemá komerčný digitálny podpis, takže Windows môže zobraziť upozornenie. Ak ju správca počítača blokuje, obráťte sa na neho.
3. Potvrďte pridanie do ponuky **Odoslať kam**. Program sa skopíruje do priečinka SendTo vášho účtu ako **ZIPio.exe**. Existujúci súbor neprepíše. Rozbalený inštalačný priečinok už potom nepotrebujete.

## Použitie

1. V Prieskumníkovi označte jeden alebo viac súborov či priečinkov. Na výber viacerých použite Ctrl alebo Shift.
2. Pravým tlačidlom otvorte **Zobraziť ďalšie možnosti → Odoslať kam → ZIP s heslom**. V angličtine: **Show more options → Send to → ZIP with password**. Klasickú ponuku otvoríte aj cez **Shift + F10**.
3. Skontrolujte počet položiek, dvakrát zadajte heslo bez diakritiky a kliknite na **Vytvoriť ZIP**.
4. Počkajte na správu o dokončení. Pri veľkých súboroch môže okno na chvíľu zmiznúť. Potvrdením otvoríte umiestnenie výsledku.

ZIP vznikne vedľa prvej vybranej položky. Pri viacerých položkách vznikne jeden súbor **Archív.zip**. Ak názov už existuje, pridá sa číslo. Originály zostanú nezmenené.

Jednotlivé súbory musia byť menšie než 3,98 GiB. Pri veľmi veľkom výbere označte radšej celý priečinok, aby ste neprekročili limit dĺžky príkazového riadka Windows. Vynechajte symbolické odkazy a priečinky bez súborov. Pred balením zatvorte otvorené dokumenty.

## Odinštalovanie alebo aktualizácia

Stlačte **Win + R**, zadajte `shell:sendto` a potvrďte. Odstráňte iba **ZIPio.exe**. Pri aktualizácii potom spustite nový inštalátor.

## Otvorenie archívu a ochrana údajov

Vo Windows 11 kliknite pravým tlačidlom na vytvorený ZIP, vyberte **Extrahovať všetko**, zvoľte nový priečinok a po výzve zadajte heslo. Na Macu otvorte ZIP dvojklikom. Ak Prieskumník šifrovaný ZIP nepodporuje, použite 7-Zip.

**Názvy súborov sú viditeľné aj bez hesla.** Heslo sa vyžaduje pri čítaní obsahu. Prieskumník si ho môže dočasne zapamätať. Rozbalené kópie už nemajú ochranu ZIP.

Pre kompatibilitu s Prieskumníkom používa aplikácia staršie šifrovanie ZipCrypto. Poskytuje slabú ochranu a nehodí sa na citlivé osobné údaje. Heslo pošlite iným kanálom ako archív. Pred prvým použitím si vytvorenie a rozbalenie vyskúšajte na obyčajnom textovom súbore.
