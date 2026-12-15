# Kernel Firmado de CachyOS en Void Linux (Secure Boot y Fortnite / EAC Linux v2)


https://github.com/user-attachments/assets/4babced8-357e-44bf-86ea-114f2e005cee




Este repositorio documenta y automatiza la descarga e instalación del kernel precompilado y firmado de **CachyOS** (`linux-cachyos-eac` y `linux-cachyos`) en **Void Linux** usando `doas`, `xbps-install`, `xbps-query`, `dracut`, `grub-mkconfig` y `sbctl`, además de incluir un template de `xbps-src` **sin `checksum`** mediante `do_fetch()`.

---

## 1. Aclaración técnica importante sobre Fortnite y el Anticheat (EAC Linux v2)

> [!IMPORTANT]
> **Easy Anti-Cheat (EAC) Linux v2 NO utiliza un módulo de kernel (`.ko`) externo.**
> Epic Games diseñó EAC Linux v2 sobre mecanismos integrados del propio kernel Linux y del sistema operativo:
> 1. **Kernel firmado** con **Lockdown en modo `integrity`**, **BPF LSM** / **eBPF**, `kexec` deshabilitado e **IOMMU** activo (esto es exactamente lo que incluye el kernel precompilado `linux-cachyos-eac`, actualmente en versión `7.3.8-1` en el mirror de CachyOS).
> 2. **UEFI Secure Boot + TPM 2.0 (Measured Boot)** con certificados de confianza.
> 3. **Un servicio `systemd` de anti-cheat** que se inicia mientras el juego está abierto.

