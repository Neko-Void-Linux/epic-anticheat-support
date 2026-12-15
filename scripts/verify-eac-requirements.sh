#!/usr/bin/env bash
# Verifica los requisitos del sistema para Secure Boot y Easy Anti-Cheat (EAC Linux v2 / Fortnite)

set -euo pipefail

echo "=== Diagnóstico de Requisitos EAC Linux v2 / Secure Boot en Void Linux ==="
echo ""

echo "1. Kernel actual:"
uname -r

echo ""
echo "2. Soporte CPU (x86-64-v3 / AVX2):"
if grep -q "avx2" /proc/cpuinfo; then
	echo "   [OK] AVX2 detectado (compatible con x86_64_v3)."
else
	echo "   [WARN] AVX2 no detectado; usa builds genéricos x86_64."
fi

echo ""
echo "3. TPM 2.0 (Measured Boot):"
if [ -e /dev/tpmrm0 ] || [ -e /dev/tpm0 ]; then
	echo "   [OK] Dispositivo TPM detectado (/dev/tpmrm0)."
else
	echo "   [FAIL] No se detecta TPM 2.0 (/dev/tpmrm0). Actívalo en BIOS/UEFI."
fi

echo ""
echo "4. IOMMU (DMA protection):"
if [ -d /sys/kernel/iommu_groups ] && [ -n "$(ls -A /sys/kernel/iommu_groups 2>/dev/null || true)" ]; then
	echo "   [OK] Grupos IOMMU activos."
else
	echo "   [FAIL] IOMMU no activo. Activa Intel VT-d / AMD-Vi en BIOS y añade intel_iommu=on o amd_iommu=on."
fi

echo ""
echo "5. Parámetros de arranque EAC en /proc/cmdline:"
CMDLINE=$(cat /proc/cmdline)
for param in "lockdown=integrity" "bpf" "iommu.passthrough=0" "module.sig_enforce=1" "kexec_load_disabled=1"; do
	if echo "${CMDLINE}" | grep -q "${param}"; then
		echo "   [OK] ${param}"
	else
		echo "   [WARN] Falta ${param} en /proc/cmdline"
	fi
done

echo ""
echo "6. Kernel Lockdown & BPF LSM:"
if [ -r /sys/kernel/security/lockdown ]; then
	echo "   Lockdown: $(cat /sys/kernel/security/lockdown)"
fi
if [ -r /sys/kernel/security/lsm ]; then
	echo "   LSM activos: $(cat /sys/kernel/security/lsm)"
fi

echo ""
echo "7. Sistema Init y Servicio EAC Helper:"
if [ -d /run/systemd/system ]; then
	echo "   [OK] systemd activo."
else
	echo "   [AVISO] Void Linux usa runit (no systemd)."
	echo "           Recuerda instalar también el EAC Helper service si ejecutas juegos en sandbox/Flatpak:"
	echo "             chmod +x easyanticheat_eos_setup && doas ./easyanticheat_eos_setup install standalone"
fi
