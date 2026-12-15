#!/usr/bin/env bash
# Utilidades compartidas para portabilidad en cualquier Void Linux (doas, sudo o root; Intel/AMD; /boot/efi o /efi)

if [ "$(id -u)" -eq 0 ]; then
	ROOT_CMD=()
elif command -v doas >/dev/null 2>&1 && [ -f /etc/doas.conf ]; then
	ROOT_CMD=(doas)
elif command -v sudo >/dev/null 2>&1; then
	ROOT_CMD=(sudo)
elif command -v doas >/dev/null 2>&1; then
	ROOT_CMD=(doas)
else
	echo "ERROR: Ejecuta como root o instala 'doas' / 'sudo'." >&2
	exit 1
fi

as_root() {
	if [ "${#ROOT_CMD[@]}" -eq 0 ]; then
		"$@"
	else
		"${ROOT_CMD[@]}" "$@"
	fi
}

as_root_env() {
	if [ "${#ROOT_CMD[@]}" -eq 0 ]; then
		env "$@"
	else
		"${ROOT_CMD[@]}" env "$@"
	fi
}

detect_esp() {
	local p
	if command -v bootctl >/dev/null 2>&1; then
		p=$(bootctl --print-esp-path 2>/dev/null || true)
		if [ -n "${p}" ] && [ -d "${p}" ]; then
			echo "${p}"
			return 0
		fi
	fi
	for p in /boot/efi /efi /boot; do
		if findmnt -rn -t vfat "${p}" >/dev/null 2>&1; then
			echo "${p}"
			return 0
		fi
	done
	echo "/boot/efi"
}

detect_iommu_param() {
	if grep -q "AuthenticAMD" /proc/cpuinfo 2>/dev/null; then
		echo "amd_iommu=on"
	else
		echo "intel_iommu=on"
	fi
}
