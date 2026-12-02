# XMG EVO 14 (E25) on CachyOS: hardware notes and quirks

Configuration needed to run Linux correctly on this machine: hardware workarounds, modules, kernel parameters,
firmware and driver settings. Last verified: 2026-12-02, read-only inspection of the running system.

## Hardware

| Component | Detail |
|-----------|--------|
| Model | XMG EVO (E25), DMI product name `XMG EVO (E25)` |
| BIOS | N.1.10A12 (2026-07-30) |
| CPU / iGPU | AMD Ryzen 7 255 (Hawk Point refresh), Radeon 780M (`1002:1900`, driver `amdgpu`) |
| Ethernet | Motorcomm YT6801 Gigabit (`1f0a:6801`), in-kernel driver `dwmac-motorcomm` |
| Wi-Fi / Bluetooth | None detected on this unit (neither PCI nor USB). The Intel AX210 listed in earlier versions of this repo is not present |
| Audio | Realtek ALC256 codec (`snd_hda_intel`), AMD ACP coprocessor (`snd_pci_ps`) |
| Storage | 2 x NVMe, both DRAM-less: Crucial P3 (`c0a9:540a`) and a Silicon Motion SM2263 based drive |

## Software versions (2026-12-02)

| Item | Version |
|------|---------|
| Kernel (running) | `linux-cachyos` 7.3.1-1 |
| Fallback kernel | `linux-cachyos-lts` 6.18.55-2 |
| linux-firmware | 20261019 |
| Mesa | 26.2.6 |
| systemd | 262.2 |
| cachyos-settings | 1.4.4 |
| Bootloader | Limine 12.9.4 |
| Power daemon | power-profiles-daemon 0.30 |
| Not installed | TLP, auto-cpufreq, fwupd, tuned |

## Kernel command line (current)

```
root=UUID=<root-fs> rootflags=subvol=@ rw
amd_pstate=active
split_lock_detect=off
threadirqs
intel_pstate=active
i915.enable_guc=3
i915.fastboot=1
resume=UUID=<swap>
```

Limine reads it from `KERNEL_CMDLINE[default]` in `/etc/default/limine`; regenerate the entries with `limine-update`.
A fallback initramfs (`MKINITCPIO_FALLBACK=yes`) and the default UEFI fallback loader (`ENABLE_LIMINE_FALLBACK=yes`)
are enabled, and boot file verification is on (`ENABLE_VERIFICATION=yes`).

- `amd_pstate=active` is the parameter that matters: the driver in use is `amd-pstate-epp`, status `active`.
- `intel_pstate=active`, `i915.enable_guc=3` and `i915.fastboot=1` are Intel parameters. They have no effect on this
  AMD machine (no `i915`, no `intel_pstate`) and can be dropped.
- `resume=` points to a swap partition (no swapfile offset, no LUKS).

### No longer in place (documented in earlier versions)

The previous revision of this repo, written for the E24, listed the following. None of it is active any more; the live
values confirm it (`amdgpu` parameters read back at their defaults, `ucsi_acpi` loaded):

| Former setting | Status |
|----------------|--------|
| `quiet nowatchdog splash` | Removed. The hardware watchdog is now used (see below) |
| `rd.luks.uuid`, `rd.luks.options=...tpm2-device=auto` | Removed. No LUKS and no TPM2 auto-unlock on this install |
| `resume_offset=` (btrfs swapfile) | Removed. Swap is a partition |
| `rcutree.enable_rcu_lazy=1` | Removed |
| `amdgpu.dcdebugmask=0x610`, `amdgpu.sg_display=0`, `amdgpu.dcfeaturemask=0x8`, `amdgpu.abmlevel=0` | Removed. No display workaround is applied on this kernel and Mesa |
| `module_blacklist=ucsi_acpi` and `/etc/modprobe.d/no-ucsi.conf` | Removed. `ucsi_acpi` and `typec_ucsi` load normally |
| `/etc/modprobe.d/amdgpu-tuxedo-fix.conf` | Removed. The `amdgpu.tuxedo_fix` option never existed; the old install script was wrong |
| `/etc/udev/rules.d/60-io-schedulers.rules` (bfq/adios) | Removed. Both NVMe drives use the kernel default (`kyber`); `adios` and `bfq` stay selectable |
| KDE input settings | Out of scope (not a hardware or driver setting) |

