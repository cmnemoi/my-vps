# Plan de reconstruction de `cmnemoi.production`

Établi le 23/10/2026, à partir de `discussion.md` (plan ChatGPT) et de `AUDIT.md`.

## Faits qui changent la donne

L'audit a révélé plusieurs choses que la discussion ChatGPT ne savait pas :

- **9 applications, pas 2** : emush (+ eternaltwin), cafejeux, askneron (emush-rag), intrusion, monster-hotel, sightcall, socratomancie, teacher-story, derrière Traefik.
- **Le serveur est très surdimensionné** : 8 vCPU / 24 Go pour 1 % de CPU, ~1,9 Go de RAM réellement utilisés (6,6 Go engagés), 20 Go de disque.
- **Les applis sont des projets personnels sans trafic réel.** Elles sont coupées depuis le 21/10 et peuvent le rester le temps de faire une reconstruction propre.
- **Le VPS doit pouvoir accueillir d'autres projets**, dont un site personnel et peut-être des projets plus sérieux. On le dimensionne pour aujourd'hui et on l'agrandira en changeant d'offre au besoin.
- **Le VPS expire le 01/11** avec un renouvellement mensuel automatique.
- **Les déploiements sont déjà automatisés** : chaque appli a son dépôt et sa CI, qui se connecte en SSH sur un utilisateur dédié pour lancer `docker compose`.
- **Le reverse proxy repose sur la découverte Docker** : Traefik lit les labels des conteneurs via le socket Docker.
- **Le DNS est chez Namecheap** (`registrar-servers.com`), pas chez OVH, avec un TTL de 30 min.
- **Ubuntu 26.04 est disponible** comme image OVH.

## Ce que je challenge

| Proposition ChatGPT | Mon avis | Pourquoi |
|---|---|---|
| Effacer et réinstaller le VPS actuel | **D'accord** (après discussion, voir D2) | J'avais proposé de commander un VPS plus petit, mais OVH n'en avait plus en stock le 23/10. Réinstaller sur place a un avantage : les domaines pointent déjà vers cette IP, donc aucune bascule DNS. Passer plus tard sur une offre plus petite prendra une heure grâce aux playbooks, et ce sera la preuve de reproductibilité (phase 7). |
| Tout reconstruire avant de remettre en ligne | **D'accord** (après discussion) | J'avais proposé une remise en ligne provisoire de l'ancien serveur avec PHP patché. Sans trafic réel, elle n'apporte rien et maintiendrait en ligne un OS hors support. L'ancien serveur reste éteint. |
| Podman rootless | **D'accord, c'est le vrai correctif de « groupe docker = root »** | Un conteneur compromis ne donne plus root sur l'hôte, et chaque appli reste isolée sous son utilisateur. Bonus : UFW redevient efficace, puisque Docker rootful contournait le pare-feu. |
| Garder le modèle actuel avec Traefik | **Remplacer Traefik par Caddy installé sur l'hôte, avec une configuration statique** | Avec Podman rootless, chaque utilisateur a son propre socket : Traefik ne peut plus découvrir les conteneurs des autres. Caddy en service systemd, avec une route par domaine vers `127.0.0.1:<port>`, est plus simple, journalise l'IP réelle des clients (impossible aujourd'hui, ce qui a limité l'audit) et gère le HTTPS seul. Ansible génère le `Caddyfile` à partir de la liste des applis. |
| `podman-compose` | **`docker compose` (v2) branché sur le socket Podman de chaque utilisateur** | `podman-compose` gère mal une partie de la spec Compose (`depends_on: condition`, profils, healthchecks). Le binaire officiel `docker compose` fonctionne avec Podman via `DOCKER_HOST`. Avec le paquet `podman-docker`, les workflows CI qui appellent `docker compose pull && up -d` restent quasi inchangés. |
| Pas de Quadlet pour l'instant | **D'accord** | Compose + `podman-restart.service` + `linger` suffisent pour redémarrer après un reboot. On pourra passer à Quadlet plus tard, appli par appli. |
| Ansible pour `bootstrap.yml` | **D'accord** | Une seule machine, mais il faut pouvoir la recréer, et Ansible est déjà dans `mise.toml`. |
| `deploy.yml` + `apps/*/compose.yaml` dans le dépôt infra | **Non : les applis restent déployées par leur propre CI** | Ce serait dupliquer les fichiers Compose qui vivent déjà dans les dépôts des applis et concurrencer les pipelines existants. L'infra prépare le terrain (utilisateur, linger, dossiers, secrets, route Caddy, port) ; l'appli se déploie elle-même. Ansible fait seulement le premier déploiement, pendant la migration. |
| Secrets hors Git, réinjectés à la main | **Secrets chiffrés dans le dépôt avec `ansible-vault`** | Sinon la reconstruction n'est pas réellement reproductible. Le mot de passe du vault reste dans ton gestionnaire de mots de passe, et c'est le seul secret à conserver hors du dépôt. |
| Ubuntu LTS | **Ubuntu 26.04 LTS** | Podman 5 (réseau `pasta`, meilleur support rootless) et support jusqu'en 2031, contre Podman 4.9 sur 24.04. |
| Pas de sauvegarde applicative | **À ajouter** | Aujourd'hui, seul le backup OVH de la VM entière existe. Il faut des dumps quotidiens (Postgres, Redis, Chroma) envoyés hors du VPS, avec un test de restauration. |
| Pas de suivi des correctifs | **À ajouter** | PHP2Shell a montré que le délai entre un patch et sa mise en production dépend de la reconstruction des images. Il faut Renovate ou Dependabot sur les Dockerfiles, une reconstruction CI hebdomadaire des images, `unattended-upgrades` sur l'OS et une sonde de disponibilité externe. |

