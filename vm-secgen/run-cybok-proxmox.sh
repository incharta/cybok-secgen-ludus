#!/usr/bin/env bash
set -euo pipefail

SECGEN_DIR="$HOME/SecGen"
PROJ_ROOT="$SECGEN_DIR/projects"

PVE_API="######"
PVE_NODE="pve"
PVE_USER="john-doe@pam"
PVE_PASS="#####"
PVE_POOL="JD"
PVE_TEMPLATE_NAME="debian-12-x64-server-template"

VM_SSH_USER="debian"
VM_SSH_PASS="debian"

die() { echo "[!] $*" >&2; exit 1; }

require_file() {
  [[ -f "$1" ]] || die "Ficheiro nao encontrado: $1"
}

KA=""
DRY_RUN=0
ONLY_SECGEN=0
DEPLOY=0
SEED=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run)     DRY_RUN=1; shift ;;
    --only-secgen) ONLY_SECGEN=1; shift ;;
    --deploy)      DEPLOY=1; shift ;;
    --seed)        SEED="${2:-}"; [[ -n "$SEED" ]] || die "--seed precisa de um numero"; shift 2 ;;
    --seed=*)      SEED="${1#*=}"; shift ;;
    -h|--help)     echo "Uso: $0 [KA] [--dry-run] [--only-secgen] [--deploy] [--seed N]"; exit 0 ;;
    --skip-secgen|--template)
                   die "Flag '$1' ainda nao implementada (a tratar no futuro)." ;;
    --*)           die "Flag desconhecida: $1" ;;
    *)             KA="$1"; shift ;;
  esac
done

if [[ $ONLY_SECGEN -eq 1 && $DEPLOY -eq 1 ]]; then
  die "--only-secgen e --deploy nao podem ser usados juntos."
fi

PICK="$SECGEN_DIR/cybok_pick.py"
require_file "$PICK"

run_picker() {
  local args=()
  [[ -n "$SEED" ]] && args+=(--seed "$SEED")
  [[ -n "$KA" ]] && args+=("$KA")
  python3 "$PICK" "${args[@]}"
}

if [[ $DRY_RUN -eq 1 ]]; then
  echo "[DRY-RUN] Apenas validar a selecao (sem patches, sem build, sem VM)."
  SCENARIO="$(run_picker)" || die "Selecao de cenario cancelada/falhou."
  [[ -n "$SCENARIO" ]] || die "Nenhum cenario devolvido pelo seletor."
  echo "[DRY-RUN] Cenario que seria usado: $SCENARIO"
  echo "[DRY-RUN] OK -- nada foi executado."
  exit 0
fi

cd "$SECGEN_DIR"
require_file "$SECGEN_DIR/secgen.rb"

require_file "$SECGEN_DIR/lib/resources/interests/malicious/world_domination/websites"
require_file "$SECGEN_DIR/lib/resources/interests/malicious/world_domination/search_phrases"

LOCAL_RB="$SECGEN_DIR/modules/generators/content/password_file/secgen_local/local.rb"
require_file "$LOCAL_RB"

if ! grep -q '__dir__' "$LOCAL_RB"; then
  echo "[+] path: $LOCAL_RB"
  cp -a "$LOCAL_RB" "$LOCAL_RB.bak.$(date +%Y%m%d-%H%M%S)"

  perl -0777 -i -pe '
    s#\.\./\.\./\.\./\.\./\.\./lib/resources/#File.expand_path("../../../../../lib/resources/", __dir__) + "#g
  ' "$LOCAL_RB" || true

  perl -i -pe '
    s#"\.\./\.\./\.\./\.\./\.\./lib/resources/interests/malicious/world_domination/websites"#File.expand_path("../../../../../lib/resources/interests/malicious/world_domination/websites", __dir__)#g;
    s#"\.\./\.\./\.\./\.\./\.\./lib/resources/interests/malicious/world_domination/search_phrases"#File.expand_path("../../../../../lib/resources/interests/malicious/world_domination/search_phrases", __dir__)#g;
  ' "$LOCAL_RB"

  echo "[+] Patch aplicado."
fi

KDE_INSTALL="$SECGEN_DIR/modules/utilities/unix/desktop/kde_minimal/manifests/install.pp"
if [[ -f "$KDE_INSTALL" ]] && grep -qE "'(ksnapshot|spectacle)'" "$KDE_INSTALL"; then
  echo "[+] Compat Debian 12: ksnapshot/spectacle -> kde-spectacle em kde_minimal"
  cp -a "$KDE_INSTALL" "$KDE_INSTALL.bak.$(date +%Y%m%d-%H%M%S)"
  sed -i -E "s/'(ksnapshot|spectacle)'/'kde-spectacle'/g" "$KDE_INSTALL"
fi

