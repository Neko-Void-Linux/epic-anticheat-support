#!/usr/bin/env bash
# Instala el kernel precompilado de CachyOS en cualquier Void Linux (doas, sudo o root)
# Uso:
#   ./scripts/install-cachyos-kernel.sh                  # Instala linux-cachyos-eac
#   ./scripts/install-cachyos-kernel.sh --variant=std    # Instala linux-cachyos estándar (x86_64_v3 o x86_64)
#   ./scripts/install-cachyos-kernel.sh --with-nvidia    # También descarga módulos nvidia-open para linux-cachyos-eac

set -euo pipefail

# shellcheck source=_common.sh
. "$(cd "$(dirname "$0")" && pwd)/_common.sh"

VARIANT="eac"
WITH_NVIDIA=0
WORKDIR="${PWD}/cachyos-kernel-work"

if grep -q "avx2" /proc/cpuinfo 2>/dev/null; then
	MIRROR_URL="https://mirror.cachyos.org/repo/x86_64_v3/cachyos-v3"
	STD_ARCH_SUFFIX="x86_64_v3"
else
	MIRROR_URL="https://mirror.cachyos.org/repo/x86_64/cachyos"
	STD_ARCH_SUFFIX="x86_64"
fi

for arg in "$@"; do
	case "${arg}" in
		--variant=std|--variant=cachyos) VARIANT="std" ;;
		--variant=eac) VARIANT="eac" ;;
		--with-nvidia) WITH_NVIDIA=1 ;;
		-h|--help)
			echo "Uso: $0 [--variant=eac|std] [--with-nvidia]"
			exit 0
			;;
		*)
			echo "Argumento desconocido: ${arg}" >&2
			exit 1
			;;
	esac
done

echo "[1/7] Verificando dependencias en Void Linux (xbps-query / xbps-install)..."
REQUIRED_PKGS=(curl tar zstd dracut grub-x86_64-efi)
MISSING_PKGS=()
for pkg in "${REQUIRED_PKGS[@]}"; do
	if ! xbps-query "${pkg}" >/dev/null 2>&1; then
		MISSING_PKGS+=("${pkg}")
	fi
done

if [ "${#MISSING_PKGS[@]}" -gt 0 ]; then
	echo "Instalando paquetes faltantes: ${MISSING_PKGS[*]}"
	as_root xbps-install -Sy "${MISSING_PKGS[@]}"
fi

if [ "${VARIANT}" = "eac" ]; then
	PKG_PREFIX="linux-cachyos-eac"
	ARCH_SUFFIX="x86_64"
else
	PKG_PREFIX="linux-cachyos"
	ARCH_SUFFIX="${STD_ARCH_SUFFIX}"
fi

echo "[2/7] Buscando última versión de ${PKG_PREFIX} en ${MIRROR_URL}..."
PKG_FILE=$(curl -sSfL "${MIRROR_URL}/" \
	| grep -oE "${PKG_PREFIX}-[0-9][^\"'<>]*-${ARCH_SUFFIX}\.pkg\.tar\.zst" \
	| grep -v '\.sig$' \
	| sort -V \
	| tail -n 1)

if [ -z "${PKG_FILE}" ]; then
	echo "ERROR: No se encontró el paquete ${PKG_PREFIX} en ${MIRROR_URL}" >&2
	exit 1
fi

rm -rf "${WORKDIR}"
mkdir -p "${WORKDIR}/extracted"

echo "[3/7] Descargando ${PKG_FILE}..."
curl -fL --progress-bar "${MIRROR_URL}/${PKG_FILE}" -o "${WORKDIR}/${PKG_FILE}"

echo "[4/7] Extrayendo paquete precompilado..."
zstd -dc "${WORKDIR}/${PKG_FILE}" | tar -xf - -C "${WORKDIR}/extracted"

if [ "${WITH_NVIDIA}" -eq 1 ] && [ "${VARIANT}" = "eac" ]; then
	NV_FILE=$(curl -sSfL "${MIRROR_URL}/" \
		| grep -oE "linux-cachyos-eac-nvidia-open-[0-9][^\"'<>]*-x86_64\.pkg\.tar\.zst" \
		| grep -v '\.sig$' \
		| sort -V \
		| tail -n 1 || true)
	if [ -n "${NV_FILE}" ]; then
		echo "Descargando y extrayendo módulo NVIDIA firmado: ${NV_FILE}..."
		curl -fL --progress-bar "${MIRROR_URL}/${NV_FILE}" -o "${WORKDIR}/${NV_FILE}"
		zstd -dc "${WORKDIR}/${NV_FILE}" | tar -xf - -C "${WORKDIR}/extracted"
	fi
fi

KVER_DIR=$(find "${WORKDIR}/extracted/usr/lib/modules" -mindepth 1 -maxdepth 1 -type d | head -n 1)
if [ -z "${KVER_DIR}" ]; then
	echo "ERROR: No se encontró el directorio de módulos dentro del paquete." >&2
	exit 1
fi
KVER=$(basename "${KVER_DIR}")
echo "Versión de kernel detectada: ${KVER}"

mkdir -p "${WORKDIR}/extracted/boot"
if [ -f "${KVER_DIR}/vmlinuz" ] && [ ! -f "${WORKDIR}/extracted/boot/vmlinuz-${KVER}" ]; then
	cp -fv "${KVER_DIR}/vmlinuz" "${WORKDIR}/extracted/boot/vmlinuz-${KVER}"
fi

echo "[5/7] Copiando kernel y módulos al sistema..."
as_root cp -rfv "${WORKDIR}/extracted/boot/"* /boot/
as_root cp -rfv "${WORKDIR}/extracted/usr/lib/modules/${KVER}" /lib/modules/

echo "[6/7] Ejecutando depmod y generando initramfs con dracut..."
as_root depmod -a "${KVER}"
as_root dracut --force "/boot/initramfs-${KVER}.img" "${KVER}"

echo "[7/7] Actualizando configuración de GRUB..."
as_root grub-mkconfig -o /boot/grub/grub.cfg

echo ""
echo "Instalación completada para ${KVER}."
