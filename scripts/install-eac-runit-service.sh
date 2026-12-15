#!/usr/bin/env bash
# Instala el servicio Easy Anti-Cheat Linux v2 en cualquier Void Linux (runit) con doas, sudo o root.
# Basado en: https://github.com/crafer32/easyanticheat-voidlinux

set -euo pipefail

# shellcheck source=_common.sh
. "$(cd "$(dirname "$0")" && pwd)/_common.sh"

SCRIPT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SHIM_DIR="${SCRIPT_DIR}/shim"
LIBEXEC="/usr/local/lib/eac-compat"
SETUP="${LIBEXEC}/easyanticheat_eos_setup"
PLAYER_UID="${SUDO_UID:-${DOAS_UID:-$(id -u)}}"

if [ "${1:-}" = "--remove" ]; then
	echo "Desinstalando servicio EAC de runit..."
	if as_root test -x "${SETUP}"; then
		as_root_env PATH="/usr/local/bin:${PATH}" "${SETUP}" uninstall standalone || true
	fi
	as_root rm -f /var/service/easyanticheat_eos
	sleep 3
	as_root rm -rf /etc/sv/easyanticheat_eos "${LIBEXEC}"
	as_root rm -f /usr/local/bin/systemctl /usr/local/lib/libsystemd.so.0
	as_root ldconfig
	echo "Servicio EAC eliminado."
	exit 0
fi

echo "[1/4] Verificando dependencias (elogind, gcc, curl, python3, openssl)..."
REQUIRED_PKGS=(elogind gcc curl python3 openssl)
MISSING_PKGS=()
for pkg in "${REQUIRED_PKGS[@]}"; do
	if ! xbps-query "${pkg}" >/dev/null 2>&1; then
		MISSING_PKGS+=("${pkg}")
	fi
done
if [ "${#MISSING_PKGS[@]}" -gt 0 ]; then
	as_root xbps-install -Sy "${MISSING_PKGS[@]}"
fi

echo "[2/4] Creando /usr/local/lib/libsystemd.so.0 desde libelogind.so.0..."
if [ -e /usr/lib/libelogind.so.0 ]; then
	LIBELOGIND="/usr/lib/libelogind.so.0"
else
	LIBELOGIND=$(ldconfig -p | awk '$1 == "libelogind.so.0" && $2 ~ /x86-64/ {print $NF}' || true)
fi
if [ -z "${LIBELOGIND}" ]; then
	echo "ERROR: No se encontró libelogind.so.0 (instala elogind)." >&2
	exit 1
fi
REAL_LIBELOGIND=$(readlink -f "${LIBELOGIND}")
as_root mkdir -p /usr/local/lib
as_root python3 -c 'import sys; d = open(sys.argv[1], "rb").read(); open(sys.argv[2], "wb").write(d.replace(b"libelogind.so.0\0", b"libsystemd.so.0\0", 1))' \
	"${REAL_LIBELOGIND}" /usr/local/lib/libsystemd.so.0
as_root chmod 755 /usr/local/lib/libsystemd.so.0
as_root ldconfig

echo "[3/4] Compilando eac-socket-activate, instalando shim systemctl y servicio runit..."
as_root mkdir -p "${LIBEXEC}" /etc/sv/easyanticheat_eos
as_root gcc -O2 -o "${LIBEXEC}/eac-socket-activate" "${SHIM_DIR}/eac-socket-activate.c"
as_root install -m 755 "${SHIM_DIR}/systemctl" /usr/local/bin/systemctl

TMP_RUN=$(mktemp)
cat > "${TMP_RUN}" <<'EOF'
#!/bin/sh
exec 2>&1
[ -x /usr/local/bin/easyanticheat_eos ] || exec sv down easyanticheat_eos
exec /usr/local/lib/eac-compat/eac-socket-activate /usr/local/bin/easyanticheat_eos
EOF
as_root install -m 755 "${TMP_RUN}" /etc/sv/easyanticheat_eos/run
rm -f "${TMP_RUN}"

echo "[4/4] Descargando e instalando el servicio oficial easyanticheat_eos_setup (standalone)..."
TMP_SETUP=$(mktemp)
curl -fsSL -o "${TMP_SETUP}" https://modules-cdn.eac-prod.on.epicgames.com/service/linux_x64/easyanticheat_eos_setup
as_root install -m 755 "${TMP_SETUP}" "${SETUP}"
rm -f "${TMP_SETUP}"

as_root_env PATH="/usr/local/bin:${PATH}" "${SETUP}" install standalone --uid="${PLAYER_UID}"
sleep 4
"${SETUP}" verify-installation standalone
echo ""
echo "Servicio EAC instalado y activo en runit (/var/service/easyanticheat_eos)."