if [[ -f "$KDE_INSTALL" ]] && ! grep -q "'sddm'" "$KDE_INSTALL"; then
  echo "[+] Compat Debian 12: adicionar sddm + xserver-xorg ao kde_minimal"
  cp -a "$KDE_INSTALL" "$KDE_INSTALL.bak.sddm.$(date +%Y%m%d-%H%M%S)"
  sed -i "s/\['kde-plasma-desktop'/['kde-plasma-desktop', 'sddm', 'xserver-xorg', 'xinit'/" "$KDE_INSTALL"
fi

if [[ -f "$KDE_INSTALL" ]] && ! grep -q "'kwin-x11'" "$KDE_INSTALL"; then
  echo "[+] Compat Debian 12: adicionar kwin-x11 + systemsettings ao kde_minimal"
  cp -a "$KDE_INSTALL" "$KDE_INSTALL.bak.kwin.$(date +%Y%m%d-%H%M%S)"
  sed -i "s/\['kde-plasma-desktop'/['kde-plasma-desktop', 'kwin-x11', 'systemsettings'/" "$KDE_INSTALL"
fi

SCENARIO="$(run_picker)" || die "Selecao de cenario cancelada/falhou."
[[ -n "$SCENARIO" && -f "$SECGEN_DIR/$SCENARIO" ]] || die "Cenario invalido devolvido pelo seletor: '$SCENARIO'"
echo "[+] Scenario (CyBOK): $SCENARIO"

if [[ $DEPLOY -eq 1 ]]; then
  PVE_HOST_IP="${PVE_API%%:*}"
  SSH_HOST="ssh -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null root@${PVE_HOST_IP}"
  EXISTING="$($SSH_HOST "bash /root/cybok_range_deploy.sh --has-template '$SCENARIO'" 2>/dev/null || true)"
  if [[ -n "$EXISTING" ]]; then
    echo "[+] --deploy: template '$EXISTING' ja existe para este cenario -> SALTAR build, deploy direto."
    $SSH_HOST "bash /root/cybok_range_deploy.sh '$SCENARIO'" || die "Passo Ludus no host falhou."
    echo "[+] DONE (deploy, template reutilizado): $SCENARIO"
    exit 0
  fi
  echo "[+] --deploy: sem template para este cenario -> build + converter + deploy."
fi

echo "[+] A gerar project..."
(
  cd "$SECGEN_DIR"
  if command -v bundle >/dev/null 2>&1 && [[ -f "$SECGEN_DIR/Gemfile" ]]; then
    bundle exec ruby secgen.rb --scenario "$SCENARIO" build-project
  else
    ruby secgen.rb --scenario "$SCENARIO" build-project
  fi
)

LATEST_PROJ="$(find "$PROJ_ROOT" -maxdepth 1 -type d -name 'SecGen*' -printf '%T@ %p\n' | sort -nr | head -n 1 | cut -d' ' -f2-)"
[[ -n "$LATEST_PROJ" && -d "$LATEST_PROJ" ]] || die "Nao encontrei project gerado em: $PROJ_ROOT"
echo "[+] Project: $LATEST_PROJ"

VF="$LATEST_PROJ/Vagrantfile"
require_file "$VF"
cp "$VF" "$VF.secgen.orig"

awk '
  BEGIN{skip=0}
  /^[[:space:]]*[A-Za-z0-9_]+\.vm\.provider[[:space:]]+:virtualbox[[:space:]]+do[[:space:]]+\|[A-Za-z0-9_]+\|[[:space:]]*$/ {skip=1; next}
  skip==1 && /^[[:space:]]*end[[:space:]]*$/ {skip=0; next}
  skip==1 {next}
  {print}
' "$VF" > "$VF.tmp" && mv "$VF.tmp" "$VF"

INJECT_FILE="$LATEST_PROJ/.proxmox_inject.vf"
cat > "$INJECT_FILE" <<EOF
  config.vm.box = "dummy"
  config.vm.synced_folder ".", "/vagrant", disabled: true

  config.ssh.username = "${VM_SSH_USER}"
  config.ssh.password = "${VM_SSH_PASS}"
  config.ssh.insert_key = true
  config.ssh.verify_host_key = false

  config.vm.provider :proxmox do |proxmox|
    proxmox.endpoint   = "${PVE_API}"
    proxmox.verify_ssl = false

    proxmox.user_name = "${PVE_USER}"
    proxmox.password  = "${PVE_PASS}"

    proxmox.pool          = "${PVE_POOL}"
    proxmox.selected_node = "${PVE_NODE}"

    proxmox.vm_id_range    = 9000..9100
    proxmox.vm_name_prefix = "secgen-"
    proxmox.vm_type        = :qemu

    proxmox.qemu_template  = "${PVE_TEMPLATE_NAME}"
    proxmox.qemu_os        = :l26
    proxmox.qemu_disk_size = "200G"

    proxmox.qemu_storage   = "local-zfs"
    proxmox.qemu_bridge    = "vmbr1000"
    proxmox.qemu_nic_model = "virtio"

    proxmox.disable_adjust_forwarded_port = true
  end

  config.vm.provision "shell", inline: <<'SHELL'