### Solución funcional para Void Linux (`runit`) basada en `easyanticheat-voidlinux`
Gracias a la arquitectura de [crafer32/easyanticheat-voidlinux](https://github.com/crafer32/easyanticheat-voidlinux) (y equivalente en [firesand/Gentoo-EAC-v2-Fortnite](https://github.com/firesand/Gentoo-EAC-v2-Fortnite)), **sí es posible ejecutar Fortnite / EAC Linux v2 en Void Linux (`runit`)**:

1. **Servicio EAC sobre `runit` ([scripts/install-eac-runit-service.sh](scripts/install-eac-runit-service.sh)):**
   - Crea `/usr/local/lib/libsystemd.so.0` renombrando el SONAME de `libelogind.so.0` (que implementa `libsystemd` completo sin romper Steam/DBus).
   - Compila [shim/eac-socket-activate.c](shim/eac-socket-activate.c) para escuchar en el socket abstracto `@easyanticheat_eos` y lanzar `/usr/local/bin/easyanticheat_eos` bajo `runit` (`/etc/sv/easyanticheat_eos`).
   - Instala [shim/systemctl](shim/systemctl) (solo responde al instalador de EAC mapeando a `sv`).
   - Descarga y ejecuta `easyanticheat_eos_setup install standalone` con `doas`.

2. **Cadena de arranque medida ([scripts/setup-cachyos-eac-efi.sh](scripts/setup-cachyos-eac-efi.sh)):**
   - GRUB por sí solo no pasa la medición TPM de EAC. Este script deja GRUB intacto para Void Linux e instala `linux-cachyos-eac` + `systemd-boot-cachyos-signed` + `cachyos-eac-signing-key` en `/boot/efi/EFI/cachyos-eac/` con entrada UEFI `"CachyOS EAC"`.
   - Si GRUB cae en `grub rescue>` con `error: prohibited by secure boot policy`, reinstálalo empaquetando los módulos dentro de `grubx64.efi` y sin shim-lock:
     ```bash
     ./scripts/sign-secureboot.sh --reinstall-grub
     ```
   - Para jugar, salta puntualmente con `./scripts/setup-cachyos-eac-efi.sh --boot-eac` (`efibootmgr --bootnext`), o déjalo como arranque UEFI por defecto con `./scripts/setup-cachyos-eac-efi.sh --set-default`.
   - Verifica todo en el arranque EAC con: `doas python3 scripts/eac-check.py` (`All checks passed.`).

- **Parámetros obligatorios del kernel para EAC:**
  ```text
  lockdown=integrity lsm=landlock,lockdown,yama,integrity,bpf iommu.passthrough=0 intel_iommu=on module.sig_enforce=1 sysctl.kernel.kexec_load_disabled=1
  ```
- Además, `linux-cachyos-eac` en modo Lockdown rechaza módulos DKMS sin firmar; si usas NVIDIA, añade `--with-nvidia` (`linux-cachyos-eac-nvidia-open` para Turing/RTX 20+ o `linux-cachyos-eac-nvidia-580xx` para Maxwell/Pascal/Volta).

---

## 2. Estructura del proyecto

- [scripts/install-cachyos-kernel.sh](scripts/install-cachyos-kernel.sh) — Descarga el paquete `.pkg.tar.zst` desde `https://mirror.cachyos.org/repo/x86_64_v3/cachyos-v3/`, extrae kernel y módulos, y ejecuta `depmod`, `dracut` y `grub-mkconfig` con `doas`.
- [scripts/sign-secureboot.sh](scripts/sign-secureboot.sh) — Instala `sbctl` y `sbsigntool` con `doas xbps-install`, crea/enrola claves UEFI y firma el arranque EFI (GRUB) y kernels.
- [scripts/eac-check.py](scripts/eac-check.py) — Verifica Secure Boot, TPM 2.0, log PCR7 (`CachyOS EAC CA`), IOMMU, Lockdown, BPF LSM, `kexec` y el socket `@easyanticheat_eos`.
- [scripts/install-cachyos-nvidia-userspace.sh](scripts/install-cachyos-nvidia-userspace.sh) — Extrae `nvidia-utils` + `lib32-nvidia-utils` de CachyOS en `/opt/nvidia-cachyos-eac/` y crea `nvidia-eac-run` para igualar la versión del módulo del kernel sin tocar Void.
- [scripts/finalize-eac-boot.sh](scripts/finalize-eac-boot.sh) — Añade los parámetros EAC a `/etc/default/grub`, regenera `grub.cfg`, enrola claves si la BIOS está en Setup Mode, verifica `/boot/efi` con `sbctl` e instala `easyanticheat_eos_setup` si está presente.
- [scripts/uninstall-cachyos-kernel.sh](scripts/uninstall-cachyos-kernel.sh) — Elimina los kernels/módulos de CachyOS en `/boot` y `/lib/modules`, limpia registros en `sbctl`, restaura opcionalmente `/etc/default/grub.bak.eac` (`--restore-grub`) y regenera `grub.cfg`.
- [void-template/linux-cachyos-eac/template](void-template/linux-cachyos-eac/template) — Template de `xbps-src` **sin `distfiles` ni `checksum`**, usando `do_fetch()`.
- [void-template/linux-cachyos-eac/INSTALL](void-template/linux-cachyos-eac/INSTALL) — Hook post-instalación para `depmod`, `dracut` y `grub-mkconfig`.

---

## 3. Requisitos previos en BIOS/UEFI y sistema

1. **CPU compatible**: Tu procesador (`Intel Core i7-9850H`) soporta `AVX2`, por lo que es compatible con `x86_64_v3` y `x86_64`.
2. **TPM 2.0**: Habilitado en BIOS/UEFI.
3. **IOMMU**: Habilitar **Intel VT-d** (o AMD-Vi) en BIOS/UEFI y añadir `intel_iommu=on` en `GRUB_CMDLINE_LINUX_DEFAULT` dentro de `/etc/default/grub`.
4. **Secure Boot**: Para enrolar tus claves con `sbctl`, pon Secure Boot en **Setup Mode** (borrando/limpiando claves PK/KEK/db previas en la BIOS antes de enrolar).

---

## 4. Procedimiento paso a paso (con `doas` y `xbps-*`)

### Paso 1: Instalar herramientas necesarias en Void Linux

```bash
xbps-query -Rs sbctl
doas xbps-install -Sy curl tar zstd dracut grub-x86_64-efi sbctl sbsigntool efibootmgr
```

### Paso 2: Ejecutar el script de instalación del kernel de CachyOS

Para instalar el kernel firmado para EAC (`linux-cachyos-eac`):

```bash
./scripts/install-cachyos-kernel.sh
```

Si usas NVIDIA y quieres incluir el módulo precompilado y firmado de CachyOS:

```bash
./scripts/install-cachyos-kernel.sh --with-nvidia
```

Si prefieres el kernel estándar de CachyOS (`linux-cachyos` `x86_64_v3`):

```bash
./scripts/install-cachyos-kernel.sh --variant=std
```

#### Equivalente manual de aplicación de kernel compilado/extraído

Una vez extraído el paquete `.pkg.tar.zst` (por ejemplo en `./extracted`), los pasos equivalentes con `doas` en Void Linux son:

```bash
# 1. Copiar imagen del kernel (si viene en usr/lib/modules/<kver>/vmlinuz, copiarla a ./boot/vmlinuz-<kver>)
doas cp -rfv ./boot/* /boot/

# 2. Copiar módulos (en Void Linux /lib/modules es enlace simbólico a /usr/lib/modules)
doas cp -rfv ./usr/lib/modules/<KVER> /lib/modules/

# 3. Regenerar dependencias de módulos
doas depmod -a <KVER>

# 4. Generar initramfs con dracut
doas dracut --force /boot/initramfs-<KVER>.img <KVER>

# 5. Actualizar GRUB
doas grub-mkconfig -o /boot/grub/grub.cfg
```

### Paso 3: Firmar el arranque para Secure Boot

Ejecuta:

```bash
./scripts/sign-secureboot.sh
```

Qué hace internamente:
1. Comprueba el estado con `doas sbctl status`.
2. Genera tus claves locales con `doas sbctl create-keys`.
3. Enrola tus claves junto con las de Microsoft (`doas sbctl enroll-keys -m`).
4. Firma los binarios EFI de GRUB en `/boot` (`doas sbctl sign -s /boot/EFI/.../grubx64.efi`).
5. Firma los kernels estándar en `/boot/vmlinuz-*`, **sin re-firmar** `vmlinuz-*cachyos-eac*` por defecto para no sobrescribir la firma original de CachyOS EAC (puedes usar `--sign-all-kernels` si solo buscas arranque con tu propia clave local de Secure Boot).
6. Verifica con `doas sbctl verify`.

> [!WARNING]
> Después de firmar GRUB, asegúrate de que en tu UEFI el arranque apunte al `grubx64.efi` firmado (y activa Secure Boot en la BIOS tras enrolar las claves).

### Paso 4: Verificar requisitos EAC / Secure Boot

```bash
./scripts/verify-eac-requirements.sh
```

---

## 5. Uso del template `xbps-src` sin `checksum` (`do_fetch()`)

En `xbps-src`, para omitir completamente la verificación `checksum=`, se eliminan las variables `distfiles` y `checksum` y se implementa la función `do_fetch()` (nota: en Void Linux el hook se llama `do_fetch()`, no `fetch()`).

Para compilar/empaquetar localmente con `void-packages`:

```bash
cp -r void-template/linux-cachyos-eac /ruta/a/void-packages/srcpkgs/
cd /ruta/a/void-packages
./xbps-src pkg linux-cachyos-eac
doas xbps-install --repository=hostdir/binpkgs linux-cachyos-eac
```
