![Godot Version](https://img.shields.io/badge/Godot-4.6+-blue)

# 📖 Kalulu — Apprends à lire intelligemment

> [!WARNING]
> **Vous consultez la version de Kalulu en cours de développement.** Tout le travail se fait sur la branche `main` : ce que vous voyez ici n'est peut-être pas encore publié et peut ne pas fonctionner. Pour jouer à Kalulu, installez-le depuis les stores (voir la [FAQ](#faq)) ou téléchargez une version publiée depuis la page [Releases](https://github.com/Excello-Recherche-Education/Kalulu-Frontend/releases).

## 🌍 Langues disponibles

- 🇬🇧 [English](README.md)
- 🇪🇸 [Español](README.es.md)
- 🇧🇷 [Português (Brasil)](README.pt-br.md)

---

## 📚 Contenu

- [🧠 Pourquoi Kalulu ?](#pourquoi-kalulu-)
- [✨ Fonctionnalités](#fonctionnalités)
- [🚀 Commencer](#commencer)
  - [1. Cloner le dépôt](#1-cloner-le-dépôt)
  - [2. Installer Godot Engine](#2-installer-godot-engine)
- [🧩 Addons intégrés](#-addons-intégrés)
- [🏷️ Versions publiées](#️-versions-publiées)
- [🤝 Envie d'aider ?](#-envie-daider-)
- [❓ FAQ](#faq)
- [🔗 Dépôts associés](#dépôts-associés)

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
# Clonez votre fork du dépôt
git clone https://github.com/VOTRE_UTILISATEUR/Kalulu-Frontend.git
# Ou
git clone git@github.com:YOUR_USERNAME/Kalulu-Frontend.git

cd Kalulu-Frontend
```

🔁 _Remplacez `VOTRE_UTILISATEUR` par votre nom d'utilisateur GitHub._

---

### 2. 🎮 Installer Godot Engine

- Téléchargez depuis [godotengine.org](https://godotengine.org/)
- Choisissez votre système d’exploitation et lancez l’éditeur

---

## 🧩 Addons intégrés

- 🔄 **EnvironmentSwitcher** – Basculer facilement entre les environnements dev/prod
- ✅ **godot-form-validator** – Plugin Godot 4 pour valider les éléments d’interface
- 🗃️ **godot-sqlite** – Intégration SQLite

> ⚠️ Téléchargez `godot-sqlite` manuellement depuis l’AssetLib.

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
   Consultez la [section Commencer](#commencer) pour apprendre à forker et cloner le dépôt.

2. **Créer une nouvelle branche**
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
   Allez sur votre dépôt forké sur GitHub et cliquez sur **Compare & pull request** pour soumettre vos changements.

Veuillez vous assurer que votre code respecte nos conventions de codage et inclut les tests ou mises à jour de documentation pertinents lorsque cela est nécessaire.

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

## Dépôts associés

| Dépôt | Description |
|---|---|
| [Kalulu-Backend](https://github.com/Excello-Recherche-Education/Kalulu-Backend) | API serverless — authentification, synchronisation, tableaux de bord et gestion des données |
| [Kalulu-Language-Lambda](https://github.com/Excello-Recherche-Education/Kalulu-Language-Lambda) | Pipeline qui traite les packs de langue et met à jour la base de données |
| [Kalulu-Languages](https://github.com/Excello-Recherche-Education/Kalulu-Languages) | Packs de données linguistiques (français, espagnol, portugais, etc.) |
| [Kalulu-ProfTool](https://github.com/Excello-Recherche-Education/Kalulu-ProfTool) | Éditeur de packs de langue — crée les packs utilisés par le jeu : correspondances graphème-phonème, mots, phrases, leçons, enregistrements |
