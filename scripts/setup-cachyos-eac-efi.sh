#!/usr/bin/env bash
# Configura la cadena de arranque firmada oficial de CachyOS EAC en cualquier Void Linux
# sin reemplazar GRUB: instala systemd-boot-cachyos-signed + linux-cachyos-eac
# + cachyos-eac-signing-key en $ESP/EFI/cachyos-eac y crea la entrada UEFI "CachyOS EAC".
#
# Uso:
#   ./scripts/setup-cachyos-eac-efi.sh               # Configura kernel EAC + systemd-boot firmado + CA y lo pone por defecto
#   ./scripts/setup-cachyos-eac-efi.sh --with-nvidia # Incluye módulo NVIDIA firmado (Turing+)
#   ./scripts/setup-cachyos-eac-efi.sh --no-default  # Mantiene GRUB como arranque UEFI principal
#   ./scripts/setup-cachyos-eac-efi.sh --boot-eac    # Programa BootNext hacia "CachyOS EAC" y reinicia
#   ./scripts/setup-cachyos-eac-efi.sh --set-default # Pone "CachyOS EAC" como arranque UEFI por defecto
#   ./scripts/setup-cachyos-eac-efi.sh --remove      # Elimina entrada UEFI y archivos $ESP/EFI/cachyos-eac

set -euo pipefail

# shellcheck source=_common.sh
. "$(cd "$(dirname "$0")" && pwd)/_common.sh"

MIRROR="https://mirror.cachyos.org/repo/x86_64/cachyos"
ESP="$(detect_esp)"
DEST="${ESP}/EFI/cachyos-eac"
WORKDIR="${PWD}/cachyos-eac-efi-work"
IOMMU_PARAM="$(detect_iommu_param)"
# Epic EAC v2 valida literalmente 'iommu.passthrough=0' y 'intel_iommu=on' en /proc/cmdline (incluso en AMD)
if [ "${IOMMU_PARAM}" = "amd_iommu=on" ]; then
	EAC_OPTIONS="lockdown=integrity lsm=landlock,lockdown,yama,integrity,bpf iommu.passthrough=0 intel_iommu=on amd_iommu=on module.sig_enforce=1 sysctl.kernel.kexec_load_disabled=1"
else
	EAC_OPTIONS="lockdown=integrity lsm=landlock,lockdown,yama,integrity,bpf iommu.passthrough=0 intel_iommu=on module.sig_enforce=1 sysctl.kernel.kexec_load_disabled=1"
fi

WITH_NVIDIA=0
BOOT_EAC=0
SET_DEFAULT=0
NO_DEFAULT=0
REMOVE=0

for arg in "$@"; do
	case "${arg}" in
		--with-nvidia) WITH_NVIDIA=1 ;;
		--boot-eac) BOOT_EAC=1 ;;
		--set-default) SET_DEFAULT=1 ;;
		--no-default) NO_DEFAULT=1 ;;
		--remove) REMOVE=1 ;;
		-h|--help)
			echo "Uso: $0 [--with-nvidia] [--no-default] [--boot-eac] [--set-default] [--remove]"
			exit 0
			;;
		*)
			echo "Argumento desconocido: ${arg}" >&2
			exit 1
			;;
	esac
done

_ensure_eac_uefi_entry() {
	local num
	num=$(as_root efibootmgr | sed -n 's/^Boot\([0-9A-F]\{4\}\)\*\? CachyOS EAC.*/\1/p' | head -n 1)
	if [ -z "${num}" ] && as_root test -f "${DEST}/systemd-bootx64.efi"; then
		echo "Creando entrada UEFI 'CachyOS EAC' en NVRAM..." >&2
		local esp_dev esp_disk esp_part create_flag="--create"
		[ "${NO_DEFAULT}" -eq 1 ] && create_flag="--create-only"
		esp_dev=$(findmnt -no SOURCE "${ESP}" | sed 's/\[.*\]//')
		esp_disk="/dev/$(lsblk -no PKNAME "${esp_dev}")"
		esp_part=$(cat "/sys/class/block/$(basename "${esp_dev}")/partition")
		as_root efibootmgr "${create_flag}" --disk "${esp_disk}" --part "${esp_part}" \
			--label "CachyOS EAC" --loader '\EFI\cachyos-eac\systemd-bootx64.efi' >/dev/null
		num=$(as_root efibootmgr | sed -n 's/^Boot\([0-9A-F]\{4\}\)\*\? CachyOS EAC.*/\1/p' | head -n 1)
	fi
	echo "${num}"
}

if [ "${BOOT_EAC}" -eq 1 ]; then
	EAC_BOOTNUM=$(_ensure_eac_uefi_entry)
	if [ -z "${EAC_BOOTNUM}" ]; then
		echo "ERROR: No se encontró la entrada UEFI 'CachyOS EAC'. Ejecuta primero $0." >&2
		exit 1
	fi
	echo "Programando BootNext=${EAC_BOOTNUM} (CachyOS EAC) y reiniciando..."
	as_root efibootmgr --bootnext "${EAC_BOOTNUM}"
	as_root reboot
	exit 0
