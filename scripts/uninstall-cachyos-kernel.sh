#!/usr/bin/env bash
# Desinstala los kernels de CachyOS instalados manualmente en cualquier Void Linux (doas, sudo o root).

set -euo pipefail

# shellcheck source=_common.sh
. "$(cd "$(dirname "$0")" && pwd)/_common.sh"

RESTORE_GRUB=0
FORCE=0

for arg in "$@"; do
	case "${arg}" in
		--restore-grub) RESTORE_GRUB=1 ;;
		--force) FORCE=1 ;;
		-h|--help) echo "Uso: $0 [--restore-grub] [--force]"; exit 0 ;;
		*) echo "Argumento desconocido: ${arg}" >&2; exit 1 ;;
	esac
done

CURRENT_KVER=$(uname -r)
if echo "${CURRENT_KVER}" | grep -q "cachyos" && [ "${FORCE}" -eq 0 ]; then
	echo "ERROR: Actualmente estás usando el kernel ${CURRENT_KVER}." >&2
	echo "Reinicia con tu kernel de Void Linux antes de desinstalarlo, o usa --force." >&2
	exit 1
fi

echo "[1/5] Buscando archivos del kernel de CachyOS..."
for f in /boot/*cachyos*; do
	[ -e "${f}" ] || continue
	if command -v sbctl >/dev/null 2>&1; then
		as_root sbctl remove-file "${f}" >/dev/null 2>&1 || true
	fi
	as_root rm -fv "${f}"
done

echo "[2/5] Eliminando módulos en /lib/modules..."
for d in /lib/modules/*cachyos* /usr/lib/modules/*cachyos*; do
	[ -d "${d}" ] || continue
	as_root rm -rf "${d}"
done

echo "[3/5] Limpiando carpetas temporales..."
rm -rf ./cachyos-kernel-work ./cachyos-eac-efi-work ./cachyos-nvidia-work

echo "[4/5] Verificando configuración de GRUB..."
if [ "${RESTORE_GRUB}" -eq 1 ] && [ -f "/etc/default/grub.bak.eac" ]; then
	as_root cp -af "/etc/default/grub.bak.eac" "/etc/default/grub"
fi

echo "[5/5] Regenerando /boot/grub/grub.cfg..."
as_root grub-mkconfig -o /boot/grub/grub.cfg
echo "Desinstalación completada."
