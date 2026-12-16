![Godot Version](https://img.shields.io/badge/Godot-4.8-blue)

# 📖 Kalulu — Apprends à lire intelligemment

> [!WARNING]
> **Vous consultez la version de Kalulu en cours de développement.** Tout le travail se fait sur la branche `main` : ce que vous voyez ici n'est peut-être pas encore publié et peut ne pas fonctionner. Pour jouer à Kalulu, installez-le depuis les stores (voir la [FAQ](#-faq)) ou téléchargez une version publiée depuis la page [Releases](https://github.com/Excello-Recherche-Education/Kalulu-Frontend/releases).

## 🌍 Langues disponibles

- 🇬🇧 [English](README.md)
- 🇪🇸 [Español](README.es.md)
- 🇧🇷 [Português (Brasil)](README.pt-br.md)

---

## 📚 Contenu

- [🧠 Pourquoi Kalulu ?](#-pourquoi-kalulu-)
- [✨ Fonctionnalités](#-fonctionnalités)
- [🚀 Commencer](#-commencer)
  - [1. Cloner le dépôt](#1--cloner-le-dépôt)
  - [2. Installer Godot Engine](#2--installer-godot-engine)
- [🧩 Addons intégrés](#-addons-intégrés)
- [🏷️ Versions publiées](#️-versions-publiées)
- [🤝 Envie d'aider ?](#-envie-daider-)
- [❓ FAQ](#-faq)
- [🔗 Dépôts associés](#-dépôts-associés)

---

## 🧠 Pourquoi Kalulu ?

**Kalulu** est plus qu’un jeu — c’est une aventure éducative fondée sur la recherche scientifique qui aide les enfants à apprendre à lire grâce à la méthode de décodage.

Chaque leçon suit une séquence structurée basée sur des données linguistiques issues de la littérature jeunesse. Les enfants commencent par les voyelles, puis progressent vers des sons plus complexes.

- 🎯 **Objectif** : Rendre l'apprentissage de la lecture amusant et efficace  
- 🌟 **Basé sur la science** : Développé grâce aux recherches en éducation et en neurosciences  
- 👶 **Public cible** : Enfants, mais utile à tous ceux qui veulent apprendre à lire
- 🔎 **Recherches publiées** : Plusieurs articles ont été publiés sur la conception de Kalulu et les résultats en lecture, à lire ici :  
  https://www.tandfonline.com/doi/pdf/10.1080/00220973.2023.2173129  
  https://hal.science/hal-03015914/document  
  https://hal.science/hal-03702075/document  

---

## ✨ Fonctionnalités

- Leçons interactives de lecture graphème-phonème
- Progression adaptative de la difficulté
- Interface adaptée aux enfants avec des visuels attrayants

---

## 🚀 Commencer

### 1. 📥 Cloner le dépôt

```bash
# Clonez votre fork du dépôt, avec son sous-module
git clone --recurse-submodules https://github.com/VOTRE_UTILISATEUR/Kalulu-Frontend.git
# Ou
git clone --recurse-submodules git@github.com:VOTRE_UTILISATEUR/Kalulu-Frontend.git

cd Kalulu-Frontend
```

🔁 _Remplacez `VOTRE_UTILISATEUR` par votre nom d'utilisateur GitHub._

🔤 _Les polices du jeu sont dans `fonts/`, un sous-module : le dépôt
[Kalulu-Fonts](https://github.com/Excello-Recherche-Education/Kalulu-Fonts).
Si vous avez cloné sans `--recurse-submodules`, lancez `git submodule update --init` avant
d'ouvrir le projet, sinon aucun texte du jeu n'a sa police. Les polices sont sous licence
SIL Open Font License, pas sous la licence de ce dépôt, et se modifient dans Kalulu-Fonts,
jamais ici._

---

### 2. 🎮 Installer Godot Engine

Kalulu demande **Godot 4.8** : le projet utilise des fonctions de la 4.8 et ne s'ouvre pas
correctement dans une version plus ancienne.

- Téléchargez Godot 4.8 depuis [godotengine.org](https://godotengine.org/) (les versions
  précédentes sont dans les [archives](https://godotengine.org/download/archive/))
- Choisissez votre système d’exploitation et lancez l’éditeur
- Installez les bibliothèques de `godot-sqlite` (voir [Addons intégrés](#-addons-intégrés))
  avant de lancer le jeu

---

## 🧩 Addons intégrés

- ✅ **godot-form-validator** – Plugin Godot 4 pour valider les éléments d’interface
- 🗃️ **godot-sqlite** – Intégration SQLite, avec laquelle Kalulu lit ses packs de langue
- 🧪 **GUT** – Le framework [Godot Unit Test](https://github.com/bitwes/Gut), qui lance les tests
  de `tests/` ; il ne sert qu'au développement et n'est pas inclus dans le jeu exporté

> ⚠️ Le dépôt contient l'addon `godot-sqlite` (version 4.7) mais pas ses bibliothèques : le
> dossier `addons/godot-sqlite/bin` n'est pas versionné, à cause de sa taille. Après le clonage,
> installez `godot-sqlite` 4.7 depuis l’AssetLib, ou copiez `addons/godot-sqlite/bin/` depuis sa
> [version publiée](https://github.com/2shady4u/godot-sqlite/releases). Sans elles, le jeu ne peut
> ouvrir aucun pack de langue.

---

## 🏷️ Versions publiées

- **`main` est la seule branche de travail.** Le jeu est développé, construit et publié depuis `main` ; il n'y a pas de branche par version.
- **Chaque version publiée porte un tag `game/x.y.z`** (par exemple `game/3.1.6`), posé sur le commit exact à partir duquel ses builds ont été faits. Le tag est créé quand les builds sont publiés sur la page [Releases](https://github.com/Excello-Recherche-Education/Kalulu-Frontend/releases), d'abord en *pre-release* pendant que les stores les examinent, puis comme dernière version une fois la version disponible sur tous les stores.
- **Pour obtenir le code d'une version publiée**, placez-vous sur son tag :
  ```bash
  git checkout game/3.1.6
  ```
- Les tags `prof_tool/*` appartiennent au Prof Tool, l'éditeur de packs de langue, qui a son propre dépôt depuis octobre 2026.

---

## 🤝 Envie d'aider ?

Toute aide est la bienvenue !

1. **Configurer le projet**  
   Consultez la [section Commencer](#-commencer) pour apprendre à forker et cloner le dépôt.

2. **Créer une nouvelle branche** depuis `main`, où se fait tout le développement
```bash
git checkout -b feature/nom-de-votre-fonctionnalite
```

3. **Apporter vos modifications**  
   Implémentez vos améliorations ou corrections.

4. **Valider et pousser les changements**
```bash
git add .
git commit -m "Décrivez vos modifications"
git push origin feature/nom-de-votre-fonctionnalite
```

5. **Ouvrir une Pull Request**  
   Allez sur votre dépôt forké sur GitHub et cliquez sur **Compare & pull request** pour soumettre vos changements, vers `main`.

Veuillez vous assurer que votre code respecte nos conventions de codage et inclut les tests ou mises à jour de documentation pertinents lorsque cela est nécessaire.
[CONTRIBUTING.md](CONTRIBUTING.md) (en anglais) détaille les conventions, les contrôles que chaque
pull request doit passer, et comment les lancer sur votre machine avant de pousser.

---

## ❓ FAQ

### 📱 Kalulu est-il disponible sur mobile ?

Oui ! Kalulu est disponible pour :

- [![Android](https://img.shields.io/badge/PlayStore-Kalulu-green?logo=google-play)](https://play.google.com/store/apps/details?id=org.godotengine.kalulu)
- [![iOS](https://img.shields.io/badge/AppStore-Kalulu-blue?logo=apple)](https://apps.apple.com/fr/app/kalulu-education/id1639075967)

### 💻 Kalulu est-il disponible sur ordinateur ?

Oui ! Des versions pour Windows, Mac et Linux sont disponibles dans la section [Releases](https://github.com/Excello-Recherche-Education/Kalulu-Frontend/releases).

### 🌐 Kalulu est-il disponible directement sur le web ?

Nous y travaillons, restez à l’écoute !

---

## 🔗 Dépôts associés

| Dépôt | Description |
|---|---|
| [Kalulu-Languages](https://github.com/Excello-Recherche-Education/Kalulu-Languages) | Packs de données linguistiques (français, espagnol, portugais, etc.) |
| [Kalulu-ProfTool](https://github.com/Excello-Recherche-Education/Kalulu-ProfTool) | Éditeur de packs de langue — crée les packs utilisés par le jeu : correspondances graphème-phonème, mots, phrases, leçons, enregistrements |
| [Kalulu-Languages-Checker](https://github.com/Excello-Recherche-Education/Kalulu-Languages-Checker) | Outil web qui permet à des bénévoles d'écouter les enregistrements d'un pack de langue et de signaler les problèmes |
| [Kalulu-Booklets](https://github.com/Excello-Recherche-Education/Kalulu-Booklets) | Générateur des livrets de lecture imprimables, qui suivent les leçons du jeu |
| [Kalulu-Manuals](https://github.com/Excello-Recherche-Education/Kalulu-Manuals) | Générateur des guides d'utilisation, un par langue |
| [Kalulu-Fonts](https://github.com/Excello-Recherche-Education/Kalulu-Fonts) | Toutes les polices de Kalulu, montées dans ce dépôt sous `fonts/` |
| Kalulu-Backend *(pas encore public)* | API serverless — authentification, synchronisation, tableaux de bord et gestion des données |
| Kalulu-Language-Lambda *(pas encore public)* | Pipeline qui traite les packs de langue et met à jour la base de données |
