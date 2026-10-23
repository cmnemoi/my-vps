# Audit de `cmnemoi.production` — 23/10/2026

Audit réalisé à froid : VPS démarré en mode rescue OVH, disque `/dev/sda1` monté en lecture seule (`ro,noload,noexec`). Le système installé n'a pas été démarré depuis l'arrêt du 21/10 à 11:29 UTC.

## Machine

| | |
|---|---|
| Service OVH | `vps-60968ff6.vps.ovh.net` — VPS-3 2026 (8 vCPU, 24 Go, 200 Go) |
| IP | 51.83.69.197 / 2001:41d0:305:2100::2e08 |
| Expiration | 01/11/2026 (renouvellement automatique) |
| Backup automatisé | souscrit, point de restauration du 23/10/2026 14:44 UTC |
| OS | **Ubuntu 25.04 — fin de support en janvier 2026**. Dernière mise à jour de paquets : 15/01/2026 |
| Disque utilisé | 20 Go / 193 Go |
| SSH | port 49512, clé uniquement, root interdit |
| Pare-feu | **UFW désactivé** (seuls 80/443 publiés par Docker + sshd) |
| Autres services | Docker, fail2ban, snapd, unattended-upgrades (inopérant vu l'EOL) |

## Applications (Docker Compose, un utilisateur Unix par appli)

| Projet | Répertoire | Conteneurs / images | Données à conserver |
|---|---|---|---|
| traefik | `/home/traefik/www` | `traefik:v3.6`, `docker-socket-proxy` | aucune (certificats regénérables) |
| emush | `/home/emush/www` (git `cmnemoi/deploy-emush`) | api (**PHP 8.5.9 FPM**), app, web, database (Postgres 17.11), eternaltwin, jaeger — images construites sur place | **volume `emush_emush-database-data` (95 Mo)**, `emush_jwt-keys`, `.env`, `eternaltwin.local.toml` |
| cafejeux | `/home/cafejeux/www` (git `cmnemoi/CafeJeux-Archive`) | **`php:8.4-apache` = PHP 8.4.13 mod_php** | aucune (tout est dans git) |
| emush-rag (askneron) | `/home/askneron/www` | `ghcr.io/cmnemoi/emush-rag/{api,grafana}`, chroma, jaeger | **`/home/askneron/www/chroma` (35 Mo)**, volume `emush-rag_grafana-data`, `.env` |
| intrusion | `/home/intrusion/www` (+ clone git `gitlab cmnemoi/intrusion`) | `ghcr.io/cmnemoi/intrusion`, redis 8.2 | volume `intrusion_redis-data` (13 Mo), `.env` |
| monster-hotel | `/home/monster-hotel/www` | `ghcr.io/cmnemoi/monster-hotel` | aucune |
| sightcall | `/home/sightcall/www` | `ghcr.io/cmnemoi/sightcall-qa-api/app` | aucune |
| socratomancie | `/home/socratomancie/socratomancie` (git `gitlab cmnemoi/socratomancie`) | image construite sur place | `Makefile` non versionné |
| teacher-story | `/home/teacher-story/www` | `ghcr.io/cmnemoi/teacher-story-godot` (déployé par GitHub Actions via SSH) | aucune |

Résidus : utilisateurs `coolify` (sudo NOPASSWD, clé sur root) et `alice` (vide), volumes Docker anonymes vides, volume `www_grafana-data` (51 Mo, doublon probable).

## PHP2Shell (CVE-2026-109618 / CVE-2026-109619)

Deux conteneurs vulnérables (correctifs : 8.4.27 et 8.5.12) :

- `cafejeux` — PHP 8.4.13 sous **Apache mod_php**, configuration pour laquelle un exploit public existe.
- `emush-api` — PHP 8.5.9 FPM.

### Recherche de compromission — rien trouvé

- Couches RW des conteneurs PHP : aucun fichier inattendu (cache Symfony et locks uniquement). Le code de `cafejeux` est monté en lecture seule.
- Pas de motif de webshell dans les `.php` de `/home`, aucun fichier modifié dans `/home/cafejeux/www` depuis septembre.
- Logs Apache `cafejeux` (01/10 → 21/10) : trafic régulier, uniquement du scan opportuniste (WordPress, `/login`…), aucune erreur 5xx, aucune trace de `wget`/`curl`/shell.
- Logs php-fpm `emush-api` : aucun worker tué par signal (pas de crash mémoire typique d'une tentative d'exploitation).
- Hôte : pas de crontab utilisateur, pas d'unité systemd ajoutée, rien de modifié dans `/etc` depuis le 10/10, pas d'exécutable récent dans `/usr`, `/opt`, `/tmp`, `/home`.
- SSH en octobre : uniquement `teacher-story` depuis des IP Azure (déploiements GitHub Actions). Aucun `sudo`.

Limites : les IP clientes réelles ne sont pas visibles (Traefik sans access log, Apache voit l'IP de Traefik) et le corps des requêtes n'est pas journalisé. Une exploitation purement en mémoire sans écriture disque ne laisserait pas de trace ici. Par prudence, considérer comme exposés les secrets lisibles par `emush-api` (`.env` emush, clés JWT).

## Points de sécurité à corriger lors de la reconstruction

1. OS hors support depuis 9 mois → Ubuntu 24.04 LTS (ou 26.04 LTS).
2. Tous les utilisateurs applicatifs sont dans le groupe `docker` → équivalent root. Rootless Podman règle ce point.
3. `coolify` : sudo NOPASSWD + sa clé dans `/root/.ssh/authorized_keys` → à ne pas reprendre.
4. UFW désactivé.
5. Images construites sur le serveur (emush, socratomancie) → construire en CI comme les autres.
6. Rotation des secrets emush (`APP_SECRET`, `JWT_*`, `OAUTH_SECRET_ID`, `POSTGRES_PASSWORD`, `VAPID_PRIVATE_KEY`, webhook Discord).

## À sauvegarder avant réinstallation

- Dump Postgres emush (ou copie du volume `emush_emush-database-data`)
- `/home/askneron/www/chroma/`
- Volumes `emush_jwt-keys`, `emush-rag_grafana-data`, `intrusion_redis-data`
- Tous les fichiers `compose*.y*ml`, `.env`, `eternaltwin.local.toml`, `database-init.sh`, `/home/socratomancie/socratomancie/Makefile`
- `/home/traefik/www/` (configuration Traefik)

## Sauvegarde réalisée — 23/10/2026

Dans `/media/cmnemoi/Data/backups/cmnemoi.production/2026-10-23/` (sommes de contrôle dans `SHA256SUMS`) :

| Fichier | Contenu |
|---|---|
| `home.tar.gz` (379 Mo) | tout `/home` sauf `node_modules` : dépôts, compose, `.env`, chroma |
| `var_lib_docker_volumes.tar.gz` (62 Mo) | tous les volumes Docker, propriétaires numériques conservés |
| `etc.tar.gz` | `/etc` de référence (contient `shadow` et les clés d'hôte SSH) |
| `emush-postgres-{emush,eternaltwin.prod}.dump` | `pg_dump -Fc` des deux bases (22 Mo et 16 Mo en base) |
| `emush-postgres-globals.sql` | rôles Postgres |

Les dumps ont été produits en redémarrant le volume sur `postgres:17-alpine` en local : la base s'était arrêtée proprement le 21/10 à 11:29 UTC. Restauration : `pg_restore -U emush -d <base> --create <fichier>.dump`.
