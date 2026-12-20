#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
SugarCube-Steuerung 1.1
Desktop-App für SugarCube ab 6.13 (Smart Pick, Stimmungs-Rhythmus, Anker, Profile)
über die JSON-RPC-Schnittstelle von LMS. Nur Python-Standardbibliothek.

1.1 (12/2026): Sterne in der Trefferliste wie SugarCube 6.18 und TrackStat,
               floor((Rating + 10) / 20); Versionsnummer im Fenstertitel.

Start: Doppelklick (pythonw) oder  python sugarcube_steuerung.pyw
Einstellungen (Server, Player, Fenster) liegen in sugarcube_steuerung.json
neben diesem Skript.
"""
import json
import os
import threading
import urllib.parse
import urllib.request
import tkinter as tk
from tkinter import ttk, messagebox

APP_VERSION = "2.0"
APP_TITLE = "SugarCube-Steuerung"
CONFIG_FILE = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                           "sugarcube_steuerung.json")
REFRESH_MS = 10000

# (Schlüssel, Beschriftung, Art, von, bis)
SETTINGS = [
    ("sugarcube_minstars", "Mindest-Sterne", "int", 0, 5),
    ("sugarcube_maxstars", "Höchst-Sterne", "int", 1, 5),
    ("sugarcube_unratedstars", "Unbewertete zählen als (Sterne)", "int", 0, 5),
    ("sugarcube_ratingweight", "Gewicht des Ratings", "int", 0, 4),
    ("sugarcube_simfocus", "Ähnlichkeits-Fokus", "int", 0, 50),
    ("sugarcube_discovery", "Entdeckungsreise (selten Gespieltes bevorzugen)", "int", 0, 4),
    ("sugarcube_norepeatdays", "Keine Wiederholung (Tage)", "int", 0, 365),
    ("sugarcube_seedguard", "Seed-Schutz", "bool", 0, 1),
    ("sugarcube_rhythm_source", "Rhythmus: Grundlage", "choice", 0, 1),
    ("sugarcube_rhythm_fast", "Rhythmus: Fast / Faden A (m)", "int", 0, 10),
    ("sugarcube_rhythm_slow", "Rhythmus: Slow / Faden B (n)", "int", 0, 10),
    ("sugarcube_rhythm_jitter", "Rhythmus: Phasenlänge variieren", "bool", 0, 1),
    ("sugarcube_rhythm_subset", "Rhythmus: Teilmenge (Filter-Präfix)", "subset", 0, 0),
    ("sugarcube_anchor_reseed", "Anker: alle x Titel zurück zum Anker", "int", 0, 20),
    ("sugarcube_anchor_guard", "Anker: Nähe zum anderen Anker meiden", "bool", 0, 1),
    ("sugarcube_anchor_tagguard", "Anker: zusätzlich Slow/Fast-Tags prüfen", "bool", 0, 1),
]
CHOICES = {"sugarcube_rhythm_source": ["Slow/Fast-Tags", "Zwei Anker"]}


def load_config():
    try:
        with open(CONFIG_FILE, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


def save_config(cfg):
    try:
        with open(CONFIG_FILE, "w", encoding="utf-8") as f:
            json.dump(cfg, f, indent=2, ensure_ascii=False)
    except OSError:
        pass


def stars_text(rating):
    """Sterne wie SugarCube 6.18 und TrackStat: floor((R + 10) / 20), unter 10 unbewertet."""
    if rating < 10:
        return ""
    return " " + "★" * min(5, (rating + 10) // 20)


class LMS:
    """Minimaler JSON-RPC-Client für LMS."""

    def __init__(self, server, user="", password=""):
        self.server = server.rstrip("/")
        self.user = user
        self.password = password

    def request(self, player, cmd, timeout=10):
        body = json.dumps({"id": 1, "method": "slim.request",
                           "params": [player or "", [str(c) for c in cmd]]}).encode("utf-8")
        req = urllib.request.Request(self.server + "/jsonrpc.js", data=body,
                                     headers={"Content-Type": "application/json"})
        if self.user:
            import base64
            tok = base64.b64encode(f"{self.user}:{self.password}".encode()).decode()
            req.add_header("Authorization", "Basic " + tok)
        with urllib.request.urlopen(req, timeout=timeout) as r:
            data = json.loads(r.read().decode("utf-8"))
        return data.get("result", {}) or {}

    def mip_filters(self, port=10002):
        """Filternamen direkt von MusicIP (gleicher Rechner wie LMS)."""
        host = urllib.parse.urlparse(self.server).hostname or "localhost"
        url = f"http://{host}:{port}/api/filters"
        with urllib.request.urlopen(url, timeout=4) as r:
            txt = r.read().decode("utf-8", errors="replace")
        return [line.strip() for line in txt.splitlines() if line.strip()]


class App(tk.Tk):
    def __init__(self):
        super().__init__()
        self.title(f"{APP_TITLE} {APP_VERSION}")
        self.cfg = load_config()
        self.lms = None
        self.players = {}          # Anzeigename -> Player-ID
        self.search_hits = []      # (track_id, Anzeige)
        self.vars = {}
        self._build()
        geo = self.cfg.get("geometry")
        if geo:
            self.geometry(geo)
        self.protocol("WM_DELETE_WINDOW", self.on_close)
        self.after(200, self.connect)

    # ------------------------------------------------------------ Aufbau
    def _build(self):
        pad = {"padx": 6, "pady": 3}
        top = ttk.Frame(self)
        top.pack(fill="x", **pad)
        ttk.Label(top, text="LMS-Server:").pack(side="left")
        self.server_var = tk.StringVar(value=self.cfg.get("server", "http://localhost:9000"))
        ttk.Entry(top, textvariable=self.server_var, width=28).pack(side="left", padx=4)
        ttk.Button(top, text="Verbinden", command=self.connect).pack(side="left")
        ttk.Label(top, text="   Player:").pack(side="left")
        self.player_var = tk.StringVar()
        self.player_box = ttk.Combobox(top, textvariable=self.player_var, state="readonly", width=24)
        self.player_box.pack(side="left", padx=4)
        self.player_box.bind("<<ComboboxSelected>>", lambda e: self.load_player())

        self.now_var = tk.StringVar(value="")
        ttk.Label(self, textvariable=self.now_var, foreground="#335").pack(fill="x", **pad)

        body = ttk.Frame(self)
        body.pack(fill="both", expand=True, **pad)

        # links: Einstellungen
        left = ttk.LabelFrame(body, text="Einstellungen des Players")
        left.pack(side="left", fill="y", padx=(0, 6))
        for row, (key, label, kind, lo, hi) in enumerate(SETTINGS):
            ttk.Label(left, text=label).grid(row=row, column=0, sticky="w", padx=6, pady=2)
            if kind == "bool":
                v = tk.IntVar(value=0)
                ttk.Checkbutton(left, variable=v).grid(row=row, column=1, sticky="w")
            elif kind == "choice":
                v = tk.StringVar(value=CHOICES[key][0])
                ttk.Combobox(left, textvariable=v, values=CHOICES[key], state="readonly",
                             width=16).grid(row=row, column=1, sticky="w")
            elif kind == "int":
                v = tk.StringVar(value=str(lo))
                ttk.Spinbox(left, from_=lo, to=hi, textvariable=v, width=6).grid(
                    row=row, column=1, sticky="w")
            else:
                v = tk.StringVar(value="")
                self.subset_box = ttk.Combobox(left, textvariable=v, width=18)
                self.subset_box.grid(row=row, column=1, sticky="w")
            self.vars[key] = (v, kind, lo, hi)
        btns = ttk.Frame(left)
        btns.grid(row=len(SETTINGS), column=0, columnspan=2, pady=8)
        ttk.Button(btns, text="Übernehmen", command=self.apply_settings).pack(side="left", padx=3)
        ttk.Button(btns, text="Neu laden", command=self.load_player).pack(side="left", padx=3)
        self.rhythm_var = tk.StringVar(value="")
        ttk.Label(left, textvariable=self.rhythm_var, foreground="#555").grid(
            row=len(SETTINGS) + 1, column=0, columnspan=2, sticky="w", padx=6)

        right = ttk.Frame(body)
        right.pack(side="left", fill="both", expand=True)

        # Profile
        prof = ttk.LabelFrame(right, text="Profile")
        prof.pack(fill="x")
        self.profile_var = tk.StringVar()
        self.profile_box = ttk.Combobox(prof, textvariable=self.profile_var, width=24)
        self.profile_box.grid(row=0, column=0, padx=6, pady=4)
        ttk.Button(prof, text="Anwenden", command=self.profile_apply).grid(row=0, column=1, padx=2)
        ttk.Button(prof, text="Aktuelles speichern als …", command=self.profile_save).grid(row=0, column=2, padx=2)
        ttk.Button(prof, text="Löschen", command=self.profile_delete).grid(row=0, column=3, padx=2)
        self.active_var = tk.StringVar(value="")
        ttk.Label(prof, textvariable=self.active_var, foreground="#555").grid(
            row=1, column=0, columnspan=4, sticky="w", padx=6)

        # Anker
        anc = ttk.LabelFrame(right, text="Anker (Rhythmus ohne Tags)")
        anc.pack(fill="x", pady=(6, 0))
        self.anchor_vars = {}
        for r, w in enumerate(("a", "b")):
            ttk.Label(anc, text=f"Anker {w.upper()}:").grid(row=r, column=0, sticky="w", padx=6)
            v = tk.StringVar(value="–")
            self.anchor_vars[w] = v
            ttk.Label(anc, textvariable=v, width=34).grid(row=r, column=1, sticky="w")
            ttk.Button(anc, text="Treffer übernehmen",
                       command=lambda w=w: self.set_anchor(w, "hit")).grid(row=r, column=2, padx=2)
            ttk.Button(anc, text="Laufender Titel",
                       command=lambda w=w: self.set_anchor(w, "current")).grid(row=r, column=3, padx=2)
        self.stats_var = tk.StringVar(value="")
        ttk.Label(anc, textvariable=self.stats_var, foreground="#555").grid(
            row=2, column=0, columnspan=4, sticky="w", padx=6, pady=(2, 0))
        ttk.Button(anc, text="Messung zurücksetzen", command=self.reset_stats).grid(row=3, column=2, columnspan=2, sticky="e", padx=2, pady=(0, 4))

        # Start
        start = ttk.LabelFrame(right, text="Starten")
        start.pack(fill="both", expand=True, pady=(6, 0))
        srow = ttk.Frame(start)
        srow.pack(fill="x", padx=6, pady=4)
        ttk.Label(srow, text="Ausgangstitel suchen:").pack(side="left")
        self.search_var = tk.StringVar()
        ent = ttk.Entry(srow, textvariable=self.search_var, width=30)
        ent.pack(side="left", padx=4)
        ent.bind("<Return>", lambda e: self.search())
        ttk.Button(srow, text="Suchen", command=self.search).pack(side="left")
        self.hits = tk.Listbox(start, height=12)
        self.hits.pack(fill="both", expand=True, padx=6)
        self.hits.bind("<Double-Button-1>", lambda e: self.play_seed())
        brow = ttk.Frame(start)
        brow.pack(fill="x", padx=6, pady=6)
        ttk.Button(brow, text="Abspielen, SugarCube mischt weiter",
                   command=self.play_seed).pack(side="left")
        ttk.Button(brow, text="Auto Mix starten", command=self.auto_mix).pack(side="left", padx=6)

        self.status_var = tk.StringVar(value="")
        ttk.Label(self, textvariable=self.status_var, relief="sunken", anchor="w").pack(
            fill="x", side="bottom")

    # ------------------------------------------------------------ Hilfen
    def player_id(self):
        return self.players.get(self.player_var.get())

    def status(self, text):
        self.status_var.set(text)

    def call(self, cmd, player=True, quiet=False):
        try:
            return self.lms.request(self.player_id() if player else "", cmd)
        except Exception as exc:  # Netzwerk, JSON, LMS
            if not quiet:
                self.status(f"Fehler: {exc}")
            return None

    # ------------------------------------------------------------ Aktionen
    def connect(self):
        server = self.server_var.get().strip()
        self.lms = LMS(server, self.cfg.get("user", ""), self.cfg.get("password", ""))
        res = self.call(["players", "0", "50"], player=False)
        if res is None:
            messagebox.showerror(APP_TITLE, f"LMS unter {server} nicht erreichbar.")
            return
        self.players = {p.get("name", p.get("playerid")): p.get("playerid")
                        for p in res.get("players_loop", [])}
        names = sorted(self.players)
        self.player_box["values"] = names
        last = self.cfg.get("player")
        self.player_var.set(last if last in self.players else (names[0] if names else ""))
        self.cfg["server"] = server
        save_config(self.cfg)
        self.load_subsets()
        self.load_profiles()
        self.load_player()
        self.status(f"Verbunden mit {server}, {len(names)} Player")
        if not getattr(self, "_loop_started", False):
            self._loop_started = True
            self.after(REFRESH_MS, self.refresh_loop)

    def load_subsets(self):
        """Teilmengen aus den MusicIP-Filternamen ableiten (… Fast / … Slow)."""
        try:
            names = self.lms.mip_filters()
        except Exception:
            names = []
        have = set(names)
        subsets = {n[:-5] for n in names
                   if n.endswith(" Fast") and len(n) > 5 and n[:-5] + " Slow" in have}
        self.subset_box["values"] = [""] + sorted(subsets)
        missing = [n for n in ("Fast", "Slow") if n not in names]
        if names and missing:
            self.status("Hinweis: MusicIP-Filter fehlen für den Rhythmus: " + ", ".join(missing))

    def load_profiles(self):
        res = self.call(["sugarcube", "profiles"], player=False, quiet=True) or {}
        names = [p.get("name") for p in res.get("profiles_loop", [])]
        self.profile_box["values"] = names

    def load_player(self):
        if not self.player_id():
            return
        self.cfg["player"] = self.player_var.get()
        save_config(self.cfg)
        res = self.call(["sugarcube", "status"])
        if res is None:
            return
        if "sugarcube_minstars" not in res:
            messagebox.showwarning(APP_TITLE, "Der Server antwortet nicht auf „sugarcube status“. "
                                   "Ist SugarCube 8.0 oder neuer installiert?")
            return
        for key, (v, kind, lo, hi) in self.vars.items():
            val = res.get(key, "")
            if kind == "bool":
                v.set(1 if str(val) == "1" else 0)
            elif kind == "choice":
                idx = int(val) if str(val).isdigit() and int(val) < len(CHOICES[key]) else 0
                v.set(CHOICES[key][idx])
            else:
                v.set(str(val))
        for w in ("a", "b"):
            self.anchor_vars[w].set(res.get(f"anchor_{w}_label") or "–")
        self.show_stats(res)
        self.active_var.set("Zuletzt angewendet: " + (res.get("profile_active") or "–"))
        self.show_rhythm(res)
        self.refresh_now()

    def show_rhythm(self, res):
        ph = res.get("rhythm_phase") or ""
        if ph:
            self.rhythm_var.set(f"Rhythmus jetzt: {ph.capitalize()} "
                                f"({res.get('rhythm_count')}/{res.get('rhythm_length')})")
        else:
            self.rhythm_var.set("")

    def show_stats(self, res):
        m, mm = int(res.get("anchorstats_match") or 0), int(res.get("anchorstats_mismatch") or 0)
        u, g = int(res.get("anchorstats_untagged") or 0), int(res.get("anchorstats_guarded") or 0)
        quote = f" – {100 * mm / (m + mm):.1f} % falsch" if m + mm else ""
        self.stats_var.set(f"Messung: {m} passend, {mm} falsch, {u} ohne Tag, "
                           f"{g} ausgeschlossen{quote}")

    def set_anchor(self, which, source):
        if not self.player_id():
            return
        if source == "hit":
            sel = self.hits.curselection()
            if not sel:
                messagebox.showinfo(APP_TITLE, "Bitte zuerst einen Titel suchen und in der Trefferliste wählen.")
                return
            value = str(self.search_hits[sel[0]][0])
        else:
            value = "current"
        res = self.call(["sugarcube", "anchor", which, value])
        if res and "label" in res:
            self.status(f"Anker {which.upper()}: {res['label']}")
        elif res:
            self.status(f"Anker nicht gesetzt: {res.get('error', '?')}")
        self.load_player()

    def reset_stats(self):
        if self.player_id():
            self.call(["sugarcube", "anchorstats", "reset"])
            self.load_player()

    def apply_settings(self):
        if not self.player_id():
            return
        errors = []
        for key, (v, kind, lo, hi) in self.vars.items():
            val = str(v.get()).strip()
            if kind == "choice":
                val = str(CHOICES[key].index(val)) if val in CHOICES[key] else "0"
            if kind == "int":
                if not val.isdigit() or not (lo <= int(val) <= hi):
                    errors.append(f"{key}: {val} (erlaubt {lo}–{hi})")
                    continue
            res = self.call(["sugarcube", "set", key, val])
            if res is None or "error" in res:
                errors.append(f"{key}: {res.get('error') if res else 'keine Antwort'}")
        if errors:
            messagebox.showwarning(APP_TITLE, "Nicht übernommen:\n" + "\n".join(errors))
        else:
            self.status("Einstellungen übernommen")
        self.load_player()

    def profile_apply(self):
        name = self.profile_var.get().strip()
        if not name:
            return
        res = self.call(["sugarcube", "profileapply", name])
        if res and "applied" in res:
            self.status(f"Profil „{name}“ angewendet")
        else:
            self.status(f"Profil „{name}“ unbekannt")
        self.load_player()

    def profile_save(self):
        name = self.profile_var.get().strip()
        if not name:
            messagebox.showinfo(APP_TITLE, "Bitte oben im Profilfeld einen Namen eintragen.")
            return
        if name in self.profile_box["values"] and not messagebox.askyesno(
                APP_TITLE, f"Profil „{name}“ überschreiben?"):
            return
        self.apply_settings()
        res = self.call(["sugarcube", "profilesave", name])
        if res and "saved" in res:
            self.status(f"Profil „{name}“ gespeichert")
        self.load_profiles()
        self.load_player()

    def profile_delete(self):
        name = self.profile_var.get().strip()
        if not name or not messagebox.askyesno(APP_TITLE, f"Profil „{name}“ löschen?"):
            return
        self.call(["sugarcube", "profiledelete", name], player=False)
        self.profile_var.set("")
        self.load_profiles()
        self.status(f"Profil „{name}“ gelöscht")

    def search(self):
        term = self.search_var.get().strip()
        if not term:
            return
        res = self.call(["titles", "0", "50", "search:" + term, "tags:alR"], player=False)
        self.hits.delete(0, "end")
        self.search_hits = []
        for t in (res or {}).get("titles_loop", []):
            stars = ""
            try:
                stars = stars_text(int(float(t.get("rating") or 0)))
            except ValueError:
                pass
            label = f"{t.get('artist', '?')} – {t.get('title', '?')}  ({t.get('album', '')}){stars}"
            self.search_hits.append((t.get("id"), label))
            self.hits.insert("end", label)
        self.status(f"{len(self.search_hits)} Treffer")

    def play_seed(self):
        sel = self.hits.curselection()
        if not sel or not self.player_id():
            messagebox.showinfo(APP_TITLE, "Bitte einen Titel in der Trefferliste wählen.")
            return
        track_id, label = self.search_hits[sel[0]]
        self.call(["playlist", "clear"])
        res = self.call(["playlistcontrol", "cmd:load", f"track_id:{track_id}"])
        if res is not None:
            self.status(f"Spielt: {label} – SugarCube mischt weiter")
        self.after(1500, self.refresh_now)

    def auto_mix(self):
        if self.player_id():
            self.call(["sugarcube", "setting", "sugarcube_auto:0"])
            self.status("Auto Mix gestartet")

    # ------------------------------------------------------------ Anzeige
    def refresh_now(self):
        if not self.player_id():
            return
        res = self.call(["status", "-", "1", "tags:al"], quiet=True)
        if not res:
            return
        loop = res.get("playlist_loop") or []
        mode = {"play": "▶", "pause": "⏸", "stop": "■"}.get(res.get("mode"), "")
        if loop:
            t = loop[0]
            self.now_var.set(f"{mode}  {t.get('artist', '')} – {t.get('title', '')}   "
                             f"({t.get('album', '')})")
        else:
            self.now_var.set(f"{mode}  –")

    def refresh_loop(self):
        def work():
            st = self.call(["sugarcube", "status"], quiet=True)
            self.after(0, lambda: (st and self.show_rhythm(st), st and self.show_stats(st),
                                   self.refresh_now()))
        if self.lms and self.player_id():
            threading.Thread(target=work, daemon=True).start()
        self.after(REFRESH_MS, self.refresh_loop)

    def on_close(self):
        self.cfg["geometry"] = self.geometry()
        save_config(self.cfg)
        self.destroy()


if __name__ == "__main__":
    App().mainloop()
