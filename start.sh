#!/bin/bash
set -eu

export BAO_ADDR="http://127.0.0.1:8200"
INIT_FILE="/app/data/init.json"
CONFIG_FILE="/app/data/config/openbao.hcl"
OIDC_CONFIGURED_FLAG="/app/data/.oidc_configured"

echo "==> Ensuring data directories exist..."
mkdir -p /app/data/raft /app/data/config

echo "==> Generating OpenBao config..."
APP_DOMAIN="${CLOUDRON_APP_DOMAIN:-localhost}"
sed "s/{{APP_DOMAIN}}/${APP_DOMAIN}/g" /etc/openbao/openbao.hcl.tmpl > "${CONFIG_FILE}"

echo "==> Starting OpenBao server..."
bao server -config="${CONFIG_FILE}" &
BAO_PID=$!

# Wait for OpenBao to be ready
echo "==> Waiting for OpenBao to start..."
for i in $(seq 1 30); do
    STATUS=$(curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:8200/v1/sys/health 2>/dev/null || echo "000")
    case "$STATUS" in
        200|501|503|429) break ;;
    esac
    sleep 1
done

# Initialize if first run
if [ ! -f "${INIT_FILE}" ]; then
    echo "==> First run — initializing OpenBao..."
    bao operator init -key-shares=1 -key-threshold=1 -format=json > "${INIT_FILE}"
    chmod 600 "${INIT_FILE}"
    echo "==> Initialized. Keys saved to ${INIT_FILE}"
fi

# Unseal
echo "==> Unsealing..."
UNSEAL_KEY=$(jq -r '.unseal_keys_b64[0]' "${INIT_FILE}")
ROOT_TOKEN=$(jq -r '.root_token' "${INIT_FILE}")
bao operator unseal "${UNSEAL_KEY}"

export BAO_TOKEN="${ROOT_TOKEN}"

# Configure OIDC auth if Cloudron OIDC addon is available and not yet configured
if [ -n "${CLOUDRON_OIDC_ISSUER:-}" ] && [ ! -f "${OIDC_CONFIGURED_FLAG}" ]; then
    echo "==> Configuring OIDC auth..."

    bao auth enable oidc || true

    bao write auth/oidc/config \
        oidc_discovery_url="${CLOUDRON_OIDC_ISSUER}" \
        oidc_client_id="${CLOUDRON_OIDC_CLIENT_ID}" \
        oidc_client_secret="${CLOUDRON_OIDC_CLIENT_SECRET}" \
        default_role="cloudron"

    bao policy write admin - <<'EOF'
path "*" {
  capabilities = ["create", "read", "update", "delete", "list", "sudo"]
}
EOF

    ROLE_TMP=$(mktemp /tmp/oidc-role.XXXXXX.json)
    cat > "${ROLE_TMP}" <<EOF
{
  "role_type": "oidc",
  "bound_audiences": ["${CLOUDRON_OIDC_CLIENT_ID}"],
  "allowed_redirect_uris": [
    "https://${APP_DOMAIN}/ui/vault/auth/oidc/oidc/callback",
    "http://localhost:8250/oidc/callback"
  ],
  "user_claim": "sub",
  "policies": ["admin"],
  "ttl": "12h"
}
EOF
    bao write auth/oidc/role/cloudron @"${ROLE_TMP}"
    rm -f "${ROLE_TMP}"

    touch "${OIDC_CONFIGURED_FLAG}"
    echo "==> OIDC auth configured."
fi

echo "==> OpenBao is ready."
wait "${BAO_PID}"
