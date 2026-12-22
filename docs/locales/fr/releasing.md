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

En CI, GitVersion calcule la version à partir de l’historique Git et des tags. GitHub Actions utilise le numéro d’exécution du workflow comme numéro de build. Envoyez le tag correspondant `vX.Y.Z` ou lancez **Build Companion Chat** sur `main` avec `publish_release` activé et `release_tag` vide. Le workflow publie une version stable après le chargement des quatre fichiers de compilation et du fichier signé `appcast.xml`. L’app récupère ce fichier depuis la dernière version stable. La CI complète les notes de version générées par GitHub avec la liste des commits depuis le précédent tag stable.

Pour les envois sur `main`, les pull requests et les exécutions manuelles sans `publish_release`, les quatre fichiers sont enregistrés dans un artefact GitHub Actions. Lors d’une compilation manuelle, vous pouvez choisir `macos-26-intel` (par défaut) ou `macos-26`. Pour compiler le commit d’un tag existant, indiquez ce tag dans `release_tag`.

## Signer et vérifier les mises à jour

Créez une paire de clés EdDSA avec `generate_keys` de Sparkle 2.11 et exportez la clé privée dans un fichier protégé à l’aide de `generate_keys -x <private-key-file>`. Placez la clé publique dans la variable de dépôt GitHub Actions `SPARKLE_PUBLIC_ED_KEY` et le texte Base64 exporté dans le secret `SPARKLE_PRIVATE_ED_KEY`. Utilisez la même paire de clés pour les prochaines versions et conservez-en une copie en lieu sûr. [Documentation Sparkle](https://sparkle-project.org/documentation/)

Pour activer les mises à jour dans une version empaquetée en local, transmettez `SPARKLE_PUBLIC_ED_KEY` et `SPARKLE_PRIVATE_ED_KEY` à `scripts/package-release.sh`. Sans clé publique, les mises à jour sont désactivées. L’app porte une signature ad hoc. Les mises à jour Sparkle sont signées séparément avec la clé EdDSA. Le PKG est dépourvu de signature Developer ID et les fichiers ne sont pas notariés.

Installez manuellement la première version avec Sparkle si votre version actuelle ne gère pas les mises à jour. Dans une version antérieure équipée de Sparkle, ouvrez **Réglages → À propos → Mises à jour** et cliquez sur **Rechercher des mises à jour…**. Cette section permet aussi de régler la recherche et l’installation automatiques. Vérifiez que la mise à jour téléchargée en arrière-plan s’installe à la fermeture de l’app et que les réglages et la session ChatGPT sont conservés après le redémarrage.
