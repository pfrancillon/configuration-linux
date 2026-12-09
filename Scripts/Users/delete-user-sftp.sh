#!/bin/bash

set -Eeuo pipefail

# Usage: ./delete-sftp-user.sh username

if [[ $# -ne 1 ]]; then
    echo "Usage: $0 <username>"
    exit 1
fi

USERNAME="$1"

CHROOT_BASE="/srv/sftp"
CHROOT_DIR="${CHROOT_BASE}/${USERNAME}"
MOUNT_DIR="${CHROOT_DIR}/site"

SSH_CONFIG="/etc/ssh/sshd_config"
FSTAB="/etc/fstab"

# Vérification root
if [[ $EUID -ne 0 ]]; then
    echo "Erreur : ce script doit être exécuté en root."
    exit 1
fi

# Validation du nom utilisateur
if [[ ! "$USERNAME" =~ ^[a-z_][a-z0-9_-]*[$]?$ ]]; then
    echo "Erreur : nom de compte invalide."
    exit 1
fi

# Vérification du compte
if ! id "$USERNAME" >/dev/null 2>&1; then
    echo "Erreur : le compte $USERNAME n'existe pas."
    exit 1
fi

# Vérification du bloc créé par le script précédent
if ! grep -Fq "# BEGIN SFTP USER ${USERNAME}" "$SSH_CONFIG" ||
   ! grep -Fq "# END SFTP USER ${USERNAME}" "$SSH_CONFIG"; then
    echo "Erreur : bloc SFTP du compte introuvable."
    echo "Aucune suppression effectuée."
    exit 1
fi

# Retrouver le répertoire source à partir de fstab
AUTHORIZED_DIR=""

if [[ -f "$FSTAB" ]]; then
    while read -r SRC DST REST; do
        if [[ "$DST" == "$MOUNT_DIR" ]]; then
            AUTHORIZED_DIR="$SRC"
            break
        fi
    done < <(awk '!/^[[:space:]]*#/ && NF >= 3 {print $1, $2, $3}' "$FSTAB")
fi

if [[ -z "$AUTHORIZED_DIR" ]]; then
    echo "Erreur : montage correspondant introuvable dans /etc/fstab."
    echo "Aucune suppression effectuée."
    exit 1
fi

if [[ ! -d "$AUTHORIZED_DIR" ]]; then
    echo "Erreur : répertoire source introuvable : $AUTHORIZED_DIR"
    echo "Aucune suppression effectuée."
    exit 1
fi

echo
echo "Compte à supprimer : $USERNAME"
echo "Répertoire autorisé : $AUTHORIZED_DIR"
echo
read -r -p "Confirmer la suppression ? (oui/non) : " CONFIRM

if [[ "$CONFIRM" != "oui" ]]; then
    echo "Opération annulée."
    exit 0
fi

# Sauvegardes
TIMESTAMP="$(date +%Y%m%d%H%M%S)"

cp -a "$SSH_CONFIG" "${SSH_CONFIG}.backup.${TIMESTAMP}"
cp -a "$FSTAB" "${FSTAB}.backup.${TIMESTAMP}"

# Supprimer uniquement les ACL spécifiques à cet utilisateur
echo "Suppression des ACL..."

setfacl -R -x "u:${USERNAME}" "$AUTHORIZED_DIR"

find "$AUTHORIZED_DIR" -type d \
    -exec setfacl -x "d:u:${USERNAME}" {} \; 2>/dev/null || true

# Démonter le répertoire
if mountpoint -q "$MOUNT_DIR"; then
    echo "Démontage de $MOUNT_DIR..."
    umount "$MOUNT_DIR"
fi

# Supprimer l'entrée fstab
awk -v mount="$MOUNT_DIR" '
    $0 ~ /^[[:space:]]*#/ { print; next }
    NF >= 2 && $2 == mount { next }
    { print }
' "$FSTAB" > "${FSTAB}.tmp"

cat "${FSTAB}.tmp" > "$FSTAB"
rm -f "${FSTAB}.tmp"

# Supprimer le bloc SSH créé par le script
sed -i \
    "/^# BEGIN SFTP USER ${USERNAME}$/,/^# END SFTP USER ${USERNAME}$/d" \
    "$SSH_CONFIG"

# Vérifier la configuration SSH
if ! sshd -t; then
    echo "ERREUR : configuration SSH invalide."
    echo "Restauration de la configuration SSH et de fstab..."

    cp -a "${SSH_CONFIG}.backup.${TIMESTAMP}" "$SSH_CONFIG"
    cp -a "${FSTAB}.backup.${TIMESTAMP}" "$FSTAB"

    echo "Attention : le montage a éventuellement déjà été démonté."
    exit 1
fi

# Recharger SSH
systemctl reload ssh

# Supprimer le compte sans supprimer de données du site
echo "Suppression du compte Linux..."
userdel "$USERNAME"

# Supprimer l'environnement Chroot
echo "Suppression de l'environnement Chroot..."
rm -rf -- "$CHROOT_DIR"

echo
echo "========================================"
echo "Compte SFTP supprimé avec succès !"
echo "========================================"
echo
echo "Utilisateur supprimé : $USERNAME"
echo "Répertoire conservé  : $AUTHORIZED_DIR"
echo "Fichiers du site     : conservés"
echo "Configuration SSH    : nettoyée"
echo
