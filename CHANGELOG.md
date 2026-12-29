# SugarCube – Änderungsprotokoll der geänderten Fassung

Diese Fassung beruht auf **SugarCube 6.01** von Charles Parker,
veröffentlicht unter der GNU General Public License v3.0.
Änderungen ab 6.10: Copyright (C) 2026 Capricorn. Die geänderte Fassung steht
ebenfalls unter der GPL v3.0 (vollständiger Text in `README.md`) und wird ohne jede
Gewährleistung weitergegeben.

Geänderte Dateien: `Plugin.pm`, `Breakout.pm`, `PlayerSettings.pm`, `Settings.pm`,
`strings.txt`, `HTML/EN/plugins/SugarCube/settings/player.html`, `settings.html`,
`liveview.html`, `history.html`, `quickplay.html`, `sugarcube.css`, `ProtocolHandler.pm`, `install.xml`.
Neu: `CHANGELOG.md`, `LIESMICH.md`, `Menu.pm`, `HomeExtra.pm`, `sc_common.html`.
Unverändert übernommen: alle übrigen Dateien, einschließlich `README.md` mit dem Lizenztext.

---

## 9.0 – Alpha 3 (8.99.11), Dezember 2026

- **Steuerung in der Live View:** Vier Startknöpfe, ein Klick genügt:
  - **Ähnlich wie jetzt:** Titel, die klingen wie der laufende
  - **Brücke zwischen A und B:** wechselt zwischen zwei Klangwelten hin und her
  - **Schwung und Ruhe:** lebhafte und ruhige Titel im Wechsel
  - **Freie Wahl:** aus der ganzen Bibliothek, ohne MusicIP
- **Schwung und Ruhe ohne Tags:** Ein lebhafter und ein ruhiger Titel als Beispiel genügen, wählbar in der
  Live View, im Kontextmenü eines Titels und im SugarCube-Menü. Fast und Slow im Genre sind nicht mehr nötig,
  gelten aber weiter, solange keine Beispiele gewählt sind.
- Die Live View lädt nur noch neu, wenn sich etwas geändert hat, und bleibt dabei an ihrer Stelle.
- Die Quelle des laufenden und des nächsten Titels steht auch nach einem Neustart von LMS da.
- Unter den Knöpfen stehen nur die zwei Titel, die zur gewählten Startart gehören: A und B oder Schwung und Ruhe.
- Die vier Knöpfe der Live View sind immer blau, gleich welche Farbe Material gerade verwendet.
- Darunter lassen sich die Anker A und B, die Titel am Stück, die Mindeststerne und das Profil direkt
  einstellen. Die Seite lädt nicht neu, solange eine Liste aufgeklappt ist.
- Dieselben vier Startarten stehen im SugarCube-Menü (Material, Apps) unter „Mix starten“.
- Neuer Befehl für Skripte: `<player> sugarcube start similar|anchors|moods|free`.

## 9.0 – Alpha 2.3 (8.99.6), Dezember 2026

- **„Mehr“ in Material:** Der Knopf öffnet jetzt das Album in der Material-Ansicht. Bisher führte er auf
  die alte Web-Ansicht, in der die Bewertungssterne von Ratings Light nur als Kästchen erschienen.

## 9.0 – Alpha 2.2 (8.99.5), Dezember 2026

- **Neues Logo:** ein Würfel statt des Atoms. In Material passt es sich der Farbe des Designs an.
- **Material, „Meine Musik“:** Der SugarCube-Eintrag zeigt jetzt das Logo statt einer Note.

## 9.0 – Alpha 2.1 (8.99.4), Dezember 2026

- **Live View, „Weitere Vorschläge“:** Eine geänderte Bewertung sprang dort nach dem nächsten Neuladen
  auf den alten Wert zurück. Gespeichert war sie richtig, die Liste zeigte nur den Stand vom Zeitpunkt
  der MusicIP-Antwort. Bewertung und Abspieldaten kommen jetzt immer frisch aus der LMS-Datenbank,
  auch wenn SugarCube aus der Liste einen Ersatztitel wählt.

## 9.0 – Alpha 2 (8.99.3), Dezember 2026

**Neu**

- **Menü unter „Eigene Musik“** (Material, Apps, Weboberfläche): nächster Titel, ersetzen, Mix ab
  dem laufenden Titel, Auto Mix, Verlauf als abspielbare Liste, Profile, Anker, Ein/Aus, Live View.
  In Material lässt sich der Verlauf außerdem als Zeile auf der Startseite einblenden.
