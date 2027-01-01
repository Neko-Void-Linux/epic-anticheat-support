# Fortnite (EAC Linux v2) + Kernel Firmado de CachyOS en Void Linux (`runit`)

Guía **paso a paso** para instalar el kernel precompilado y firmado `linux-cachyos-eac`, configurar Secure Boot con `systemd-boot-cachyos-signed` (sin romper GRUB), activar el servicio de Easy Anti-Cheat sobre **`runit`** y jugar Fortnite en **cualquier Void Linux** (compatible con `doas`, `sudo` o `root`, CPU Intel/AMD).

> [!IMPORTANT]
> **Easy Anti-Cheat (EAC) Linux v2 no usa un módulo `.ko` externo.** Usa funciones del kernel (`lockdown=integrity`, `BPF LSM`, `IOMMU`, `module.sig_enforce=1`, `kexec` deshabilitado), **UEFI Secure Boot + TPM 2.0** medido por `systemd-boot` firmado con `CachyOS EAC CA`, y el servicio de Epic ejecutado bajo `runit` mediante el shim incluido ([shim/eac-socket-activate.c](shim/eac-socket-activate.c)).

---

## Requisitos previos (BIOS / UEFI)

Antes de empezar, entra a la BIOS de tu PC y verifica:
1. **TPM 2.0**: **Activado** (Intel PTT o AMD fTPM).
2. **IOMMU**: **Activado** (Intel VT-d o AMD-Vi).
3. **Secure Boot**: **Desactivado** temporalmente y en **Setup Mode** (en BIOS Aptio/AMI: cambia `Secure Boot Mode` a **`Custom`** y ejecuta **`Reset To Setup Mode`** hasta que `System Mode` muestre **`Setup`**; guarda con `F10` y arranca a Void Linux).

---

## Instalación paso a paso

### Paso 1: Clonar y entrar al repositorio
```bash
git clone [https://github.com/Neko-Void-Linux/epic-anticheat-support.git](https://github.com/Neko-Void-Linux/epic-anticheat-support.git) epic-anticheat-support
cd epic-anticheat-support

```

### Paso 2: Instalar el kernel EAC, `systemd-boot` firmado y enrolar claves Secure Boot

* **Si usas Intel o AMD:**
```bash
./scripts/setup-cachyos-eac-efi.sh

```


* **Si usas NVIDIA (Turing / GTX 16xx / RTX 20+):**
```bash
./scripts/setup-cachyos-eac-efi.sh --with-nvidia

```



Este paso descarga `linux-cachyos-eac`, `systemd-boot-cachyos-signed` y `cachyos-eac-signing-key`, genera `initramfs.img` en tu partición EFI, crea la entrada UEFI **`CachyOS EAC`** y enrola tus claves + Microsoft + `CachyOS EAC CA`.

### Paso 3: Reinstalar y firmar GRUB para tu Void Linux normal

Para que tu Void normal también arranque cuando actives Secure Boot (evitando `grub rescue> error: prohibited by secure boot policy`):

```bash
./scripts/sign-secureboot.sh --reinstall-grub

```

Verifica que aparezcan tus claves y **`CachyOS EAC CA`** en `DB`:

```bash
doas sbctl list-enrolled-keys   # o sudo sbctl list-enrolled-keys

```

### Paso 4: Instalar el servicio EAC sobre `runit`

```bash
./scripts/install-eac-runit-service.sh

```

Esto crea `libsystemd.so.0` desde `libelogind.so.0`, compila el activador del socket `@easyanticheat_eos`, configura `/etc/sv/easyanticheat_eos` y ejecuta `easyanticheat_eos_setup install standalone`.

### Paso 5: Activar Secure Boot y arrancar en modo EAC

1. Entra a la BIOS y **activa Secure Boot** (modo **Custom**, **sin** restaurar claves de fábrica).
2. Arranca en modo EAC:
* **Una sola vez** (mantiene GRUB como arranque principal):
```bash
./scripts/setup-cachyos-eac-efi.sh --boot-eac

```


* **O dejarlo por defecto** en UEFI:
```bash
./scripts/setup-cachyos-eac-efi.sh --set-default

```




