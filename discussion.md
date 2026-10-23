Oui, et je pense qu'on tient une bonne architecture pour ton VPS : Claude Code sur ton PC, une configuration déclarative sur GitHub, et un VPS qu'on peut reconstruire à partir de zéro.

Et surtout, on ne va pas s'embêter à convertir toute ton application complexe en Quadlet. Ce serait beaucoup de travail pour un bénéfice assez discutable à ce stade.

## 1. Claude Code peut parfaitement administrer ton VPS sans y être installé

Tu peux le lancer localement, dans ton dépôt d'infrastructure, et lui faire exécuter des commandes SSH.

Par exemple, dans ton `~/.ssh/config` local :

```
Host ovh-vps
    HostName IP_DU_VPS
    User ubuntu
    Port 49513
    IdentityFile ~/.ssh/ovh_vps
    IdentitiesOnly yes
```

Puis :

```
ssh ovh-vps "cat /etc/os-release"
ssh ovh-vps "podman ps -a"
```

Claude Code peut utiliser ces mêmes commandes, récupérer leur sortie, générer des fichiers de configuration localement et les transférer avec `scp` ou `rsync`.

Il n'y a besoin ni d'installer Claude Code ni de lui fournir une clé API sur le serveur.

Attention tout de même : le fait que l'agent tourne localement ne diminue pas les privilèges des commandes SSH qu'il exécute. Je lui laisserais faire librement l'inspection, mais je garderais une validation manuelle pour les opérations privilégiées, les suppressions et les changements de configuration SSH.

## 2. Je te recommande même Ansible pour ça

Je sais qu'Ansible ne t'avait pas particulièrement enthousiasmé jusque-là, mais c'est justement le cas d'usage où il devient intéressant.

Il s'exécute sur ton PC et administre le VPS via SSH, sans installer d'agent Ansible sur le serveur.&#x20;

[image](https://www.google.com/s2/favicons?domain=https://docs.ansible.com\&sz=32)

Ansible Community Documentation

+1



Et tu peux confier à Claude Code la rédaction des playbooks.

PC local

Claude Code + Git + Ansible

SSH / configuration reproductible

VPS Ubuntu LTS

Caddy

HTTPS

Podman

Rootless

Application 1

Compose

Application 2

Compose

La différence avec une succession de scripts SSH, c'est notamment qu'Ansible sait vérifier l'état cible avant de modifier le serveur. Relancer un playbook correctement écrit ne doit pas tout recréer ou casser.

Tu peux aussi demander à Claude Code de préparer les changements localement, puis examiner le diff avant de les appliquer.

## 3. Et tu peux conserver Compose avec Podman

Podman propose `podman compose`, qui délègue à un fournisseur externe comme Docker Compose ou `podman-compose`.&#x20;

[image](https://www.google.com/s2/favicons?domain=https://github.com\&sz=32)

GitHub

+1



Donc tu peux tenter de réutiliser ton `compose.yaml` existant plutôt que de le convertir en Quadlet.

Il faudra tester les éventuelles incompatibilités, particulièrement les montages de volumes, les permissions, les réseaux et les conteneurs qui nécessitent des privilèges élevés.

Je commencerais avec `podman-compose`, qui privilégie un fonctionnement sans daemon et rootless, et ne passerais à Quadlet que pour les services qui s'y prêtent naturellement.

## 4. Le plan de reconstruction que je suivrais

Phase 1 — Archiver l'ancien VPS

Avant l'effacement, faire un dernier inventaire : volumes, bases de données, fichiers `.env`, services et configurations. Conserver une sauvegarde hors du VPS et vérifier les données importantes.

Pas besoin de sauver les images Docker : elles sont déjà publiées sur GitHub.

Phase 2 — Réinstaller Ubuntu LTS

Nouvelle installation depuis OVH, nouvelle clé SSH administrateur, clé de secours, mises à jour, pare-feu, durcissement SSH et protections basiques.

Ne pas fermer la session administrative avant d'avoir vérifié que le nouvel accès SSH fonctionne.

Phase 3 — Installer Podman rootless

Installer Podman, configurer les utilisateurs de service, vérifier leurs plages UID/GID subordonnées et activer `linger` pour les services devant survivre aux déconnexions SSH.

Tester la persistance après un redémarrage du VPS.

Phase 4 — Reprendre les deux applications

Reprendre leurs Compose existants, restaurer uniquement les données nécessaires et utiliser des images PHP corrigées.

Tester leur compatibilité rootless, leurs volumes et leur redémarrage automatique. Configurer ensuite le reverse proxy et HTTPS.

Phase 5 — Vérifier la reproductibilité

Faire tourner les playbooks une deuxième fois, s'assurer qu'ils ne produisent pas de changements inutiles, puis documenter la restauration des sauvegardes et des secrets.

L'objectif est de pouvoir reconstruire un serveur vierge sans dépendre de ton historique de commandes.

## 5. Le dépôt Git à créer

Je garderais quelque chose de volontairement petit :

vps-infra/

```
vps-infra/
├── inventory.ini
├── bootstrap.yml
├── deploy.yml
├── apps/
│   ├── app1/compose.yaml
│   └── app2/compose.yaml
├── caddy/
│   └── Caddyfile
├── README.md
└── .gitignore
```

`bootstrap.yml` configure la machine. `deploy.yml` s'occupe des applications. Les secrets restent hors Git, avec une procédure documentée pour les réinjecter.

Pour l'application dont tu clones directement le code sur le VPS : ce n'est pas intrinsèquement une mauvaise pratique de sécurité. Mais puisque tu as déjà une chaîne de construction et de publication d'images pour les autres, je privilégierais la même approche pour celle-ci : construire ailleurs, puis déployer une version immuable.

Et je garderais un principe fondamental pour Claude Code : modifier le dépôt d'infrastructure, pas improviser des changements persistants directement en production. Il peut administrer le VPS via SSH, mais tout changement durable devrait aboutir dans le dépôt.

Au final, tu aurais seulement deux commandes conceptuelles :

```
ansible-playbook -i inventory.ini bootstrap.yml
ansible-playbook -i inventory.ini deploy.yml
```

Ce serait une base propre, reproductible, pas particulièrement sophistiquée, et adaptée à un seul VPS.

Je commencerais par créer ce dépôt et le premier playbook de bootstrap avec Claude Code, avant même de réinstaller OVH. Comme ça, la reconstruction serait déjà décrite avant de toucher au nouveau serveur.