- **Kontextmenü eines Titels:** „Nächsten Titel ersetzen“ steht nur noch beim laufenden und beim
  nächsten Titel, bei späteren heißt es „Diesen Titel ersetzen“, und der Ersatz kommt an dieselbe
  Stelle. Alles andere liegt im Untermenü „SugarCube“: Mix ab diesem Titel, als Anker A oder B
  setzen und wieder entfernen, Album spielen, Modus, Ein/Aus, auf anderem Player spielen.
- **Live View** liest die Warteschlange selbst und stimmt damit sofort. Neu sind der Knopf
  „Den nicht“ (ersetzt den nächsten Titel), Sterne in halben Schritten und das **Bewerten per
  Klick**. Gespeichert wird über Ratings Light; ohne Ratings Light werden die Sterne nur angezeigt.
- **Quelle je Titel** in Live View und Verlauf: MusicIP, FreeStyle, gesammelte Brücke oder Rückfall.
- **Abgelehnte Titel** schlägt SugarCube 12 Stunden lang nicht wieder vor. Sie zählen nicht für
  den Stimmungs-Rhythmus und verschwinden aus dem Verlauf.
- **Don't Stop The Music** hält sich heraus, solange SugarCube für den Player zuständig ist.
- **Auto Mix** meldet auf seiner Seite, für welchen Player der Mix gestartet wurde.
- **Alle Texte auf Deutsch und Englisch.** Die Hilfen zu Rating-Gewicht und unbewerteten Titeln
  haben Beispiele.

- Antwortet auf dem MusicIP-Port ein MusicIP-kompatibler Dienst mit `/health`, erhält er zusätzlich
  den Titel, auf den der neue folgt (`&prev=`), wenn der Mix von einem anderen ausgeht. MusicIP
  selbst bekommt den Zusatz nicht.

**Entfallen**

- **TrackStat als Rating-Quelle.** Ratings, Playcounts und Abspieldaten kommen nur noch aus der
  LMS-Datenbank, in die auch Ratings Light schreibt. Wer seine Ratings nur in TrackStat hat,
  muss sie vor dem Update nach LMS übertragen.

**Behoben**

- **Umlaute und andere Sonderzeichen im Dateipfad:** SugarCube fand solche Titel in der
  Bibliothek nicht wieder und ließ sie aus der MusicIP-Liste fallen. Ebenso griffen die
  Sperrlisten bei Interpreten mit Umlauten nicht.
- Mehrere Startsignale für denselben Titel lösen nur noch eine MusicIP-Anfrage aus. Antworten,
  die zu spät kommen, werden verworfen.
- Antwortet MusicIP nicht, spielt SugarCube sofort einen bewerteten Zufallstitel, statt weitere
  Startpunkte zu probieren. Auto Mix und Wecker starten jetzt auch dann.
- Der Seed wird mit `&song=` übergeben statt mit `&song%3d`.
- Auf Samplern gilt die Interpreten-Sperre für den Interpreten des Titels, nicht für „Various Artists“.
- „Für alle Player übernehmen“ überträgt auch Mix-Modus und FreeStyle-Einstellungen.
- „Als Nächstes“ im Player-Menü hatte keine Wirkung mehr.
- Der Wecker wartet wie vorgesehen eine Sekunde, statt einen Fehler ins Log zu schreiben.

## 9.0 – Alpha 1 (8.99.1), Dezember 2026

Großes Aufräumen. Smart Pick ist jetzt die einzige Auswahl, und alles, was Smart Pick
ersetzt oder was mit Musikauswahl nichts zu tun hat, ist entfernt – samt Code.

- **Smart Pick immer an.** Der Schalter entfällt. Das alte Verhalten („nimm den ähnlichsten
  Titel“) entspricht Ähnlichkeits-Fokus 0, Rating-Gewicht 0, Mindest-Sterne 0.
- **Entfernt:** Wobble; der TrackStat-Block (Sortierung nach zuletzt gespielt, Playcount,
  Rating und die drei Sperren); Vintage Mode; „Remember Played Tracks“ und „Forget when
  Playlist Cleared“; Lautstärke nachts absenken, automatischer Sleep, Fade beim
  Titelwechsel; MusicIP-Recipe und Mix-Typ „Artist“; Google Traffic; Duplication Tweak;
  „Enable TrackStat“ (TrackStat wird genutzt, wenn die Rating-Quelle „Automatisch“ ist und
  TrackStat installiert ist); Live-View-Breite und Menü-Gewichte.
