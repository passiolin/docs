#!/usr/bin/env bash
# acme.sh 续期后统一同步：远端 nginx -> 阿里云 CDN -> 飞书卡片
# 由 acme.sh --install-cert 的 reloadcmd 调用，也可手工执行。
# 手工只同步 nginx：SKIP_CDN=1 /opt/acme-sync/sync-all.sh
set -uo pipefail

SECRETS_FILE="/root/.acme-secrets/acme.env"
CONFIG_FILE="/opt/acme-sync/config.env"
SELF_DIR="/opt/acme-sync"

log() { printf '[%s] %s\n' "$(date '+%F %T')" "$*"; }

[ -r "$SECRETS_FILE" ] || { log "缺少密钥文件: $SECRETS_FILE"; exit 1; }
[ -r "$CONFIG_FILE" ] || { log "缺少配置文件: $CONFIG_FILE"; exit 1; }

set -a
# shellcheck disable=SC1090
. "$SECRETS_FILE"
# shellcheck disable=SC1090
. "$CONFIG_FILE"
set +a

CERT_DIR="${CERT_DIR:-/etc/ssl/${CERT_DOMAIN}}"
FULLCHAIN="$CERT_DIR/fullchain.pem"
KEY="$CERT_DIR/key.pem"
for f in "$FULLCHAIN" "$KEY"; do
  [ -s "$f" ] || { log "证书文件不存在或为空: $f"; exit 1; }
done

EXPIRY="$(openssl x509 -in "$FULLCHAIN" -noout -enddate | cut -d= -f2)"
SUMMARY=""
FAILED=0

# ---------- 1. 远端 nginx ----------
if [ -n "${SSH_TARGETS:-}" ]; then
  while IFS='|' read -r name host port user cert_path key_path reload_cmd; do
    name="$(echo "$name" | xargs)"
    [ -z "$name" ] && continue
    case "$name" in \#*) continue ;; esac
    port="${port:-22}"
    log "同步 nginx: $name ($user@$host:$port)"
    tmp_cert="/tmp/.acme-${name}.cert.$$"
    tmp_key="/tmp/.acme-${name}.key.$$"
    if scp -q -P "$port" -o BatchMode=yes -o ConnectTimeout=10 "$FULLCHAIN" "$user@$host:$tmp_cert" \
       && scp -q -P "$port" -o BatchMode=yes "$KEY" "$user@$host:$tmp_key" \
       && ssh -n -p "$port" -o BatchMode=yes -o ConnectTimeout=10 "$user@$host" \
            "install -m 0644 '$tmp_cert' '$cert_path' && install -m 0600 '$tmp_key' '$key_path' && rm -f '$tmp_cert' '$tmp_key' && { $reload_cmd; }"; then
      SUMMARY="${SUMMARY}nginx ${name}: 成功"$'\n'
    else
      SUMMARY="${SUMMARY}nginx ${name}: 失败"$'\n'
      FAILED=1
      log "同步失败: $name"
    fi
  done <<< "$SSH_TARGETS"
fi

# ---------- 2. 阿里云 CDN ----------
if [ "${SKIP_CDN:-0}" != "1" ] && [ -n "${CDN_DOMAINS:-}" ]; then
  log "绑定 CDN: $CDN_DOMAINS"
  if cdn_out="$(python3 "$SELF_DIR/aliyun-cdn-cert.py" --cert "$FULLCHAIN" --key "$KEY" --domains "$CDN_DOMAINS" 2>&1)"; then
    SUMMARY="${SUMMARY}CDN: 成功（${CDN_DOMAINS}）"$'\n'
    log "$cdn_out"
  else
    SUMMARY="${SUMMARY}CDN: 失败（${CDN_DOMAINS}）"$'\n'
    FAILED=1
    log "CDN 绑定失败: $cdn_out"
  fi
fi

# ---------- 3. 飞书 ----------
if [ "$FAILED" -ne 0 ]; then
  STATUS="failure"; TITLE="SSL 证书同步失败"
else
  STATUS="success"; TITLE="SSL 证书同步成功"
fi

BODY="证书: ${CERT_DOMAIN} + *.${CERT_DOMAIN}
到期: ${EXPIRY}
${SUMMARY}"
python3 "$SELF_DIR/notify-feishu.py" --status "$STATUS" --title "$TITLE" --content "$BODY" \
  || log "飞书通知发送失败"

exit "$FAILED"
