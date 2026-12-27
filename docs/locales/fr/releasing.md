# Préparer une publication de Companion Chat

[English](../../releasing.md) · [Русский](../ru/releasing.md) · [Deutsch](../de/releasing.md) · **Français** · [简体中文](../zh-Hans/releasing.md)

## Publier depuis `main`

Un push sur une branche de publication telle que `release/1.2.0` ne lance pas le workflow. Pour vérifier le commit choisi, ouvrez une pull request ou lancez **Build Companion Chat** manuellement sur cette branche en laissant `publish_release` désactivé. Vérifiez la version calculée par GitVersion et les [notes de version](../../release-notes/1.2.0.md) (en russe).

Après validation, fusionnez la branche dans `main`. Vérifiez que la compilation sur `main` réussit et indique la version attendue. Après approbation, lancez **Build Companion Chat** sur ce même commit avec `publish_release` activé et `release_tag` vide. La CI crée le tag (par exemple `v1.2.0`) et publie la version.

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

Vérifiez le ZIP avec le manifeste correspondant à la version d’`Info.plist`.

```bash
app_version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' packaging/Info.plist)"
(
  cd .build/release
  shasum -a 256 -c "Companion-Chat-${app_version}-macos-universal.zip.sha"
)
```

Pour une compilation de débogage, lancez `./scripts/build-app.sh debug`. Les deux configurations locales produisent `.build/Companion Chat.app`. Pour tester les autorisations macOS avec la même identité de signature entre les compilations, définissez `COMPANION_CHAT_DEV_SIGNING_IDENTITY` ou le réglage Git local `companionChat.devSigningIdentity`. Sans identité configurée, l’app locale reçoit une signature ad hoc. Utilisez un compte de test pour la connexion et des données de test pour les captures publiques.

## Publier une version sur GitHub

GitVersion calcule la version à partir de l’historique Git et des tags. GitHub Actions utilise le numéro d’exécution du workflow comme numéro de build. Une fois la publication approuvée, lancez **Build Companion Chat** sur `main` avec `publish_release` activé et `release_tag` vide. L’envoi d’un tag `vX.Y.Z` correspondant peut aussi déclencher la publication. La CI envoie les quatre fichiers de compilation et le fichier signé `appcast.xml`, puis publie la version stable. L’app récupère ce fichier depuis la dernière version stable. La CI complète les notes générées par GitHub avec les commits depuis le précédent tag stable.

La fusion d’une pull request dans `main` lance la compilation habituelle sans publier de version. Pour les envois sur `main`, les pull requests et les exécutions manuelles sans `publish_release`, les quatre fichiers sont enregistrés dans un artefact GitHub Actions. Lors d’une compilation manuelle, vous pouvez choisir `macos-26-intel` (par défaut) ou `macos-26`. Pour compiler le commit d’un tag existant, indiquez ce tag dans `release_tag`.

## Signer et vérifier les mises à jour

Créez une paire de clés EdDSA avec `generate_keys` de Sparkle 2.11 et exportez la clé privée dans un fichier protégé à l’aide de `generate_keys -x <private-key-file>`. Placez la clé publique dans la variable de dépôt GitHub Actions `SPARKLE_PUBLIC_ED_KEY` et le texte Base64 exporté dans le secret `SPARKLE_PRIVATE_ED_KEY`. Utilisez la même paire de clés pour les prochaines versions et conservez-en une copie en lieu sûr. [Documentation Sparkle](https://sparkle-project.org/documentation/)

Pour activer les mises à jour dans une version empaquetée en local, transmettez `SPARKLE_PUBLIC_ED_KEY` et `SPARKLE_PRIVATE_ED_KEY` à `scripts/package-release.sh`. Sans clé publique, les mises à jour sont désactivées. L’app porte une signature ad hoc. Les mises à jour Sparkle sont signées séparément avec la clé EdDSA. Le PKG est dépourvu de signature Developer ID et les fichiers ne sont pas notariés.

Installez manuellement la première version avec Sparkle si votre version actuelle ne gère pas les mises à jour. Dans une version antérieure équipée de Sparkle, ouvrez **Réglages → À propos → Mises à jour** et cliquez sur **Rechercher des mises à jour…**. Cette section permet aussi de régler la recherche et l’installation automatiques. Vérifiez que la mise à jour téléchargée en arrière-plan s’installe à la fermeture de l’app et que les réglages et la session ChatGPT sont conservés après le redémarrage.