- **Beim ersten Start** übernimmt SugarCube alte Einstellungen: Wer Smart Pick aus hatte,
  bekommt Fokus und Mindest-Sterne passend zu Wobble und TrackStat-Sperren. Die bisherigen
  drei Felder für dauerhaft gesperrte Interpreten und Genres wandern in die neuen Listen.
- **Neu: Entdeckungsreise** (0–4). Selten gespielte Titel bekommen mehr Gewicht.
- **Neu: Dauerhaft gesperrte Interpreten und Genres** als Listen beliebiger Länge,
  ein Eintrag pro Zeile.
- **Wiederholungen** als eigener Abschnitt: Tage, Interpret, Album, Various Artists.
- **Immer an statt Schalter:** Shuffle wird beim Mixen ausgeschaltet, „Andere Titel des
  Albums spielen“ wird gesetzt, und SugarCube legt immer genau einen Titel nach.
- **FreeStyle** folgt den Regeln von Smart Pick (Sterne, Wiederholungssperre, Sperren) und
  wählt aus 200 statt 10 Zufallstiteln.
- Einstellungsseiten neu gegliedert; selten Gebrauchtes unter „Weitere Optionen“.
- SugarCube-Steuerung 2.0 passt dazu (ohne Smart-Pick-Schalter, mit Entdeckungsreise).
- Live View: Das Bild am Knopf „Add Track“ wird wieder angezeigt.
- Live View: „More“ öffnet in Material und den Apps kein zusätzliches Browserfenster mehr
  (im Classic-Skin weiter im Bibliotheksbereich). Gemeldet von frankd.

## 8.0.3 – Dezember 2026

- **Umlaute und andere Sonderzeichen im Dateipfad:** SugarCube fand solche Titel in der
  LMS-Bibliothek nicht wieder. Vorschläge von MusicIP mit Umlauten im Pfad fielen deshalb
  weg, und beim laufenden Titel fehlten Interpret und Album für die Wiederholungssperren. Der
  Fehler steckte schon in 6.01.
- **Live View und Verlauf** zeigen Umlaute in Titel, Album und Interpret richtig an.
- Dauerhaft gesperrte Interpreten mit Umlauten im Namen bleiben auch bei Zufallstiteln gesperrt.
- Der Wecker wartet wie vorgesehen eine Sekunde, statt einen Fehler ins Log zu schreiben.

## 8.0.1 – Dezember 2026

- **Live View:** Die Knöpfe Play Album, Add Album und Add Track funktionierten in keinem
  Skin. Die Seite übergab die Player-ID URL-kodiert (`aa%3Abb…`) an den JSON-RPC-Aufruf,
  und LMS fand den Player nicht. Die ID wird jetzt vor dem Aufruf dekodiert. Gemeldet von
  frankd im Forum.

## 8.0 – Dezember 2026

