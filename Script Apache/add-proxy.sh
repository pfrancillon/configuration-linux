#!/bin/bash
# Usage :
#   sudo ./add-proxy.sh [--no-rollback] <domaine> <backend_url> [email]
#   sudo ./add-proxy.sh --rollback <domaine> [--yes]
# Crée un vhost reverse proxy Apache (HTTP + HTTPS) et obtient un certificat Let's Encrypt.
# En cas d'échec, la configuration créée par le script est automatiquement défaite.
set -Eeuo pipefail

usage() {
  cat >&2 <<EOF
Usage :
  $0 [--no-rollback] <domaine> <backend_url> [email]   Crée le reverse proxy
  $0 --rollback <domaine> [--yes]                      Défait la configuration d'un domaine

Options :
  --no-rollback  Ne pas défaire automatiquement la configuration en cas d'échec
  --rollback     Supprimer les vhosts HTTP/HTTPS et le certificat d'un domaine
  -y, --yes      Ne pas demander de confirmation (avec --rollback)
  -h, --help     Afficher cette aide
EOF
  exit 1
}

MODE="create"
AUTO_ROLLBACK=1
ASSUME_YES=0
ARGS=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --rollback)    MODE="rollback" ;;
    --no-rollback) AUTO_ROLLBACK=0 ;;
    -y|--yes)      ASSUME_YES=1 ;;
    -h|--help)     usage ;;
    -*)            echo "Option inconnue : $1" >&2; usage ;;
    *)             ARGS+=("$1") ;;
  esac
  shift
done

DOMAIN="${ARGS[0]:-}"
BACKEND="${ARGS[1]:-}"
EMAIL="${ARGS[2]:-admin@prosveta.com}"

if [[ -z "$DOMAIN" ]] || [[ "$MODE" == "create" && -z "$BACKEND" ]]; then
  usage
fi
if [[ $EUID -ne 0 ]]; then
  echo "À lancer avec sudo/root." >&2
  exit 1
fi
if ! [[ "$DOMAIN" =~ ^[a-zA-Z0-9]([a-zA-Z0-9.-]*[a-zA-Z0-9])?$ ]]; then
  echo "Nom de domaine invalide : $DOMAIN" >&2
  exit 1
fi

CONF="/etc/apache2/sites-available/${DOMAIN}.conf"
SSL_CONF="/etc/apache2/sites-available/${DOMAIN}-le-ssl.conf"
CERT_RENEWAL="/etc/letsencrypt/renewal/${DOMAIN}.conf"

# Supprime les éléments demandés, en continuant même si une étape échoue.
#   $1 : 1 = supprimer le vhost HTTPS (certbot)
#   $2 : 1 = supprimer le vhost HTTP
#   $3 : 1 = supprimer le certificat Let's Encrypt
remove_config() {
  local rm_ssl="$1" rm_http="$2" rm_cert="$3"
  set +e

  if (( rm_ssl )); then
    if [[ -e "/etc/apache2/sites-enabled/${DOMAIN}-le-ssl.conf" ]]; then
      a2dissite -q "${DOMAIN}-le-ssl.conf" && echo "  désactivé : ${DOMAIN}-le-ssl.conf"
    fi
    if [[ -f "$SSL_CONF" ]]; then
      rm -f "$SSL_CONF" && echo "  supprimé  : $SSL_CONF"
    fi
  fi

  if (( rm_http )); then
    if [[ -e "/etc/apache2/sites-enabled/${DOMAIN}.conf" ]]; then
      a2dissite -q "${DOMAIN}.conf" && echo "  désactivé : ${DOMAIN}.conf"
    fi
    if [[ -f "$CONF" ]]; then
      rm -f "$CONF" && echo "  supprimé  : $CONF"
    fi
  fi

  if (( rm_cert )) && [[ -f "$CERT_RENEWAL" ]]; then
    if certbot delete --cert-name "$DOMAIN" --non-interactive >/dev/null 2>&1; then
      echo "  supprimé  : certificat Let's Encrypt ${DOMAIN}"
    else
      echo "  ATTENTION : échec de 'certbot delete --cert-name ${DOMAIN}'" >&2
    fi
  fi

  if apache2ctl configtest >/dev/null 2>&1; then
    systemctl reload apache2 && echo "  Apache rechargé."
  else
    echo "  ATTENTION : la configuration Apache reste invalide, Apache n'a pas été rechargé." >&2
    echo "  Vérifier avec : apache2ctl configtest" >&2
  fi

  set -e
}

