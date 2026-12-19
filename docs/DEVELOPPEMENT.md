# Brume — notes de développement

(L'ancien README, gardé ici : le README public est maintenant `README.md`.)


Module **qlaunch-ext** (`brume.dnro`) qui dessine directement avec **deko3d** (neko3d), sans SDL.
Le loader qlaunch-ext garde la partie système (HOME, veille, retour de jeu, rien n'est appelé quand un jeu tourne).

- `src/Gpu.*` : petit moteur deko3d (720p en portable, 1080p en dock, 2 images, chrono GPU).
- `src/Entry.cpp` : les 7 fonctions appelées par le loader + la première scène (brume + cubes de verre).
- `shaders/` : GLSL 460, compilés par `uam` (`common.glsl` = bloc d'uniformes partagé).
- Compiler (WSL) : `wsl -d archlinux -u root -- sh <le dépôt vu depuis WSL, ex. /mnt/c/...>/scripts/build.sh`
  → `builds/brume/brume.dnro` (vérifie que tous les imports existent dans le loader et `sdmc:/lib`).

## Installer / revenir en arrière (sur la SD)

- Copier `brume.dnro` dans `sdmc:/qlaunch-ext/menus/`.
- `sdmc:/qlaunch-ext/config/menu.ini` : `[menu]` puis `path=sdmc:/qlaunch-ext/menus/brume.dnro`.
- **Mode essai** : si `sdmc:/brume/essai.txt` existe, Brume supprime `menu.ini` dès son démarrage → au prochain
  redémarrage, sLaunch revient tout seul.
- **Secours** : supprimer `sdmc:/qlaunch-ext/config/menu.ini` → sLaunch (`menu.dnro`) redémarre.
- Mesures : `sdmc:/brume/perf.log` (fréquences, temps d'image, temps GPU et CPU, les 2 premières minutes).

## Ajouts (2026-11-17)

- `scripts/build-loader.sh` : recompile le loader qlaunch-ext avec nos corrections (v42.4 : `avm` n'est plus gardé
  ouvert) et vérifie qu'aucune fonction exportée aux menus n'est perdue. Sorties : `../builds/loader/`.
- `scripts/package.sh [version]` : le paquet d'installation `../dist/brume-<version>/` (+ `.zip`).
- Les fichiers de l'heure (polices à la demande) : `$(BUILD)/polices/*.bfnt` → `sdmc:/brume/polices/`.
- Profil actif : `sdmc:/brume/profil.txt` ; réglages de Brume : `sdmc:/brume/reglages.ini`.

## Compiler sur Mac (2026-12-19)

Mise en place, une fois :
- devkitPro : l'installeur `devkitpro-pacman-installer.pkg` (github.com/devkitPro/pacman), puis
  `sudo dkp-pacman -S switch-dev uam switch-zlib` (`switch-zlib` : l'en-tête `zlib.h` de `src/Covers.cpp`).
- `brew install freetype pkgconf` (pour `tools/fontbake.cpp`, compilé avec le clang du Mac).
- Dans `~/Dev/brume-deps/` (le `/root` du WSL) :
  - `qlaunch-ext/` : github.com/Horizon-OC/qlaunch-ext au commit `d7306be`, `git submodule update --init --recursive`
    (les commits de `sources/README.md`) ;
  - `libnx-master-install/` : github.com/switchbrew/libnx (master, `846b36ed`), `make` puis
    `make install DESTDIR=~/Dev/brume-deps/libnx-master-install`.

Compiler : `sh scripts/build.sh` (même script que dans WSL ; il choisit les chemins selon le système, `DEPS=...` pour
un autre dossier). La vérification des imports a besoin de `qlaunch-ext/loader/loader.elf`, fait par
`scripts/build-loader.sh` dans WSL : copier ce fichier dans `~/Dev/brume-deps/qlaunch-ext/loader/`. Sans lui, le script
s'arrête, sauf avec `SANS_VERIF_IMPORTS=1` (le `.dnro` est fait mais pas vérifié).

Le loader (même script) : `sources/qlaunch-ext/loader-brumenx.patch` appliqué à `~/Dev/brume-deps/qlaunch-ext`
(`git apply`), GNU make (`brew install make`, le make 3.81 de macOS bute sur le BOM du Makefile de libnx-dlink), puis
```sh
python3 -I tools/nso_exports.py <release>/atmosphere/contents/0100000000001000/exefs/main > loader-vX.exports
sort -u loader-vX.exports ~/Dev/brume-deps/brume-build/brume.undef > loader-undef.txt
UNDEF=loader-undef.txt OLD_EXPORTS=loader-vX.exports sh scripts/build-loader.sh
```
(sur Mac il n'y a pas le build de sLaunch : la liste de référence est celle du loader de la dernière release, que le
nouveau doit garder en entier ; `builds/loader/main` + `main.npdm`, et `qlaunch-ext/loader/loader.elf` pour build.sh).

Le paquet (2.0.0, fait sur Mac) : `overlay/build.sh` (avec Pillow : `~/Dev/brume-deps/venv`), puis `scripts/package.sh`
avec les binaires qui n'ont pas changé repris du zip de la release précédente (dézippé) :
```sh
Z=<release dézippée>; D=~/Dev/brume-deps
PATH=$D/venv/bin:$PATH QSD=$Z HBL=$Z/brume/bin/hbloader_app LAUNCHER=$Z/switch/brume-launcher/brume-launcher.nro \
  POLICES=$D/brume-build/polices QEXT=$D/qlaunch-ext sh scripts/package.sh v2.0.0
```
Pas encore sur Mac : recompiler les bibliothèques (`lib/*.dnro`, FFmpeg, SDL, nroloader), le hbloader, le Brume
Launcher, Brume Musique et HalcyonNX (`scripts/package-halcyon.sh`).
