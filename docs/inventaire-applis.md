# Inventaire des applications — phase 2

Relevé le 23/10/2026 dans les dépôts et dans l'archive du 23/10. Source unique pour Ansible : `group_vars/all/main.yml`.

## Vue d'ensemble

| Appli | Dépôt | Déploiement | Image | Domaines | Données à restaurer | Secrets |
|---|---|---|---|---|---|---|
| monster-hotel | GitHub `cmnemoi/monster-hotel` | GitHub Actions | GHCR | `monster-hotel.cmnemoi.com` | — | — |
| teacher-story | GitHub `cmnemoi/teacher-story-godot` | GitHub Actions | GHCR | `teacher-story.cmnemoi.com` | — | — |
| sightcall | GitHub `cmnemoi/sightcall-qa-api` | GitHub Actions | GHCR | `api.sightcall.cmnemoi.com` | — (base externe via `DATABASE_URL`) | dans GitHub, injectés au déploiement |
| intrusion | GitHub `cmnemoi/intrusion` | GitHub Actions | GHCR + `redis:8.2-alpine` | `intrusion.cmnemoi.com` | volume `redis-data` | — |
| askneron | GitHub `cmnemoi/emush-rag` | GitHub Actions | GHCR (api, grafana) + opensearch + jaeger | `api.askneron.cmnemoi.com`, `grafana.askneron.cmnemoi.com` | volume `opensearch-data` (non sauvegardé : se reconstruit à partir des wikis), volume `grafana-data` | dans GitHub, injectés au déploiement |
| cafejeux | GitHub `cmnemoi-oss/CafeJeux-Archive` | **manuel** : `git pull` + `compose up` | `php:8.4-apache`, code monté en lecture seule | `cafejeux.cmnemoi.com` | — | — |
| socratomancie | GitLab `cmnemoi/socratomancie` (fork d'`eternaltwin/socratomancie`) | **manuel** : `make deploy` = `git pull` + build sur le serveur | construite sur place | `socratomancie.cmnemoi.com` | — | — |
| emush | GitHub `cmnemoi/deploy-emush` + sous-module GitLab `cmnemoi/mush` | GitHub Actions déclenché à la main → `deploy.cmnemoi.sh` : `git pull` + build sur le serveur | 5 images construites sur place | `emush.cmnemoi.com`, `api.emush.cmnemoi.com`, `eternaltwin.cmnemoi.com` | Postgres (`emush`, `eternaltwin.prod`), volume `jwt-keys` | `.env` + `eternaltwin.local.toml` **sur le serveur** |

Toutes les CI GitHub suivent le même schéma : `scp compose.prod.y*ml ~/www`, puis en SSH `docker compose pull && docker compose up -d --remove-orphans && docker image prune -f`. Variables de connexion :

| Dépôt | Variables |
|---|---|
| monster-hotel, teacher-story, intrusion | secrets `VPS_HOST`, `VPS_PORT`, `VPS_USER`, `VPS_SSH_KEY` |
| sightcall, emush-rag | variables `SERVER_HOST`, `SERVER_SSH_PORT`, `SERVER_USERNAME` + secret `SERVER_SSH_KEY` |
| deploy-emush | secrets `HOST`, `PORT`, `USERNAME`, `SSH_KEY` |

## Plan d'adressage local

Chaque appli publie ses ports uniquement sur `127.0.0.1`, par tranche de 10 ; Caddy route chaque domaine vers son port.

Depuis le 01/11, ces ports ne sont plus écrits dans les composes des dépôts, qui se contentent d'un `expose:`, et restent ainsi déployables sur une autre infra. `apps.yml` génère `~/compose.vps.yaml` à partir de `main.yml` (`port`, `service`, `container_port`), et chaque CI l'ajoute au compose du dépôt : `docker compose -f compose.prod.yaml -f ~/compose.vps.yaml …` (emush : `COMPOSE_FILE` dans `deploy.cmnemoi.sh`).

| Port hôte | Domaine | Service → port conteneur |
|---|---|---|
| 8100 | `monster-hotel.cmnemoi.com` | `website` → 80 |
| 8110 | `teacher-story.cmnemoi.com` | `teacher-story` → 8080 |
| 8120 | `api.sightcall.cmnemoi.com` | `app` → 3000 |
| 8130 | `cafejeux.cmnemoi.com` | `cafejeux` → 80 |
| 8140 | `socratomancie.cmnemoi.com` | `socratomancie` → 8080 |
| 8150 | `intrusion.cmnemoi.com` | `website` → 8001 |
| 8160 | `api.askneron.cmnemoi.com` | `app` → 8080 |
| 8161 | `grafana.askneron.cmnemoi.com` | `grafana` → 3000 |
| 8162 | — (tunnel SSH, pour réindexer depuis un poste ou la CI) | `vector_store` → 9200 |
| 8170 | `emush.cmnemoi.com` | `emush-app` → 5173 |
| 8171 | `api.emush.cmnemoi.com` | `emush-web` → 80 |
| 8172 | `eternaltwin.cmnemoi.com` | `emush-eternaltwin` → 50320 |
| 8180 | `cmnemoi.com` (`www.cmnemoi.com` y est redirigé par Caddy) | `site` → 80 |
| 8190 | `rockfaller.cmnemoi.com` | `website` → 8080 |
| 8200 | `pytest-doubles.cmnemoi.com` | `docs` → 8080 |
| 8210 | `attrape-coeff.cmnemoi.com` | `website` → 8000 |

## Modifications pendant la migration (phase 4) : le strict minimum

Principe décidé le 23/10 : on migre **à l'identique**, et les améliorations viennent après, une fois tout en ligne.

Dans chaque dépôt, **une seule modification** : ajouter `ports: ["127.0.0.1:<port hôte>:<port conteneur>"]` au service exposé (voir le plan d'adressage). Pour emush, c'est trois lignes, une par service exposé.

Tout le reste ne change pas :

- **Labels Traefik** : conservés et ignorés (Caddy ne les lit pas).
- **Réseau `traefik-proxy`** : Ansible crée un réseau vide de ce nom pour chaque utilisateur, donc les `external: true` restent valides.
- **Commandes `docker compose`, `docker image prune` et `docker volume inspect`** : elles fonctionnent telles quelles avec `podman-docker` et le socket Podman de l'utilisateur.

Côté CI, on ne touche qu'aux secrets et variables : hôte, port, et la nouvelle clé SSH de chaque appli.

Côté serveur :

| Appli | À faire |
|---|---|
| cafejeux | pas de CI. Ansible clone le dépôt et lance `docker compose -f compose.prod.yaml up -d` ; ensuite, mise à jour manuelle comme aujourd'hui. `php:8.4-apache` sera ≥ 8.4.27 au premier `pull` |
| socratomancie | pas de CI. Ansible clone le dépôt, recrée le `Makefile` de déploiement, puis lance `make deploy` |
| emush | Ansible clone `deploy-emush` avec son sous-module et dépose `.env` + `eternaltwin.local.toml` (vault). Le déploiement reste `deploy-cmnemoi.yaml` → `deploy.cmnemoi.sh`, build sur le serveur compris |
| intrusion | ne pas recréer le dossier obsolète `~/intrusion` (clone + `.env` avec un `REDIS_PASSWORD` inutile depuis le 25/09/2025) : seul `~/www` sert |

Vérifié le 23/10 en rootless, en tant que `monster-hotel` :

- ✅ `docker compose pull/up -d --remove-orphans` via `podman-docker` : monster-hotel répond en HTTPS avec un certificat Let's Encrypt ;
- ✅ `extra_hosts: host.docker.internal:host-gateway` → `169.254.1.2` (l'hôte vu par `pasta`) ;
- ✅ `cap_add: SYS_PTRACE` est accordé ;
- ✅ `docker compose up --wait` attend le healthcheck ;
- ✅ `deploy.cmnemoi.sh` avec `podman-docker` (après le correctif du délai d'attente).

## Migration (phase 4), état au 23/10

| Appli | Déployée par | Changement dans le dépôt | Données restaurées | État |
|---|---|---|---|---|
| monster-hotel | Ansible (dépôt **archivé** sur GitHub, plus de CI) | aucun | — | ✅ |
| teacher-story | sa CD | `ports:` + retrait de l'option de log `tag` | — | ✅ |
| sightcall | sa CD | `ports:` | — (base externe) | ✅ |
| cafejeux | Ansible | aucun | — | ✅ |
| socratomancie | Ansible | aucun | — | ✅ |
| intrusion | sa CD | `ports:` | volume Redis (84 clés) | ✅ |
| askneron | sa CD | `ports:` ×2 | `chroma/` (854 documents), volume Grafana | ✅ |
| emush | sa CD (`deploy-cmnemoi.yaml`, branche `legacy`) | `ports:` ×3 + `--wait-timeout 60` dans `deploy.cmnemoi.sh` | Postgres (`emush`, `eternaltwin.prod`) par `pg_restore` ; clés JWT régénérées | ✅ |

Incompatibilités Podman rencontrées et leur parade :

| Symptôme | Cause | Parade |
|---|---|---|
| `rootless netns: kill network process: permission denied` à chaque recréation | bug Ubuntu LP#2154379 : AppArmor bloque le SIGTERM de podman vers pasta | règle `signal (receive) peer=podman` dans `abstractions/base.d` (rôle `podman`) |
| `k8s-file doesn't support --log-tag` | `json-file` devient `k8s-file` sous Podman, sans option `tag` | option retirée du compose de teacher-story |
| `start_interval as feature require Docker Engine v25` | Podman se déclare en 5.7, compose croit à un vieux Docker | `start_interval: !reset null` dans `compose.podman.yaml` (cafejeux) |
| `unknown mount option "uid=1001"` | Podman ne connaît pas `uid=`/`gid=` sur un tmpfs | `tmpfs: !override` avec l'option `U` (socratomancie) |
| après un reboot, seuls les conteneurs `restart: always` reviennent | `podman-restart.service` ne relance que `always` | surcharge systemd qui ajoute `unless-stopped` (rôle `podman`) |
| `Container emush-web Error` pendant `docker compose up --wait --wait-timeout 15` | Podman lance le premier healthcheck au démarrage, puis attend tout l'intervalle (30 s) | délai porté à 60 s dans `deploy.cmnemoi.sh` |
| `Failed to set permissions on the temporary files` (Ansible) | pas de `setfacl` pour passer les fichiers à un utilisateur non privilégié | paquet `acl` dans le rôle `system` |

Secrets d'emush tous renouvelés le 24/10 (sauf le webhook Discord, conservé) : ils vivent dans le vault (`vault_emush_env`, `vault_emush_eternaltwin_toml`) et Ansible ne les écrit que s'ils manquent sur le serveur.

## Déploiement, état au 24/10 (phase 8)

Chaque appli se déploie avec sa propre CI ; Ansible ne fait que préparer l'hébergement (utilisateur, clé de déploiement, route Caddy).

| Appli | CI | Image | Reconstruction hebdomadaire | Dependabot |
|---|---|---|---|---|
| monster-hotel | GitHub Actions (dépôt **archivé** : désarchiver, modifier, laisser la CD déployer, réarchiver) | GHCR | non (archivé) | non |
| teacher-story, sightcall, intrusion, askneron | GitHub Actions | GHCR, `pull: true` | lundi 5h UTC | oui |
| cafejeux | GitHub Actions (`cmnemoi-oss`) | GHCR `cmnemoi-oss/cafejeux-archive` (`php:8.4-apache` + code) | lundi 5h UTC | oui |
| socratomancie | GitLab CI (`.gitlab-ci.yml`) | GHCR `cmnemoi/socratomancie` | lundi 5h UTC (planification de pipeline GitLab) | non (GitLab) |
| emush | GitHub Actions (`deploy-cmnemoi.yaml`, build sur le serveur avec `--pull`) | construite sur le serveur | lundi 5h UTC (`legacy`) | oui |
| site (ajouté le 01/11) | GitHub Actions (`cmnemoi/site`, ex-`cmnemoi.github.io`, GitHub Pages désactivé) | GHCR `cmnemoi/site` (build Astro servi par nginx) | lundi 5h UTC | oui |
| pytest-doubles (ajouté le 30/12) | GitHub Actions (`cmnemoi/pytest-doubles`, documentation seulement) | GHCR `cmnemoi/pytest-doubles-docs` (site Zensical servi par nginx) | lundi 5h UTC | oui |
| attrape-coeff (ajouté le 01/01) | GitHub Actions (`cmnemoi/hammerfest-attrape-coeff`) | GHCR `cmnemoi/hammerfest-attrape-coeff` (page servie par Node) | lundi 5h UTC | oui |

Depuis le 01/11, aucun processus ne tourne en root dans un conteneur, et aucun ne garde de capacité Linux hormis le `SYS_PTRACE` d'emush-api (`container_capabilities` dans `main.yml`) : `verify.yml` le vérifie. Pour y arriver :

- sightcall et l'API d'askneron tournent sous `app` (UID 10001), l'OpenSearch d'askneron sous l'UID 1000 de son image ;
- les nginx de site, monster-hotel et emush-web partent de `nginxinc/nginx-unprivileged` et l'apache de cafejeux tourne sous `www-data` : tous écoutent sur 8080 dans le conteneur ;
- le Caddy d'emush-app perd la capacité `cap_net_bind_service` que son image pose sur le binaire (`setcap -r`) ;
- le code servi appartient à root, y compris `/var/www/html` de cafejeux, que `php:apache` ouvrait en écriture à tous, et le `/srv` d'emush-app.

`SYS_PTRACE` sert au slowlog de php-fpm (`request_slowlog_timeout = 30s`), qui trace la pile des requêtes lentes.

Les paquets GHCR doivent être **publics** : le serveur les télécharge sans authentification, et un nouveau paquet est privé par défaut.

Les sections ci-dessous décrivent la migration du 23 et 24/10 ; les adaptations à Podman qui y sont listées vivent désormais dans les dépôts des applis.

## Après la migration

| Appli | Changement prévu |
|---|---|
| toutes | ✅ labels Traefik et réseau `traefik-proxy` supprimés (24/10) |
| askneron | garder son Jaeger : c'est la seule source de données de Grafana (`grafana/provisioning/datasources/jaegar.yml`) |
| emush | supprimer `emush-jaeger` (et le DNS `jaeger.emush.cmnemoi.com`), puis désactiver l'export OpenTelemetry (`OTEL_EXPORTER_OTLP_ENDPOINT`) en vérifiant que l'API démarre sans. Construire les images en CI |
| sightcall, askneron | supprimer `extra_hosts` s'il ne sert à rien |

## Secrets à mettre dans `ansible-vault`

Seuls les secrets stockés sur le serveur ; ceux des CI restent dans GitHub.

| Appli | Fichier | Origine |
|---|---|---|
| emush | `~/www/.env` | archive du 23/10, **à faire tourner** |
| emush | `~/www/eternaltwin.local.toml` | archive du 23/10, **à faire tourner** (secret OAuth) |

## DNS (Namecheap)

Pointent tous vers 51.83.69.197, TTL 1800 s : les 11 domaines ci-dessus, plus `jaeger.emush.cmnemoi.com`, à supprimer.

## Réponses (23/10)

- sightcall : la base est hébergée ailleurs, rien à migrer.
- emush : le workflow utilisé est `deploy-cmnemoi.yaml` (`deploy.cmnemoi.sh`). `deploy.yaml` sert au déploiement sans Traefik partagé.

## Autres améliorations pour plus tard

- **Images de cafejeux et socratomancie sur GHCR**, construites en CI comme les autres, pour supprimer le `git pull` et le build sur le serveur. cafejeux : workflow dans `cmnemoi-oss/CafeJeux-Archive` (image = `php:8.4-apache` + code copié). socratomancie est sur GitLab : soit un miroir GitHub, soit une CI GitLab qui pousse sur `ghcr.io`.
- **Ne plus copier le fichier compose par `scp`** : `DOCKER_HOST=ssh://<user>@<hôte>:<port>` dans la CI, et `docker compose` s'exécute depuis le runner contre le moteur distant. À vérifier avec Podman (le client Docker lance `docker system dial-stdio` sur le serveur, que `podman-docker` doit relayer à `podman system dial-stdio`). Limite : les montages relatifs (`.` pour cafejeux) et les `env_file` sont résolus côté runner, donc ces applis devront passer par des volumes nommés.