## Décisions

| # | Question | Décision |
|---|---|---|
| D1 | Remettre l'ancien serveur en ligne, patché, pendant la reconstruction ? | ✅ **Non** (23/10) : pas de trafic, on prend le temps. |
| D2 | Quel VPS ? | ✅ **Le VPS actuel, réinstallé** (23/10). Le VPS-2 2027 (4 vCPU, 8 Go, 75 Go, 8,49 € HT/mois) était en rupture de stock, et Hetzner a été écarté. On gardera la VPS-3 2026 (~20 € HT/mois) jusqu'au retour du stock, puis on migrera grâce aux playbooks. |
| D3 | Garder Jaeger (×2) et Grafana en production ? | ✅ **Garder Grafana askneron** (23/10), **donc aussi le Jaeger d'askneron**, qui est sa seule source de données. Supprimer le Jaeger d'emush **après** la migration (D8). |
| D4 | cafejeux : garder PHP ou passer en site statique ? | ✅ **On garde tel quel** (23/10) : le code ne t'appartient pas. On le migre comme les autres, en `php:8.4-apache` à jour. |
| D5 | Destination des sauvegardes hors VPS ? | ✅ **OVH Object Storage** (compatible S3), avec `restic`. |
| D6 | Sudo sans mot de passe pour l'admin ? | ✅ **Non** : sudo avec mot de passe, et Ansible lancé avec `-K`. |
| D8 | Que changer dans les dépôts pendant la migration ? | ✅ **Le strict minimum** (23/10) : une ligne `ports:` par service exposé, plus les secrets CI. Les améliorations (images de cafejeux et socratomancie sur GHCR, `DOCKER_HOST=ssh://` au lieu de `scp`, suppression des labels Traefik et du Jaeger d'emush) viennent après. Détail dans `docs/inventaire-applis.md`. |
| D7 | Que faire de l'ancien VPS au 01/11 ? | ✅ **On le garde** (23/10, remplace la résiliation décidée plus tôt le même jour) : renouvellement mensuel réactivé, `deleteAtExpiration` revenu à `false`. |

## Architecture cible

```
Internet ──► :443/:80  Caddy (systemd, apt)   ── access logs avec IP réelle
                │  emush.cmnemoi.com        → 127.0.0.1:8101
                │  api.emush.cmnemoi.com    → 127.0.0.1:8102
                │  cafejeux.cmnemoi.com     → 127.0.0.1:8201  …
                ▼
   utilisateur emush    (rootless, linger)  podman + docker compose ── volumes sous ~/.local/share/containers
   utilisateur cafejeux (rootless, linger)  …
   …
   UFW : 49512/tcp, 80/tcp, 443/tcp, rien d'autre
   admin : utilisateur `cmnemoi`, clé SSH, sudo avec mot de passe
   CI : une clé de déploiement par appli, limitée à son utilisateur, sans sudo
```

Chaque appli publie ses ports **uniquement sur 127.0.0.1**. Elles ne partagent aucun réseau entre elles et passent par leurs URL publiques si elles doivent communiquer.

## Dépôt `my-vps`

```
my-vps/
├── inventory.yml
├── group_vars/all/
│   ├── main.yml          # liste des applis : nom, domaines, ports, données
│   └── vault.yml         # secrets chiffrés (.env de chaque appli)
├── bootstrap.yml         # OS, SSH, UFW, Podman, Caddy, utilisateurs
├── apps.yml              # utilisateurs applicatifs, linger, .env, routes Caddy
├── backup.yml            # restic + timers de dump
├── verify.yml            # tests de fumée (écrits avant le reste)
├── roles/…
├── AUDIT.md
├── PLAN.md
└── docs/restore.md
```

La liste des applis dans `main.yml` est la source unique : elle produit les utilisateurs, le `Caddyfile`, les ports et les sauvegardes.

## Méthode de test

Conformément à `AGENTS.md`, chaque lot commence par ses assertions dans `verify.yml`, qui échouent d'abord, puis vient le code qui les fait passer :

- `ansible-lint` et `ansible-playbook --check --diff` avant chaque application ;
- **l'idempotence** : un deuxième passage doit donner `changed=0` ;
- `verify.yml` vérifie l'état réel : SSH sans mot de passe, UFW actif, aucun utilisateur dans un groupe privilégié, `linger` actif, conteneurs en rootless, chaque domaine répond en HTTPS avec un certificat valide, tout redémarre après un reboot.

Pas de machine jetable : le VPS réinstallé sert à la fois de cible de test et de production. Ce n'est pas un problème tant que les applis sont coupées.

## Phases

### Phase 1 — Archivage — ✅ fait le 23/10

Voir `AUDIT.md`. L'archive du 23/10 sur la partition Data est définitive. La réinstallation efface le disque : à partir de là, l'archive et les points de restauration du backup automatisé OVH sont les seules copies de l'ancien système.

### Phase 2 — Inventaire des déploiements — ✅ fait le 23/10

Résultat : `docs/inventaire-applis.md` et `group_vars/all/main.yml`.

### Phase 3 — Réinstallation et `bootstrap.yml` — ✅ faite le 23/10

Ubuntu 26.04 LTS réinstallé ; `bootstrap.yml` en deux passages (`ubuntu` sur le port 22, puis `cmnemoi` sur le 49512). `verify.yml` : rouge sur la machine vierge, vert après le bootstrap et après un reboot. Un troisième passage donne `changed=0`.

Appris en route :

- Ansible plante sous Python 3.15 : Python 3.13 est épinglé dans `mise.toml`.
- Ubuntu 26.04 utilise `sudo-rs`, qui ne gère pas l'invite de mot de passe d'Ansible : `ansible_become_exe: sudo.ws` dans l'inventaire.
- SSH y est activé par socket : le rôle `ssh` repasse sur `ssh.service` pour que le port de `sshd_config` s'applique.
- Le mot de passe du vault est lu dans le trousseau GNOME ; le mot de passe sudo est dans le vault (`README.md`).

Reste à vérifier sur un utilisateur rootless, au début de la phase 4 : `host-gateway`, `SYS_PTRACE`, `docker compose --wait` et `deploy.cmnemoi.sh` avec `podman-docker` (voir `docs/inventaire-applis.md`).

### Phase 4 — `apps.yml` et migration appli par appli — ✅ faite le 24/10

Les 8 applis et leurs 11 domaines répondent en HTTPS, et tout revient seul après un reboot (`verify.yml` au vert, avant et après). `apps.yml` est idempotent.

- `app_hosting` : un utilisateur Podman rootless par appli (linger, socket, `podman-restart`, réseau `traefik-proxy` vide), une route Caddy par domaine, une clé de déploiement par CI.
- `app_deployment` : Ansible déploie les applis sans CI (cafejeux, socratomancie, monster-hotel dont le dépôt est archivé), avec `compose.ports.yaml` et `compose.podman.yaml` à côté du compose du dépôt.
- emush : clone et secrets (tous renouvelés, dans le vault) posés par Ansible ; bases restaurées par `pg_restore` ; déploiement par `deploy-cmnemoi.yaml` en `legacy`.

Détail, incompatibilités Podman et parades : `docs/inventaire-applis.md`.

### Phase 5 — Sauvegardes et maintenance — ✅ faite le 24/10

- `backup.yml` : chaque nuit à 3h30, dumps Postgres d'emush puis `restic` sur les dumps, les volumes, `chroma/` et `/etc/subuid`/`/etc/subgid` ; rétention 7 jours, 4 semaines, 6 mois.
- Dépôt restic dans le bucket `cmnemoi-my-vps-restic` (OVH Object Storage, **Strasbourg**, chiffré AES256), loin du VPS de Gravelines. L'utilisateur Public Cloud `my-vps-restic` (892132) n'a accès qu'à ce bucket.
- `verify.yml` exige un snapshot de moins de 26 h contenant toutes les données, un dépôt intègre (`restic check`), et **restaure le dernier snapshot à l'écart** pour vérifier dossiers et dumps.
- `docs/restore.md` : reconstruction complète depuis zéro.
- Sonde de disponibilité : workflow `availability.yml` du dépôt privé `cmnemoi/my-vps`, toutes les 15 minutes, e-mail de GitHub en cas d'échec. GitHub suspend les workflows planifiés d'un dépôt sans activité depuis 60 jours : le réactiver si besoin.
- Mises à jour : `unattended-upgrades` sur l'OS (phase 3). Renovate ou Dependabot sur les images des applis : reporté en phase 8.

Pistes : verrouiller les objets du bucket (Object Lock), pour qu'un serveur compromis ne puisse pas effacer ses propres sauvegardes ; alerter si la sauvegarde nocturne échoue (aujourd'hui, seul `verify.yml` le détecte).

