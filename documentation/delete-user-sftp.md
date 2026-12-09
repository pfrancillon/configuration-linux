# `delete-user-sftp.sh` — Suppression d'un compte SFTP chrooté

Emplacement : [`Scripts/Users/delete-user-sftp.sh`](../Scripts/Users/delete-user-sftp.sh)

Supprime un compte créé par [`create-user-sftp.sh`](create-user-sftp.md), **sans supprimer les fichiers du répertoire autorisé**.

## Prérequis

- Exécution en **root** (`sudo`)
- Le compte doit avoir été créé par `create-user-sftp.sh` (présence du bloc `# BEGIN/END SFTP USER <username>` dans `sshd_config` et de l'entrée de montage dans `/etc/fstab`)

## Usage

```bash
sudo ./Scripts/Users/delete-user-sftp.sh <username>
```

**Exemple :**

```bash
sudo ./Scripts/Users/delete-user-sftp.sh client1
```

## Étapes réalisées

1. Vérifie les droits root, l'existence du compte et la présence du bloc SFTP dans `sshd_config`.
2. Retrouve le répertoire autorisé à partir de `/etc/fstab`.
3. Demande une confirmation (`oui` pour continuer).
4. Sauvegarde `sshd_config` et `/etc/fstab` (`*.backup.<horodatage>`).
5. Retire les ACL de l'utilisateur, démonte le bind mount et supprime l'entrée `fstab`.
6. Supprime le bloc `Match User`, valide avec `sshd -t` (restauration de `sshd_config` et `fstab` en cas d'erreur) et recharge SSH.
7. Supprime le compte Linux et le répertoire chroot `/srv/sftp/<username>`.

## Remarques

- Un compte configuré manuellement (sans les balises `# BEGIN/END SFTP USER`) n'est pas modifié.
- En cas d'échec de `sshd -t`, les fichiers sont restaurés mais le répertoire a pu être démonté : le remonter avec `mount -a`.
- Les sauvegardes de `sshd_config` et `fstab` s'accumulent ; pensez à les nettoyer.
