<img src="../../../packaging/Brand/companion-chat-icon.svg" width="104" alt="">

# Companion Chat

**Le chat compagnon de ChatGPT Classic est de retour**

[English](../../../README.md) · [Русский](../ru/README.md) · [Deutsch](../de/README.md) · **Français** · [简体中文](../zh-Hans/README.md)

> Cette branche documente la future version 1.2.0. Les versions déjà publiées sont disponibles sur la [page des versions](https://github.com/DiegoV71/Companion-Chat/releases).
>
> [Brouillon des notes de version](../../release-notes/1.2.0.md) (en russe)

Depuis n’importe quelle app sur votre Mac, appuyez sur `⌥Space` pour ouvrir ChatGPT et commencer à écrire. La fenêtre reste au-dessus de l’app que vous utilisez. Appuyez à nouveau sur le raccourci lorsque la fenêtre est active pour la masquer et rendre le focus à l’app précédente.

<img src="../../media/chat-window-dark.png" width="400" alt="Fenêtre flottante de ChatGPT dans Companion Chat en thème sombre.">

## Prise en main

Ouvrez Companion Chat et connectez-vous à votre compte dans la fenêtre. Une fois connecté, accédez à la discussion avec le raccourci clavier ou depuis l’icône de Companion Chat dans la barre des menus de macOS.

| Raccourci par défaut | Action |
| --- | --- |
| `⌥Space` | Ouvrir ChatGPT |
| `⌥⇧Space` | Ouvrir Codex sur le web |
| `⌃⇧D` | Lancer la dictée dans la fenêtre ChatGPT active |

ChatGPT et Codex gardent chacun leur page ouverte et partagent la même session de connexion. Vous pouvez modifier les raccourcis globaux dans les réglages. Pour la dictée, utilisez la touche physique `D` avec Ctrl et Maj, quelle que soit la disposition du clavier. Autorisez ChatGPT à utiliser le microphone au premier accès et confirmez l’autorisation macOS si elle est demandée. Dans **Réglages → Général → Microphone**, vous pouvez activer l’annulation de l’écho pour la dictée. Désactivée par défaut, elle peut retarder le début de l’enregistrement.

Pour l’insertion automatique, choisissez **Autoriser l’accès…** dans **Réglages → Général** et accordez à Companion Chat l’autorisation Accessibilité de macOS. À partir de macOS 27.3, cliquez sur **+** pour sélectionner l’app dans la liste des demandes récentes. Activez ensuite **Insérer la sélection à l’ouverture**. L’option est désactivée par défaut.

Sélectionnez du texte dans une app compatible, puis appuyez sur `⌥Space`. Le texte est inséré sans mise en forme dans la dernière fenêtre ChatGPT utilisée, avec ses sauts de ligne. Si vous avez déjà un brouillon, le texte est ajouté à la fin sur une nouvelle ligne. Vous pouvez le modifier avant de l’envoyer. L’insertion laisse le presse-papiers intact. Si l’app ne rend pas la sélection accessible, le brouillon reste inchangé.

## Fonctionnalités

- La fenêtre s’ouvre sur l’écran de votre choix ou sur celui où se trouve le pointeur. Vous pouvez régler sa taille et son emplacement et lui faire mémoriser vos ajustements manuels.
- Ouvrez d’autres fenêtres de chat et ancrez-les aux coins, au centre de l’écran ou près d’une autre fenêtre de chat. Un contour indique la position d’ancrage. Maintenez `⌥` pendant le déplacement pour placer la fenêtre librement.
- Cliquez avec le bouton droit sur **Nouvelle instance** pour ouvrir une discussion temporaire ChatGPT dans une nouvelle fenêtre avec un effet de verre. L’opacité du contenu est de 80 %.
- Si le chat visible est affiché en bas de la conversation, il suit la réponse en cours même quand vous travaillez dans une autre app. Faites défiler vers le haut pour interrompre le suivi, puis revenez en bas pour le reprendre.
- Quand Companion Chat détecte la visionneuse d’images de ChatGPT, il agrandit la fenêtre de discussion actuelle et la centre sur l’écran. Quand vous fermez la visionneuse, la fenêtre retrouve sa taille et sa position initiales.
- Réglez séparément la position de la barre de commandes, l’effet d’apparition et la durée de l’animation de masquage. L’apparence peut suivre le réglage système ou utiliser le thème clair ou sombre.
- L’interface est disponible en russe, anglais, allemand, français et chinois simplifié. Avec le réglage système, l’app choisit une langue prise en charge parmi les langues préférées de macOS.

<img src="../../media/settings-window-dark-fr.png" width="680" alt="Onglet Fenêtre des réglages de Companion Chat en thème sombre, avec les options d’emplacement, de taille, d’animation et de discussion.">

## Scripts de page

Dans **Réglages → Scripts de page**, vous pouvez compacter le champ de saisie et la discussion, ajouter un raccourci vers le début d’une réponse ou masquer la barre latérale de ChatGPT. Le script intégré **Zone de saisie jusqu’aux bords** est activé par défaut. Sur la page d’accueil et dans les discussions, il supprime les marges sur les côtés et sous la zone de saisie.

Sélectionnez **Ajouter un script…**, choisissez un fichier `.js` de confiance, puis activez-le. Les scripts personnalisés sont désactivés par défaut. Le menu **…** permet d’ouvrir le dossier des scripts ou d’actualiser la liste après une modification manuelle.

[API et exemples de scripts de page](../../page-scripts.md)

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