### Phase 6 — Passage sur une offre plus petite (quand le stock OVH revient)

1. Commander un VPS-2 (ou équivalent) et y lancer `bootstrap.yml` puis `apps.yml`.
2. Restaurer les données depuis `restic` (phase 5).
3. Basculer les enregistrements A chez Namecheap (TTL 1800 s), vérifier, puis résilier la VPS-3 2026.

C'est aussi la preuve de reproductibilité de la phase 7.

### Phase 7 — Preuve de reproductibilité

Sur une VM jetable, ou le jour d'une vraie réinstallation : `bootstrap.yml` + `apps.yml` + restauration `restic`, puis `verify.yml` au vert, sans aucune commande manuelle. Noter dans `README.md` le temps de reconstruction mesuré.

### Phase 8 — Rapatrier les adaptations dans les dépôts des applis

Pendant la migration, Ansible a patché sur le serveur les compose des applis sans CI (D8 : ne pas toucher aux dépôts). Une fois tout stabilisé, mettre ces adaptations dans les dépôts eux-mêmes, pour que chaque compose suffise à lancer son appli :

| Appli | À reporter dans le dépôt | Remarque |
|---|---|---|
| cafejeux | `ports: ["127.0.0.1:8130:80"]` ; retrait de `healthcheck.start_interval` | dépôt `cmnemoi-oss/CafeJeux-Archive` |
| socratomancie | `ports: ["127.0.0.1:8140:8080"]` ; tmpfs avec l'option `U` au lieu de `uid=`/`gid=` | dépôt GitLab ; ajouter aussi le `Makefile` de déploiement |
| monster-hotel | `ports: ["127.0.0.1:8100:80"]` | dépôt **archivé** : à désarchiver, ou laisser tel quel |

