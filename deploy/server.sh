#!/bin/bash
# Runs on the server, called by deploy.sh and by two timers. Everything lives in /opt/ndr-rescue, the settings in /etc/ndr-rescue.env.
set -euo pipefail
cd /
HOME_DIR=${NDR_HOME:-/opt/ndr-rescue} ENV_FILE=${NDR_ENV:-/etc/ndr-rescue.env} CADDYFILE=${NDR_CADDY:-/etc/caddy/Caddyfile}
GITHUB_API=${NDR_GITHUB_API:-https://api.github.com} GITHUB_FILES=${NDR_GITHUB_FILES:-https://codeload.github.com}

value_of() { sed -n "s/^$1=//p" "$ENV_FILE" 2>/dev/null | tail -1; }
put() {                                   # put NAME: the value comes through stdin, so it is in no list of commands and no log
  local new; new=$(cat)
  [[ $new != *$'\n'* ]] || { echo "One line only."; exit 1; }
  umask 077; touch "$ENV_FILE"
  { grep -v "^$1=" "$ENV_FILE" || true; printf '%s=%s\n' "$1" "$new"; } > "$ENV_FILE.new" && mv "$ENV_FILE.new" "$ENV_FILE"
  umask 022
}
healthy() { for _ in $(seq "${2:-25}"); do curl -fsS -m 3 "http://127.0.0.1:${1:-8000}/api/health" >/dev/null 2>&1 && return 0; sleep 1; done; return 1; }
version() { head -c 40 "$1/VERSION" 2>/dev/null || true; }
as_app() { if [ "$(id -u)" = 0 ] && id ndr >/dev/null 2>&1; then runuser -u ndr -- "$@"; else "$@"; fi; }      # never as root: this code comes from outside
main_commit() { curl -fsS -m 20 -H 'Accept: application/vnd.github.sha' "$GITHUB_API/repos/$1/commits/main" 2>/dev/null | grep -xE '[0-9a-f]{40}'; }

libraries() { as_app "$HOME_DIR/venv/bin/pip" install -q --disable-pip-version-check --no-cache-dir -r "$1/requirements.txt"; }

save_data() {                             # a copy of the chats before every change of version
  [ -f "$HOME_DIR/data/ndr.db" ] || return 0
  as_app "$HOME_DIR/venv/bin/python" -c 'import sqlite3, sys; a, b = map(sqlite3.connect, sys.argv[1:]); a.backup(b)' "$HOME_DIR/data/ndr.db" "$HOME_DIR/data/before-update.db"
}

swap_in() {                               # $HOME_DIR/next becomes the running version. If it doesn't start, the old one comes back
  save_data
  rm -rf "$HOME_DIR/old"; [ ! -d "$HOME_DIR/app" ] || mv "$HOME_DIR/app" "$HOME_DIR/old"
  mv "$HOME_DIR/next" "$HOME_DIR/app"
  systemctl restart ndr-rescue
  healthy && return 0
  journalctl -u ndr-rescue -n 15 --no-pager || true
  [ -d "$HOME_DIR/old" ] || return 1
  rm -rf "$HOME_DIR/app"; mv "$HOME_DIR/old" "$HOME_DIR/app"
  libraries "$HOME_DIR/app" || true
  systemctl restart ndr-rescue
  healthy && echo "The new version didn't start, so the old one is back."
  return 1
}

starts() {                                # try the new version next to the running one: other port, empty database, no keys
  local try pid ok=1; try=$(mktemp -d); chmod 777 "$try"
  (cd "$HOME_DIR/next" && exec env -i PATH="$PATH" HOME="$try" PYTHONDONTWRITEBYTECODE=1 DB_PATH="$try/try.db" OPS_PASSWORD=x \
    $([ "$(id -u)" = 0 ] && id ndr >/dev/null 2>&1 && echo "setpriv --reuid=ndr --regid=ndr --clear-groups") \
    "$HOME_DIR/venv/bin/python" -m uvicorn app:server --host 127.0.0.1 --port 8001 >"$try/log" 2>&1) & pid=$!
  healthy 8001 40 && ok=0
  kill "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true
  [ $ok = 0 ] || tail -5 "$try/log"
  rm -rf "$try"; return $ok
}

[[ $1 != install && $1 != update ]] || { exec 9>"$HOME_DIR.lock"; flock -n 9 || { [ "$1" = update ] && exit 0; flock -w 300 9; }; }      # never two at the same time

case "$1" in
set)  tr -d ' \r\n\t' | put "$2"; systemctl restart ndr-rescue; healthy && echo "Saved on the server." ;;
has)  [ -n "$(value_of "$2")" ] ;;
show) value_of "$2" ;;
live) printf 'https://%s' "$2" | put PUBLIC_URL; systemctl restart ndr-rescue; healthy ;;
tms-key)                                  # AccioJob's page gives errors at times: ask every 15 minutes until a key comes
  [ -z "$(value_of TMS_API_KEY)" ] || exit 0
  answer=$(curl -fsS -m 60 -X POST "$(value_of TMS_BASE_URL)/v1/sandbox/tenants" -H 'Content-Type: application/json' -d '{"name":"ndr-rescue"}' 2>/dev/null) || exit 0
  key=$(printf '%s' "$answer" | python3 -c '
import json, sys
def find(x):
    if isinstance(x, dict):
        for name in ("api_key", "apiKey", "key", "token"):
            if isinstance(x.get(name), str): return x[name]
        x = list(x.values())
    for y in x if isinstance(x, list) else []:
        if find(y): return find(y)
print(find(json.load(sys.stdin)) or "")')
  [ -n "$key" ] || { echo "The key page answered, but there was no key in it."; exit 0; }
  printf '%s' "$key" | put TMS_API_KEY; systemctl restart ndr-rescue; echo "The practice key is here." ;;

update)                                   # every 5 minutes: is there a new version on GitHub? The repo is public, so no key is needed for this
  repo=$(value_of UPDATE_REPO)
  [[ $repo =~ ^[A-Za-z0-9-]+/[A-Za-z0-9._-]+$ ]] || exit 0                   # "off"
  new=$(main_commit "$repo") || exit 0                                       # not public, empty, or GitHub doesn't answer: nothing to do
  [ "$new" != "$(cat "$HOME_DIR/seen" 2>/dev/null || true)" ] || exit 0       # looked at it before, good or bad
  if [ "$new" = "$(version "$HOME_DIR/app")" ]; then echo "$new" > "$HOME_DIR/seen"; exit 0; fi
  busy=$(as_app "$HOME_DIR/venv/bin/python" - "$HOME_DIR/data/ndr.db" <<'P' || true
import sqlite3, sys
from datetime import datetime, timedelta, timezone
since = (datetime.now(timezone(timedelta(hours=5, minutes=30))) - timedelta(minutes=3)).isoformat(timespec="seconds")
print(sqlite3.connect(sys.argv[1]).execute("SELECT COUNT(*) FROM messages WHERE sender='customer' AND at>=?", (since,)).fetchone()[0])
P
  )
  [ "${busy:-0}" = 0 ] || exit 0                                              # a customer is writing right now: next time
  echo "New version on GitHub: ${new:0:7}"
  rm -rf "$HOME_DIR/next" && mkdir "$HOME_DIR/next"
  file=$(mktemp); curl -fsSL -m 120 --max-filesize 20000000 "$GITHUB_FILES/$repo/tar.gz/$new" -o "$file" || { rm -f "$file"; exit 0; }
  tar xzf "$file" -C "$HOME_DIR/next" --strip-components=1 --no-same-owner; rm -f "$file"
  echo "$new" > "$HOME_DIR/seen"                                              # a bad version is tried once, not every 5 minutes
  [ -f "$HOME_DIR/next/app.py" ] && [ -f "$HOME_DIR/next/requirements.txt" ] || { echo "There is no app in it. Nothing changed."; exit 1; }
  printf '%s\n' "$new" > "$HOME_DIR/next/VERSION"
  cmp -s "$HOME_DIR/next/requirements.txt" "$HOME_DIR/app/requirements.txt" || libraries "$HOME_DIR/next" ||
    { libraries "$HOME_DIR/app" || true; echo "Its libraries could not be installed. The old version goes on."; exit 1; }
  if ! starts; then libraries "$HOME_DIR/app" || true; echo "It doesn't start. The old version goes on."; exit 1; fi
  swap_in; echo "Now running ${new:0:7}." ;;

