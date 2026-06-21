#!/usr/bin/env bash
set -euo pipefail

KALI_TEMPLATE="kali-s"
ENV_FILE="/root/cybok_ludus.env"
YAML="/root/cybok-range-config.yml"
MAP="/root/cybok_templates.map"

die() { echo "[!] $*" >&2; exit 1; }
num_vms() { ludus range list --json 2>/dev/null | grep -oE '"numberOfVMs":[0-9]+' | grep -oE '[0-9]+' || echo 0; }

template_exists() {
  local name="$1" id
  id="$(qm list | awk -v n="$name" 'NR>1 && $2==n {print $1; exit}')"
  [[ -n "$id" ]] || return 1
  qm config "$id" | grep -q '^template:'
}

lookup_template() {
  local scen="$1" name
  [[ -f "$MAP" ]] || return 1
  name="$(awk -F'|' -v s="$scen" '$1==s {print $2; exit}' "$MAP")"
  [[ -n "$name" ]] || return 1
  template_exists "$name" || return 1
  echo "$name"
}

if [[ "${1:-}" == "--has-template" ]]; then
  lookup_template "${2:?cenario em falta}" || exit 1
  exit 0
fi

SCENARIO="${1:?Uso: $0 <scenario> [vmid]}"
VMID="${2:-}"

[[ -f "$ENV_FILE" ]] || die "Falta $ENV_FILE (LUDUS_API_KEY)"
source "$ENV_FILE"
[[ -n "${LUDUS_API_KEY:-}" ]] || die "LUDUS_API_KEY nao definida em $ENV_FILE"

if TEMPLATE_NAME="$(lookup_template "$SCENARIO")"; then
  echo "[+] Template ja existe para este cenario -> REUTILIZAR: '$TEMPLATE_NAME' (sem build/conversao)"
else
  [[ -n "$VMID" ]] || die "Sem template para o cenario e sem VMID para converter."
  TEMPLATE_NAME="$(qm config "$VMID" 2>/dev/null | awk -F': ' '/^name:/{print $2}')"
  [[ -n "$TEMPLATE_NAME" ]] || die "VM $VMID nao encontrada no Proxmox."
  echo "[+] Novo cenario -> VM $VMID sera o template '$TEMPLATE_NAME'"

  if qm status "$VMID" | grep -q running; then
    echo "[+] Shutdown da VM $VMID..."
    qm shutdown "$VMID" --timeout 120 || qm stop "$VMID" || true
    for _ in $(seq 1 90); do
      qm status "$VMID" 2>/dev/null | grep -q stopped && break
      sleep 2
    done
    qm status "$VMID" | grep -q stopped || die "VM $VMID nao parou a tempo."
  fi
  if ! qm config "$VMID" | grep -q '^template:'; then
    echo "[+] A converter VM $VMID em template..."
    qm template "$VMID"
  fi
  touch "$MAP"
  grep -v -F "${SCENARIO}|" "$MAP" > "${MAP}.tmp" 2>/dev/null || true
  mv "${MAP}.tmp" "$MAP" 2>/dev/null || true
  echo "${SCENARIO}|${TEMPLATE_NAME}" >> "$MAP"
  echo "[+] Registado: ${SCENARIO} -> ${TEMPLATE_NAME}"
fi

N="$(num_vms)"
if [[ "${N:-0}" -gt 0 ]]; then
  echo "[+] Range ativa com $N VMs -> a eliminar (ludus range rm)..."
  ludus range rm --no-prompt || die "ludus range rm falhou."
  for _ in $(seq 1 120); do
    [[ "$(num_vms)" -eq 0 ]] && break
    sleep 5
  done
  echo "[+] Range antiga eliminada."
else
  echo "[+] Sem range ativa (nada a eliminar)."
fi

cat > "$YAML" <<EOF
ludus:
  - vm_name: "{{ range_id }}-target"
    hostname: "{{ range_id }}-target"
    template: ${TEMPLATE_NAME}
    full_clone: true
    vlan: 10
    ip_last_octet: 11
    ram_gb: 4
    cpus: 2
    linux: true
    testing:
      snapshot: false
      block_internet: false

  - vm_name: "{{ range_id }}-kali"
    hostname: "{{ range_id }}-kali"
    template: ${KALI_TEMPLATE}
    full_clone: true
    vlan: 10
    ip_last_octet: 12
    force_ip: true
    ram_gb: 4
    cpus: 4
    linux: true
    testing:
      snapshot: false
      block_internet: false

network:
  external_default: ACCEPT
  inter_vlan_default: REJECT
  rules: []
EOF
echo "[+] Range config gerada: $YAML"

echo "[+] ludus range config set..."
ludus range config set -f "$YAML" || die "ludus range config set falhou."
echo "[+] ludus range deploy..."
ludus range deploy || die "ludus range deploy falhou."
echo "[+] Deploy iniciado (acompanhar: ludus range list / ludus range logs -f)."
