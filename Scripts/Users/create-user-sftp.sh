#!/bin/bash

set -Eeuo pipefail

# Usage: ./create-sftp-user.sh username /path/to/directory

if [[ $# -ne 2 ]]; then
    echo "Usage: $0 <username> <authorized_directory>"
    exit 1
fi

USERNAME="$1"
AUTHORIZED_DIR="$2"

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

# Vérification du répertoire
if [[ ! -d "$AUTHORIZED_DIR" ]]; then
    echo "Erreur : le répertoire n'existe pas : $AUTHORIZED_DIR"
    exit 1
fi

AUTHORIZED_DIR="$(realpath "$AUTHORIZED_DIR")"

# Éviter les espaces et caractères spéciaux dans les chemins
if [[ "$AUTHORIZED_DIR" =~ [[:space:]] ]]; then
    echo "Erreur : les espaces dans le chemin ne sont pas supportés."
    exit 1
fi

if [[ "$AUTHORIZED_DIR" == "/" ]]; then
    echo "Erreur : impossible d'autoriser la racine du système."
    exit 1
fi

# Vérification des dépendances
for CMD in setfacl sshd mount findmnt; do
    if ! command -v "$CMD" >/dev/null 2>&1; then
        echo "Installation de la dépendance : $CMD"
        apt-get update
        apt-get install -y acl openssh-server
        break
    fi
done

# Création du compte si nécessaire
if ! id "$USERNAME" >/dev/null 2>&1; then
    echo "Création du compte $USERNAME..."
    useradd -M -s /bin/bash "$USERNAME"
else
    echo "Le compte $USERNAME existe déjà."
fi

# Demande du mot de passe
echo
echo "Définition du mot de passe pour $USERNAME"
passwd "$USERNAME"

# Création de l'environnement Chroot
mkdir -p "$CHROOT_DIR" "$MOUNT_DIR"

chown root:root "$CHROOT_BASE"
chown root:root "$CHROOT_DIR"

chmod 755 "$CHROOT_BASE"
chmod 755 "$CHROOT_DIR"

# Configuration des permissions ACL
echo "Configuration des permissions sur $AUTHORIZED_DIR..."

setfacl -R -m "u:${USERNAME}:rwX" "$AUTHORIZED_DIR"

find "$AUTHORIZED_DIR" -type d \
    -exec setfacl -m "d:u:${USERNAME}:rwX" {} \;

# Configuration du montage Bind
if mountpoint -q "$MOUNT_DIR"; then
    CURRENT_SOURCE="$(findmnt -n -o SOURCE --target "$MOUNT_DIR")"
    if [[ "$CURRENT_SOURCE" != "$AUTHORIZED_DIR" ]]; then
        echo "Erreur : un autre répertoire est déjà monté sur $MOUNT_DIR."
        exit 1
    fi
else
    echo "Montage de $AUTHORIZED_DIR vers $MOUNT_DIR..."
    mount --bind "$AUTHORIZED_DIR" "$MOUNT_DIR"
fi

# Ajout dans /etc/fstab si nécessaire
FSTAB_ENTRY="$AUTHORIZED_DIR $MOUNT_DIR none bind 0 0"

if ! grep -Fqx "$FSTAB_ENTRY" "$FSTAB"; then
    echo "$FSTAB_ENTRY" >> "$FSTAB"
fi

# Vérification d'une configuration SSH existante
if grep -Eq "^[[:space:]]*Match[[:space:]]+User[[:space:]].*\\b${USERNAME}\\b" "$SSH_CONFIG"; then
    echo "Erreur : une configuration Match User existe déjà pour $USERNAME."
    echo "Vérifie manuellement $SSH_CONFIG."
    exit 1
fi

# Sauvegarde de la configuration SSH
cp -a "$SSH_CONFIG" "${SSH_CONFIG}.backup.$(date +%Y%m%d%H%M%S)"

# Configuration SFTP
cat >> "$SSH_CONFIG" <<EOF

# BEGIN SFTP USER ${USERNAME}
Match User ${USERNAME}
    ChrootDirectory ${CHROOT_DIR}
    ForceCommand internal-sftp -d /site
    AllowTcpForwarding no
    X11Forwarding no
    AllowAgentForwarding no
    PermitTunnel no
    PermitTTY no
# END SFTP USER ${USERNAME}
EOF

# Vérification de la configuration SSH
if ! sshd -t; then
    echo "ERREUR : configuration SSH invalide."
    echo "Restauration de la configuration précédente..."

    cp -a "$(ls -t ${SSH_CONFIG}.backup.* | head -n 1)" "$SSH_CONFIG"
    exit 1
fi

# Rechargement SSH
systemctl reload ssh

echo
echo "========================================"
echo "Compte SFTP configuré avec succès !"
echo "========================================"
echo
echo "Utilisateur      : $USERNAME"
echo "Répertoire réel  : $AUTHORIZED_DIR"
echo "Répertoire SFTP  : /site"
echo "Chroot           : $CHROOT_DIR"
echo "Accès            : SFTP uniquement"
echo
echo "Connexion :"
echo "sftp ${USERNAME}@IP_DU_SERVEUR"
echo
