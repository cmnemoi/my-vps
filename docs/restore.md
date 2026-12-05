# Restaurer le serveur depuis zéro

Ce qu'il faut avoir sous la main : ce dépôt (avec `group_vars/all/vault.yml`), le mot de passe du vault, et la clé SSH admin. Tout le reste en découle : le vault contient le mot de passe sudo, les secrets d'emush et le mot de passe du dépôt restic.

## 1. Réinstaller et configurer la machine

```sh
ovhcloud vps reinstall vps-60968ff6.vps.ovh.net --image-id 814bc778-a8c3-4f43-b256-3cb47746c95d \
  --public-ssh-key "$(cat ~/.ssh/cmnemoi-production.pub)" --do-not-send-password
mise exec -- ansible-playbook bootstrap.yml -e ansible_user=ubuntu -e ansible_port=22
mise exec -- ansible-playbook bootstrap.yml
mise exec -- ansible-playbook apps.yml
mise exec -- ansible-playbook backup.yml
```

`apps.yml` crée les utilisateurs, leurs clés de déploiement et les routes Caddy ; aucune appli n'est encore lancée. `backup.yml` reconnaît le dépôt restic existant et ne le réinitialise pas.

## 2. Restaurer les données, avant de déployer les applis qui en ont

```sh
ssh -p 49512 cmnemoi@<serveur>
sudo my-vps-restic snapshots                     # choisir un snapshot, ou prendre latest
sudo my-vps-restic restore latest --target /root/restore
```

### Vérifier les plages d'UID

restic enregistre les propriétaires tels que l'hôte les voit : un fichier écrit par l'UID 999 d'un conteneur de `intrusion` est stocké avec l'UID *début de la plage d'intrusion* + 998. Comparer les plages sauvegardées et les nouvelles :

```sh
sudo diff /root/restore/etc/subuid /etc/subuid && sudo diff /root/restore/etc/subgid /etc/subgid
```

- **Identiques** (cas normal : `apps.yml` crée les utilisateurs dans le même ordre) : les fichiers peuvent être copiés tels quels.
- **Différentes** : décaler les UID et GID de chaque fichier restauré de *nouveau début − ancien début* pour l'utilisateur concerné, avant de les copier.

### Volumes et dossiers

Arrêter l'appli si elle tourne, puis copier en conservant les propriétaires :

```sh
sudo rsync -aHAX --numeric-ids /root/restore/home/intrusion/.local/share/containers/storage/volumes/intrusion_redis-data/_data/ \
  /home/intrusion/.local/share/containers/storage/volumes/intrusion_redis-data/_data/
```

Le volume doit exister : le créer d'abord en tant qu'utilisateur de l'appli, avec les labels attendus par `docker compose`, par exemple :

```sh
podman volume create --label com.docker.compose.project=intrusion --label com.docker.compose.volume=redis-data intrusion_redis-data
```

| Appli | À restaurer | Avant de déployer ? |
|---|---|---|
| intrusion | volume `intrusion_redis-data` | oui |
| askneron | volume `emush-rag_grafana-data`. L'index OpenSearch n'est pas sauvegardé : après restauration, le reconstruire avec le workflow « Index documents » d'emush-rag (ou `make index-documents`) | oui |
| emush | volume `emush_jwt-keys` (sinon les sessions sont perdues) ; dumps Postgres (ci-dessous) | après un premier déploiement |

### Bases Postgres d'emush

1. Lancer le workflow `deploy-cmnemoi.yaml` du dépôt `deploy-emush` (branche `legacy`) : il crée des bases vides.
2. Donner les dumps à `emush` (depuis la session de `cmnemoi`) :

   ```sh
   sudo install -o emush -g emush -m 0600 /root/restore/var/backups/my-vps/emush/*.dump /home/emush/
   ```

3. Se connecter **en SSH** en tant qu'`emush` (la clé admin y est autorisée). Il faut une vraie session pour Podman rootless : `sudo -iu emush` ne suffit pas. Arrêter les services qui utilisent les bases, puis restaurer :

   ```sh
   ssh -p 49512 emush@<serveur>
   cd ~/www && export COMPOSE_FILE=compose.prod.yaml
   docker compose stop emush-app emush-web emush-api emush-eternaltwin
   for db in emush eternaltwin.prod; do
     docker compose exec -T emush-database pg_restore -U emush -d "$db" --clean --if-exists --no-owner --exit-on-error < ~/$db.dump
   done
   shred -u ~/*.dump
   ```

4. Relancer `deploy-cmnemoi.yaml` : il resynchronise l'admin Eternaltwin et le client OAuth.

## 3. Déployer les autres applis et vérifier

Relancer la CD de chaque appli : depuis GitHub pour monster-hotel (dépôt archivé : le désarchiver le temps du lancement), teacher-story, sightcall, cafejeux, intrusion et emush-rag ; depuis GitLab pour socratomancie. Puis :

```sh
mise exec -- ansible-playbook verify.yml
sudo rm -rf /root/restore
```

`verify.yml` doit passer au vert, y compris après un reboot.

### Exercice de restauration sans basculer le DNS

Utiliser un inventaire séparé, avec l’adresse IP du serveur de secours dans
`production.ansible_host`. Ne pas utiliser l’inventaire habituel pour cet exercice.

```sh
mise exec -- ansible-playbook -i inventory-rehearsal.yml verify.yml -e verify_https_rehearsal=true
```

Le contrôle HTTPS utilise `curl` sur la machine qui lance Ansible. Il vise
directement cette IP, sans proxy ni DNS public, tout en gardant le nom de domaine
pour le routage et la validation TLS. Le serveur de secours doit donc présenter
un certificat valide pour ce nom et reconnu par cette machine. Sans ce
certificat, le contrôle doit échouer ; ne pas désactiver la validation.