fi

if [ "${SET_DEFAULT}" -eq 1 ]; then
	EAC_BOOTNUM=$(_ensure_eac_uefi_entry)
	if [ -z "${EAC_BOOTNUM}" ]; then
		echo "ERROR: No se encontró la entrada UEFI 'CachyOS EAC'. Ejecuta primero $0." >&2
		exit 1
	fi
	CUR_ORDER=$(as_root efibootmgr | sed -n 's/^BootOrder: //p' | head -n 1)
	NEW_ORDER="${EAC_BOOTNUM}"
	IFS=',' read -ra ORDER_ARR <<< "${CUR_ORDER}"
	for item in "${ORDER_ARR[@]}"; do
		if [ "${item}" != "${EAC_BOOTNUM}" ] && [ -n "${item}" ]; then
			NEW_ORDER="${NEW_ORDER},${item}"
		fi
	done
	echo "Estableciendo BootOrder=${NEW_ORDER} (CachyOS EAC por defecto)..."
	as_root efibootmgr -o "${NEW_ORDER}"
	exit 0
fi

if [ "${REMOVE}" -eq 1 ]; then
	EAC_BOOTNUM=$(as_root efibootmgr | sed -n 's/^Boot\([0-9A-F]\{4\}\)\*\? CachyOS EAC.*/\1/p' | head -n 1)
	if [ -n "${EAC_BOOTNUM}" ]; then
		as_root efibootmgr -b "${EAC_BOOTNUM}" -B >/dev/null
	fi
	as_root rm -rf "${DEST}" "${ESP}/loader/entries/cachyos-eac.conf" /usr/lib/modules/*-cachyos-eac
	echo "Entrada 'CachyOS EAC' eliminada."
	exit 0
fi

echo "[1/6] Verificando dependencias (sbctl, efibootmgr, dracut, zstd, curl, tar)..."
REQUIRED_PKGS=(sbctl efibootmgr dracut zstd curl tar)
MISSING_PKGS=()
for pkg in "${REQUIRED_PKGS[@]}"; do
	if ! xbps-query "${pkg}" >/dev/null 2>&1; then
		MISSING_PKGS+=("${pkg}")
	fi
done
if [ "${#MISSING_PKGS[@]}" -gt 0 ]; then
	as_root xbps-install -Sy "${MISSING_PKGS[@]}"
fi

rm -rf "${WORKDIR}"
mkdir -p "${WORKDIR}/extract"

echo "[2/6] Descargando paquetes CachyOS EAC (kernel, systemd-boot firmado y CA)..."
INDEX_HTML=$(curl -sSfL "${MIRROR}/")
PKGS=("linux-cachyos-eac" "systemd-boot-cachyos-signed" "cachyos-eac-signing-key")
if [ "${WITH_NVIDIA}" -eq 1 ]; then
	PKGS+=("linux-cachyos-eac-nvidia-open")
fi

for pkg in "${PKGS[@]}"; do
	if [ "${pkg}" = "cachyos-eac-signing-key" ] || [ "${pkg}" = "systemd-boot-cachyos-signed" ]; then
		FILE=$(echo "${INDEX_HTML}" | grep -oE "${pkg}-[0-9][^\"'<>]*-(any|x86_64)\.pkg\.tar\.zst" | grep -v '\.sig$' | sort -V | tail -n 1)
	else
		FILE=$(echo "${INDEX_HTML}" | grep -oE "${pkg}-[0-9][^\"'<>]*-x86_64\.pkg\.tar\.zst" | grep -v '\.sig$' | sort -V | tail -n 1)
	fi
	if [ -z "${FILE}" ]; then
		echo "ERROR: No se encontró ${pkg} en ${MIRROR}" >&2
		exit 1
	fi
	echo "  -> ${FILE}"
	curl -fL --progress-bar "${MIRROR}/${FILE}" -o "${WORKDIR}/${FILE}"
	zstd -dc "${WORKDIR}/${FILE}" | tar -xf - -C "${WORKDIR}/extract"
done

KVER_DIR=$(find "${WORKDIR}/extract/usr/lib/modules" -mindepth 1 -maxdepth 1 -type d | head -n 1)
KVER=$(basename "${KVER_DIR}")
echo "Kernel detectado: ${KVER}"

echo "[3/6] Instalando módulos en /usr/lib/modules/${KVER} y kernel/initramfs en ${DEST}..."
as_root rm -rf /usr/lib/modules/*-cachyos-eac
as_root cp -rf "${KVER_DIR}" /usr/lib/modules/
as_root depmod -a "${KVER}"

as_root mkdir -p "${DEST}"
as_root install -m 644 "/usr/lib/modules/${KVER}/vmlinuz" "${DEST}/vmlinuz"
as_root dracut --force --kver "${KVER}" "${DEST}/initramfs.img"

echo "[4/6] Instalando systemd-boot firmado por CachyOS y CachyOS EAC CA..."
SIGNED_SDBOOT="${WORKDIR}/extract/usr/lib/systemd/boot/efi/systemd-bootx64.efi.signed"
if [ ! -f "${SIGNED_SDBOOT}" ]; then
	echo "ERROR: No se encontró systemd-bootx64.efi.signed en el paquete." >&2
	exit 1
fi
as_root install -m 644 "${SIGNED_SDBOOT}" "${DEST}/systemd-bootx64.efi"

if [ -d "${WORKDIR}/extract/usr/share/secureboot" ]; then
	as_root cp -rf "${WORKDIR}/extract/usr/share/secureboot/"* /usr/share/secureboot/ 2>/dev/null || true
fi
if [ -d "${WORKDIR}/extract/var/lib/sbctl" ]; then
	as_root mkdir -p /var/lib/sbctl
	as_root cp -rf "${WORKDIR}/extract/var/lib/sbctl/"* /var/lib/sbctl/ 2>/dev/null || true
fi

for f in "${DEST}/vmlinuz" "${DEST}/systemd-bootx64.efi"; do
	as_root sbctl remove-file "${f}" >/dev/null 2>&1 || true
done

echo "[5/6] Creando entrada UEFI 'CachyOS EAC' y configuración de systemd-boot..."
EAC_BOOTNUM=$(_ensure_eac_uefi_entry)
if [ "${NO_DEFAULT}" -eq 0 ] && [ -n "${EAC_BOOTNUM}" ]; then
	CUR_ORDER=$(as_root efibootmgr | sed -n 's/^BootOrder: //p' | head -n 1)
	NEW_ORDER="${EAC_BOOTNUM}"
	IFS=',' read -ra ORDER_ARR <<< "${CUR_ORDER}"
	for item in "${ORDER_ARR[@]}"; do
		if [ "${item}" != "${EAC_BOOTNUM}" ] && [ -n "${item}" ]; then
			NEW_ORDER="${NEW_ORDER},${item}"
		fi
	done
	echo "Estableciendo 'CachyOS EAC' (${EAC_BOOTNUM}) como arranque UEFI por defecto..."
	as_root efibootmgr -o "${NEW_ORDER}" >/dev/null
	as_root efibootmgr | grep -E '^(BootOrder|Boot[0-9A-F]{4}\*? CachyOS EAC)' || true
elif [ -z "${EAC_BOOTNUM}" ]; then
	echo "AVISO: No se pudo registrar 'CachyOS EAC' en efibootmgr." >&2
fi

CMDLINE_BASE=$(sed -E 's/(^| )(BOOT_IMAGE|initrd)=[^ ]*//g' /proc/cmdline | xargs)
EAC_OPTS="${CMDLINE_BASE} ${EAC_OPTIONS}"

