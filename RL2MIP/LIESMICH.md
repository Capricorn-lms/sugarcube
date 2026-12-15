# RL2MIP 1.1.2 – Ratings Light nach MusicIP

Überträgt Ratings aus **Ratings Light** sowie Wiedergabezahl und letzte Wiedergabe aus
LMS an **MusicIP Mixer**. Damit kennen die MusicIP-Filter immer die aktuellen Ratings,
auch ohne TrackStat und CustomScan.

Copyright (C) 2026 Capricorn. GNU GPL v3 oder später (`LICENSE.txt`),
ohne jede Gewährleistung.

## Wie es arbeitet

- **Sofort:** Jede Bewertung in Ratings Light löst das Ereignis `ratingslight changedrating`
  aus. RL2MIP schickt daraufhin `api/setRating` und danach `api/flush` an MusicIP.
- **Nachabgleich:** Alle paar Minuten (Standard 5) und rund 45 Sekunden nach jedem neuen
  Titel sucht RL2MIP in `tracks_persistent` nach neueren Ratings (`lastRated`) und
  Wiedergaben (`lastPlayed`). So kommen auch Album-Ratings, Importe und verpasste
  Ereignisse an.
- **Mehrere Ports:** Jede Änderung geht an jeden eingetragenen Port, Standard `10002,10003`.
  Jeder Port hat seine eigene Warteschlange.
- **Ausfallsicher:** Antwortet MusicIP nicht, etwa beim Hochfahren, wartet die
  Warteschlange und versucht es jede Minute erneut. Ändert sich ein Rating mehrfach,
  solange MusicIP nicht erreichbar ist, wird nur der letzte Wert gesendet.
- **Komplettabgleich** per Knopf: alle bewerteten und gespielten Titel, in Paketen von 500.
  Unbewertete Titel werden nicht gesendet, Ratings, die nur in MusicIP stehen, bleiben.

## Speichern in MusicIP (flush)

Nach einem Schub von Änderungen schickt RL2MIP `api/flush`, damit MusicIP seine Datenbank
schreibt. Seit 1.1 lässt sich wählen, an welche Ports:

- **Nur erster Port** (Standard): wie TrackStat/CustomScan. Laufen zwei MusicIP-Instanzen auf
  derselben Datenbank, schreibt nur eine; die andere bekommt die Ratings trotzdem sofort in
  den Speicher.
- **Alle Ports:** jede Instanz schreibt. Nur sinnvoll, wenn jede ihre eigene Datenbank hat.
- **Nie:** MusicIP speichert selbst, etwa beim Beenden.

Jeder Flush ändert die Cache-ID von MusicIP. LMS fragt sie alle zwei Minuten ab und startet
bei einer Änderung einen Rescan, höchstens einmal je MusicIP-Rescan-Intervall (LMS-Einstellung
der MusicIP-Anbindung; 0 = aus). Gibt es Dauer-Scans, zeigt die Protokollierung
`plugin.musicip` auf „Debug“, ob sie daher kommen („music library has changed“).

## Umrechnung

MusicIP-Sterne = (Rating + 10) / 20, abgerundet, wie bei TrackStat:

| LMS-Rating | 0–9 | 10–29 | 30–49 | 50–69 | 70–89 | 90–100 |
|---|---|---|---|---|---|---|
| MusicIP | 0 | 1 | 2 | 3 | 4 | 5 |

Duplikat-Wert 10 kommt also wie bisher als 1 Stern an, einstellige Werte als unbewertet.

## Einrichtung

1. Über das Repository `https://capricorn-lms.github.io/sugarcube/repository.xml` installieren, LMS neu starten.
2. *Einstellungen → Plugins → Ratings Light nach MusicIP*: Rechner und Ports prüfen.
   Pfad-Umsetzung leer lassen, wenn LMS und MusicIP dieselben Pfade sehen.
3. Einmal **Komplettabgleich** starten. Den Fortschritt zeigt ein Neuladen der Seite.
4. Läuft TrackStat parallel, den MusicIP-Export in CustomScan abschalten, damit nicht zwei
   Plugins an MusicIP schreiben.

## Fehlersuche

`plugin.rl2mip` unter *Einstellungen → Erweitert → Protokollierung* auf „Info“ oder „Debug“.
Die Statustabelle auf der Einstellungsseite zeigt je Port: Zustand, wartende, gesendete und
abgelehnte Aufträge, die letzte Antwort und die Zahl der Flushes (– = kein Flush an diesen Port). „Abgelehnt“ heißt meist: MusicIP kennt den
Pfad nicht.

## Versionen

- **1.1.2** (Dezember 2026): Fehler behoben: Das Feld „MusicIP-Rechner“ hieß intern wie ein LMS-Parameter, beim Speichern der Einstellungen landete dort die Adresse der LMS-Weboberfläche (z. B. `localhost:9000`), und MusicIP war nicht mehr erreichbar. Ein so verfälschter Wert wird beim Start auf `127.0.0.1` zurückgesetzt.
- **1.1.1** (Dezember 2026): Projekt auf GitHub (Capricorn-lms/sugarcube), keine Funktionsänderung.
- **1.1** (Dezember 2026): Flush wählbar (nur erster Port, alle Ports, nie), Standard nur
  erster Port; vorher gingen Flushes an alle Ports. Statustabelle zeigt die Flushes.
- **1.0** (Dezember 2026): erste Fassung.
