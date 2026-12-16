# Contributing to Kalulu

Thank you for your interest in Kalulu! This short guide explains **how to contribute** (code, docs, i18n).

---

## 1) Requirements

- **Godot 4.8** (required since 2026/12: the project declares 4.8 and uses features older versions lack)
- **Git**, to clone the repository **with its submodule**: the fonts live in `fonts/`, a submodule
  pointing at [Kalulu-Fonts](https://github.com/Excello-Recherche-Education/Kalulu-Fonts).
- **SQLite addon binaries**: the repository holds the `godot-sqlite` 4.7 addon but not its libraries.
  Install `godot-sqlite` 4.7 from the AssetLib, or copy `addons/godot-sqlite/bin/` from its
  [release](https://github.com/2shady4u/godot-sqlite/releases).  
  > The folder `addons/godot-sqlite/bin` is not versioned; do not commit it.

---

## 2) Getting started

1. **Fork** the repository and **clone** your fork with its submodule:
   `git clone --recurse-submodules <your fork's URL>`.  
   Already cloned without it? Run `git submodule update --init` in the clone.
2. Open the project in **Godot 4.8** (`project.godot`).
3. Make sure the project runs without errors (F5).

---

## 3) Branches & Pull Requests

- Create a branch from **`main`** (e.g. `feature/...`, `fix/...`).
- Open your **PR to `main`**.
- Clearly describe your changes (include screenshots if relevant).

---

## 4) Minimal conventions (to pass CI)

Kalulu uses **automatic checks** on PRs:

- **GDScript naming conventions** (scripts).  
- **File naming conventions** (scripts, scenes, resources, images, models, sounds, and their folders).  
- **No single-character variable names** in GDScript code.  
- **Translations**: every key of `kalulu_localization.csv` has a value in every language.  
- **Tests**: the GUT test suite under `tests/` must pass.  

A further check lists the voice lines a change needs recorded and posts them as a comment on the
pull request. It is a reminder only and never fails a build.

Please follow these rules:

- **Variables & functions**: `snake_case`.
- **File and folder names**: lowercase letters, digits and underscores only (`garden_plant_01.png`,
  not `Garden Plant_1.png`). `addons/` is not checked.
- **Meaningful names** (avoid `a`, `b`, `x`, etc.).

---

## 5) Run checks locally (optional but recommended)

From the repository root:

```bash
# GDScript naming conventions
python3 .github/scripts/check_gd_nomenclature.py

# Godot file naming conventions (.gd, .tscn, etc.)
python3 .github/scripts/check_file_naming.py

# Single-character variable names (fails if found)
python3 .github/scripts/check_single_char_vars.py

# Every translation key has a value in every language
python3 .github/scripts/check_localization_translations.py

# The test suite, as CI runs it (replace godot with your Godot 4.8 executable)
godot --headless --import --path .
godot --headless --path . -s res://addons/gut/gut_cmdln.gd -gdir=res://tests -ginclude_subdirs=true -gexit
```

The test suite includes one integration test that creates and then deletes an account on
Kalulu's development server. Without an internet connection, it is skipped.

---

## 6) Translations (i18n)

- Edit **`kalulu_localization.csv`** to add/update keys.  
- Fill in **every language column** (`fr`, `es`, `pt_BR`, `it`) for each key: CI fails on an empty one.  
- Do not remove existing keys and keep the file structure.  
- Do not edit or commit `.translation` files: Godot generates them from the CSV when it imports
  the project, and they are not versioned.

---

## 7) License

By contributing, you agree that your contributions will be released under the **repository license**, Creative Commons Attribution-ShareAlike 4.0 (see `LICENSE`).

---

## 8) Need help?

Open an **Issue** (question/bug/feature) and describe the context clearly.
