# OpenBao Administration Guide

## First-Run Checklist

- [ ] Copy root token from `/app/data/init.json` to a secure password manager
- [ ] Create a dedicated admin token (see below)
- [ ] Rotate or revoke the root token after setup
- [ ] Verify OIDC login works via the OpenBao UI
- [ ] Take an initial Raft snapshot backup

All commands below run in the **App Terminal** (Cloudron Admin → App → Terminal).

---

## Retrieve Root Token

The root token and unseal key are saved on first run:

```
cat /app/data/init.json | jq -r '.root_token'
```

Store this value in a secure password manager immediately.

---

## Authenticate in the Terminal

```
export BAO_ADDR=http://127.0.0.1:8200
export BAO_TOKEN=$(jq -r '.root_token' /app/data/init.json)
bao status
```

---

## Create Admin Policy & Long-Lived Token

```
export BAO_ADDR=http://127.0.0.1:8200
export BAO_TOKEN=$(jq -r '.root_token' /app/data/init.json)

bao policy write admin - <<'EOF'
path "*" {
  capabilities = ["create", "read", "update", "delete", "list", "sudo"]
}
EOF

bao token create -policy=admin -display-name=admin-cli -ttl=720h -renewable=true
```

Save the `token` value from the output — it will not be shown again.

---

## Backup (Raft Snapshot)

Cloudron backs up `/app/data` automatically via the localstorage addon. For a consistent application-level snapshot:

```
export BAO_ADDR=http://127.0.0.1:8200
export BAO_TOKEN=$(jq -r '.root_token' /app/data/init.json)
bao operator raft snapshot save /app/data/snapshot-$(date +%Y%m%d-%H%M%S).snap
```

Snapshot files in `/app/data` are included in Cloudron's regular backups.

---

## Restore from Snapshot

> **Warning:** This overwrites all current data.

```
export BAO_ADDR=http://127.0.0.1:8200
export BAO_TOKEN=$(jq -r '.root_token' /app/data/init.json)
bao operator raft snapshot restore /app/data/snapshot-YYYYMMDD-HHMMSS.snap
```

After restore, re-unseal if needed:

```
UNSEAL_KEY=$(jq -r '.unseal_keys_b64[0]' /app/data/init.json)
bao operator unseal $UNSEAL_KEY
```