set -eux
export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get install -y rsync puppet
puppet --version
SHELL

EOF

LINE="$(grep -n -m1 'Vagrant\.configure' "$VF" | cut -d: -f1 || true)"
[[ -n "${LINE}" ]] || die "Nao encontrei 'Vagrant.configure' em $VF"

sed -i "${LINE}r $INJECT_FILE" "$VF"
rm -f "$INJECT_FILE"

sed -i -E 's/(\.vm\.network[[:space:]]+:private_network),[[:space:]]+ip:[[:space:]]+"[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+"/\1, type: "dhcp", auto_config: false/g' "$VF"

echo "[+] Vagrantfile patchado para Proxmox."

echo "[+] Confirmar provider proxmox no Vagrantfile:"
grep -n 'config\.vm\.provider[[:space:]]*:proxmox' "$VF" >/dev/null || die "Falhou: nao existe provider proxmox no Vagrantfile"
grep -n 'proxmox\.endpoint' "$VF" >/dev/null || die "Falhou: nao existe proxmox.endpoint"
grep -n 'proxmox\.user_name' "$VF" >/dev/null || die "Falhou: nao existe proxmox.user_name"
grep -n 'proxmox\.password' "$VF" >/dev/null || die "Falhou: nao existe proxmox.password"
grep -n 'proxmox\.vm_type' "$VF" >/dev/null || die "Falhou: nao existe proxmox.vm_type"

cd "$LATEST_PROJ"
vagrant validate

set +e
vagrant up --provider=proxmox
VAGRANT_RC=$?
set -e
if [[ $VAGRANT_RC -ne 0 ]]; then
  echo "[!] vagrant up devolveu codigo $VAGRANT_RC (a VM pode ter sido criada; continuo para notas/reboot)."
fi

if [[ $ONLY_SECGEN -eq 1 ]]; then
  echo "[+] --only-secgen: VM vulneravel criada. A parar aqui (sem notas/reboot)."
  echo "[+] DONE (only-secgen): $LATEST_PROJ"
  exit 0
fi

ID_FILE="$(find "$LATEST_PROJ/.vagrant" -path '*/proxmox/id' 2>/dev/null | head -1)"
[[ -f "$ID_FILE" ]] || die "Nao encontrei o VMID em .vagrant; nao posso continuar."
VMID="$(cut -d/ -f2 "$ID_FILE")"
echo "[+] VMID criado no Proxmox: $VMID"

if [[ $DEPLOY -eq 1 ]]; then
  PVE_HOST_IP="${PVE_API%%:*}"
  echo "[+] --deploy: a acionar conversao em template + deploy de range Ludus em root@${PVE_HOST_IP}..."
  ssh -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
      root@"${PVE_HOST_IP}" "bash /root/cybok_range_deploy.sh '${SCENARIO}' ${VMID}" \
    || die "Passo Ludus no host falhou (ver output acima)."
  echo "[+] DONE (deploy): VM ${VMID} -> template -> range Ludus (alvo + kali-s)."
  exit 0
fi

if [[ -f "$SECGEN_DIR/cybok_notes.py" ]]; then
  CREDS="$(grep -rhoE '\{"username":"[^"]+","password":"[^"]+"' "$LATEST_PROJ" 2>/dev/null \
            | sed -E 's/.*"username":"([^"]+)","password":"([^"]+)".*/  \1 \/ \2/' | sort -u || true)"
  [[ -n "$CREDS" ]] || CREDS="  (nao encontradas no project)"
  DESC="$(printf '=== CyBOK Range (SecGen) ===\nCenario: %s\nVMID: %s\n\nLogin do ambiente grafico (autologin KDE) -- utilizador / password:\n%s\n\nLogin base do template: debian / debian' \
            "$SCENARIO" "$VMID" "$CREDS")"
  echo "[+] A escrever credenciais nas Notas da VM $VMID e a reiniciar (para a GUI subir)..."
  if printf '%s' "$DESC" | PVE_HOST="${PVE_API%%/*}" PVE_NODE="$PVE_NODE" \
        PVE_USER="$PVE_USER" PVE_PASS="$PVE_PASS" python3 "$SECGEN_DIR/cybok_notes.py" "$VMID" reboot; then
    echo "[+] Notas atualizadas + reboot pedido (ve Proxmox -> VM $VMID -> Notes/Console)."
  else
    echo "[!] Notas/reboot falharam (o build correu na mesma)."
  fi
else
  echo "[!] cybok_notes.py em falta; Notas nao escritas."
fi

echo "[+] DONE: $LATEST_PROJ"
