# my-vps

Configuration reproductible du VPS `cmnemoi.production` (OVH, Ubuntu 26.04, Podman rootless, Caddy). Contexte : `AUDIT.md` et `PLAN.md`.

## Outillage

```sh
mise install
mise exec -- ansible-galaxy collection install -r requirements.yml -p .ansible/collections
```

## Secrets

Deux mots de passe, à garder dans ton gestionnaire de mots de passe :

| Mot de passe | Sert à | Où il est stocké |
|---|---|---|
| vault | déchiffrer `group_vars/all/vault.yml` | trousseau du système (GNOME ou macOS), lu par `scripts/vault-password-from-keyring.sh` |
| sudo de `cmnemoi` | `sudo` sur le serveur ; Ansible l'utilise pour `become` | chiffré dans `group_vars/all/vault.yml` (`vault_admin_password`) ; le hash posé sur le serveur en est dérivé |

Mise en place, une fois par poste, dans un terminal à toi. Chaque commande demande le mot de passe du vault :

```sh
# Linux (GNOME)
sudo apt install libsecret-tools
secret-tool store --label='my-vps vault' service my-vps account ansible-vault
# macOS
security add-generic-password -s my-vps -a ansible-vault -w
```

Pour modifier le vault :

```sh
cd ~/code/my-vps
mise exec -- ansible-vault edit group_vars/all/vault.yml
```

Contenu attendu du vault :

```yaml
vault_admin_password: '<mot de passe sudo>'
```

Tant que ton trousseau est déverrouillé, Ansible (et Claude Code) peut déchiffrer le vault sans rien te demander.

## Clés SSH

```sh
ssh-keygen -t ed25519 -f ~/.ssh/cmnemoi-production -C cmnemoi.production.admin
ssh-keygen -t ed25519 -f ~/.ssh/cmnemoi-production-secours -C cmnemoi.production.secours
cp ~/.ssh/cmnemoi-production.pub files/ssh/admin.pub
cp ~/.ssh/cmnemoi-production-secours.pub files/ssh/secours.pub
```

Range la clé privée de secours hors du PC.

Chaque poste a sa propre clé, sous le même nom de fichier local : celle du Mac est publiée dans `files/ssh/mac.pub`. Pour autoriser ou retirer un poste, modifier `admin_ssh_public_keys` puis relancer `bootstrap.yml` et `apps.yml` depuis un poste déjà autorisé.

## Utilisation

```sh
mise exec -- ansible-playbook verify.yml                                           # état attendu, ne modifie rien
mise exec -- ansible-playbook bootstrap.yml -e ansible_user=ubuntu -e ansible_port=22  # premier passage
mise exec -- ansible-playbook bootstrap.yml                                        # passages suivants
mise exec -- ansible-playbook apps.yml                                             # utilisateurs, clés de déploiement, routes Caddy
mise exec -- ansible-playbook backup.yml                                           # sauvegardes restic (restauration : docs/restore.md)
```

Avant chaque application : `mise exec -- ansible-lint` puis `--check --diff`. Un deuxième passage doit donner `changed=0`.