as_root mkdir -p "${ESP}/loader/entries"
TMP_CONF=$(mktemp)
printf 'title   Void Linux (CachyOS EAC)\nlinux   /EFI/cachyos-eac/vmlinuz\ninitrd  /EFI/cachyos-eac/initramfs.img\noptions %s\n' "${EAC_OPTS}" > "${TMP_CONF}"
as_root install -m 644 "${TMP_CONF}" "${ESP}/loader/entries/cachyos-eac.conf"

printf 'default cachyos-eac.conf\ntimeout 0\n' > "${TMP_CONF}"
as_root install -m 644 "${TMP_CONF}" "${ESP}/loader/loader.conf"
rm -f "${TMP_CONF}"

echo "[6/6] Enrolando claves Secure Boot (requiere BIOS en Setup Mode o --append si ya usas sbctl)..."
SB_STATUS=$(as_root sbctl status 2>&1 || true)
echo "${SB_STATUS}"
if echo "${SB_STATUS}" | grep -qi "Setup Mode:.*Enabled"; then
	if ! as_root test -f /var/lib/sbctl/keys/db/db.key && ! as_root test -f /usr/share/secureboot/keys/db/db.key; then
		as_root sbctl create-keys
	fi
	as_root sbctl enroll-keys --microsoft --custom
elif echo "${SB_STATUS}" | grep -qi "Secure Boot:.*Enabled"; then
	as_root sbctl enroll-keys --append --partial db --custom --ignore-immutable || true
else
	echo ""
	echo "AVISO: Tu BIOS NO está en Setup Mode. Entra a BIOS, borra las claves de Secure Boot,"
	echo "arranca Void Linux, ejecuta: ${ROOT_CMD[*]:-doas/sudo} sbctl enroll-keys --microsoft --custom"
	echo "y luego activa Secure Boot en la BIOS."
fi

echo ""
echo "Listo. Para arrancar en el entorno EAC una sola vez (sin tocar GRUB):"
echo "  ./scripts/setup-cachyos-eac-efi.sh --boot-eac"
echo "O para dejarlo como arranque por defecto:"
echo "  ./scripts/setup-cachyos-eac-efi.sh --set-default"
