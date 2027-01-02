# Encoche

L'encoche du MacBook devient une petite Dynamic Island : musique en cours, volume de chaque app, batteries, minuteur, et une étagère pour garder des fichiers sous la main.

<img src="apercu.png" width="480" alt="Encoche ouverte sur le lecteur">

## Il te faut

- un MacBook **avec une encoche** ;
- **macOS 14.2** ou plus récent, macOS 27 compris (menu Pomme → À propos de ce Mac). C'est la même app pour toutes les versions.

## Installer

1. Ouvre l'app **Terminal**, colle cette ligne et appuie sur Entrée :

   ```bash
   zsh -c "$(curl -fsSL https://raw.githubusercontent.com/JuiceMat/why-mac-got-a-notch-if-we-aint-usin-it/main/installer.sh)"
   ```

2. Si macOS parle de la clé « Encoche », entre le mot de passe de ta session, puis clique sur **Toujours autoriser**.

C'est tout : la ligne télécharge l'app, l'installe et l'ouvre. Une petite note de musique apparaît dans la barre des menus.

**Tu préfères lire avant de lancer ?** Le script est [ici](installer.sh). Tu peux aussi télécharger **Encoche.zip** depuis la [dernière version](../../releases/latest), l'ouvrir, puis lancer `zsh ~/Downloads/Encoche/installer.sh`.

## Ton certificat à toi

À la première installation, ton Mac fabrique son propre certificat et signe l'app avec. Tu n'as aucun code à inventer ni à recopier.

- **À quoi il sert :** macOS reconnaît l'app d'une version à l'autre et garde les autorisations que tu as données.
- **Où il est :** dans ton trousseau, sous le nom « Encoche ». Sa clé n'est jamais envoyée et ne peut pas être exportée. Il n'y a aucun certificat dans ce dépôt ni dans le fichier téléchargé.
- **Ce qu'il ne fait pas :** il n'accorde aucune autorisation à ta place, et Apple n'a pas vérifié l'app. Tout le code est ici : tu peux le lire avant d'installer.

Ne le supprime pas tant que tu utilises Encoche, sinon macOS te redemandera tout.

## Les autorisations demandées

| Autorisation | À quoi elle sert | Si tu refuses |
| --- | --- | --- |
| Audio du système | Les vagues suivent la musique (sur macOS 27, des morceaux d'Apple Music peuvent rester inaudibles pour Encoche : les vagues ondulent alors sans suivre le son), et le volume se règle app par app. Rien n'est enregistré. | Les vagues bougent sans suivre le son, et certains volumes ne se règlent pas. |
| Bluetooth | Annoncer tes AirPods quand tu ouvres leur boîtier et les appareils qui se connectent, et afficher la batterie de ton iPhone à proximité. Son nom doit contenir « iPhone » (Réglages > Général > Informations). | Pas d'annonce des AirPods ni des appareils connectés, ni de batterie d'iPhone. |
| Accessibilité (facultatif) | Ranger l'encoche quand les menus d'une app passent dessous. Demandée seulement si tu coches « Ranger si les menus passent dessous » dans le menu de la note de musique. | L'encoche peut cacher un menu. |

## Confidentialité et sécurité

- **Rien n'est envoyé.** Pas de compte, pas de statistiques, pas de publicité. Une seule connexion est possible : télécharger la pochette d'un morceau sur les serveurs de Spotify, si macOS ne la fournit pas.
- **Rien n'est enregistré.** Le son sert à animer les vagues et à régler le volume, puis il est oublié aussitôt.
- **Ce qui reste sur ton Mac :** les volumes choisis, les raccourcis vers les fichiers de l'étagère et l'identifiant Bluetooth de ton iPhone.
- **L'app est protégée** contre l'ajout de code par un autre programme, et vérifie ses propres fichiers avant de s'en servir.
- **Ne la télécharge que depuis ce dépôt.** Une copie trouvée ailleurs peut avoir été modifiée.

## S'en servir

- **Ouvrir :** passe la souris sur l'encoche.
- **Changer de page :** glisse à deux doigts vers la gauche ou la droite. Il y a Lecture, Sources, Sortie et Étagère.
- **Au clavier :** Contrôle + Commande + E ouvre et ferme l'encoche, dans toutes les apps.
- **Minuteur :** en bas de la page Sortie. Le temps restant s'affiche à côté de l'encoche fermée. Il s'arrête si tu quittes Encoche.
- **Ranger ou ressortir l'encoche :** double-clique dessus.
- **Garder un fichier :** glisse-le sur l'encoche, puis ressors-le où tu veux. Il ne bouge pas de son dossier d'origine.
- **Musique :** Apple Music, Spotify et les sites de musique comme Deezer. Les vidéos du navigateur se règlent sur la page Sources.

L'app s'ouvre toute seule au démarrage du Mac. Pour changer ça ou la quitter, clique sur la note de musique dans la barre des menus.

## Mettre à jour

Colle de nouveau la ligne d'installation. Ton certificat et tes réglages sont gardés.

## Désinstaller

Décoche « Ouvrir au démarrage du Mac » dans le menu de la note de musique, quitte Encoche, puis mets-la à la corbeille. Tu peux aussi supprimer le certificat « Encoche » dans l'app Trousseaux d'accès.

## Bon à savoir

- **L'installateur** a été essayé dans un environnement de test, pas encore sur un autre Mac.
- **L'app** a été essayée sur un seul Mac, sous macOS 26, mais elle est compatible avec tous les autres MacBook qui ont une encoche, à partir de macOS 14.2 :
  - MacBook Pro 14 et 16 pouces : puces M1 Pro et M1 Max, puis tous les modèles suivants ;
  - MacBook Air : puce M2, puis tous les modèles suivants.
