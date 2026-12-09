# `create-user-sftp.sh` — Création d'un compte SFTP chrooté

Emplacement : [`Scripts/Users/create-user-sftp.sh`](../Scripts/Users/create-user-sftp.sh)

Crée (ou réutilise) un compte Linux et lui donne un accès **SFTP uniquement**, enfermé dans un chroot et limité à un seul répertoire du serveur (par exemple le dossier d'un site web).

## Prérequis

- Debian / Ubuntu, exécution en **root** (`sudo`)
- Paquets `openssh-server` et `acl` : installés automatiquement si absents

## Usage

```bash
sudo ./Scripts/Users/create-user-sftp.sh <username> <répertoire_autorisé>
```

**Exemple :**

```bash
sudo ./Scripts/Users/create-user-sftp.sh client1 /var/www/client1
```

## Organisation

| Élément | Valeur |
|---|---|
| Base des chroots | `/srv/sftp` |
| Chroot de l'utilisateur | `/srv/sftp/<username>` |
| Point de montage | `/srv/sftp/<username>/site` |
| Répertoire vu en SFTP | `/site` |
| Droits | ACL `rwX` sur le répertoire autorisé |

Le répertoire autorisé est monté en **bind mount** dans le chroot (montage persistant via `/etc/fstab`), et un bloc `Match User` est ajouté à `/etc/ssh/sshd_config` entre les balises :

```
# BEGIN SFTP USER <username>
...
# END SFTP USER <username>
```

## Étapes réalisées

1. Vérifie les droits root, la validité du nom d'utilisateur et du répertoire (refus de `/` et des chemins contenant des espaces).
2. Installe `acl` et `openssh-server` si nécessaire.
3. Crée le compte (sans répertoire home) s'il n'existe pas, puis demande le mot de passe.
4. Crée l'arborescence du chroot (propriété `root:root`, droits `755`, exigés par OpenSSH).
5. Applique les ACL d'accès et les ACL par défaut pour l'utilisateur sur le répertoire autorisé.
6. Monte le répertoire en bind dans le chroot et ajoute l'entrée dans `/etc/fstab`.
7. Refuse de continuer si un bloc `Match User` existe déjà pour ce compte.
8. Sauvegarde `sshd_config` (`sshd_config.backup.<horodatage>`) et ajoute le bloc `Match User` (`internal-sftp`, pas de TTY ni de forwarding).
9. Valide la configuration avec `sshd -t` (restauration automatique de la sauvegarde en cas d'erreur) puis recharge SSH.

## Connexion

```bash
sftp client1@IP_DU_SERVEUR
```

## Remarques

- Pour annuler : [`delete-user-sftp.sh`](delete-user-sftp.md).
- En cas d'échec avant l'étape 8, le compte, les ACL et le montage déjà créés restent en place : les supprimer manuellement ou relancer le script après correction.
- Les sauvegardes de `sshd_config` s'accumulent à chaque exécution ; pensez à les nettoyer.