Ajouter aussi Renovate ou Dependabot dans chaque dépôt, avec une reconstruction CI planifiée chaque semaine, pour que les correctifs des images de base (comme PHP2Shell) arrivent sans attendre.

Ensuite, supprimer `compose_overrides` et les `compose.ports.yaml` / `compose.podman.yaml` générés (rôle `app_deployment`), et retirer les labels Traefik et le réseau `traefik-proxy` de tous les compose (voir « Après la migration » dans `docs/inventaire-applis.md`).

## Calendrier indicatif

Pas d'échéance : phase 5 puis 8 à ton rythme, 6 et 7 quand le stock OVH revient.

## Risques

| Risque | Parade |
|---|---|
| Incompatibilité rootless (UID des volumes, ports < 1024, `chown` dans les entrypoints) | Restaurer les données par dump plutôt que par copie de fichiers ; Caddy seul sur 80/443 ; migrer appli par appli |
| Workflows CI qui supposent Docker (`docker network`, `docker login ghcr.io`) | Phase 2 ; `podman-docker` couvre la plupart des commandes |
| Se bloquer hors de SSH | Second terminal, clé de secours, console KVM OVH (`ovhcloud vps get-console-url`) |
| Oubli d'une donnée ou d'un secret | Archive du 23/10 (`/home`, `/etc` et tous les volumes Docker) conservée jusqu'à la fin de la phase 5 |
| Perte de l'archive du 23/10 | Les points de restauration du backup automatisé OVH restent disponibles ; données d'applis sans trafic |
| Compromission en mémoire passée inaperçue | Rotation des secrets emush (phase 4) ; aucun binaire de l'ancien serveur réutilisé |
