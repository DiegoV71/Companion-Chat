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

## Publier une version sur GitHub

En CI, GitVersion calcule la version à partir de l’historique Git complet et de ses tags. Le workflow écrit cette version dans `Info.plist` avant la compilation. L’empaquetage local utilise la version indiquée dans `Info.plist`.

Pour publier une version, lancez **Build Companion Chat** sur `main` avec `publish_release` activé. Après avoir vérifié les quatre fichiers, le workflow crée le tag `vX.Y.Z` sur le commit compilé et publie la version avec ces fichiers. L’envoi d’un tag valide correspondant à une version stable publie aussi la version. La CI complète les notes de version générées par GitHub avec la liste des commits depuis le précédent tag stable.

Lors d’un envoi sur `main`, d’une pull request ou d’une exécution manuelle avec `publish_release` désactivé, les fichiers sont uniquement enregistrés dans un artefact GitHub Actions. Lors d’une compilation manuelle, vous pouvez choisir `macos-26-intel` (par défaut) ou `macos-26`. Pour compiler le commit d’un tag existant, saisissez ce tag, par exemple `v1.0.0`, dans `release_tag`.

L’application porte une signature ad hoc. Le PKG est dépourvu de signature Developer ID, et les fichiers ne sont pas notariés.
