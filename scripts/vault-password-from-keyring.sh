#!/bin/sh
# Appelé par Ansible (vault_password_file) : lit le mot de passe du vault dans le trousseau GNOME.
# Enregistrement, une seule fois :
#   secret-tool store --label='my-vps vault' service my-vps account ansible-vault
if ! secret-tool lookup service my-vps account ansible-vault; then
	echo "Mot de passe du vault absent du trousseau GNOME : voir README.md." >&2
	exit 1
fi
