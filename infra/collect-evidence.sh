#!/usr/bin/env bash
# Runs the Stage 7 tests and saves each result to docs/evidence/ as text.
# Usage (repo root, compute switched on, after: source ~/p4.env):
#   ./infra/collect-evidence.sh spread    # zones and load balancing
#   ./infra/collect-evidence.sh submit    # sends four test enquiries
#   ./infra/collect-evidence.sh results   # 2 minutes later: triage, RAG drafts, alerts
#   ./infra/collect-evidence.sh private   # database and storage only reachable privately
#   ./infra/collect-evidence.sh secrets   # what the VMs are configured with (names only)
#   ./infra/collect-evidence.sh daily     # daily summary on every VM at once: only one sends
set -uo pipefail

: "${P4_RG:?Run: source ~/p4.env}" "${P4_PREFIX:?}" "${ARM_SUBSCRIPTION_ID:?}"

out="docs/evidence"
mkdir -p "$out"
url=$(terraform -chdir=infra output -raw app_url)
vmss="vmss-$P4_PREFIX"

vms() { az vmss list-instances -g "$P4_RG" -n "$vmss" --query "[].name" -o tsv; }
vmrun() {
  az vm run-command invoke -g "$P4_RG" -n "$1" --command-id RunShellScript --scripts "$2" \
    --query "value[0].message" -o tsv
}
header() { printf '### %s\nRun: %s\n\n' "$1" "$(date -u '+%Y-%m-%d %H:%M UTC')"; }
save() {
  sed "s/$ARM_SUBSCRIPTION_ID/<subscription-id>/g" > "$out/$1"
  echo "Saved $out/$1"
}
staff_password() { az keyvault secret show --vault-name "kv-$P4_PREFIX-app" -n staff-password --query value -o tsv; }

spread() {
  {
    header "Scale set VMs and their availability zones"
    az vm list -g "$P4_RG" --query "[?contains(name, '$vmss')].{name:name, zone:zones[0], size:hardwareProfile.vmSize}" -o table
    echo
    header "20 requests through the load balancer: which VM answered"
    for _ in $(seq 1 20); do curl -s "$url/healthz"; echo; done | sort | uniq -c
  } 2>&1 | save 01-zones-and-load-balancing.txt
}

submit() {
  post() { curl -s -o /dev/null -w "%{http_code} -> %{redirect_url}\n" -X POST "$url/enquiries" \
    --data-urlencode "name=$1" --data-urlencode "email=$2" --data-urlencode "subject=$3" --data-urlencode "message=$4"; }
  {
    header "Four test enquiries"
    post "Priya Shah" "priya@example.com" "Charged twice for my order" \
      "I've been charged twice for order 10482 and both payments have been showing for a week now. Please sort this out urgently or I'll raise a chargeback."
    post "Tom Hughes" "tom@example.com" "Returning boots" \
      "I bought walking boots three weeks ago and they're too small. I've only tried them on indoors. Can I still return them and does it cost anything? The order was £85."
    post "Ana Costa" "ana@example.com" "Gift wrapping" \
      "Do you offer gift wrapping and a gift message? I'm sending a jacket to my dad for his birthday."
    post "Northside Scouts" "leader@example.com" "Quote for 30 rucksacks" \
      "We're a scout group looking to buy 30 of your 35-litre rucksacks for our members. Could you send a quote with any group discount?"
  } 2>&1 | save 02-test-enquiries-submitted.txt
  echo "Wait about 2 minutes, then run: ./infra/collect-evidence.sh results"
}

results() {
  local pw
  pw=$(staff_password)
  {
    header "Staff list: category and priority set by the worker"
    curl -s -u "staff:$pw" "$url/staff?status=all" | sed -n '/<tbody>/,/<\/tbody>/p' | sed -e 's/<[^>]*>/ /g' -e 's/  */ /g' | grep -v '^ *$'
    echo
    for id in $(curl -s -u "staff:$pw" "$url/staff?status=all" | grep -o '/staff/[0-9]*"' | grep -o '[0-9]*' | sort -un | tail -4); do
      header "Enquiry #$id"
      curl -s -u "staff:$pw" "$url/staff/$id" | sed -n '/<dl>/,/<\/form>/p' | sed -e 's/<[^>]*>/ /g' -e 's/  */ /g' | grep -v '^ *$'
      echo
    done
    header "Without the password"
    curl -s -o /dev/null -w "GET /staff -> HTTP %{http_code}\n" "$url/staff"
  } 2>&1 | save 03-triage-rag-and-alerts.txt
}

private() {
  local sql="sql-$P4_PREFIX.database.windows.net" st="st${P4_PREFIX}app.blob.core.windows.net"
  {
    header "From my laptop (outside Azure)"
    nslookup "$sql" | grep -E "Name|Address|canonical" | tail -4
    echo "SQL public network access: $(az sql server show -g "$P4_RG" -n "sql-$P4_PREFIX" --query publicNetworkAccess -o tsv)"
    echo "Storage public network access: $(az storage account show -n "st${P4_PREFIX}app" --query publicNetworkAccess -o tsv)"
    az storage blob list --account-name "st${P4_PREFIX}app" -c attachments --auth-mode login -o table 2>&1 | head -n 2
    echo
    vm=$(vms | head -1)
    header "From scale set VM $vm"
    vmrun "$vm" "getent hosts $sql $st; timeout 5 bash -c '</dev/tcp/$sql/1433' && echo 'SQL reachable on 1433'"
  } 2>&1 | save 04-private-data.txt
}

secrets() {
  vm=$(vms | head -1)
  {
    header "Settings on $vm (names only): no passwords or keys"
    vmrun "$vm" "cut -d= -f1 /etc/inquiry/app.env"
    echo
    header "Secrets in Key Vault"
    az keyvault secret list --vault-name "kv-$P4_PREFIX-app" --query "[].name" -o tsv
  } 2>&1 | save 05-no-secrets.txt
}

daily() {
  {
    header "Daily summary started on every VM at the same moment"
    for vm in $(vms); do
      vmrun "$vm" "systemctl start inquiry-daily.service; journalctl -u inquiry-daily.service -n 20 --no-pager | grep -E 'Daily summary|sent|skipped' | tail -2" &
    done
    wait
  } 2>&1 | save 06-daily-summary-lock.txt
}

case "${1:-}" in
  spread | submit | results | private | secrets | daily) "$1" ;;
  *) echo "Usage: $0 spread|submit|results|private|secrets|daily" >&2; exit 1 ;;
esac
