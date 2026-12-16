#!/usr/bin/env python3
"""Verificación completa para Easy Anti-Cheat Linux v2 en Void Linux (runit).
Uso: doas python3 scripts/eac-check.py
Basado en: https://github.com/crafer32/easyanticheat-voidlinux
"""
import glob
import os
import socket
import struct
import subprocess

EV_EFI_VARIABLE_AUTHORITY = 0x800000E0
results = []


def check(name, ok, detail=""):
    results.append(ok)
    print(f"[{'OK' if ok else 'FAIL'}] {name}" + (f": {detail}" if detail else ""))


def read(path, default=""):
    try:
        with open(path, "rb") as f:
            return f.read()
    except OSError:
        return default.encode() if isinstance(default, str) else default


def cert_subject(der):
    r = subprocess.run(["openssl", "x509", "-inform", "DER", "-noout", "-subject"],
                       input=der, capture_output=True)
    return r.stdout.decode().strip().removeprefix("subject=").strip() or "(unknown certificate)"


def boot_log():
    d = read("/sys/kernel/security/tpm0/binary_bios_measurements", b"")
    if not d or len(d) < 32:
        return
    size = struct.unpack_from("<I", d, 28)[0]
    spec = d[32:32 + size]
    if len(spec) < 28:
        return
    algs = {}
    for i in range(struct.unpack_from("<I", spec, 24)[0]):
        alg, length = struct.unpack_from("<HH", spec, 28 + 4 * i)
        algs[alg] = length
    p = 32 + size
    while p + 12 <= len(d):
        pcr, typ, count = struct.unpack_from("<III", d, p)
        q = p + 12
        for _ in range(count):
            alg_id = struct.unpack_from("<H", d, q)[0]
            q += 2 + algs[alg_id]
        esize = struct.unpack_from("<I", d, q)[0]
        yield pcr, typ, d[q + 4:q + 4 + esize]
        p = q + 4 + esize


sb = read("/sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c", b"")
check("Secure Boot enabled", sb[-1:] == b"\x01")
check("TPM 2.0 device", os.path.exists("/dev/tpmrm0") or os.path.exists("/dev/tpm0"))

iommu_groups = glob.glob("/sys/kernel/iommu_groups/*")
check("IOMMU enabled", len(iommu_groups) > 0, f"{len(iommu_groups)} groups")

lockdown = read("/sys/kernel/security/lockdown", "").decode(errors="ignore")
check("Kernel lockdown integrity", "[integrity]" in lockdown or "[confidentiality]" in lockdown, lockdown.strip())

lsm = read("/sys/kernel/security/lsm", "").decode(errors="ignore")
check("BPF LSM active", "bpf" in lsm.split(","), lsm.strip())

sig_enforce = read("/sys/module/module/parameters/sig_enforce", "").decode(errors="ignore").strip()
check("Module signature enforcement", sig_enforce in ("Y", "1"), sig_enforce or "missing")

kexec_disabled = read("/proc/sys/kernel/kexec_load_disabled", "").decode(errors="ignore").strip()
check("kexec disabled", kexec_disabled == "1", kexec_disabled or "missing")

cmdline = read("/proc/cmdline", "").decode(errors="ignore").split()
check("cmdline iommu.passthrough=0", "iommu.passthrough=0" in cmdline)
check("cmdline intel_iommu=on", "intel_iommu=on" in cmdline)

# Comprobar certificados en el TPM event log (PCR 7)
certs = []
for pcr, typ, data in boot_log():
    if pcr == 7 and typ == EV_EFI_VARIABLE_AUTHORITY and len(data) > 32:
        # UEFI_SIGNATURE_DATA: SignatureOwner (16 bytes) + X509 DER
        # EFI_VARIABLE_DATA: VariableName (16) + UnicodeNameLength (8) + VariableDataLength (8) + Name + Data
        try:
            name_len, data_len = struct.unpack_from("<QQ", data, 16)
            var_data = data[32 + name_len * 2:32 + name_len * 2 + data_len]
            if len(var_data) > 16:
                subj = cert_subject(var_data[16:])
                if subj not in certs:
                    certs.append(subj)
        except Exception:
            pass

has_cachy_ca = any("CachyOS EAC CA" in c for c in certs)
check("TPM PCR7 verified by CachyOS EAC CA", has_cachy_ca, ", ".join(certs) if certs else "no TPM log")

# Comprobar socket @easyanticheat_eos
sock_ok = False
try:
    s = socket.socket(socket.AF_UNIX, socket.SOCK_SEQPACKET)
    s.settimeout(1.0)
    s.connect(b"\x00easyanticheat_eos")
    sock_ok = True
    s.close()
except OSError:
    sock_ok = False
check("Socket @easyanticheat_eos listening (runit)", sock_ok)

print("")
print("All checks passed." if all(results) else f"{results.count(False)} check(s) failed.")
