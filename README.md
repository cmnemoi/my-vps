# my-vps

Configuration reproductible du VPS `cmnemoi.production` (OVH, Ubuntu 26.04, Podman rootless, Caddy). Contexte : `AUDIT.md` et `PLAN.md`.

## Outillage

```sh
mise install
mise exec -- ansible-galaxy collection install -r requirements.yml -p .ansible/collections
```

## Secrets

Deux mots de passe, **à garder uniquement dans ton gestionnaire de mots de passe** :

| Mot de passe | Sert à | Où il apparaît |
|---|---|---|
| sudo de `cmnemoi` | `sudo` sur le serveur ; Ansible le demande (`BECOME password`) | nulle part en clair : seul son **hash** est stocké, chiffré, dans `group_vars/all/vault.yml` (`vault_admin_password_hash`) |
| vault | déchiffrer `group_vars/all/vault.yml` ; Ansible le demande (`Vault password`) | nulle part |

Créer le vault (dans un terminal à toi, car les deux commandes posent des questions) :

```sh
cd ~/code/my-vps
printf "vault_admin_password_hash: '%s'\n" "$(openssl passwd -6)" > /dev/shm/vault.yml   # demande le mot de passe sudo
mise exec -- ansible-vault encrypt --output group_vars/all/vault.yml /dev/shm/vault.yml  # demande le mot de passe du vault
shred -u /dev/shm/vault.yml
```

Le fichier en clair passe par `/dev/shm`, qui est en mémoire : il n'est jamais écrit sur le disque.

Le modifier plus tard : `mise exec -- ansible-vault edit group_vars/all/vault.yml`.

## Clés SSH

```sh
ssh-keygen -t ed25519 -f ~/.ssh/cmnemoi-production -C cmnemoi.production.admin
ssh-keygen -t ed25519 -f ~/.ssh/cmnemoi-production-secours -C cmnemoi.production.secours
cp ~/.ssh/cmnemoi-production.pub files/ssh/admin.pub
cp ~/.ssh/cmnemoi-production-secours.pub files/ssh/secours.pub
```

Range la clé privée de secours hors du PC.

## Utilisation

```sh
mise exec -- ansible-playbook verify.yml                                           # état attendu, ne modifie rien
mise exec -- ansible-playbook bootstrap.yml -e ansible_user=ubuntu -e ansible_port=22  # premier passage
mise exec -- ansible-playbook bootstrap.yml                                        # passages suivants
```

Avant chaque application : `mise exec -- ansible-lint` puis `--check --diff`. Un deuxième passage doit donner `changed=0`.
