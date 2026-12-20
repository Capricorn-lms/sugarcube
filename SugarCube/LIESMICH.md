# SugarCube 9.0 Alpha 1 – Version 8.99.1 (geänderte Fassung von Capricorn)

SugarCube setzt die Wiedergabe in Lyrion Music Server (LMS) automatisch fort, sobald die
Warteschlange zur Neige geht. Die Titel schlägt MusicIP Mixer vor. Diese Fassung ergänzt
das Original von Charles Parker um eine Auswahl, die das Rating ernst nimmt, und um einen
Wechsel zwischen schnellen und langsamen Titeln. Was sich geändert hat, steht in `CHANGELOG.md`.

**Dies ist nicht das Original.** Fragen und Fehlermeldungen zu dieser Fassung bitte an
https://github.com/Capricorn-lms/sugarcube/issues oder im LMS-Forum an Capricorn,
nicht an Charles Parker.

## Voraussetzungen

- Lyrion Music Server (getestet mit 8.5.2 und 9.1.1)
- MusicIP Mixer, eigene Installation (wird nicht mitgeliefert)
- Ein Rating-Plugin: TrackStat oder Ratings Light. Ohne beide gelten alle Titel als unbewertet.

## Installation

In LMS unter *Einstellungen → Plugins* die Repository-Adresse
`https://capricorn-lms.github.io/sugarcube/repository.xml` hinzufügen, SugarCube installieren und LMS neu starten.
Eine vorhandene SugarCube-Installation wird dabei aktualisiert, die Einstellungen bleiben erhalten.

## Wichtig: Smart Pick ist ab Werk eingeschaltet

Wer von 6.01 kommt, merkt das sofort. Die Standardwerte (je Player, unter
*Player-Einstellungen → SugarCube*):

| Einstellung | Standard | Bedeutung |
|---|---|---|
| Smart Pick | an | aus = Auswahl wie im Original |
| Mindest-Sterne | 3 | 0 = aus |
| Höchst-Sterne | 5 | 5 = aus |
| Sterne für unbewertete Titel | 3 | 0 = unbewertete Titel ausschließen |
| Rating 10 = Duplikat (Plugin-Einstellung) | aus | an = Titel mit Rating 10 nie einreihen |
| Keine Wiederholung (Tage) | 14 | 0 = aus |
| Rhythmus Fast / Slow (m / n) | 0 / 0 | beide größer 0 = Rhythmus an |
| Rhythmus: Grundlage | Slow/Fast Tags | oder Two Anchors |

Wer seine Sammlung kaum bewertet hat, sollte die Mindest-Sterne zunächst auf 0 stellen.

## Rating

Sterne werden aus dem Rating (0–100) berechnet wie in der 5-Sterne-Anzeige von TrackStat:
Sterne = abgerundet (Rating + 10) / 20. Ein voller Stern sind 20 Punkte, ein halber Stern
zählt nach oben:

| Rating | 0–9 | 10–29 | 30–49 | 50–69 | 70–89 | 90–100 |
|---|---|---|---|---|---|---|
| Sterne | unbewertet | 1 | 2 | 3 | 4 | 5 |

3½ Sterne in Ratings Light (Rating 70) sind also 4 Sterne in SugarCube.

Woher die Ratings kommen, legt die Plugin-Einstellung **Rating-Quelle** fest:
*Automatisch* nimmt TrackStat, falls vorhanden, sonst die LMS-Datenbank. *Nur LMS* nimmt
immer die LMS-Datenbank. Das ist die richtige Wahl für Ratings Light, besonders wenn
TrackStat früher installiert war und noch alte Daten in der Datenbank liegen.

Damit die MusicIP-Filter die Ratings aus Ratings Light kennen, gibt es das Plugin
**RL2MIP** im selben Repository.

Werte unter 10 gelten als unbewertet; sie stammen meist aus fremden Tags.

**Rating 10 = Duplikat** (Plugin-Einstellung, ab Werk aus): Wer die unterste Stufe
(½ Stern in Ratings Light, 1 von 10 in TrackStat) für Duplikate nutzt, schaltet sie ein.
Dann werden Titel mit genau Rating 10 nie eingereiht, unabhängig von den Sternen-Grenzen.
Ausgeschaltet ist Rating 10 eine gewöhnliche 1-Stern-Bewertung.

## Stimmungs-Rhythmus (optional)

Der Rhythmus braucht eine Einteilung in schnell und langsam:

1. Im Genre-Feld der Titel steht hinter dem Hauptgenre `;Fast` oder `;Slow`,
   zum Beispiel `Pop;Slow`. LMS muss mehrere Genres trennen (Standard bei `;`).
2. In MusicIP gibt es die Filter **„Fast“** und **„Slow“**, etwa „Genre enthält ;slow“.
3. Für Teilmengen wie „80er“ zusätzlich die Filter „80er Fast“ und „80er Slow“ anlegen,
   für Brücken innerhalb der Teilmenge außerdem „80er“.

Danach in den Player-Einstellungen m (Fast) und n (Slow) setzen, zum Beispiel 3 und 2.
Ohne diese Vorbereitung bleibt der Rhythmus einfach aus, Smart Pick funktioniert trotzdem.

## Zwei-Anker-Modus (Rhythmus ohne Tags)

Statt Slow/Fast-Tags geben zwei Titel den Charakter vor: Anker A für die ersten m Titel,
Anker B für die folgenden n. SugarCube mischt jeweils in der Nähe des Ankers.

1. Unter *Player-Einstellungen → SugarCube* „Rhythmus: Grundlage“ auf **Two Anchors** stellen
   und m und n setzen.
2. Anker setzen: im Player-Menü unter SugarCube („Laufenden Titel als Anker A“ bzw. „… B“ übernimmt den laufenden
   Titel), in der Desktop-App „SugarCube-Steuerung“ oder per Befehl
   `sugarcube anchor a current`. Auf der Einstellungsseite werden die Anker nur angezeigt.
3. Die Anker selbst werden selten gespielt, sie sind Bezugspunkte.

Die **Messung** auf der Einstellungsseite zeigt, wie oft die gewählten Titel nach ihren
Slow/Fast-Tags zum Anker passen (nur aussagekräftig, wenn Tags vorhanden sind).

## Fehlersuche

Unter *Einstellungen → Erweitert → Protokollierung* den Eintrag `plugin.sugarcube` auf
„Info“ stellen und die Einstellung für den nächsten Neustart speichern. Dann steht jede
Rhythmus-Entscheidung mit dem Namen des Players im Server-Log, beim Anker-Modus etwa
„SugarCube anchors [SB3]: next track thread A (1/3)“. Ist der Rhythmus aus, nennt das Log
den Grund. „Debug“ zeigt zusätzlich jede Smart-Pick-Auswahl.
Zeilen mit „no bridge“ zeigen, wie oft MusicIP beim Stimmungswechsel keinen Übergang liefert.

## Lizenz

GNU General Public License v3.0, vollständiger Text in `README.md`.
Original: Copyright 2008–2021 Charles Parker (die frühere Website spicefly.com gibt es nicht mehr).
Änderungen ab 6.10: Copyright (C) 2026 Capricorn.
Ohne jede Gewährleistung.
