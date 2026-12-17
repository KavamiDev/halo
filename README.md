# Halo

Petite app macOS de barre de menu qui **assombrit tout l'écran sauf une zone autour de la souris**. Pratique contre les regards indiscrets : toi tu lis ce qui est sous ton curseur, le reste de l'écran est sombre et difficile à lire de loin ou de côté.

- Zone claire qui suit la souris, avec un fondu progressif vers le sombre
- Très léger : 0 % de CPU au repos, quasiment aucun coût GPU
- Réglages : rayon, largeur du fondu, niveau d'assombrissement
- Raccourci global **⌃⌥H** (Ctrl + Option + H) pour activer / désactiver
- Les clics passent à travers le voile, tout s'utilise normalement
- 100 % local, aucune autorisation requise

## Installation

Il faut un Mac sous macOS 13 ou plus récent, et les outils de développement d'Apple (`xcode-select --install` s'ils ne sont pas déjà là).

```bash
git clone https://github.com/KavamiDev/halo.git
cd halo
./install.sh
```

L'app est compilée sur ton Mac, copiée dans `~/Applications/Halo.app` et lancée. Une icône en cercle pointillé apparaît dans la barre de menu.

## Utilisation

- **⌃⌥H** : activer / désactiver le voile
- Icône de la barre de menu › **Réglages…** : rayon, fondu, assombrissement (appliqués en direct, gardés entre deux lancements)
- Icône › **Quitter Halo**

Pour la lancer à chaque démarrage : Réglages Système › Général › Ouverture › **Ouvrir à la connexion** › **+** › `Halo.app`.

## Mise à jour

```bash
cd halo
git pull
./install.sh
```

## Désinstallation

```bash
./uninstall.sh
```

## Limites

Halo est un voile logiciel : il gêne la lecture à distance ou de côté, mais ne remplace pas un filtre de confidentialité physique. Monte l'assombrissement si tu veux plus de discrétion.

## Licence

MIT
