#!/bin/sh
# Appelé par Ansible (vault_password_file) : lit le mot de passe du vault dans le trousseau du système.
# Enregistrement, une seule fois :
#   Linux (GNOME) : secret-tool store --label='my-vps vault' service my-vps account ansible-vault
#   macOS         : security add-generic-password -s my-vps -a ansible-vault -w
read_vault_password() {
	case "$(uname)" in
		Darwin) security find-generic-password -s my-vps -a ansible-vault -w ;;
		*) secret-tool lookup service my-vps account ansible-vault ;;
	esac
}

if ! read_vault_password; then
	echo "Mot de passe du vault absent du trousseau : voir README.md." >&2
	exit 1
fi
