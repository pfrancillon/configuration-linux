#!/bin/bash

set -e

BASE_DIR="/data/ftp"
FTP_GROUP="ftpusers"
NOLOGIN="/usr/sbin/nologin"
# Adresse affichée en fin de script : variable FTP_HOST, sinon première IP du serveur
FTP_HOST="${FTP_HOST:-$(hostname -I 2>/dev/null | awk '{print $1}')}"

if [ "$EUID" -ne 0 ]; then
    echo "Exécuter ce script avec sudo ou root"
    exit 1
fi

if [ $# -lt 1 ]; then
    echo "Usage : $0 <utilisateur>"
    exit 1
fi

USER_NAME="$1"
USER_DIR="${BASE_DIR}/${USER_NAME}"

if id "${USER_NAME}" >/dev/null 2>&1; then
    echo "L'utilisateur ${USER_NAME} existe déjà"
    exit 1
fi

echo "Préparation du groupe ${FTP_GROUP}..."
getent group "${FTP_GROUP}" >/dev/null || groupadd "${FTP_GROUP}"

echo "Création du dossier racine..."
mkdir -p "${BASE_DIR}"

chown root:root "${BASE_DIR}"
chmod 755 "${BASE_DIR}"

echo "Création utilisateur ${USER_NAME}..."

useradd \
    -m \
    -d "${USER_DIR}" \
    -s "${NOLOGIN}" \
    -g "${FTP_GROUP}" \
    "${USER_NAME}"

echo "Définition du mot de passe"
passwd "${USER_NAME}"

echo "Création du dossier FTP..."

mkdir -p "${USER_DIR}"

chown "${USER_NAME}:${FTP_GROUP}" "${USER_DIR}"
chmod 750 "${USER_DIR}"

echo
echo "Utilisateur créé : ${USER_NAME}"
echo "Répertoire : ${USER_DIR}"
echo "Shell : ${NOLOGIN}"

echo
echo "Test FTP :"
echo "  hôte : ${FTP_HOST:-IP_DU_SERVEUR}"
echo "  utilisateur : ${USER_NAME}"
