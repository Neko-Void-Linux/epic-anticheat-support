#!/usr/bin/env bash
# Pasos finales para habilitar parámetros EAC en GRUB, enrolar claves Secure Boot
# y verificar firmas en la partición EFI (compatible con doas, sudo o root).

set -euo pipefail

# shellcheck source=_common.sh
. "$(cd "$(dirname "$0")" && pwd)/_common.sh"

ESP="$(detect_esp)"
IOMMU_PARAM="$(detect_iommu_param)"
EAC_PARAMS=(
	"lockdown=integrity"
	"lsm=landlock,lockdown,yama,integrity,bpf"
	"iommu.passthrough=0"
	"intel_iommu=on"
	"module.sig_enforce=1"
	"sysctl.kernel.kexec_load_disabled=1"
)
if [ "${IOMMU_PARAM}" = "amd_iommu=on" ]; then
	EAC_PARAMS+=("amd_iommu=on")
fi

WITH_NVIDIA=0
for arg in "$@"; do
	case "${arg}" in
		--with-nvidia) WITH_NVIDIA=1 ;;
		-h|--help) echo "Uso: $0 [--with-nvidia]"; exit 0 ;;
		*) echo "Argumento desconocido: ${arg}" >&2; exit 1 ;;
	esac
done

if [ "${WITH_NVIDIA}" -eq 1 ]; then
	"$(dirname "$0")/install-cachyos-kernel.sh" --with-nvidia
fi

echo "[1/4] Configurando parámetros EAC en /etc/default/grub..."
GRUB_FILE="/etc/default/grub"
if [ ! -f "${GRUB_FILE}" ]; then
	echo "ERROR: No se encontró ${GRUB_FILE}" >&2
	exit 1
fi
if [ ! -f "${GRUB_FILE}.bak.eac" ]; then
	as_root cp -a "${GRUB_FILE}" "${GRUB_FILE}.bak.eac"
fi

CURRENT_LINE=$(grep -E '^GRUB_CMDLINE_LINUX_DEFAULT=' "${GRUB_FILE}" || true)
if [ -z "${CURRENT_LINE}" ]; then
	printf 'GRUB_CMDLINE_LINUX_DEFAULT="%s"\n' "${EAC_PARAMS[*]}" | as_root tee -a "${GRUB_FILE}" >/dev/null
else
	VAL=$(echo "${CURRENT_LINE}" | sed -E 's/^GRUB_CMDLINE_LINUX_DEFAULT="(.*)"$/\1/')
	for p in "${EAC_PARAMS[@]}"; do
		key="${p%%=*}"
		if ! echo " ${VAL} " | grep -qE " ${key}="; then
			VAL="${VAL} ${p}"
		fi
	done
	VAL=$(echo "${VAL}" | xargs)
	as_root sed -i -E "s|^GRUB_CMDLINE_LINUX_DEFAULT=.*|GRUB_CMDLINE_LINUX_DEFAULT=\"${VAL}\"|" "${GRUB_FILE}"
fi

as_root grub-mkconfig -o /boot/grub/grub.cfg

echo "[2/4] Verificando estado de Secure Boot..."
SB_STATUS=$(as_root sbctl status 2>&1 || true)
echo "${SB_STATUS}"

if echo "${SB_STATUS}" | grep -qi "Setup Mode:.*Enabled"; then
	as_root sbctl enroll-keys --microsoft --custom
else
	echo "AVISO: La BIOS no está en Setup Mode. Borra las claves en la BIOS y vuelve a ejecutar este script."
fi

echo "[3/4] Verificando firmas EFI en ${ESP}..."
as_root_env ESP_PATH="${ESP}" sbctl verify || true

echo "[4/4] Comprobando EAC Helper Service..."
if [ -f "./easyanticheat_eos_setup" ]; then
	chmod +x ./easyanticheat_eos_setup
	as_root ./easyanticheat_eos_setup install standalone || true
fi