## Modules: AMD TCO watchdog

CachyOS (`cachyos-settings`) blacklists the TCO watchdog modules in `/usr/lib/modprobe.d/blacklist.conf`. A
blacklisted module is silently skipped even when listed in `modules-load.d` or in the initramfs, so `/dev/watchdog0`
never appeared (`journalctl -b` shows `Module 'sp5100_tco' is deny-listed`).

Fix: shadow the package file (a package update would overwrite an edit in `/usr/lib`) and load the module.

`/etc/modprobe.d/blacklist.conf`:

```
blacklist iTCO_wdt
```

`/etc/modules-load.d/watchdog.conf`:

```
sp5100_tco
```

`iTCO_wdt` (Intel) stays blacklisted: it cannot load on this AMD CPU. To have systemd use the device, set
`RuntimeWatchdogSec=` in `/etc/systemd/system.conf.d/`.

Check: `ls /dev/watchdog*`.

## CPU and platform power settings

Values observed live on 2026-12-02, applied at boot by a oneshot unit writing to sysfs:

| Setting | Value | Note |
|---------|-------|------|
| CPU driver | `amd-pstate-epp`, status `active`, governor `powersave` | normal mode for EPP, not a throttle |
| `energy_performance_preference` | `power` | about equal to `balance_power` at idle in measurements |
| `platform_profile` | `balanced` | |
| CPU boost (`cpufreq/boost`) | `0` (disabled) | lowers peak temperature |
| PCI runtime PM (`power/control`) | `auto` | USB autosuspend left untouched |
| HDA codec `power_save` | `1` | |

power-profiles-daemon is installed (profile `balanced`); TLP and auto-cpufreq are not, as they would conflict with it
and with the settings above.

Wake-on-LAN on the wired interface is enabled with `ethtool -s <iface> wol g` (not persistent across reboot by
itself); the YT6801 driver supports magic packets.

Sleep: `/sys/power/mem_sleep` reports `s2idle` only (no S3 deep sleep exposed by this firmware).

## Firmware

- `fwupd` is not installed, so no firmware is delivered through LVFS. The BIOS is N.1.10A12 (2026-07-30).
- `linux-firmware` 20261019 from the CachyOS repositories.

## Known issues and open points

- Idle power: the E24 notes (BIOS blocking some PC6/C6 states, PCIe devices not reaching ASPM L1.2) were not
  re-measured on the E25, so no figure is claimed. Diagnostics: `sudo powertop`,
  `cat /sys/kernel/debug/pmc_core/package_cstate_show` (not available on every AMD platform).
- Leftover Intel parameters on the kernel command line (see above).
- No Wi-Fi/Bluetooth hardware found on this unit. If yours has one, check `lspci -k` and `rfkill list`.

## Install script

`xmgoncachy.sh` (fish) applies the watchdog fix and the power settings above, asking before each step. It does not
edit the bootloader: change the command line in `/etc/default/limine`, then run `limine-update`.

## Changelog

| Date | Change |
|------|--------|
| 2026-12-02 | Rewritten for the E25 and the current state (Limine, kernel 7.3.1, watchdog fix, power settings); former E24 workarounds listed as removed; UUID and swap offset removed |
| 2025-01-30 | Blacklisted `ucsi_acpi` (kernel + modprobe), since removed |
| 2025-01-29 | Created `tuned.conf` (empty) |
| 2025-01-28 | Added `amdgpu-tuxedo-fix.conf`, since removed |

## References

- [Laptop/Schenker on ArchWiki](https://wiki.archlinux.org/title/Laptop/Schenker) (community wiki)
- [AMD GPU module parameters](https://docs.kernel.org/gpu/amdgpu/module-parameters.html) (kernel documentation)
- [AMD P-State driver](https://docs.kernel.org/admin-guide/pm/amd-pstate.html) (kernel documentation)
- [Limine on the CachyOS wiki](https://wiki.cachyos.org/) (distribution documentation)
