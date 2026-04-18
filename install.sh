#!/usr/bin/env bash
set -Eeuo pipefail

SAMBA_VERSION="4.24.1"
SAMBA_TARBALL="samba-${SAMBA_VERSION}.tar.gz"
SAMBA_URL="https://download.samba.org/pub/samba/stable/${SAMBA_TARBALL}"

INSTALL_PREFIX="/opt/samba"
SRC_DIR="/usr/local/src"
BUILD_DIR="${SRC_DIR}/samba-${SAMBA_VERSION}"
LOG_FILE="/var/log/install-ad.log"

CURRENT_LABEL=""
CURRENT_CMD=""

if [[ -t 1 ]]; then
  C_RESET=$'\033[0m'
  C_BOLD=$'\033[1m'
  C_DIM=$'\033[2m'
  C_RED=$'\033[38;5;196m'
  C_GREEN=$'\033[38;5;46m'
  C_YELLOW=$'\033[38;5;226m'
  C_BLUE=$'\033[38;5;39m'
  C_CYAN=$'\033[38;5;51m'
  C_GRAY=$'\033[38;5;245m'
  C_WHITE=$'\033[38;5;255m'
else
  C_RESET=""
  C_BOLD=""
  C_DIM=""
  C_RED=""
  C_GREEN=""
  C_YELLOW=""
  C_BLUE=""
  C_CYAN=""
  C_GRAY=""
  C_WHITE=""
fi

# Layout fixo
LEFT_MARGIN=4
LABEL_COL=9
VALUE_COL=32

PROMPT_LABEL_COL=9
PROMPT_INPUT_COL=32

TASK_LABEL_COL=9
TASK_TEXT_WIDTH=44
STATUS_COL=60

require_root() {
  [[ "${EUID}" -eq 0 ]] || {
    echo "Execute como root."
    exit 1
  }
}

shell_escape() {
  printf '%q' "$1"
}

col() {
  printf '\033[%sG' "$1"
}

print_line() {
  printf '%b\n' "$*"
}

banner() {
  clear 2>/dev/null || true
  printf '%b\n' "${C_CYAN}"
  cat <<'EOF'
 ███████╗ █████╗ ███╗   ███╗██████╗  █████╗      █████╗ ██████╗
 ██╔════╝██╔══██╗████╗ ████║██╔══██╗██╔══██╗    ██╔══██╗██╔══██╗
 ███████╗███████║██╔████╔██║██████╔╝███████║    ███████║██║  ██║
 ╚════██║██╔══██║██║╚██╔╝██║██╔══██╗██╔══██║    ██╔══██║██║  ██║
 ███████║██║  ██║██║ ╚═╝ ██║██████╔╝██║  ██║    ██║  ██║██████╔╝
 ╚══════╝╚═╝  ╚═╝╚═╝     ╚═╝╚═════╝ ╚═╝  ╚═╝    ╚═╝  ╚═╝╚═════╝
EOF
  printf '%b\n' "${C_RESET}"
  print_line "${C_GRAY}   Debian 13 • Samba ${SAMBA_VERSION} • Functional Level 2016${C_RESET}"
  echo
}

section() {
  local icon="$1"
  local title="$2"
  printf "%*s%b%s%b %b%s%b\n\n" \
    "$LEFT_MARGIN" "" \
    "$C_YELLOW" "$icon" "$C_RESET" \
    "$C_YELLOW" "$title" "$C_RESET"
}

kv() {
  local icon="$1"
  local label="$2"
  local value="$3"

  printf "%*s%b%s%b" "$LEFT_MARGIN" "" "$C_CYAN" "$icon" "$C_RESET"
  col "$LABEL_COL"
  printf "%b%s%b" "$C_WHITE" "$label" "$C_RESET"
  col "$VALUE_COL"
  printf "%b%s%b\n" "$C_GREEN" "$value" "$C_RESET"
}

prompt_inline() {
  local icon="$1"
  local label="$2"

  printf "%*s%b%s%b" "$LEFT_MARGIN" "" "$C_CYAN" "$icon" "$C_RESET"
  col "$PROMPT_LABEL_COL"
  printf "%b%s%b" "$C_WHITE" "$label" "$C_RESET"
  col "$PROMPT_INPUT_COL"
}

