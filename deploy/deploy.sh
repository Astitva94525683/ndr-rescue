#!/bin/bash
# Puts NDR Rescue online. Run it in Google Cloud Shell:   bash deploy.sh
# Run it again to put a newer version online. The keys and the data on the server stay.
#
#   bash deploy.sh               make the server, or update the app on it
#   bash deploy.sh key           type a new OpenRouter key
#   bash deploy.sh updates off   stop taking new versions from GitHub ("updates on" starts it again)
#   bash deploy.sh off           switch everything off for good
#
# The server looks at the public GitHub repo every 5 minutes. A new version is tried first, next to the running one.
# If it starts, it takes over, and if not, the old one goes on. This script itself is not updated that way.
#
# It makes one new project of its own and never touches another project.
set -euo pipefail
cd "$(dirname "$0")"
NOTE="$HOME/.ndr-rescue-project"          # which project is ours
ZONE=asia-south1-a REGION=asia-south1 VM=ndr-rescue REPO=Astitva94525683/ndr-rescue
say() { printf '\n\033[1m%s\033[0m\n' "$*"; }
ask() { local a; read -rp "$1 (y/n) " a; [[ $a == [yY]* ]]; }
gc() { gcloud --project="$PROJECT" --quiet "$@"; }
on_server() { gc compute ssh "$VM" --zone="$ZONE" --command="$1"; }

PROJECT=""
[ -f "$NOTE" ] && PROJECT=$(cat "$NOTE")
case "$PROJECT" in ""|ndr-rescue-*) ;; *) echo "The file $NOTE holds something unexpected. Stopped."; exit 1;; esac

if [ "${1:-}" = off ]; then
  [ -n "$PROJECT" ] || { echo "There is nothing to switch off."; exit 0; }
  say "This deletes the project $PROJECT: the server, its disk and its address."
  ask "Really switch it off?" || exit 0
  gcloud --quiet projects delete "$PROJECT" && rm "$NOTE" && say "Off. Nothing in it costs money any more."
  exit 0
fi

type_key() {        # the key goes straight to the server. It is not shown, not saved here and not in any log
  local key
  read -rsp "Paste your OpenRouter key and press Enter (you won't see it): " key; echo
  [ -n "$key" ] || { echo "No key typed. The app works on its rules, and the call uses the browser's own voice."; return 0; }
  printf '%s' "$key" | gc compute ssh "$VM" --zone="$ZONE" --command="sudo bash /opt/ndr-rescue/server.sh set OPENROUTER_API_KEY"
}
if [ "${1:-}" = key ]; then
  [ -n "$PROJECT" ] || { echo "First run: bash deploy.sh"; exit 1; }
  type_key; exit 0
fi

if [ "${1:-}" = updates ]; then
  [ -n "$PROJECT" ] || { echo "First run: bash deploy.sh"; exit 1; }
  case "${2:-}" in on) repo=$REPO;; off) repo=off;; *) echo "Type: bash deploy.sh updates on   or   bash deploy.sh updates off"; exit 1;; esac
  on_server "printf %s '$repo' | sudo bash /opt/ndr-rescue/server.sh set UPDATE_REPO" && say "Updates from GitHub are ${2}."
  exit 0
fi

if [ -z "$PROJECT" ] || [ "$(gcloud billing projects describe "$PROJECT" --format='value(billingEnabled)' 2>/dev/null)" != True ]; then
  say "Signed in as $(gcloud config get-value account 2>/dev/null)"
  gcloud billing accounts list --filter=open=true --format='table(displayName,name.basename())'
  mapfile -t BILLING < <(gcloud billing accounts list --filter=open=true --format='value(name.basename())')
  case ${#BILLING[@]} in
    0) echo "This account has no open billing account. Check that you are signed in as the right account."; exit 1;;
    1) ACCOUNT=${BILLING[0]};;
    *) read -rp "Which one? Copy its ACCOUNT_ID here: " ACCOUNT
       [[ " ${BILLING[*]} " == *" $ACCOUNT "* ]] || { echo "That is not one of them. Stopped."; exit 1; };;
  esac
  ask "Make one small server in Mumbai on this billing account, about 66 US cents a day?" || exit 0
  if [ -z "$PROJECT" ]; then
    PROJECT="ndr-rescue-$(tr -dc a-z0-9 </dev/urandom | head -c 6 || true)"
    gcloud --quiet projects create "$PROJECT" --name="NDR Rescue"
    echo "$PROJECT" > "$NOTE"
  fi
  gcloud --quiet billing projects link "$PROJECT" --billing-account="$ACCOUNT" >/dev/null
fi

if ! gc compute instances describe "$VM" --zone="$ZONE" >/dev/null 2>&1; then
  say "Making the server ..."
  gc services enable compute.googleapis.com
  gc compute addresses describe ndr-address --region="$REGION" >/dev/null 2>&1 || gc compute addresses create ndr-address --region="$REGION"
  gc compute firewall-rules describe allow-web >/dev/null 2>&1 || gc compute firewall-rules create allow-web --allow=tcp:80,tcp:443 --target-tags=web
  gc compute instances create "$VM" --zone="$ZONE" --machine-type=e2-small --tags=web --address=ndr-address \
    --image-family=ubuntu-2404-lts-amd64 --image-project=ubuntu-os-cloud --boot-disk-size=10GB --boot-disk-type=pd-balanced \
    --no-service-account --no-scopes --shielded-secure-boot
fi
IP=$(gc compute addresses describe ndr-address --region="$REGION" --format='value(address)')

say "Waiting until the server answers ..."
for i in $(seq 20); do on_server true >/dev/null 2>&1 && break; [ "$i" = 20 ] && { echo "It doesn't answer yet. Run bash deploy.sh again in a minute."; exit 1; }; sleep 6; done

say "Sending the app ..."
if [ -d ndr-rescue ]; then tar czf /tmp/ndr-app.tgz ndr-rescue                      # from the zip
else git -C .. archive --format=tar.gz --prefix=ndr-rescue/ -o /tmp/ndr-app.tgz HEAD; fi     # from a clone: only what is committed, never .env
gc compute scp /tmp/ndr-app.tgz server.sh "$VM":/tmp/ --zone="$ZONE"
on_server "sudo bash /tmp/server.sh install $IP"
on_server "sudo bash /opt/ndr-rescue/server.sh has OPENROUTER_API_KEY" >/dev/null 2>&1 || type_key

say "Waiting for the secure link ..."
NAME=${IP//./-}
for i in $(seq 30); do
  for host in "$NAME.sslip.io" "$NAME.nip.io"; do
    if curl -fsS -m 8 "https://$host/api/health" 2>/dev/null | grep -q '"ok":true'; then
      on_server "sudo bash /opt/ndr-rescue/server.sh live $host"
      say "It is online:  https://$host"
      echo "Password of the ops console: $(on_server 'sudo bash /opt/ndr-rescue/server.sh show OPS_PASSWORD')"
      exit 0
    fi
  done
  sleep 5
done
echo "The app runs, but the secure link isn't ready. Wait five minutes and run bash deploy.sh again."
exit 1