3. *(Recomendado si usas multi-boot)* Verifica con `efibootmgr -v` que **`CachyOS EAC`** y **`void_grub`** estén antes de la entrada fallback **`UEFI OS`** (`\EFI\BOOT\BOOTX64.EFI`). Si `UEFI OS` aparece primero, reordena con:
```bash
doas efibootmgr -o <ID_CACHYOS_EAC>,<ID_VOID_GRUB>,<ID_UEFI_OS>

```



### Paso 6: Verificar que todo esté en verde

Ya dentro de **`Void Linux (CachyOS EAC)`**, ejecuta:

```bash
doas python3 scripts/eac-check.py   # o sudo python3 scripts/eac-check.py

```

Debe mostrar `[OK]` en todas las líneas y terminar en:

```text
All checks passed.

```

---

## Paso 7: Instalar y jugar Fortnite

1. Descarga **Heroic Games Launcher (`.AppImage`, no Flatpak)** desde GitHub Releases y ejecútalo:
```bash
chmod +x Heroic-*.AppImage
./Heroic-*.AppImage

```


2. En Heroic: **Settings → Advanced** → activa **"Allow installation of games with broken or denied anticheat"**.
3. En **Wine Manager**, descarga la última versión de **Proton-GE** o **Proton Experimental**.
4. Instala **Fortnite**, selecciona ese Proton en los ajustes del juego (si tienes NVIDIA + Intel, activa **Use Dedicated Graphics Card**) y pulsa **Play Now**.

*(Solo si tu `nvidia-smi` da `version mismatch` contra el módulo del kernel EAC, ejecuta `./scripts/install-cachyos-nvidia-userspace.sh` y lanza Heroic con `nvidia-eac-run ./Heroic-*.AppImage`).*

---

## Solución de problemas (Troubleshooting)

### Error `error: prohibited by secure boot policy.` (`grub rescue>`) incluso después de enrolar las claves

Aunque `sbctl list-enrolled-keys` ya muestre tus claves y **`CachyOS EAC CA`**, la BIOS puede seguir arrancando la entrada fallback **`UEFI OS`** (`\EFI\BOOT\BOOTX64.EFI`) en vez de **`CachyOS EAC`** o **`void_grub`**.

1. Desactiva Secure Boot temporalmente en la BIOS, guarda con **`F10`** y arranca Void Linux.
2. Revisa el orden de arranque UEFI:
```bash
efibootmgr -v

```


Identifica los números de **`CachyOS EAC`** (ej. `000D`), **`void_grub`** (ej. `0009`) y **`UEFI OS`** (ej. `0012`).
3. Pon **`CachyOS EAC`** y **`void_grub`** delante de **`UEFI OS`**:
```bash
doas efibootmgr -o 000D,0009,0012   # o sudo efibootmgr -o 000D,0009,0012

```


*(Sustituye `000D,0009,0012` por los IDs que te muestre `efibootmgr -v`.)*
4. Vuelve a entrar a la BIOS, activa **`Secure Boot: Enabled`** en modo **`Custom`** (sin restaurar claves de fábrica) y guarda con **`F10`**.

### Error `Your system is not in Setup Mode!` en `sbctl enroll-keys`

Si el script firma correctamente tus binarios de `void_grub` y kernels pero muestra `Setup Mode: Disabled` (y `System Mode: User` en la BIOS):

1. Entra a la BIOS (en **Aptio Setup / AMI**: `Security` → `Secure Boot`).
2. Cambia `Secure Boot Mode` a **`Custom`**.
3. Selecciona **`Reset To Setup Mode`** y confirma (`Yes`).
4. Guarda con **`F10`**, arranca en Void Linux y ejecuta:
```bash
doas sbctl enroll-keys --microsoft --custom   # o sudo sbctl enroll-keys --microsoft --custom

```


5. Reinicia, entra a la BIOS y confirma que **`Secure Boot`** esté **`Enabled`** (`Active`).

### BIOS Aptio Setup (AMI): Setup Mode no se activa tras "Reset To Setup Mode"

Si tras usar **Reset To Setup Mode** el modo Secure Boot sigue sin cambiar, entra a la BIOS y haz lo siguiente:

