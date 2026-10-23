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
| Effacer et réinstaller le VPS actuel | **Commander un nouveau VPS plus petit, migrer, puis résilier l'ancien** | OVH ne permet pas de réduire l'offre d'un VPS, et 24 Go, c'est 3 à 6 fois trop. Construire en parallèle permet de tester les playbooks sur une machine vierge sans pression, puis de basculer appli par appli par DNS. L'échéance du 01/11 tombe bien. |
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
| D2 | Taille du nouveau VPS ? | ✅ **Plus petit que l'actuel** (23/10), agrandi plus tard si un projet le demande. Viser ~8 Go de RAM et ≥ 80 Go de disque ; choisir l'offre exacte au moment de la commande. |
| D3 | Garder Jaeger (×2) et Grafana en production ? | ✅ **Garder Grafana askneron** (23/10), **donc aussi le Jaeger d'askneron**, qui est sa seule source de données. Supprimer le Jaeger d'emush **après** la migration (D8). |
| D4 | cafejeux : garder PHP ou passer en site statique ? | ✅ **On garde tel quel** (23/10) : le code ne t'appartient pas. On le migre comme les autres, en `php:8.4-apache` à jour. |
| D5 | Destination des sauvegardes hors VPS ? | ✅ **OVH Object Storage** (compatible S3), avec `restic`. |
| D6 | Sudo sans mot de passe pour l'admin ? | ✅ **Non** : sudo avec mot de passe, et Ansible lancé avec `-K`. |
| D8 | Que changer dans les dépôts pendant la migration ? | ✅ **Le strict minimum** (23/10) : une ligne `ports:` par service exposé, plus les secrets CI. Les améliorations (images de cafejeux et socratomancie sur GHCR, `DOCKER_HOST=ssh://` au lieu de `scp`, suppression des labels Traefik et du Jaeger d'emush) viennent après. Détail dans `docs/inventaire-applis.md`. |
| D7 | Que faire de l'ancien VPS au 01/11 ? | ✅ **Résiliation** (23/10) : `deleteAtExpiration` activé, le VPS et son backup OVH seront supprimés le 01/11. Pas de seconde copie de l'archive. |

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

Le nouveau VPS sert d'environnement de test tant que le DNS ne pointe pas dessus.

## Phases

### Phase 1 — Archivage — ✅ fait le 23/10

Voir `AUDIT.md`. L'ancien serveur reste éteint : l'archive du 23/10 sur la partition Data est définitive, et c'est la seule copie des données après le 01/11.

### Phase 2 — Inventaire des déploiements — ✅ fait le 23/10

Résultat : `docs/inventaire-applis.md` et `group_vars/all/main.yml`. Deux points restent ouverts, listés en fin d'inventaire.

Pour chaque appli, relever dans son dépôt le workflow CI de déploiement, les fichiers Compose utilisés, les variables attendues, les volumes, les ports internes et les healthchecks. En sortie : remplir `group_vars/all/main.yml`. Points à éclaircir :

- `emush` et `socratomancie` construisent leurs images sur le serveur ;
- `intrusion` a deux dossiers (`www` et un clone `intrusion`) ;
- `.env` d'askneron dans un format non standard.

**Fini quand** chaque appli a une fiche (domaines, port, image, données, secrets, workflow) et que le plan de bascule est validé.

### Phase 3 — Nouveau VPS et `bootstrap.yml` — 1 à 2 journées

0. Réparer Ansible en local : `mise` l'a installé sous Python 3.15, qui le casse (`module 'dataclasses' has no attribute '_is_type'`). Épingler une version de Python compatible dans `mise.toml`.
1. Commander le VPS (D2), sous Ubuntu 26.04, avec une **nouvelle** clé SSH admin et une clé de secours stockée hors ligne.
2. `verify.yml` : écrire les assertions sur l'hôte et les voir échouer.
3. `bootstrap.yml` :
   - mises à jour et `unattended-upgrades` (avec redémarrage automatique la nuit) ;
   - utilisateur admin, puis durcissement SSH (port 49512, sans mot de passe, sans root) ;
   - UFW ;
   - `fail2ban` sur sshd ;
   - Podman 5, `podman-docker`, `docker-compose` v2 ;
   - Caddy depuis le dépôt officiel ;
   - swap de 2 Go.
4. Sur SSH, toujours vérifier la nouvelle connexion dans un second terminal avant de fermer la première.
5. Lancer deux fois, vérifier l'idempotence, redémarrer, relancer `verify.yml`.

**Fini quand** `verify.yml` passe au vert après un reboot et qu'un deuxième passage donne `changed=0`.

### Phase 4 — `apps.yml` et migration appli par appli — 2 à 4 journées

Ordre, de la plus simple à la plus complexe : monster-hotel → teacher-story → sightcall → cafejeux → socratomancie → intrusion → askneron → emush. Le site personnel s'ajoute ensuite de la même façon : une entrée dans `main.yml`, un dépôt et sa CI.

Rotation des secrets emush lors de sa migration : `APP_SECRET`, `JWT_*` et paire de clés JWT, `OAUTH_SECRET_ID` côté Eternaltwin, `POSTGRES_PASSWORD`, `VAPID_*`, webhook Discord.

Pour chaque appli :

1. Ajouter ses assertions dans `verify.yml` : utilisateur, linger, port local qui répond, route Caddy.
2. L'ajouter à `main.yml` et ses secrets à `vault.yml`, puis lancer `apps.yml`.
3. Dans le dépôt de l'appli, ajouter **uniquement** la ligne `ports: ["127.0.0.1:<port>:<port conteneur>"]` (D8). Labels et réseau `traefik-proxy` restent, Ansible crée ce réseau vide pour chaque utilisateur.
4. Pointer le secret de déploiement de la CI vers le nouveau VPS et déployer.
5. Restaurer les données :
   - `pg_restore` pour emush et eternaltwin : on reconstruit la base, pas besoin de copier les fichiers bruts, ce qui évite les problèmes d'UID en rootless ;
   - copie du `dump.rdb` pour intrusion ;
   - dossier `chroma/` pour askneron.
6. Test sans DNS : `curl --resolve <domaine>:443:<nouvelle IP>`. Le certificat Let's Encrypt ne peut pas encore être émis : utiliser `tls internal` pour ce test, ou passer d'abord par un sous-domaine `*.new.cmnemoi.com`.
7. Bascule : modifier l'enregistrement A chez Namecheap, attendre le TTL, vérifier le certificat et l'accès réel.

Comme tout est déjà coupé, aucune fenêtre de maintenance n'est nécessaire : on peut basculer le DNS dès que l'appli répond sur le nouveau VPS.

**Fini quand** tous les domaines pointent vers le nouveau VPS, `verify.yml` passe, et que reboot puis `verify.yml` passent aussi.

### Phase 5 — Sauvegardes et maintenance — 1 journée

1. `backup.yml` : un timer systemd par appli qui a des données (`pg_dump`, `redis-cli SAVE` + copie, archive de `chroma/`), puis `restic` vers le stockage D5 (rétention 7 jours, 4 semaines, 6 mois).
2. **Tester une restauration** de bout en bout sur une machine jetable et écrire `docs/restore.md`.
3. Sonde de disponibilité externe sur chaque domaine (UptimeRobot, healthchecks.io ou équivalent), avec alerte e-mail.
4. Dans chaque dépôt d'appli : Renovate ou Dependabot sur les images de base, et une reconstruction CI planifiée chaque semaine.

**Fini quand** une restauration a été faite depuis `restic` sur une machine vierge et que la procédure est documentée.

### Phase 6 — Fermeture de l'ancien VPS

✅ Programmée le 23/10 : suppression automatique par OVH le 01/11/2026. Conserver l'archive du 23/10 au moins jusqu'à la fin de la phase 5.

Pour annuler avant le 01/11 : `ovhcloud vps service-info edit vps-60968ff6.vps.ovh.net --renew-automatic --renew-period 1`, puis vérifier que `deleteAtExpiration` est revenu à `false`.

### Phase 7 — Preuve de reproductibilité

Sur une VM jetable, ou le jour d'une vraie réinstallation : `bootstrap.yml` + `apps.yml` + restauration `restic`, puis `verify.yml` au vert, sans aucune commande manuelle. Noter dans `README.md` le temps de reconstruction mesuré.

## Calendrier indicatif

Pas d'échéance : phases 2 → 3 → 4 → 5 → 7 à ton rythme. L'ancien VPS disparaît le 01/11 quoi qu'il arrive (phase 6).

## Risques

| Risque | Parade |
|---|---|
| Incompatibilité rootless (UID des volumes, ports < 1024, `chown` dans les entrypoints) | Restaurer les données par dump plutôt que par copie de fichiers ; Caddy seul sur 80/443 ; migrer appli par appli |
| Workflows CI qui supposent Docker (`docker network`, `docker login ghcr.io`) | Phase 2 ; `podman-docker` couvre la plupart des commandes |
| Se bloquer hors de SSH | Second terminal, clé de secours, console KVM OVH (`ovhcloud vps get-console-url`) |
| Oubli d'une donnée ou d'un secret | Archive du 23/10 (`/home`, `/etc` et tous les volumes Docker) conservée jusqu'à la fin de la phase 5 |
| Perte de l'archive du 23/10, seul exemplaire après le 01/11 | Risque accepté (D7) : les données sont celles d'applis sans trafic |
| Compromission en mémoire passée inaperçue | Rotation des secrets emush (phase 4) ; aucun binaire de l'ancien serveur réutilisé |
