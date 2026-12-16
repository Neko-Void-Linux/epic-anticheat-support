#!/usr/bin/env bash
# Firma el gestor de arranque (GRUB EFI) y kernels no firmados para Secure Boot en Void Linux,
# compatible con doas, sudo o root.

set -euo pipefail

# shellcheck source=_common.sh
. "$(cd "$(dirname "$0")" && pwd)/_common.sh"

ESP="$(detect_esp)"
SIGN_EAC_KERNEL=0
APPEND_EAC_CA=0
REINSTALL_GRUB=0
for arg in "$@"; do
	case "${arg}" in
		--sign-all-kernels) SIGN_EAC_KERNEL=1 ;;
		--append-eac-ca) APPEND_EAC_CA=1 ;;
		--reinstall-grub) REINSTALL_GRUB=1 ;;
		-h|--help)
			echo "Uso: $0 [--append-eac-ca] [--sign-all-kernels] [--reinstall-grub]"
			exit 0
			;;
		*)
			echo "Argumento desconocido: ${arg}" >&2
			exit 1
			;;
	esac
done

echo "[1/5] Verificando herramientas de firma Secure Boot (sbctl, sbsigntool, efibootmgr)..."
REQUIRED_PKGS=(sbctl sbsigntool efibootmgr)
MISSING_PKGS=()
for pkg in "${REQUIRED_PKGS[@]}"; do
	if ! xbps-query "${pkg}" >/dev/null 2>&1; then
		MISSING_PKGS+=("${pkg}")
	fi
done
if [ "${#MISSING_PKGS[@]}" -gt 0 ]; then
	as_root xbps-install -Sy "${MISSING_PKGS[@]}"
fi

echo "[2/5] Estado actual de Secure Boot:"
as_root sbctl status || true

echo ""
echo "[3/5] Creando claves propias si no existen..."
if ! as_root test -f /usr/share/secureboot/keys/db/db.key && ! as_root test -f /var/lib/sbctl/keys/db/db.key; then
	as_root sbctl create-keys
else
	echo "Las claves de sbctl ya existen; omitiendo create-keys."
fi

echo "[4/5] Enrolando claves en UEFI..."
if [ "${APPEND_EAC_CA}" -eq 1 ]; then
	as_root sbctl enroll-keys --append --partial db --custom --ignore-immutable || true
else
	if ! as_root sbctl enroll-keys --microsoft --custom; then
		echo "AVISO: 'sbctl enroll-keys --microsoft --custom' falló (¿BIOS no está en Setup Mode?)."
	fi
fi

echo "[5/5] Firmando binarios EFI (GRUB) y kernels estándar..."
if [ "${REINSTALL_GRUB}" -eq 1 ]; then
	BOOT_ID="void_grub"
	for candidate in neko NekoVoid void_grub GRUB void; do
		if as_root test -d "${ESP}/EFI/${candidate}"; then
			BOOT_ID="${candidate}"
			break
		fi
	done
	echo "Reinstalando GRUB (${BOOT_ID}) con módulos empaquetados y --disable-shim-lock..."
	GRUB_MODULES="part_gpt part_msdos fat ext2 btrfs xfs cryptodisk luks gcry_rijndael gcry_sha256 tpm normal linux configfile search search_fs_uuid search_label echo test all_video efi_gop font gfxterm"
	as_root grub-install --target=x86_64-efi --efi-directory="${ESP}" --bootloader-id="${BOOT_ID}" --modules="${GRUB_MODULES}" --disable-shim-lock
	# Si existe la entrada 'CachyOS EAC', mantenerla primera en BootOrder por defecto
	EAC_NUM=$(as_root efibootmgr | sed -n 's/^Boot\([0-9A-F]\{4\}\)\*\? CachyOS EAC.*/\1/p' | head -n 1)
	if [ -n "${EAC_NUM}" ]; then
		CUR_ORDER=$(as_root efibootmgr | sed -n 's/^BootOrder: //p' | head -n 1)
		NEW_ORDER="${EAC_NUM}"
		IFS=',' read -ra ORDER_ARR <<< "${CUR_ORDER}"
		for item in "${ORDER_ARR[@]}"; do
			if [ "${item}" != "${EAC_NUM}" ] && [ -n "${item}" ]; then
				NEW_ORDER="${NEW_ORDER},${item}"
			fi
		done
		as_root efibootmgr -o "${NEW_ORDER}" >/dev/null
		echo "Manteniendo 'CachyOS EAC' (${EAC_NUM}) como arranque UEFI por defecto."
	fi
fi

EFI_BINS=$(as_root find /boot -type f -iname "*.efi" 2>/dev/null || true)
for efi in ${EFI_BINS}; do
	if echo "${efi}" | grep -qE "cachyos-eac|systemd-bootx64\.efi"; then
		echo "Omitiendo firma de ${efi} (firmado por CachyOS EAC)."
		continue
	fi
	echo "Firmando EFI: ${efi}"
	as_root sbctl sign -s "${efi}" || true
done

for kimg in /boot/vmlinuz-*; do
	[ -e "${kimg}" ] || continue
	if echo "${kimg}" | grep -q "cachyos-eac" && [ "${SIGN_EAC_KERNEL}" -eq 0 ]; then
		echo "Omitiendo re-firma de ${kimg} para preservar la firma original de CachyOS EAC."
		continue
	fi
	echo "Firmando kernel: ${kimg}"
	as_root sbctl sign -s "${kimg}" || true
done

echo ""
echo "Claves enroladas (db):"
as_root sbctl list-enrolled-keys || true
echo ""
echo "Verificando firmas con sbctl verify:"
as_root_env ESP_PATH="${ESP}" sbctl verify || true