1. Ve a `Security` → `Key Management` (o `Expert Key Management`).
2. Si aparece **`Factory Key Provision`**, déjalo en **`Disabled`**.
3. Entra en **`Platform Key (PK)`** y ejecuta **`Delete`/`Erase`** hasta que **`System Mode`** cambie a **`Setup`** y **`PK`** muestre **`0 | No Keys`**.
4. Mantén **`Secure Boot`** en **`Disabled`** y **`Secure Boot Mode`** en **`Custom`**, guarda con **`F10`** y arranca Void Linux.

### Error `File is immutable: /sys/firmware/efi/efivars/...` al ejecutar `sbctl enroll-keys`

Si `sbctl status` ya muestra **`Setup Mode: Enabled`** pero `sbctl enroll-keys --microsoft --custom` falla indicando que `KEK` o `db` son inmutables, quita primero el atributo inmutable antes de enrolar (usa `doas`, `sudo` o `root` según corresponda):

```sh
doas chattr -i /sys/firmware/efi/efivars/KEK-* /sys/firmware/efi/efivars/db-*
doas sbctl enroll-keys --microsoft --custom

```

> Si no usas `doas`, sustituye por `sudo`, o ejecuta los comandos directamente como `root`.

### Falsos positivos en `sbctl verify`

Es **normal** que `sbctl verify` marque como no firmados `/boot/efi/EFI/cachyos-eac/systemd-bootx64.efi` y `/boot/efi/EFI/cachyos-eac/vmlinuz`: no se firman con la clave local de `sbctl`, sino con **`CachyOS EAC CA`**. No es un error.

---

## Scripts y archivos incluidos

| Archivo | Función |
| --- | --- |
| [scripts/setup-cachyos-eac-efi.sh](https://www.google.com/search?q=scripts/setup-cachyos-eac-efi.sh) | Instala kernel EAC + `systemd-boot` firmado + CA (`--with-nvidia`, `--boot-eac`, `--set-default`, `--remove`). |
| [scripts/sign-secureboot.sh](https://www.google.com/search?q=scripts/sign-secureboot.sh) | Reinstala GRUB monolítico (`--reinstall-grub`), crea/enrola claves y firma binarios EFI/kernels estándar. |
| [scripts/install-eac-runit-service.sh](https://www.google.com/search?q=scripts/install-eac-runit-service.sh) | Configura `libsystemd.so.0`, socket `@easyanticheat_eos` en `runit` y `easyanticheat_eos_setup` (`--remove` para quitar). |
| [scripts/eac-check.py](https://www.google.com/search?q=scripts/eac-check.py) | Comprueba Secure Boot, TPM PCR7 (`CachyOS EAC CA`), IOMMU, Lockdown, BPF LSM, `kexec` y socket EAC. |
| [scripts/install-cachyos-kernel.sh](https://www.google.com/search?q=scripts/install-cachyos-kernel.sh) | Instalador directo del kernel CachyOS sobre `/boot` y `/lib/modules` para GRUB (`--variant=eac|std`, `--with-nvidia`). |
| [scripts/uninstall-cachyos-kernel.sh](https://www.google.com/search?q=scripts/uninstall-cachyos-kernel.sh) | Desinstala kernels de CachyOS en `/boot` y `/lib/modules` (`--restore-grub`, `--force`). |
| [scripts/install-cachyos-nvidia-userspace.sh](https://www.google.com/search?q=scripts/install-cachyos-nvidia-userspace.sh) | Userspace NVIDIA aislado en `/opt/nvidia-cachyos-eac/` si difiere la versión de Void (`nvidia-eac-run`). |
| [scripts/finalize-eac-boot.sh](https://www.google.com/search?q=scripts/finalize-eac-boot.sh) | Añade parámetros EAC a `/etc/default/grub` y verifica `/boot/efi`. |
| [scripts/_common.sh](https://www.google.com/search?q=scripts/_common.sh) | Helper de portabilidad (`doas`/`sudo`/`root`, ESP, Intel/AMD IOMMU). |
| [void-template/linux-cachyos-eac/template](https://www.google.com/search?q=void-template/linux-cachyos-eac/template) | Template `xbps-src` **sin `checksum`** usando `do_fetch()`. |

---

## Desinstalación completa

```bash
./scripts/install-eac-runit-service.sh --remove
./scripts/setup-cachyos-eac-efi.sh --remove
./scripts/uninstall-cachyos-kernel.sh --restore-grub

```
