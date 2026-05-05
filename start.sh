#!/bin/bash
set -eu

export BAO_ADDR="http://127.0.0.1:8200"
INIT_FILE="/app/data/init.json"
CONFIG_FILE="/app/data/config/openbao.hcl"
LDAP_CONFIGURED_FLAG="/app/data/.ldap_configured"

echo "==> Ensuring data directories exist..."
mkdir -p /app/data/raft /app/data/config

echo "==> Generating OpenBao config..."
APP_DOMAIN="${APP_DOMAIN:-localhost}"
sed "s/{{APP_DOMAIN}}/${APP_DOMAIN}/g" /etc/openbao/openbao.hcl.tmpl > "${CONFIG_FILE}"

echo "==> Starting OpenBao server..."
bao server -config="${CONFIG_FILE}" &
BAO_PID=$!

# Wait for OpenBao to be ready
echo "==> Waiting for OpenBao to start..."
for i in $(seq 1 30); do
    if curl -sf http://127.0.0.1:8200/v1/sys/health > /dev/null 2>&1; then
        break
    fi
    # 501 = not initialized, still running — that's fine
    STATUS=$(curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:8200/v1/sys/health)
    if [ "$STATUS" = "501" ] || [ "$STATUS" = "503" ] || [ "$STATUS" = "429" ]; then
        break
    fi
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

# Configure LDAP auth if Cloudron LDAP addon is available and not yet configured
if [ -n "${LDAP_URL:-}" ] && [ ! -f "${LDAP_CONFIGURED_FLAG}" ]; then
    echo "==> Configuring LDAP auth..."

    bao auth enable ldap || true

    bao write auth/ldap/config \
        url="${LDAP_URL}" \
        binddn="${LDAP_BIND_DN}" \
        bindpass="${LDAP_BIND_PASSWORD}" \
        userdn="${LDAP_USERS_BASE_DN}" \
        userattr="uid" \
        groupdn="${LDAP_GROUPS_BASE_DN}" \
        groupattr="cn" \
        insecure_tls=true

    # Map Cloudron 'admin' group to OpenBao admin policy
    bao policy write admin - <<'EOF'
path "*" {
  capabilities = ["create", "read", "update", "delete", "list", "sudo"]
}
EOF

    bao write auth/ldap/groups/admin policies=admin

    touch "${LDAP_CONFIGURED_FLAG}"
    echo "==> LDAP auth configured."
fi

echo "==> OpenBao is ready."
wait "${BAO_PID}"
