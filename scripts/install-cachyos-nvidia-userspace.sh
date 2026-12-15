#!/usr/bin/env bash
# Instala las librerías userspace de NVIDIA de CachyOS de forma aislada en /opt/nvidia-cachyos-eac/
# Compatible con doas, sudo o root en cualquier Void Linux.

set -euo pipefail

# shellcheck source=_common.sh
. "$(cd "$(dirname "$0")" && pwd)/_common.sh"

if grep -q "avx2" /proc/cpuinfo 2>/dev/null; then
	MIRROR_PKG="https://mirror.cachyos.org/repo/x86_64_v3/cachyos-v3"
	ARCH_SUFFIX="x86_64_v3"
else
	MIRROR_PKG="https://mirror.cachyos.org/repo/x86_64/cachyos"
	ARCH_SUFFIX="x86_64"
fi

DEST="/opt/nvidia-cachyos-eac"
WRAPPER="/usr/local/bin/nvidia-eac-run"
WORKDIR="${PWD}/cachyos-nvidia-work"

if [ "${1:-}" = "--remove" ]; then
	as_root rm -rf "${DEST}" "${WRAPPER}"
	echo "Eliminado ${DEST} y ${WRAPPER}."
	exit 0
fi

NV_VER=$(modinfo -F version nvidia 2>/dev/null || true)
if [ -z "${NV_VER}" ]; then
	echo "ERROR: No se pudo detectar la versión del módulo nvidia cargado." >&2
	exit 1
fi
echo "Versión del módulo nvidia del kernel actual: ${NV_VER}"

INDEX_HTML=$(curl -sSfL "${MIRROR_PKG}/")
PKG64=$(echo "${INDEX_HTML}" | grep -oE "nvidia-utils-${NV_VER}-[0-9]+-${ARCH_SUFFIX}\.pkg\.tar\.zst" | grep -v '\.sig$' | sort -V | tail -n 1 || true)
PKG32=$(echo "${INDEX_HTML}" | grep -oE "lib32-nvidia-utils-${NV_VER}-[0-9]+-${ARCH_SUFFIX}\.pkg\.tar\.zst" | grep -v '\.sig$' | sort -V | tail -n 1 || true)

if [ -z "${PKG64}" ]; then
	echo "ERROR: No se encontró nvidia-utils-${NV_VER} en ${MIRROR_PKG}" >&2
	exit 1
fi

rm -rf "${WORKDIR}"
mkdir -p "${WORKDIR}/root"

echo "Descargando ${PKG64}..."
curl -fL --progress-bar "${MIRROR_PKG}/${PKG64}" -o "${WORKDIR}/${PKG64}"
zstd -dc "${WORKDIR}/${PKG64}" | tar -xf - -C "${WORKDIR}/root"

if [ -n "${PKG32}" ]; then
	echo "Descargando ${PKG32}..."
	curl -fL --progress-bar "${MIRROR_PKG}/${PKG32}" -o "${WORKDIR}/${PKG32}"
	zstd -dc "${WORKDIR}/${PKG32}" | tar -xf - -C "${WORKDIR}/root"
fi

echo "Instalando en ${DEST}..."
as_root rm -rf "${DEST}"
as_root mkdir -p "${DEST}"
as_root cp -a "${WORKDIR}/root/." "${DEST}/"

ICD_FILE="${DEST}/usr/share/vulkan/icd.d/nvidia_icd.json"
if as_root test -f "${ICD_FILE}"; then
	as_root sed -i "s|\"library_path\": \"libGLX_nvidia.so.0\"|\"library_path\": \"${DEST}/usr/lib/libGLX_nvidia.so.0\"|g" "${ICD_FILE}"
fi

TMP_WRAP=$(mktemp)
cat > "${TMP_WRAP}" <<EOF
#!/bin/sh
export PATH="${DEST}/usr/bin:\${PATH}"
export LD_LIBRARY_PATH="${DEST}/usr/lib:${DEST}/usr/lib32\${LD_LIBRARY_PATH:+:\${LD_LIBRARY_PATH}}"
export VK_ICD_FILENAMES="${DEST}/usr/share/vulkan/icd.d/nvidia_icd.json"
export __EGL_VENDOR_LIBRARY_FILENAMES="${DEST}/usr/share/glvnd/egl_vendor.d/10_nvidia.json"
export __NV_PRIME_RENDER_OFFLOAD=1
export __GLX_VENDOR_LIBRARY_NAME=nvidia
exec "\$@"
EOF
as_root install -m 755 "${TMP_WRAP}" "${WRAPPER}"
rm -f "${TMP_WRAP}"
rm -rf "${WORKDIR}"

echo ""
echo "Listo. Prueba ahora con:"
echo "  nvidia-eac-run nvidia-smi"
