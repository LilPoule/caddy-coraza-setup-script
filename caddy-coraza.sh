#!/usr/bin/env bash
set -euo pipefail

# --- Vérification root ---
if [[ $EUID -ne 0 ]]; then
  echo "Erreur : exécute ce script avec sudo (ex: sudo bash $0)"
  exit 1
fi

# --- Paramètres (avec valeurs par défaut pour test local) ---
read -rp "Nom de domaine ou adresse [http://localhost] : " SITE_ADDR
SITE_ADDR="${SITE_ADDR:-http://localhost}"

read -rp "Port de ton application locale [3000] : " APP_PORT
APP_PORT="${APP_PORT:-3000}"

read -rp "Mode WAF (On = blocage, DetectionOnly = observation) [On] : " WAF_MODE
WAF_MODE="${WAF_MODE:-On}"

echo "[1/6] Installation des dépendances (curl, git, Go, xcaddy)..."
apt-get update -qq
apt-get install -y -qq curl git ca-certificates tar

# Installation de Go si absent
if ! command -v go >/dev/null 2>&1; then
  GO_VERSION="$(curl -fsSL https://go.dev/VERSION?m=text | head -n1)"
  curl -fsSL "https://go.dev/dl/${GO_VERSION}.linux-amd64.tar.gz" -o /tmp/go.tar.gz
  rm -rf /usr/local/go
  tar -C /usr/local -xzf /tmp/go.tar.gz
  rm -f /tmp/go.tar.gz
  export PATH="/usr/local/go/bin:$PATH"
fi

# Installation de xcaddy si absent
if ! command -v xcaddy >/dev/null 2>&1; then
  go install github.com/caddyserver/xcaddy/cmd/xcaddy@latest
  export PATH="$(go env GOPATH)/bin:$PATH"
fi

echo "[2/6] Compilation de Caddy avec le module Coraza WAF..."
xcaddy build --with github.com/corazawaf/coraza-caddy/v2 --output /usr/bin/caddy
chmod +x /usr/bin/caddy

echo "[3/6] Création de l'utilisateur caddy et des répertoires..."
if ! id -u caddy >/dev/null 2>&1; then
  groupadd --system caddy
  useradd --system \
    --gid caddy \
    --create-home \
    --home-dir /var/lib/caddy \
    --shell /usr/sbin/nologin \
    --comment "Caddy web server" \
    caddy
fi

mkdir -p /etc/caddy /var/log/caddy /var/lib/caddy
touch /var/log/caddy/coraza_audit.log
chown -R caddy:caddy /var/log/caddy /var/lib/caddy
chmod 755 /var/log/caddy
chmod 640 /var/log/caddy/coraza_audit.log

echo "[4/6] Téléchargement de coraza.conf et OWASP Core Rule Set (CRS)..."
curl -fsSL https://raw.githubusercontent.com/corazawaf/coraza/main/coraza.conf-recommended -o /etc/caddy/coraza.conf
sed -i "s/^SecRuleEngine .*/SecRuleEngine ${WAF_MODE}/" /etc/caddy/coraza.conf

rm -rf /etc/caddy/coreruleset
git clone --depth 1 https://github.com/coreruleset/coreruleset.git /etc/caddy/coreruleset
cp /etc/caddy/coreruleset/crs-setup.conf.example /etc/caddy/coreruleset/crs-setup.conf
chown -R root:caddy /etc/caddy
chmod -R g+rX /etc/caddy

echo "[5/6] Génération et validation du Caddyfile..."
HSTS_LINE=""
if [[ "$SITE_ADDR" != http://* ]]; then
  HSTS_LINE='Strict-Transport-Security "max-age=31536000; includeSubDomains; preload"'
fi

cat <<EOF > /etc/caddy/Caddyfile
{
	order coraza_waf first
}

${SITE_ADDR} {
	coraza_waf {
		directives \`
			Include /etc/caddy/coraza.conf
			Include /etc/caddy/coreruleset/crs-setup.conf
			Include /etc/caddy/coreruleset/rules/*.conf
			SecRequestBodyAccess On
			SecAuditEngine RelevantOnly
			SecAuditLog /var/log/caddy/coraza_audit.log
			SecAuditLogParts ABIJDEFHZ
		\`
	}

	header {
		${HSTS_LINE}
		X-Content-Type-Options "nosniff"
		X-Frame-Options "DENY"
		Referrer-Policy "strict-origin-when-cross-origin"
		-Server
	}

	encode zstd gzip
	reverse_proxy 127.0.0.1:${APP_PORT}
}
EOF

/usr/bin/caddy fmt --overwrite /etc/caddy/Caddyfile
# Validation exécutée en tant que caddy pour vérifier aussi les permissions de logs
su -s /bin/sh caddy -c "/usr/bin/caddy validate --config /etc/caddy/Caddyfile"

echo "[6/6] Création et activation du service systemd..."
cat <<'EOF' > /etc/systemd/system/caddy.service
[Unit]
Description=Caddy Reverse Proxy avec Coraza WAF
Documentation=https://caddyserver.com/docs/
After=network.target network-online.target
Requires=network-online.target

[Service]
Type=notify
User=caddy
Group=caddy
ExecStart=/usr/bin/caddy run --environ --config /etc/caddy/Caddyfile
ExecReload=/usr/bin/caddy reload --config /etc/caddy/Caddyfile --force
TimeoutStopSec=5s
LimitNOFILE=1048576
PrivateTmp=true
ProtectSystem=full
ReadWritePaths=/var/log/caddy /var/lib/caddy
AmbientCapabilities=CAP_NET_ADMIN CAP_NET_BIND_SERVICE

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now caddy

echo ""
echo "Installation terminée. Vérification du service :"
systemctl --no-pager -l status caddy | head -n 12
