# Encoche

**Donne enfin une utilité à l'encoche de ton MacBook.** Passe la souris dessus : elle s'ouvre comme la Dynamic Island de l'iPhone, avec ta musique, tes batteries, un minuteur et tes fichiers sous la main.

Gratuit, sans compte et sans pub.

<img src="apercu.png" width="480" alt="Encoche ouverte : pochette, titre, boutons de lecture, batteries de l'iPhone et des AirPods">

## Ce que ça fait

- 🎵 **Ta musique :** pochette, titre et boutons de lecture, avec des vagues qui bougent au rythme du son. Marche avec Apple Music, Spotify et les sites comme Deezer.
- 🔊 **Le volume de chaque app :** baisse une vidéo sans toucher à ta musique.
- 🎧 **Tes AirPods :** leur batterie s'affiche dès que tu ouvres le boîtier.
- 🔋 **Tes batteries :** celles de ton iPhone et de tes accessoires, avec une alerte quand elles sont faibles.
- ⏱️ **Un minuteur :** le temps restant s'affiche à côté de l'encoche.
- 📁 **Une étagère à fichiers :** dépose un fichier sur l'encoche, reprends-le plus tard où tu veux.

## Installer

Il te faut un **MacBook avec une encoche** et **macOS 14.2 ou plus récent**, macOS 27 compris.

1. Ouvre l'app **Terminal** (Commande + Espace, puis tape « Terminal »).
2. Colle cette ligne et appuie sur Entrée :

   ```bash
   zsh -c "$(curl -fsSL https://raw.githubusercontent.com/JuiceMat/clean-notchito/main/installer.sh)"
   ```

3. Si macOS parle de la clé « Encoche », entre le mot de passe de ta session, puis clique sur **Toujours autoriser**.

C'est prêt ! Une petite note de musique apparaît dans la barre des menus, et l'app s'ouvrira toute seule au démarrage du Mac.

**Pour mettre à jour**, colle la même ligne. Tes réglages sont gardés.

## S'en servir

| Tu veux… | Fais ça |
| --- | --- |
| Ouvrir l'encoche | Passe la souris dessus, ou Contrôle + Commande + E |
| Changer de page | Glisse à deux doigts vers la gauche ou la droite |
| Lancer un minuteur | Va en bas de la page Sortie |
| Garder un fichier | Glisse-le sur l'encoche : il reste aussi dans son dossier |
| Ranger ou ressortir l'encoche | Double-clique dessus |
| Régler ou quitter l'app | Clique sur la note de musique, dans la barre des menus |

## Questions fréquentes

**Pourquoi macOS me demande des autorisations ?**
Tu peux toutes les refuser, l'app marche quand même :

| Autorisation | À quoi elle sert | Si tu refuses |
| --- | --- | --- |
| Audio du système | Faire bouger les vagues au rythme du son et régler le volume de chaque app | Les vagues ne suivent pas le son, et certains volumes ne se règlent pas |
| Bluetooth | Annoncer tes AirPods et tes appareils, et lire la batterie de ton iPhone | Pas d'annonces, ni de batterie d'iPhone |
| Automatisation | Afficher et contrôler Apple Music et Spotify | Certains boutons et le volume de ces apps peuvent ne pas marcher |
| Accessibilité (facultatif) | Ranger l'encoche quand un menu passe dessous, si tu coches cette option | L'encoche peut cacher un menu |

**Est-ce que l'app m'écoute ou envoie mes données ?**
Non. Rien n'est enregistré ni envoyé : pas de compte, pas de statistiques. Une seule connexion est possible : télécharger la pochette d'un morceau chez Spotify, si macOS ne la fournit pas.

**Les vagues ne suivent pas le rythme, c'est normal ?**
Sur macOS 27, ça peut arriver avec Apple Music : Encoche n'entend pas certains morceaux, alors les vagues bougent toutes seules.

**La batterie de mon iPhone n'apparaît pas ?**
Il doit être à proximité, et son nom doit contenir « iPhone » (sur l'iPhone : Réglages > Général > Informations).

**Mon minuteur a disparu ?**
Il s'arrête si tu quittes ou mets à jour Encoche.

**Comment la désinstaller ?**
Dans le menu de la note de musique, décoche « Ouvrir au démarrage du Mac » et quitte Encoche. Mets-la ensuite à la corbeille.

**Ça marche sur mon MacBook ?**
Oui, s'il a une encoche : MacBook Air à partir de la puce M2, MacBook Pro 14 et 16 pouces à partir des puces M1 Pro et M1 Max. L'app n'a été essayée que sur un seul Mac pour l'instant : si quelque chose cloche, essaie la [version 0.9](../../releases/tag/v0.9) ou [signale-le ici](../../issues).

## Pour les curieux

<details>
<summary><b>Lire le script ou installer à la main</b></summary>

Le script d'installation est [ici](installer.sh). Tu peux aussi télécharger **Encoche.zip** depuis la [dernière version](../../releases/latest), l'ouvrir, puis lancer `zsh ~/Downloads/Encoche/installer.sh`.

L'installateur a été essayé dans un environnement de test, pas encore sur un autre Mac.

</details>

<details>
<summary><b>Le certificat « Encoche » créé sur ton Mac</b></summary>

À la première installation, ton Mac fabrique son propre certificat et signe l'app avec. Tu n'as rien à inventer ni à recopier.

- **À quoi il sert :** macOS reconnaît l'app d'une version à l'autre et garde les autorisations que tu as données. Ne le supprime pas tant que tu utilises Encoche, sinon macOS te redemandera tout.
- **Où il est :** dans ton trousseau, sous le nom « Encoche ». Sa clé n'est jamais envoyée et ne peut pas être exportée. Il n'y a aucun certificat dans ce dépôt ni dans le fichier téléchargé.
- **Ce qu'il ne fait pas :** il n'accorde aucune autorisation à ta place, et Apple n'a pas vérifié l'app. Tout le code est ici : tu peux le lire avant d'installer.
- **Après une désinstallation :** tu peux le supprimer dans l'app Trousseaux d'accès.

</details>

<details>
<summary><b>Sécurité et confidentialité</b></summary>

- **Le son** sert à animer les vagues et à régler le volume, puis il est oublié aussitôt.
- **Ce qui reste sur ton Mac :** les volumes choisis, les raccourcis vers les fichiers de l'étagère et l'identifiant Bluetooth de ton iPhone.
- **L'app est protégée** contre l'ajout de code par un autre programme, et vérifie ses propres fichiers avant de s'en servir.
- **Ne la télécharge que depuis ce dépôt.** Une copie trouvée ailleurs peut avoir été modifiée.

</details>
