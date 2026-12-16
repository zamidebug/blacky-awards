# Blacky Awards 2026

Interne Jahresabschluss-Gala einer SK-Sturm-Graz-Fangruppe: 13 Awards, Wunschelf, Wunsch für 2027.
Statische Seite (GitHub Pages) + Supabase als Datenbank. Voting schließt am 24.12.2026 um 12:00 (Wien) – auch serverseitig.

## Setup
1. Supabase-Projekt anlegen, `supabase/setup.sql` im SQL Editor ausführen (vorher Admin-Passwort eintragen).
2. In `index.html` oben `SB_URL` und `SB_KEY` (anon/publishable key) eintragen.
3. GitHub Pages aktivieren (Branch `main`, Ordner `/`).

## Admin
Seite mit `#admin` am Ende öffnen, Admin-Passwort eingeben: Stimmzettel ansehen, als JSON exportieren, Spam löschen, Ergebnisse veröffentlichen.

## Datenschutz
Kein Login. Jedes Gerät bekommt einen zufälligen Code (localStorage), in der DB liegt nur dessen SHA-256-Hash.
Private Stimmzettel sind nur über die Admin-Funktion lesbar; Tabellen sind für `anon` komplett gesperrt.

## Tests
`node tests/mobile.test.js` – 85 Prüfungen auf iPhone-13-Emulation (Playwright/Chromium) gegen eine simulierte Supabase-API:
Layout 320–430 px, Auswahlfenster, Suche, eigene Eingaben, Autosave, Offline/Wiederholung, Wunschelf, Gerätewechsel per Code,
Admin, Ergebnisse, Deadline-Sperre, Script-Einschleusung, Tippflächen ≥ 44 px.
