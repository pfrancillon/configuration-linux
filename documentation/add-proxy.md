# `add-proxy.sh` — Reverse proxy Apache + HTTPS

Emplacement : [`Script Apache/add-proxy.sh`](../Script%20Apache/add-proxy.sh)

Crée un vhost Apache en **reverse proxy** vers un service interne, obtient un certificat **Let's Encrypt** via certbot et active la redirection HTTP → HTTPS. En cas d'échec, la configuration créée est **automatiquement défaite**.

## Prérequis

- Debian / Ubuntu, exécution en **root** (`sudo`)
- Le nom de domaine doit pointer (DNS) vers le serveur, et le port 80 doit être joignable depuis Internet (challenge HTTP Let's Encrypt)
- Paquets `apache2`, `certbot`, `python3-certbot-apache` : installés automatiquement si absents

## Usage

```bash
# Création
sudo ./add-proxy.sh [--no-rollback] <domaine> <backend_url> [email]

# Suppression de la configuration d'un domaine
sudo ./add-proxy.sh --rollback <domaine> [--yes]
```

| Paramètre / option | Description |
|---|---|
| `<domaine>` | Nom de domaine public (ex. `track1.prosveta.com`) |
| `<backend_url>` | URL du service à exposer (ex. `http://10.0.0.5:8080`), sans `/` final |
| `[email]` | Adresse pour Let's Encrypt (défaut : `admin@prosveta.com`) |
| `--no-rollback` | En cas d'échec, laisser la configuration en place (utile pour diagnostiquer) |
| `--rollback` | Défaire la configuration d'un domaine : vhosts HTTP et HTTPS, certificat |
| `-y`, `--yes` | Avec `--rollback` : ne pas demander de confirmation |

## Exemples

```bash
sudo ./add-proxy.sh track1.prosveta.com http://10.0.0.5:8080
sudo ./add-proxy.sh app.exemple.fr http://127.0.0.1:3000 ops@exemple.fr

# Garder les fichiers en cas d'erreur pour les examiner
sudo ./add-proxy.sh --no-rollback app.exemple.fr http://127.0.0.1:3000

# Supprimer le proxy (avec confirmation)
sudo ./add-proxy.sh --rollback app.exemple.fr
```

## Étapes réalisées (création)

1. Vérifie les droits root et la validité du nom de domaine ; refuse si `/etc/apache2/sites-available/<domaine>.conf` existe déjà.
2. Installe les paquets nécessaires et active les modules `proxy`, `proxy_http`, `ssl`, `headers`, `rewrite`.
3. Crée le vhost HTTP `<domaine>.conf` (port 80) : `ProxyPass` / `ProxyPassReverse` vers le backend, `ProxyPreserveHost On`, en-tête `X-Forwarded-Proto: http`, journaux dédiés.
4. Active le site, vérifie la configuration (`apache2ctl configtest`) et recharge Apache.
5. Lance `certbot --apache --redirect` : obtention du certificat, création du vhost HTTPS `<domaine>-le-ssl.conf` et ajout de la redirection HTTP → HTTPS.
6. Remplace `X-Forwarded-Proto "http"` par `"https"` dans le vhost HTTPS.
7. Vérifie à nouveau la configuration et recharge Apache.

## Fichiers produits

| Fichier | Rôle |
|---|---|
| `/etc/apache2/sites-available/<domaine>.conf` | vhost HTTP (redirige ensuite vers HTTPS) |
| `/etc/apache2/sites-available/<domaine>-le-ssl.conf` | vhost HTTPS créé par certbot |
| `/etc/letsencrypt/live/<domaine>/` | certificat Let's Encrypt (renouvelé automatiquement par certbot) |
| `/var/log/apache2/<domaine>-error.log`, `-access.log` | journaux |

## Rollback

### Automatique (en cas d'échec)

Si une étape échoue (ou si le script est interrompu par Ctrl+C), le script supprime **uniquement ce qu'il a créé pendant cette exécution** :

- désactive et supprime le vhost HTTPS `<domaine>-le-ssl.conf` (s'il n'existait pas avant) ;
- désactive et supprime le vhost HTTP `<domaine>.conf` ;
- supprime le certificat avec `certbot delete` (s'il n'existait pas avant) ;
- recharge Apache si la configuration est valide, sinon affiche un avertissement.

Le script se termine ensuite avec le code d'erreur de l'étape en échec. Utiliser `--no-rollback` pour désactiver ce comportement.

### Manuel (`--rollback`)

Supprime la configuration d'un domaine déjà en place (créée par ce script ou non) : vhost HTTP, vhost HTTPS et certificat. La liste des éléments trouvés est affichée et une confirmation (`oui`) est demandée, sauf avec `--yes`.

## Remarques

- Les modules Apache activés et les paquets installés ne sont **pas** retirés par le rollback (ils peuvent servir à d'autres sites).
- Les journaux `<domaine>-*.log` sont conservés.
- Let's Encrypt limite le nombre de certificats émis pour un même domaine (5 identiques par semaine) : éviter d'enchaîner de nombreux essais création / rollback. Pour tester, `--no-rollback` permet de corriger sans réémettre de certificat.