install)                                  # from the zip, through deploy.sh
  ip=$2; name=${ip//./-}
  export DEBIAN_FRONTEND=noninteractive
  command -v caddy >/dev/null && [ -d /usr/share/doc/python3-venv ] || { apt-get update -qq; apt-get install -y -qq python3-venv caddy curl >/dev/null; }
  [ -f /swapfile ] || { fallocate -l 1G /swapfile && chmod 600 /swapfile && mkswap /swapfile >/dev/null && swapon /swapfile && echo '/swapfile none swap sw 0 0' >> /etc/fstab; }
  id ndr >/dev/null 2>&1 || useradd --system --home "$HOME_DIR" --shell /usr/sbin/nologin ndr
  mkdir -p "$HOME_DIR/data"
  cp "$0" "$HOME_DIR/server.sh" 2>/dev/null || true
  rm -rf "$HOME_DIR/next" && mkdir "$HOME_DIR/next" && tar xzf /tmp/ndr-app.tgz -C "$HOME_DIR/next" --strip-components=1 --no-same-owner
  [ -x "$HOME_DIR/venv/bin/python" ] || python3 -m venv "$HOME_DIR/venv"
  chown -R ndr:ndr "$HOME_DIR/venv" "$HOME_DIR/data"
  libraries "$HOME_DIR/next"

  # settings that are missing get a value once, then they stay
  default() { [ -n "$(value_of "$1")" ] || printf '%s' "$2" | put "$1"; }
  default TMS_BASE_URL https://d2fx6o52qv8n2b.cloudfront.net
  default DB_PATH "$HOME_DIR/data/ndr.db"
  default EVAL_ENDPOINTS 1
  default AI_DAILY_USD 0.5
  default OPS_PASSWORD "desk-$(tr -dc a-z0-9 </dev/urandom | head -c 8 || true)"
  default WEBHOOK_TOKEN "$(tr -dc a-z0-9 </dev/urandom | head -c 24 || true)"
  default UPDATE_REPO Astitva94525683/ndr-rescue
  main_commit "$(value_of UPDATE_REPO)" > "$HOME_DIR/seen" || true             # what is on GitHub now doesn't replace this zip, only a later version does

  UNITS=${NDR_UNITS:-/etc/systemd/system}
  cat > "$UNITS/ndr-rescue.service" <<U
[Unit]
Description=NDR Rescue
After=network-online.target
[Service]
User=ndr
WorkingDirectory=$HOME_DIR/app
EnvironmentFile=$ENV_FILE
ExecStart=$HOME_DIR/venv/bin/python -m uvicorn app:server --host 127.0.0.1 --port 8000
Restart=always
RestartSec=3
NoNewPrivileges=yes
ProtectSystem=strict
ProtectHome=yes
PrivateTmp=yes
ReadWritePaths=$HOME_DIR/data
[Install]
WantedBy=multi-user.target
U
  timer() {                               # timer NAME WHAT-FOR COMMAND EVERY
    printf '[Unit]\nDescription=%s\n[Service]\nType=oneshot\nExecStart=/bin/bash %s/server.sh %s\n' "$2" "$HOME_DIR" "$3" > "$UNITS/$1.service"
    printf '[Unit]\nDescription=%s\n[Timer]\nOnBootSec=1min\nOnUnitActiveSec=%s\n[Install]\nWantedBy=timers.target\n' "$2" "$4" > "$UNITS/$1.timer"
  }
  timer ndr-tms-key "Ask AccioJob for a practice key" tms-key 15min
  timer ndr-update "Look for a new version on GitHub" update 5min
  # two free names for the same address: if one can't get a certificate, the other one can
  cat > "$CADDYFILE" <<C
$name.sslip.io, $name.nip.io {
	encode gzip
	reverse_proxy 127.0.0.1:8000
}
C
  systemctl daemon-reload
  systemctl enable -q ndr-rescue caddy ndr-tms-key.timer ndr-update.timer
  swap_in
  systemctl reload-or-restart caddy
  systemctl start ndr-tms-key.timer ndr-update.timer
  echo "The app runs." ;;
esac
