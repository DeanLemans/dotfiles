#!/bin/sh
# runs as root from a shepherd timer (voice.scm). lets encrypt cert for the voice chat page.
# dns-01 over duckdns (txt record) ∴ no port 80 from the internet. certbot keeps a cert till its
# due, then renews. nginx reads /etc/certs/voice, a 1 day self signed one till the first real cert.
# certbot calls this script again as its hooks: auth, cleanup, deploy
# token: /run/secrets/duckdns-token, goes to curl over stdin (-K -) like dns-update.sh
set -eu
certs=/etc/certs/voice

duckdns() {
	token=$(cat /run/secrets/duckdns-token)
	printf 'url = "https://www.duckdns.org/update?domains=%s&token=%s&%s"\n' "${CERTBOT_DOMAIN%.duckdns.org}" "$token" "$1" |
		curl -fsS -m 30 -K - | grep -qx OK || {
		echo "voice-cert: duckdns txt update failed" >&2
		exit 1
	}
}

case ${1:-} in
	auth)
		duckdns "txt=$CERTBOT_VALIDATION"
		# lets encrypt asks the duckdns servers, give them time
		sleep 60
		;;
	cleanup) duckdns "txt=&clear=true" ;;
	deploy)
		cp "$RENEWED_LINEAGE/fullchain.pem" "$certs/fullchain.pem"
		cp "$RENEWED_LINEAGE/privkey.pem" "$certs/privkey.pem"
		chmod 600 "$certs/privkey.pem"
		/run/current-system/profile/bin/herd reload nginx ||
			echo "voice-cert: nginx not running, it reads the new cert when it starts"
		;;
	*)
		domain=$1
		if [ ! -f "$certs/fullchain.pem" ]; then
			mkdir -p "$certs"
			openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj "/CN=$domain" \
				-keyout "$certs/privkey.pem" -out "$certs/fullchain.pem"
			chmod 600 "$certs/privkey.pem"
		fi
		certbot certonly -n --agree-tos --register-unsafely-without-email \
			--manual --preferred-challenges=dns \
			--manual-auth-hook "sh $0 auth" --manual-cleanup-hook "sh $0 cleanup" \
			--deploy-hook "sh $0 deploy" \
			--cert-name voice -d "$domain"
		;;
esac
