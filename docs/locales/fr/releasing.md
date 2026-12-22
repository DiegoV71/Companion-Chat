# Préparer une publication de Companion Chat

[English](../../releasing.md) · [Русский](../ru/releasing.md) · [Deutsch](../de/releasing.md) · **Français** · [简体中文](../zh-Hans/releasing.md)

## Compiler et vérifier

Sur macOS, exécutez les commandes depuis la racine du dépôt.

```bash
./scripts/build-app.sh
OPENSPEC_TELEMETRY=0 pnpm dlx @fission-ai/openspec@2.4.1 validate companion-chat --type spec --strict --no-interactive
./scripts/package-release.sh
```

Le script `scripts/package-release.sh` vérifie les architectures `arm64` et `x86_64`, signe l’application ad hoc et enregistre quatre fichiers dans `.build/release/`. Il lit le numéro de version dans le champ `CFBundleShortVersionString` de [Info.plist](../../../packaging/Info.plist).

- Le `.zip` contient l’application universelle. Le fichier `.zip.sha` fournit sa somme de contrôle SHA-256.
- Le `.pkg` installe l’application dans `/Applications`. Le `.dmg` contient l’application et un raccourci vers le dossier Applications pour l’installation par glisser-déposer.

Vérifiez la somme de contrôle depuis le dossier des fichiers générés. Voici la commande pour la version 1.0.0.

```bash
cd .build/release
shasum -a 256 -c Companion-Chat-1.0.0-macos-universal.zip.sha
```

Dans l’app compilée, testez les deux raccourcis globaux, le changement de thème et de langue dans **Général**, ainsi que l’enregistrement d’un raccourci et la gestion des conflits. Vérifiez la connexion avec un compte de test. Utilisez des captures contenant des données de test dans les contenus publics.

## Préparer un brouillon sur GitHub

Lors d’un envoi sur `main`, d’une pull request ou d’une exécution manuelle, le workflow assemble les quatre fichiers et les enregistre dans un artefact GitHub Actions. L’envoi d’un tag de version, par exemple `v1.0.0`, crée ou met à jour un brouillon de release. Le tag doit correspondre à la version indiquée dans `Info.plist`.

Pour une exécution manuelle, choisissez la branche `main`. Le runner par défaut est `macos-26-intel`. Vous pouvez sélectionner `macos-26` lors du lancement manuel. Si vous indiquez un tag existant, comme `v1.0.0`, dans le champ facultatif `release_tag`, le workflow compile le commit associé à ce tag.

Vérifiez le brouillon et les notes de version avant la publication. L’application porte une signature ad hoc. Le PKG est dépourvu de signature Developer ID, et les fichiers ne sont pas notariés.
