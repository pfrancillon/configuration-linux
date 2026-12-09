# `create-vsftpd-user.sh` — Création d'un compte FTP (vsftpd)

Emplacement : [`Scripts/Users/create-vsftpd-user.sh`](../Scripts/Users/create-vsftpd-user.sh)

Crée un compte Linux destiné à **vsftpd**, sans shell de connexion, avec son propre répertoire FTP.

## Prérequis

- Exécution en **root** (`sudo`)
- vsftpd installé et configuré séparément (le script ne modifie pas `/etc/vsftpd.conf`). Selon la configuration PAM, `/usr/sbin/nologin` doit figurer dans `/etc/shells` pour que le compte puisse se connecter.

## Usage

```bash
sudo ./Scripts/Users/create-vsftpd-user.sh <utilisateur>
```

**Exemple :**

```bash
sudo ./Scripts/Users/create-vsftpd-user.sh client1
```

## Organisation

| Élément | Valeur |
|---|---|
| Base des répertoires | `/data/ftp` (`root:root`, `755`) |
| Répertoire de l'utilisateur | `/data/ftp/<utilisateur>` (`<utilisateur>:ftpusers`, `750`) |
| Groupe | `ftpusers` |
| Shell | `/usr/sbin/nologin` |

## Étapes réalisées

1. Vérifie les droits root et refuse si l'utilisateur existe déjà.
2. Crée le groupe `ftpusers` s'il n'existe pas.
3. Crée `/data/ftp` avec la propriété `root:root` et les droits `755`.
4. Crée l'utilisateur avec `/data/ftp/<utilisateur>` comme home, le shell `nologin` et le groupe `ftpusers`.
5. Demande le mot de passe.
6. Applique la propriété `<utilisateur>:ftpusers` et les droits `750` sur le répertoire.
7. Affiche les informations de connexion.

## Remarques

- L'adresse affichée en fin de script est la première IP du serveur (`hostname -I`). Pour en afficher une autre (IP publique derrière un NAT, nom DNS…), définir `FTP_HOST` :

  ```bash
  sudo FTP_HOST=ftp.exemple.fr ./Scripts/Users/create-vsftpd-user.sh client1
  ```
- Il n'existe pas de script de suppression : `sudo userdel -r <utilisateur>` supprime le compte et son répertoire.
