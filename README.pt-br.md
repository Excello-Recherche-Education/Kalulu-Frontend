![Godot Version](https://img.shields.io/badge/Godot-4.8-blue)

# 📖 Kalulu — Aprenda a Ler de Forma Inteligente

> [!WARNING]
> **Você está vendo a versão do Kalulu em desenvolvimento.** Todo o trabalho é feito na branch `main`, então o que você vê aqui pode ainda não ter sido publicado e pode não funcionar. Para jogar Kalulu, instale-o pelas lojas (veja as [Perguntas Frequentes](#-faq)) ou baixe uma versão publicada na página [Releases](https://github.com/Excello-Recherche-Education/Kalulu-Frontend/releases).

## 🌍 Idiomas Disponíveis

- 🇬🇧 [English](README.md)
- 🇫🇷 [Français](README.fr.md)
- 🇪🇸 [Español](README.es.md)

---

## 📚 Índice

- [🧠 Por que Kalulu?](#-por-que-kalulu)
- [✨ Funcionalidades](#-funcionalidades)
- [🚀 Como começar](#-como-começar)
  - [1. Clonar o repositório](#1--clonar-o-repositório)
  - [2. Instalar o Godot Engine](#2--instalar-o-godot-engine)
- [🧩 Addons inclusos](#-addons-inclusos)
- [🏷️ Versões publicadas](#️-versões-publicadas)
- [🤝 Quer ajudar?](#-quer-ajudar)
- [❓ Perguntas Frequentes](#-faq)
- [🔗 Repositórios relacionados](#-repositórios-relacionados)

---

## 🧠 Por que Kalulu?

**Kalulu** é mais que um jogo — é uma jornada educativa baseada em ciência para ensinar crianças a ler usando técnicas de decodificação.

Cada lição segue uma sequência estruturada com base em dados da literatura infantil.

- 🎯 **Objetivo**: Tornar a leitura acessível, divertida e eficaz  
- 🌟 **Base científica**: Criado com base em pesquisas em educação e neurociência  
- 👶 **Público-alvo**: Crianças, mas útil para qualquer pessoa começando a ler
- 🔎 **Pesquisas publicadas**: Vários artigos foram publicados sobre o design do Kalulu e os resultados de leitura, leia aqui:  
  https://www.tandfonline.com/doi/pdf/10.1080/00220973.2023.2173129  
  https://hal.science/hal-03015914/document  
  https://hal.science/hal-03702075/document  
  
---

## ✨ Funcionalidades

- Lições interativas de leitura grafema-fonema
- Progressão adaptativa de dificuldade
- Interface amigável para crianças com visuais envolventes

---

## 🚀 Como começar

### 1. 📥 Clonar o repositório

```bash
# Clone o seu fork do repositório, com o seu submódulo
git clone --recurse-submodules https://github.com/SEU_USUARIO/Kalulu-Frontend.git
# Ou então
git clone --recurse-submodules git@github.com:SEU_USUARIO/Kalulu-Frontend.git

cd Kalulu-Frontend
```

🔁 _Substitua `SEU_USUARIO` pelo seu nome de usuário do GitHub._

🔤 _As fontes do jogo estão em `fonts/`, um submódulo: o repositório
[Kalulu-Fonts](https://github.com/Excello-Recherche-Education/Kalulu-Fonts).
Se você clonou sem `--recurse-submodules`, execute `git submodule update --init` antes de abrir
o projeto; senão, nenhum texto do jogo terá a sua fonte. As fontes estão sob a SIL Open Font
License, não sob a licença deste repositório, e são alteradas no Kalulu-Fonts, nunca aqui._

---

### 2. 🎮 Instalar o Godot Engine

O Kalulu precisa do **Godot 4.8**: o projeto usa recursos da 4.8 e não abre corretamente em uma
versão anterior.

- Baixe o Godot 4.8 de [godotengine.org](https://godotengine.org/) (as versões anteriores estão
  no [arquivo de downloads](https://godotengine.org/download/archive/))
- Escolha o seu sistema e abra o editor
- Instale as bibliotecas do `godot-sqlite` (veja [Addons inclusos](#-addons-inclusos)) antes de
  executar o jogo

---

## 🧩 Addons inclusos

- ✅ **godot-form-validator** – Validação de UI no Godot 4
- 🗃️ **godot-sqlite** – Integração com SQLite, com a qual o Kalulu lê os seus pacotes de idioma
- 🧪 **GUT** – O framework [Godot Unit Test](https://github.com/bitwes/Gut), que executa os testes
  de `tests/`; é usado só durante o desenvolvimento e não faz parte do jogo exportado

> ⚠️ O repositório contém o addon `godot-sqlite` (versão 4.7), mas não as suas bibliotecas: a
> pasta `addons/godot-sqlite/bin` não é versionada por causa do tamanho. Depois de clonar, instale
> o `godot-sqlite` 4.7 pelo AssetLib, ou copie `addons/godot-sqlite/bin/` da sua
> [versão publicada](https://github.com/2shady4u/godot-sqlite/releases). Sem elas, o jogo não
> consegue abrir nenhum pacote de idioma.

---

## 🏷️ Versões publicadas

- **`main` é a única branch de trabalho.** O jogo é desenvolvido, compilado e publicado a partir de `main`; não há branches por versão.
- **Cada versão publicada recebe uma tag `game/x.y.z`** (por exemplo `game/3.1.6`) no commit exato a partir do qual suas compilações foram feitas. A tag é criada quando as compilações são publicadas na página [Releases](https://github.com/Excello-Recherche-Education/Kalulu-Frontend/releases), primeiro como *pre-release* enquanto as lojas as analisam, e depois como a versão mais recente quando a versão está disponível em todas as lojas.
- **Para obter o código de uma versão publicada**, mude para a tag dela:
  ```bash
  git checkout game/3.1.6
  ```
- As tags `prof_tool/*` pertencem ao Prof Tool, o editor de pacotes de idioma, que tem seu próprio repositório desde outubro de 2026.

---

## 🤝 Quer ajudar?

Sua contribuição é muito bem-vinda!

1. **Configure o projeto**  
   Veja a [seção de Como começar](#-como-começar) para saber como fazer fork e clonar o repositório.

2. **Crie um novo branch** a partir de `main`, onde todo o desenvolvimento acontece
```bash
git checkout -b feature/nome-da-sua-funcionalidade
```

3. **Faça suas alterações**  
   Implemente as melhorias ou correções.

4. **Comite e envie para o repositório**
```bash
git add .
git commit -m "Descreva suas alterações"
git push origin feature/nome-da-sua-funcionalidade
```

5. **Abra um Pull Request**  
   Vá até seu fork no GitHub e clique em **Compare & pull request** para enviar suas alterações para revisão, para `main`.

Certifique-se de que seu código siga nossas convenções de codificação e inclua os testes ou atualizações de documentação relevantes quando apropriado.
O [CONTRIBUTING.md](CONTRIBUTING.md) (em inglês) detalha as convenções, as verificações que cada
pull request precisa passar e como executá-las na sua máquina antes de enviar.

---

## ❓ FAQ

### 📱 O Kalulu está disponível para dispositivos móveis?

Sim! Kalulu está disponível para:

- [![Android](https://img.shields.io/badge/PlayStore-Kalulu-green?logo=google-play)](https://play.google.com/store/apps/details?id=org.godotengine.kalulu)
- [![iOS](https://img.shields.io/badge/AppStore-Kalulu-blue?logo=apple)](https://apps.apple.com/fr/app/kalulu-education/id1639075967)

### 💻 O Kalulu está disponível no desktop?

Sim! Versões para Windows, Mac e Linux estão disponíveis na seção [Releases](https://github.com/Excello-Recherche-Education/Kalulu-Frontend/releases).

### 🌐 O Kalulu está disponível diretamente na web?

Estamos trabalhando nisso, fique ligado!

---

## 🔗 Repositórios relacionados

| Repositório | Descrição |
|---|---|
| [Kalulu-Languages](https://github.com/Excello-Recherche-Education/Kalulu-Languages) | Pacotes de dados linguísticos (francês, espanhol, português etc.) |
| [Kalulu-ProfTool](https://github.com/Excello-Recherche-Education/Kalulu-ProfTool) | Editor de pacotes de idioma — cria os pacotes que o jogo usa: correspondências grafema-fonema, palavras, frases, lições, gravações |
| [Kalulu-Languages-Checker](https://github.com/Excello-Recherche-Education/Kalulu-Languages-Checker) | Ferramenta web para voluntários ouvirem as gravações de um pacote de idioma e apontarem problemas |
| [Kalulu-Booklets](https://github.com/Excello-Recherche-Education/Kalulu-Booklets) | Gerador dos livretos de leitura para imprimir, que acompanham as lições do jogo |
| [Kalulu-Manuals](https://github.com/Excello-Recherche-Education/Kalulu-Manuals) | Gerador dos guias de uso, um por idioma |
| [Kalulu-Fonts](https://github.com/Excello-Recherche-Education/Kalulu-Fonts) | Todas as fontes do Kalulu, montadas neste repositório como `fonts/` |
| Kalulu-Backend *(ainda não é público)* | API serverless — autenticação, sincronização, painéis e gestão de dados |
| Kalulu-Language-Lambda *(ainda não é público)* | Pipeline que processa os pacotes de idioma e atualiza o banco de dados |