task_begin() {
  local icon="$1"
  local label="$2"

  CURRENT_LABEL="$label"

  printf "%*s%b%s%b" "$LEFT_MARGIN" "" "$C_BLUE" "$icon" "$C_RESET"
  col "$TASK_LABEL_COL"
  printf "%-*s" "$TASK_TEXT_WIDTH" "$label"
}

spinner_wait() {
  local pid="$1"
  local frames=('⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏')
  local i=0

  while kill -0 "$pid" 2>/dev/null; do
    col "$STATUS_COL"
    printf "%b%s%b" "$C_YELLOW" "${frames[i]}" "$C_RESET"
    i=$(( (i + 1) % ${#frames[@]} ))
    sleep 0.12
  done
}

task_ok() {
  col "$STATUS_COL"
  printf "%b✔%b\n" "$C_GREEN" "$C_RESET"
}

task_fail() {
  col "$STATUS_COL"
  printf "%b❌%b\n" "$C_RED" "$C_RESET"
}

run_task() {
  local icon="$1"
  local label="$2"
  local cmd="$3"

  CURRENT_LABEL="$label"
  CURRENT_CMD="$cmd"

  task_begin "$icon" "$label"

  bash -lc "$cmd" >>"$LOG_FILE" 2>&1 &
  local pid=$!
  spinner_wait "$pid"

  if wait "$pid"; then
    task_ok
  else
    task_fail
    return 1
  fi
}

fail_trap() {
  local exit_code=$?
  task_fail
  echo
  section "❌" "Erro na instalação"
  kv "🧾" "Etapa" "$CURRENT_LABEL"
  kv "🔢" "Exit code" "$exit_code"
  kv "📄" "Log" "$LOG_FILE"
  echo
  print_line "${C_RED}   Comando:${C_RESET}"
  print_line "   ${CURRENT_CMD}"
  echo
  print_line "${C_YELLOW}   Últimas 60 linhas do log${C_RESET}"
  tail -n 60 "$LOG_FILE" || true
  exit "${exit_code}"
}

trap fail_trap ERR

confirm_yes_no() {
  local prompt="$1"
  local default="${2:-Y}"
  local answer=""
  if [[ "$default" == "Y" ]]; then
    read -r -p "$prompt [Y/n]: " answer
    answer="${answer:-Y}"
  else
    read -r -p "$prompt [y/N]: " answer
    answer="${answer:-N}"
  fi
  [[ "$answer" =~ ^[Yy]$ ]]
}

detect_iface() {
  ip route get 1.1.1.1 2>/dev/null | awk '/dev/ {for(i=1;i<=NF;i++) if($i=="dev") {print $(i+1); exit}}'
}

detect_ip_cidr() {
  local iface="$1"
  ip -4 -o addr show dev "$iface" scope global | awk '{print $4}' | head -n1
}

detect_gateway() {
  ip route | awk '/default/ {print $3; exit}'
}

detect_dns_servers() {
  awk '/^nameserver /{print $2}' /etc/resolv.conf | head -n 2
}

validate_fqdn() {
  local fqdn="$1"
  [[ "$fqdn" =~ ^[A-Za-z0-9][A-Za-z0-9.-]*\.[A-Za-z]{2,}$ ]]
}

write_hosts() {
  cat > /etc/hosts <<EOF
127.0.0.1 localhost
${IP_ADDR} ${HOST_FQDN} ${HOST_SHORT}
EOF
}

require_root
: > "$LOG_FILE"
banner

# Autodetect
IFACE="$(detect_iface)"
[[ -n "$IFACE" ]] || { echo "Não foi possível detectar a interface principal."; exit 1; }

IP_CIDR_DETECTED="$(detect_ip_cidr "$IFACE")"
[[ -n "$IP_CIDR_DETECTED" ]] || { echo "Não foi possível detectar IP/CIDR da interface $IFACE."; exit 1; }

IP_ADDR="${IP_CIDR_DETECTED%/*}"
CIDR="${IP_CIDR_DETECTED#*/}"
GATEWAY="$(detect_gateway)"
[[ -n "$GATEWAY" ]] || { echo "Não foi possível detectar gateway."; exit 1; }

mapfile -t DNS_DETECTED < <(detect_dns_servers)
DNS1="${DNS_DETECTED[0]:-}"
DNS2="${DNS_DETECTED[1]:-}"
HOST_SHORT="$(hostname -s)"

# Perguntas
section "📝" "Entrada"

while true; do
  prompt_inline "🌐" "Domínio:"
  read -r AD_DOMAIN
  validate_fqdn "$AD_DOMAIN" && break
  print_line "${C_RED}    Domínio inválido.${C_RESET}"
done

while true; do
  prompt_inline "🔐" "Senha do Administrator:"
  read -r -s ADMIN_PASS
  echo
  [[ -n "$ADMIN_PASS" ]] && break
  print_line "${C_RED}    A senha não pode ser vazia.${C_RESET}"
done

while true; do
  prompt_inline "🔐" "Confirmar senha:"
  read -r -s ADMIN_PASS_CONFIRM
  echo
  [[ "$ADMIN_PASS" == "$ADMIN_PASS_CONFIRM" ]] && break
  print_line "${C_RED}    As senhas não conferem.${C_RESET}"

  while true; do
    prompt_inline "🔐" "Senha do Administrator:"
    read -r -s ADMIN_PASS
    echo
    [[ -n "$ADMIN_PASS" ]] && break
    print_line "${C_RED}    A senha não pode ser vazia.${C_RESET}"
  done
done

while true; do
  prompt_inline "👨🏻‍💻" "Usuário Admin:"
  read -r EXTRA_ADMIN_USER
  [[ -n "$EXTRA_ADMIN_USER" ]] && break
  print_line "${C_RED}    O usuário admin não pode ser vazio.${C_RESET}"
done

# Derivados
REALM="$(printf '%s' "$AD_DOMAIN" | tr '[:lower:]' '[:upper:]')"
NETBIOS="$(printf '%s' "$AD_DOMAIN" | cut -d. -f1 | tr '[:lower:]' '[:upper:]' | tr -cd 'A-Z0-9' | cut -c1-15)"
HOST_FQDN="${HOST_SHORT}.${AD_DOMAIN}"

# Resumo
echo
section "✨" "Using Advanced Settings"
kv "🖧" "Interface" "$IFACE"
kv "🌍" "IP Address" "${IP_ADDR}/${CIDR}"
kv "🚪" "Gateway" "$GATEWAY"
kv "📡" "DNS Servers" "${DNS1}${DNS2:+, $DNS2}"
kv "🏷️" "Hostname" "$HOST_SHORT"
kv "💻" "FQDN" "$HOST_FQDN"
kv "🌐" "Domain" "$AD_DOMAIN"
kv "🏛️" "Realm" "$REALM"
kv "📦" "NetBIOS" "$NETBIOS"
kv "👨🏻‍💻" "Usuário Admin" "$EXTRA_ADMIN_USER"
kv "🔧" "Samba Version" "$SAMBA_VERSION"
kv "🧬" "Functional Level" "2016"
echo

printf "%*s" "$LEFT_MARGIN" ""
confirm_yes_no "Prosseguir com a instalação?" "Y" || {
  print_line "${C_YELLOW}   Instalação cancelada.${C_RESET}"
  exit 0
}

echo
section "🚀" "Deployment Progress"

ESC_IFACE="$(shell_escape "$IFACE")"
ESC_IP_ADDR="$(shell_escape "$IP_ADDR")"
ESC_CIDR="$(shell_escape "$CIDR")"
ESC_GATEWAY="$(shell_escape "$GATEWAY")"
ESC_DNS1="$(shell_escape "$DNS1")"
ESC_DNS2="$(shell_escape "$DNS2")"
ESC_HOST_SHORT="$(shell_escape "$HOST_SHORT")"
ESC_HOST_FQDN="$(shell_escape "$HOST_FQDN")"
ESC_AD_DOMAIN="$(shell_escape "$AD_DOMAIN")"
ESC_REALM="$(shell_escape "$REALM")"
ESC_NETBIOS="$(shell_escape "$NETBIOS")"
ESC_ADMIN_PASS="$(shell_escape "$ADMIN_PASS")"
ESC_EXTRA_ADMIN_USER="$(shell_escape "$EXTRA_ADMIN_USER")"
ESC_INSTALL_PREFIX="$(shell_escape "$INSTALL_PREFIX")"
ESC_SRC_DIR="$(shell_escape "$SRC_DIR")"
ESC_BUILD_DIR="$(shell_escape "$BUILD_DIR")"
ESC_TARBALL="$(shell_escape "$SAMBA_TARBALL")"
ESC_URL="$(shell_escape "$SAMBA_URL")"

run_task "🔎" "Validando conectividade" "ping -c 1 ${ESC_GATEWAY}"
run_task "🔎" "Validando alcance do DNS" "ping -c 1 ${ESC_DNS1}"
run_task "🏷️" "Definindo hostname" "hostnamectl set-hostname ${ESC_HOST_FQDN}"

CURRENT_LABEL="Gravando /etc/hosts"
CURRENT_CMD="write_hosts"
task_begin "📄" "$CURRENT_LABEL"
write_hosts >>"$LOG_FILE" 2>&1
task_ok

run_task "🖧" "Aplicando rede estática" "
cat > /etc/network/interfaces <<'EOF'
auto lo
iface lo inet loopback

auto ${IFACE}
iface ${IFACE} inet static
    address ${IP_ADDR}/${CIDR}
    gateway ${GATEWAY}
EOF
systemctl stop dhcpcd 2>/dev/null || true
systemctl disable dhcpcd 2>/dev/null || true
ip addr flush dev ${ESC_IFACE} || true
systemctl restart networking || true
ifdown ${ESC_IFACE} 2>/dev/null || true
ifup ${ESC_IFACE}
"

run_task "📡" "Configurando resolver inicial" "
systemctl disable --now systemd-resolved 2>/dev/null || true
rm -f /etc/resolv.conf
cat > /etc/resolv.conf <<'EOF'
search ${AD_DOMAIN}
nameserver ${DNS1}
EOF
"

if [[ -n "${DNS2:-}" ]]; then
  CURRENT_LABEL="Adicionando DNS secundário"
  CURRENT_CMD="echo nameserver ${DNS2} >> /etc/resolv.conf"
  task_begin "📡" "$CURRENT_LABEL"
  printf 'nameserver %s\n' "$DNS2" >> /etc/resolv.conf
  task_ok
fi

run_task "📦" "Atualizando índice de pacotes" "apt-get update"

run_task "🧹" "Removendo Samba do repositório" "
systemctl stop samba-ad-dc smbd nmbd winbind 2>/dev/null || true
systemctl disable samba-ad-dc smbd nmbd winbind 2>/dev/null || true
systemctl mask smbd nmbd winbind 2>/dev/null || true
DEBIAN_FRONTEND=noninteractive apt-get purge -y samba samba-ad-dc samba-ad-provision samba-common samba-common-bin samba-dsdb-modules samba-libs smbclient winbind libnss-winbind libpam-winbind python3-samba tdb-tools || true
DEBIAN_FRONTEND=noninteractive apt-get autoremove --purge -y || true
"

run_task "📚" "Instalando dependências" "
DEBIAN_FRONTEND=noninteractive apt-get install -y \
  build-essential wget curl tar gzip xz-utils gnupg dirmngr ca-certificates \
  python3 python3-dev python3-setuptools python3-markdown python3-dnspython python3-cryptography \
  perl perl-modules-5.40 pkg-config flex bison gdb acl attr rsync dnsutils chrony \
  libacl1-dev libattr1-dev libblkid-dev libbsd-dev libcap-dev libcups2-dev \
  libgnutls28-dev libgpgme-dev libjansson-dev libjson-perl libldap2-dev liblmdb-dev \
  libncurses-dev libpam0g-dev libparse-yapp-perl libpopt-dev libreadline-dev \
  libsqlite3-dev libsystemd-dev libtasn1-6-dev libtasn1-bin libtirpc-dev libutf8proc-dev \
  zlib1g-dev xsltproc docbook-xml docbook-xsl krb5-user krb5-config \
  libarchive-dev libssl-dev libicu-dev libdbus-1-dev
"

run_task "🕒" "Configurando sincronismo de hora" "
systemctl disable --now systemd-timesyncd 2>/dev/null || true
mkdir -p /etc/chrony/sources.d
rm -f /etc/chrony/sources.d/*
cat > /etc/chrony/sources.d/pfsense.sources <<'EOF'
server ${GATEWAY} iburst prefer
EOF
systemctl enable chrony
systemctl restart chrony
"

run_task "📁" "Preparando diretórios" "
mkdir -p ${ESC_SRC_DIR}
mkdir -p /etc/samba /var/lib/samba/private /var/cache/samba /var/log/samba /run/samba
chmod 755 /var/lib/samba
chmod 700 /var/lib/samba/private
cat > /etc/ld.so.conf.d/opt-samba.conf <<'EOF'
${INSTALL_PREFIX}/lib
${INSTALL_PREFIX}/lib64
EOF
ldconfig
"

run_task "⬇️" "Baixando Samba ${SAMBA_VERSION}" "
cd ${ESC_SRC_DIR}
rm -f ${ESC_TARBALL}
rm -rf ${ESC_BUILD_DIR}
wget -O ${ESC_TARBALL} ${ESC_URL}
"

run_task "📂" "Extraindo código-fonte" "
cd ${ESC_SRC_DIR}
tar -xzf ${ESC_TARBALL}
"

run_task "🛠️" "Configurando build" "
cd ${ESC_BUILD_DIR}
./configure \
  --prefix=${ESC_INSTALL_PREFIX} \
  --enable-fhs \
  --sysconfdir=/etc/samba \
  --localstatedir=/var \
  --with-systemd \
  --with-piddir=/run/samba \
  --with-lockdir=/run/samba \
  --with-statedir=/var/lib/samba \
  --with-cachedir=/var/cache/samba \
  --with-privatedir=/var/lib/samba/private \
  --with-logfilebase=/var/log/samba \
  --with-configdir=/etc/samba \
  --with-ads \
  --with-acl-support \
  --with-ldap \
  --with-pam \
  --with-winbind \
  --with-json
"

run_task "🔨" "Compilando Samba" "
cd ${ESC_BUILD_DIR}
make -j\$(nproc)
"

run_task "📥" "Instalando Samba" "
cd ${ESC_BUILD_DIR}
make install
ldconfig
cat > /etc/profile.d/samba-path.sh <<'EOF'
export PATH=${INSTALL_PREFIX}/bin:${INSTALL_PREFIX}/sbin:\$PATH
EOF
chmod 644 /etc/profile.d/samba-path.sh
"

run_task "🧽" "Limpando estado anterior" "
systemctl stop samba-ad-dc 2>/dev/null || true
rm -f /etc/samba/smb.conf
rm -f /etc/krb5.conf
find /var/lib/samba -mindepth 1 -maxdepth 1 ! -name private -exec rm -rf {} + 2>/dev/null || true
rm -rf /var/lib/samba/private/*
rm -rf /var/cache/samba/*
rm -rf /run/samba/*
"

run_task "🔐" "Provisionando Active Directory" "
${INSTALL_PREFIX}/bin/samba-tool domain provision \
  --use-rfc2307 \
  --realm=${ESC_REALM} \
  --domain=${ESC_NETBIOS} \
  --server-role=dc \
  --dns-backend=SAMBA_INTERNAL \
  --host-name=${ESC_HOST_SHORT} \
  --host-ip=${ESC_IP_ADDR} \
  --adminpass=${ESC_ADMIN_PASS} \
  --option='ad dc functional level = 2016' \
  --function-level=2016
"

run_task "⚙️" "Aplicando ajustes pós-provision" "
cp /var/lib/samba/private/krb5.conf /etc/krb5.conf
chmod 644 /etc/krb5.conf
python3 - <<'PY'
from pathlib import Path
p = Path('/etc/samba/smb.conf')
s = p.read_text()

wanted = []
wanted.append('\\tdns forwarder = ${DNS1}\\n')
if '${DNS2}'.strip():
    wanted.append('\\tdns forwarder = ${DNS2}\\n')
wanted.append('\\tad dc functional level = 2016\\n')

if '[global]\\n' in s:
    for line in reversed(wanted):
        if line.strip() not in s:
            s = s.replace('[global]\\n', '[global]\\n' + line, 1)

p.write_text(s)
PY
rm -f /etc/resolv.conf
cat > /etc/resolv.conf <<'EOF'
search ${AD_DOMAIN}
nameserver 127.0.0.1
EOF
"

run_task "🚀" "Criando serviço systemd" "
cat > /etc/systemd/system/samba-ad-dc.service <<'EOF'
[Unit]
Description=Samba Active Directory Domain Controller
After=network-online.target remote-fs.target nss-lookup.target time-sync.target
Wants=network-online.target

[Service]
Type=forking
PIDFile=/run/samba/samba.pid
Environment=KRB5_CONFIG=/etc/krb5.conf
ExecStartPre=/bin/mkdir -p /run/samba
ExecStartPre=/bin/chmod 755 /run/samba
ExecStart=${INSTALL_PREFIX}/sbin/samba -D
ExecReload=/bin/kill -HUP \$MAINPID
ExecStop=/bin/kill -TERM \$MAINPID
Restart=on-failure
RestartSec=5
LimitNOFILE=65536

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable samba-ad-dc
systemctl restart samba-ad-dc
sleep 8
"

run_task "🌐" "Validando DNS do domínio" "
host -t A ${ESC_HOST_FQDN} 127.0.0.1
host -t SRV _ldap._tcp.${ESC_AD_DOMAIN} 127.0.0.1
host -t SRV _kerberos._udp.${ESC_AD_DOMAIN} 127.0.0.1
host -t SRV _ldap._tcp.dc._msdcs.${ESC_AD_DOMAIN} 127.0.0.1
"

run_task "🧪" "Validando Kerberos" "
printf '%s\n' ${ESC_ADMIN_PASS} | kinit administrator
klist
"

run_task "👤" "Criando usuário admin adicional" "
${INSTALL_PREFIX}/bin/samba-tool user create ${ESC_EXTRA_ADMIN_USER} ${ESC_ADMIN_PASS}
${INSTALL_PREFIX}/bin/samba-tool group addmembers 'Administrators' ${ESC_EXTRA_ADMIN_USER}
${INSTALL_PREFIX}/bin/samba-tool group addmembers 'Domain Admins' ${ESC_EXTRA_ADMIN_USER}
${INSTALL_PREFIX}/bin/samba-tool group addmembers 'Enterprise Admins' ${ESC_EXTRA_ADMIN_USER}
${INSTALL_PREFIX}/bin/samba-tool group addmembers 'Schema Admins' ${ESC_EXTRA_ADMIN_USER}
"

REVERSE_NET="$(printf '%s' "$IP_ADDR" | awk -F. '{print $3"."$2"."$1".in-addr.arpa"}')"
REVERSE_PTR_OCTET="$(printf '%s' "$IP_ADDR" | awk -F. '{print $4}')"
ESC_REVERSE_NET="$(shell_escape "$REVERSE_NET")"
ESC_REVERSE_PTR_OCTET="$(shell_escape "$REVERSE_PTR_OCTET")"

run_task "🔁" "Criando zona reversa" "
${INSTALL_PREFIX}/bin/samba-tool dns zonecreate 127.0.0.1 ${ESC_REVERSE_NET} -U administrator%${ESC_ADMIN_PASS}
${INSTALL_PREFIX}/bin/samba-tool dns add 127.0.0.1 ${ESC_REVERSE_NET} ${ESC_REVERSE_PTR_OCTET} PTR ${ESC_HOST_FQDN} -U administrator%${ESC_ADMIN_PASS}
host ${ESC_IP_ADDR} 127.0.0.1
"

echo
section "✅" "Instalação concluída"
kv "✅" "Status" "Installation completed successfully"
kv "🧩" "Samba Version" "$(${INSTALL_PREFIX}/sbin/samba -V)"
kv "💻" "Hostname" "$(hostname -f)"
kv "🌐" "Domain" "$AD_DOMAIN"
kv "🏛️" "Realm" "$REALM"
kv "📦" "NetBIOS" "$NETBIOS"
kv "👤" "Usuário Admin" "$EXTRA_ADMIN_USER"
kv "📄" "Log" "$LOG_FILE"
echo
