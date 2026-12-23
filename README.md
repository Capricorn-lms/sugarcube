# SugarCube for Lyrion Music Server

> **Branch `dev-9.0`: development of SugarCube 9.0 (alpha, version 8.99.x).**
> The released version is on `main`. Install the alpha only for testing, via
> https://capricorn-lms.github.io/sugarcube/repository-test.xml
> Pull requests for 9.0 please against this branch, one topic per pull request.

A modified version of **SugarCube** by Charles Parker, the LMS plugin that keeps the music
playing with tracks suggested by MusicIP Mixer. This version adds:

- **Smart Pick** – weighted choice from MusicIP's similar tracks by similarity *and* rating
- **Hard limits** for minimum/maximum stars and no repeats within N days, also for the fallback
- **Mood rhythm** – m fast, then n slow tracks, each mood following its own thread, with bridge
  tracks; based on Slow/Fast genre tags or on **two anchor tracks** without any tags
- **Profiles** for all settings, selectable from the player menu
- Ratings from the LMS database (Ratings Light); rate with a click in Live View
- **Menu** under My Music and in the context menu of every track: replace a waiting track,
  start a mix from a track, set the anchors
- Many fixes to 6.01

**Documentation:** https://capricorn-lms.github.io/sugarcube/en.html (English) ·
https://capricorn-lms.github.io/sugarcube/ (Deutsch)

## Install

In LMS, add this repository under *Settings → Plugins → Additional repositories*,
install SugarCube and restart LMS:

```
https://capricorn-lms.github.io/sugarcube/repository.xml
```

Smart Pick is on by default with a 3-star minimum. If your library is mostly unrated, set
minimum stars to 0 first.

Remove any other SugarCube first – the old 5.x/6.x from spicefly.com, AF's version 7.x, or a
copy placed in the plugin folder by hand. Version 8.0 continues the 6.1x line; 7.x was AF's
fork (now archived), from which 8.0 takes over a few fixes.

## Contents

| Folder | What |
|---|---|
| `SugarCube/` | the plugin (Perl), as installed by LMS |
| `SugarCube-Steuerung/` | optional desktop app (Python 3, standard library only; German UI) |
| `RL2MIP/` | Ratings Light → MusicIP bridge, **test version** (`docs/repository-rl.xml`) |
| `docs/` | project pages and repository files (GitHub Pages) |

Release ZIPs are under [Releases](https://github.com/Capricorn-lms/sugarcube/releases).
MusicIP Mixer itself is not part of this project; see the documentation for where to get it.

## Licence

GNU General Public License v3.0, see `LICENSE`.
Original SugarCube: Copyright 2008–2021 Charles Parker (the former website spicefly.com no
longer exists). Changes from 6.10 on: Copyright 2026 Capricorn. No warranty.

Questions and bug reports: [Issues](https://github.com/Capricorn-lms/sugarcube/issues) or
Capricorn on the Lyrion forum – not to Charles Parker.