- **Versionssprung:** 8.0 setzt die Linie 6.10–6.20 fort. Die Nummern 7.x gehören zur
  Fassung von AF (https://github.com/AF-1/lms-sugarcube, inzwischen archiviert), die
  unabhängig ebenfalls auf 6.01 aufbaut. 8.0 liegt über allen bisherigen Nummern, damit LMS
  sie als Update anbietet.
- **Aus AFs Fassung übernommen** (mit Dank an AF und die Mitwirkenden dort):
  - Knöpfe in Live View und Verlauf („Play Album“, „Add Track“ usw.) laufen über die
    JSON-RPC-Schnittstelle von LMS statt über SqueezeJS. Damit funktionieren sie auch
    außerhalb des Standard-Skins, etwa mit Material Skin.
  - Das Google-Traffic-Modul wird nur geladen, wenn es eingeschaltet ist.
  - Kleine Fehler behoben, die Warnungen im Log erzeugten (Dateityp-Vorgabe, leere Werte
    bei Playcount, Rating und Zuletzt gespielt).
- Die Ähnlichkeitsrangfolge von MusicIP blieb in dieser Linie schon seit 6.1x erhalten;
  AFs Fassung hat denselben Fehler im Juli 2026 unabhängig behoben.
- **MusicIP Vintage Mode** steht jetzt direkt unter dem Mix-Modus und erklärt, dass er
  Smart Pick, Sterngrenzen, Rhythmus und Anker umgeht. Sind Vintage Mode und Smart Pick
  zugleich an, erscheint ein Warnhinweis.
- **Wobble und der TrackStat-Block** sind als „ohne Wirkung bei Smart Pick“ gekennzeichnet.
- **Name:** Das Plugin heißt in LMS jetzt „SugarCube“ statt „Spicefly SugarCube“.
- Texte des „Spicefly Noise Mode“ entfernt. Die Option war in 6.01 schon nicht mehr auf
  den Einstellungsseiten und hätte ohnehin nichts bewirkt: Der Teil, der den Modus
  einschaltet, fehlt im Code von 6.01.
- Seiten in Rahmen (Live View, Verlauf, Quickplay) aktualisieren den Status-Rahmen des
  Standard-Skins nur noch, wenn es ihn gibt, und brechen in anderen Skins nicht mehr ab.

## 6.20 – Dezember 2026

- **Neues Zuhause:** SugarCube liegt jetzt auf GitHub, https://github.com/Capricorn-lms/sugarcube.
  Projektseite: https://capricorn-lms.github.io/sugarcube/
- **Neue Repository-Adresse:** https://capricorn-lms.github.io/sugarcube/repository.xml
  Die bisherige Adresse entfällt; wer sie eingetragen hat, ersetzt sie in
  *Einstellungen → Plugins* durch die neue.
- Fußzeile, Plugin-Beschreibung und Startzeile im Log verweisen auf die neue Projektseite.
  Sonst keine Änderungen gegenüber 6.19.

## 6.19 – Dezember 2026

- **Versionsnummer** in der Fußzeile der Einstellungsseiten und beim Start im Server-Log
  („SugarCube 6.19 started“). Die Nummer kommt aus `install.xml`.
- **Links auf spicefly.com entfernt**, die Website gibt es nicht mehr. Verweise führen jetzt
  auf die Projektseite. Die Copyright-Hinweise von Charles Parker in `Plugin.pm` und
  `README.md` bleiben unverändert, wie es die GPL verlangt.
- Der Satz „for your own personal, non-commercial use“ in der Fußzeile ist entfallen; er
  widersprach der GPL v3, unter der SugarCube steht.

## 6.18 – Dezember 2026

- **Sterne wie in TrackStat:** Sterne = abgerundet (Rating + 10) / 20, also 0–9 unbewertet,
  10–29 = 1, 30–49 = 2, 50–69 = 3, 70–89 = 4, 90–100 = 5. Ein halber Stern zählt nach oben.
  Für die üblichen Werte (10, 20 … 100) ändert sich nichts. Krumme Werte aus automatischer
  Bewertung (z. B. 65 oder 72) ergaben bisher teils einen Stern mehr als in TrackStat.
  Werte von 11 bis 19 galten bisher als unbewertet, jetzt als 1 Stern.
- **Rating 10 = Duplikat** ist jetzt eine Plugin-Einstellung, ab Werk **aus**. Ausgeschaltet
  ist Rating 10 eine gewöhnliche 1-Stern-Bewertung. Wer die Regel nutzt, schaltet sie nach
  dem Update einmal ein.

## 6.17 – Dezember 2026

Übernimmt die Rating-Quelle aus der Linie für Ratings Light (6.50) in die fortlaufende
Zählung.

- **Rating-Quelle** in den Plugin-Einstellungen (aus 6.50): *Automatisch* (TrackStat, falls
  vorhanden, sonst LMS, wie bisher) oder *Nur LMS*. „Nur LMS“ liest die Ratings aus der
  LMS-Datenbank, wie sie etwa Ratings Light schreibt. Alte TrackStat-Daten werden dann
  ignoriert, auch von der Option „Enable TrackStat“. Ab Werk *Automatisch*: Wer TrackStat
  nutzt, merkt keinen Unterschied.
- **Protokollierung:** Die Kategorie `plugin.sugarcube` hat jetzt überall dieselbe
  Voreinstellung (Warnung). Vorher hing es von der Ladereihenfolge ab, ob nach einem
  Neustart „Debug“ oder „Warnung“ galt. Eine gespeicherte Einstellung geht vor.
- Kontakt und Homepage in `install.xml` auf die Projektseite umgestellt (aus 6.50).

## 6.16 – Dezember 2026

- **Einstellungsseite repariert:** Der Block mit Rhythmus, Ankern und Profilen stand
  mitten in der Auswahl „Seed-Schutz“. Dadurch kamen „Rhythmus: Grundlage“, der Seed-Schutz
  und einige Anker-Schalter beim Speichern nicht an.
- **Diagnose im Log:** Jede Rhythmus-Zeile nennt den Player. Ist der Rhythmus aus, steht
  der Grund im Log (Stufe „Info“).

## 6.15 – Dezember 2026

- **Doppelte Rating-Zeilen:** Hat TrackStat oder LMS für einen Titel mehrere Zeilen, zählte
  der Titel mehrfach als Kandidat. Jetzt eine Zeile je Titel, mit dem jeweils höchsten Wert.

## 6.14 – Dezember 2026

- **Anker-Modus:** Ein Faden kehrt nicht mehr genau zum Anker zurück, sondern zu einem
  zufälligen Titel unter dessen 75 nächsten Nachbarn. So nutzt sich die Nachbarschaft des
  Ankers über mehrere Abende nicht ab.

## 6.13 – Dezember 2026

- **Zwei-Anker-Modus:** Stimmungs-Rhythmus ohne Slow/Fast-Tags. Zwei Anker-Titel geben
  den Charakter der beiden Fäden vor; MusicIP sucht in ihrer Nähe.
- **Schutz gegen Drift:** Rückkehr zum Anker alle x Titel; Titel, die dem anderen Anker
  näher liegen, werden ausgelassen; optional zusätzlich Prüfung der Slow/Fast-Tags.
- **Messung:** zählt passende, falsche, ungetaggte und ausgeschlossene Titel.
- Anker setzen über das Player-Menü, die Desktop-App oder den Befehl `sugarcube anchor`.

## 6.12 – Dezember 2026

- **Stimmungs-Rhythmus:** m Titel Fast, dann n Titel Slow, im Wechsel, wahlweise mit
  einer Schwankung von ±1 Titel. Jede Stimmung führt ihren eigenen Faden.
- **Brücken:** Beim Wechsel der Stimmung fragt SugarCube MusicIP einmal ohne
  Stimmungsfilter. Ein Titel der anderen Stimmung wird als Übergang gespielt und gesammelt.
- **Teilmengen:** Teilmenge „80er“ nutzt die MusicIP-Filter „80er Fast“ und „80er Slow“.
- **Profile:** Einstellungen als Profil speichern und anwenden, auch am Player.
- **Höchst-Sterne** zusätzlich zu den Mindest-Sternen.
- **Duplikate:** Rating 10 wird nie eingereiht. Andere Werte unter 20 gelten als unbewertet.
- Neue Befehle für die Desktop-App „SugarCube-Steuerung“ (eigenes Paket).

## 6.11 – Dezember 2026

- Titel, die schon in der Playlist stehen, werden nicht erneut gewählt. Ihre Künstler und
  Alben gelten als kürzlich gespielt.

## 6.10 – Dezember 2026

- **Smart Pick:** gewichtete Auswahl aus den MusicIP-Kandidaten nach Ähnlichkeit und Rating.
- **Mindest-Sterne** als harte Grenze, auch beim Ersatzweg.
- **Keine Wiederholung** innerhalb von N Tagen (Standard 14).
- **Ersatzweg mit Rating:** gleiches Genre und gleiche Stimmung zuerst, statt reinem Zufall.
- **Seed-Schutz:** Liegt der laufende Titel unter den Mindest-Sternen, fragt SugarCube
  mit dem letzten Titel, der die Grenze erfüllt hat.
- **Rating-Quelle:** TrackStat, falls vorhanden, sonst LMS. Sterne = aufgerundet Rating / 20.
- **Fehlerbehebungen aus 6.01:** MusicIP-Reihenfolge ging verloren; Sperrlisten mehrerer
  Player löschten sich gegenseitig; fehlende Klammern in den Sperrabfragen; Genre-Sperre
  prüfte nur das ganze Genrefeld; mit TrackStat fielen Titel ohne Eintrag heraus; leere
  MusicIP-Antwort erzeugte ungültiges SQL; Reste abgebrochener Läufe blieben in der
  Kandidatenliste.