# ---------------------------------------------------------------------------
# Mode --rollback : défaire la configuration d'un domaine existant
# ---------------------------------------------------------------------------
if [[ "$MODE" == "rollback" ]]; then
  FOUND=()
  [[ -f "$CONF" ]]         && FOUND+=("vhost HTTP  : $CONF")
  [[ -f "$SSL_CONF" ]]     && FOUND+=("vhost HTTPS : $SSL_CONF")
  [[ -f "$CERT_RENEWAL" ]] && FOUND+=("certificat  : Let's Encrypt ${DOMAIN}")

  if [[ ${#FOUND[@]} -eq 0 ]]; then
    echo "Aucune configuration trouvée pour ${DOMAIN}." >&2
    exit 1
  fi

  echo "Éléments à supprimer pour ${DOMAIN} :"
  printf '  - %s\n' "${FOUND[@]}"
  echo "(les journaux ${DOMAIN}-*.log sont conservés)"

  if (( ! ASSUME_YES )); then
    read -r -p "Confirmer la suppression ? (oui/non) : " CONFIRM
    if [[ "$CONFIRM" != "oui" ]]; then
      echo "Opération annulée."
      exit 0
    fi
  fi

  remove_config 1 1 1
  echo "Configuration de ${DOMAIN} supprimée."
  exit 0
fi

# ---------------------------------------------------------------------------
# Mode création
# ---------------------------------------------------------------------------
if [[ -e "$CONF" ]]; then
  echo "Le vhost $CONF existe déjà." >&2
  echo "Pour le supprimer : $0 --rollback ${DOMAIN}" >&2
  exit 1
fi

# État avant modification : on ne défait que ce que ce script a créé.
SSL_EXISTED=0;  [[ -e "$SSL_CONF" ]]     && SSL_EXISTED=1
CERT_EXISTED=0; [[ -e "$CERT_RENEWAL" ]] && CERT_EXISTED=1

rollback_create() {
  echo "Rollback : suppression de la configuration créée pour ${DOMAIN}..." >&2
  local rm_ssl=1 rm_cert=1
  (( SSL_EXISTED ))  && rm_ssl=0
  (( CERT_EXISTED )) && rm_cert=0
  remove_config "$rm_ssl" 1 "$rm_cert"
}

on_failure() {
  local rc="$1" line="$2"
  trap - ERR INT TERM
  echo "ERREUR (code ${rc}) ligne ${line}." >&2
  if (( AUTO_ROLLBACK )); then
    rollback_create
  else
    echo "Rollback automatique désactivé (--no-rollback)." >&2
    echo "Pour nettoyer : $0 --rollback ${DOMAIN}" >&2
  fi
  exit "$rc"
}
trap 'on_failure $? $LINENO' ERR
trap 'on_failure 130 $LINENO' INT TERM

# Prérequis (idempotent)
apt-get install -y apache2 certbot python3-certbot-apache >/dev/null
a2enmod -q proxy proxy_http ssl headers rewrite

# 1) vhost HTTP minimal (sert au challenge Let's Encrypt)
cat > "$CONF" <<EOF
<VirtualHost *:80>
    ServerName ${DOMAIN}
    ProxyPreserveHost On
    ProxyRequests Off
    RequestHeader set X-Forwarded-Proto "http"
    ProxyPass        / ${BACKEND}/
    ProxyPassReverse / ${BACKEND}/
    ErrorLog  \${APACHE_LOG_DIR}/${DOMAIN}-error.log
    CustomLog \${APACHE_LOG_DIR}/${DOMAIN}-access.log combined
</VirtualHost>
EOF

a2ensite "${DOMAIN}.conf" >/dev/null
apache2ctl configtest
systemctl reload apache2

# 2) certificat + vhost 443 + redirection HTTP -> HTTPS
certbot --apache -d "$DOMAIN" \
  --non-interactive --agree-tos -m "$EMAIL" --redirect

# 3) X-Forwarded-Proto correct dans le vhost 443 créé par certbot
if [[ -f "$SSL_CONF" ]]; then
  sed -i 's|RequestHeader set X-Forwarded-Proto "http"|RequestHeader set X-Forwarded-Proto "https"|' "$SSL_CONF"
fi

apache2ctl configtest
systemctl reload apache2

trap - ERR INT TERM
echo "OK : https://${DOMAIN} -> ${BACKEND}"
