#!/bin/sh
# Vérifie que chaque domaine passé en argument répond en HTTPS avec un certificat valide.
# Un 404 de l'appli est une réponse ; un 502 à 504 signifie que Caddy n'atteint pas le conteneur.
unavailable_domains=0
for domain in "$@"; do
	status=$(curl --silent --output /dev/null --max-time 30 --write-out '%{http_code}' "https://$domain/")
	case "$status" in
		000 | 502 | 503 | 504)
			echo "KO $domain ($status)"
			unavailable_domains=$((unavailable_domains + 1))
			;;
		*) echo "OK $domain ($status)" ;;
	esac
done
[ "$unavailable_domains" -eq 0 ]
