<img src="../../../packaging/Brand/companion-chat-icon.svg" width="104" alt="">

# Companion Chat

**Le chat compagnon de ChatGPT Classic est de retour**

[English](../../../README.md) · [Русский](../ru/README.md) · [Deutsch](../de/README.md) · **Français** · [简体中文](../zh-Hans/README.md)

Depuis n’importe quelle app sur votre Mac, appuyez sur `⌥Space` pour ouvrir ChatGPT et commencer à écrire. La fenêtre reste au-dessus de l’app que vous utilisez. Appuyez à nouveau sur le raccourci lorsque la fenêtre est active pour la masquer et rendre le focus à l’app précédente.

<img src="../../media/chat-window-dark.png" width="400" alt="Fenêtre flottante de ChatGPT dans Companion Chat en thème sombre.">

## Prise en main

Ouvrez Companion Chat et connectez-vous à votre compte dans la fenêtre. Une fois connecté, accédez à la discussion avec le raccourci clavier ou depuis l’icône de Companion Chat dans la barre des menus de macOS.

| Raccourci par défaut | Action |
| --- | --- |
| `⌥Space` | Ouvrir ChatGPT |
| `⌥⇧Space` | Ouvrir Codex sur le web |

ChatGPT et Codex gardent chacun leur page ouverte et partagent la même session de connexion. Vous pouvez modifier les raccourcis dans les réglages.

## Fonctionnalités

- La fenêtre s’ouvre sur l’écran de votre choix ou sur celui où se trouve le pointeur. Vous pouvez régler sa taille et son emplacement et lui faire mémoriser vos ajustements manuels.
- Réglez séparément la position de la barre de commandes, l’effet d’apparition et la durée de l’animation de masquage. L’apparence peut suivre le réglage système ou utiliser le thème clair ou sombre.
- L’interface est disponible en russe, anglais, allemand, français et chinois simplifié. Avec le réglage système, l’app choisit une langue prise en charge parmi les langues préférées de macOS.

<img src="../../media/settings-window-dark-fr.png" width="680" alt="Onglet Fenêtre des réglages de Companion Chat en thème sombre, avec les options d’emplacement, de taille, d’animation et de discussion.">

## Installation et compilation

Companion Chat nécessite macOS 13 ou une version ultérieure. Le binaire universel prend en charge les Mac équipés d’une puce Apple Silicon ou Intel.

Dans [Releases](https://github.com/DiegoV71/Companion-Chat/releases), choisissez le ZIP, le PKG ou le DMG. Décompressez le ZIP ou ouvrez le DMG, puis déplacez `Companion Chat.app` dans le dossier Applications. Le PKG installe l’application dans `/Applications`.

Pour compiler depuis les sources, vous avez besoin de Xcode ou des Command Line Tools avec Swift 5.9 ou une version ultérieure. Exécutez ces commandes depuis la racine du dépôt.

```bash
./scripts/build-app.sh
open ".build/Companion Chat.app"
```

[Compiler l’archive universelle et préparer une publication](releasing.md)

## Connexion

Companion Chat ouvre `chatgpt.com` dans le moteur WebKit de macOS. Vous vous connectez sur la page de ChatGPT et la session est conservée dans le stockage WebKit persistant de l’app. Pour l’utilisation courante, il suffit de Companion Chat et d’un compte ChatGPT. Si l’app ChatGPT pour Mac est installée, vous pouvez y ouvrir la conversation.

Les fonctions et les méthodes de connexion disponibles dépendent de ChatGPT et du fournisseur d’identité choisi. La connexion avec une clé d’accès comme seule méthode d’authentification reste à vérifier.

Companion Chat est un projet indépendant de Pavel Kuznetsov. ChatGPT et Codex sont des produits d’OpenAI.

[Spécification fonctionnelle](../../../openspec/specs/companion-chat/spec.md)
