# XMG EVO 14 (E25) on CachyOS: hardware notes and quirks

What actually runs on this machine today, and which former workarounds are no longer in place.
Last verified: 2026-12-02, read-only inspection of the running system.

This unit is used as an always-on headless server, not as a laptop, so the power and sleep settings below are
server-oriented. Identifiers (UUIDs, serial numbers, host names, addresses) are deliberately left out.

## Hardware

| Component | Detail |
|-----------|--------|
| Model | XMG EVO (E25), DMI product name `XMG EVO (E25)` |
| BIOS | N.1.10A12 (2026-07-30) |
| CPU | AMD Ryzen 7 255 (Hawk Point refresh), Radeon 780M iGPU (`1002:1900`, driver `amdgpu`) |
| Ethernet | Motorcomm YT6801 Gigabit (`1f0a:6801`), driver `dwmac-motorcomm` (in kernel, no out-of-tree module) |
| Wi-Fi / Bluetooth | No Wi-Fi or Bluetooth controller is detected on this unit (neither PCI nor USB). The Intel AX210 mentioned in earlier versions of this repo is not present |
| Audio | Realtek ALC256 codec on the AMD HD Audio controller (`snd_hda_intel`), AMD ACP coprocessor (`snd_pci_ps`) |
| Storage | 2 x NVMe: Crucial P3 (Micron, `c0a9:540a`) and a Silicon Motion SM2263 based drive, both DRAM-less. No LUKS on the system disk |
| Battery | Li-ion, used as a built-in UPS (clean shutdown on critical level) |

## Software versions (2026-12-02)

| Item | Version |
|------|---------|
| Kernel (running) | `linux-cachyos` 7.3.1-1 |
| Fallback kernel | `linux-cachyos-lts` 6.18.55-2 |
| linux-firmware | 20261019 |
| Mesa | 26.2.6 |
| systemd | 262.2 |
| cachyos-settings | 1.4.4 |
| Bootloader | Limine 12.9.4 (not GRUB, not systemd-boot) |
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

Limine reads it from `KERNEL_CMDLINE[default]` in `/etc/default/limine`. `MKINITCPIO_FALLBACK=yes` and
`ENABLE_LIMINE_FALLBACK=yes` are set (fallback initramfs, and Limine copied to the default UEFI path so the disk stays
bootable on another chassis). Boot integrity verification is on (`ENABLE_VERIFICATION=yes`).

Notes:
- `amd_pstate=active` is the only parameter that matters for this CPU: the driver in use is `amd-pstate-epp`, status `active`.
- `intel_pstate=active`, `i915.enable_guc=3` and `i915.fastboot=1` are Intel parameters. They are ignored on this AMD
  machine (no `i915`, no `intel_pstate`) and are harmless leftovers. They can be dropped.
- `resume=` points to a swap partition (no swapfile offset, no LUKS). Hibernation is nevertheless disabled, see
  "Power and sleep".

### No longer in place (documented in earlier versions)

The previous revision of this repo, written for the E24, listed the following. None of it is active any more, and the
live values confirm it (`amdgpu` parameters read back at their defaults, `ucsi_acpi` loaded):

| Former setting | Status |
|----------------|--------|
| `quiet nowatchdog splash` | Removed. The hardware watchdog is now wanted (see below) |
| `rd.luks.uuid`, `rd.luks.options=...tpm2-device=auto` | Removed. No LUKS and no TPM2 auto-unlock on this install |
| `resume_offset=` (btrfs swapfile) | Removed. Swap is a partition |
| `rcutree.enable_rcu_lazy=1` | Removed |
| `amdgpu.dcdebugmask=0x610`, `amdgpu.sg_display=0`, `amdgpu.dcfeaturemask=0x8`, `amdgpu.abmlevel=0` | Removed. No glitch workaround is needed on this kernel/Mesa on a headless unit |
| `module_blacklist=ucsi_acpi` and `/etc/modprobe.d/no-ucsi.conf` | Removed. `ucsi_acpi` and `typec_ucsi` load normally |
| `/etc/modprobe.d/amdgpu-tuxedo-fix.conf` | Removed. Note that `amdgpu.tuxedo_fix` never existed; the old install script was wrong |
| `/etc/udev/rules.d/60-io-schedulers.rules` (bfq/adios) | Removed. Both NVMe drives use the kernel default (`kyber`); `adios` and `bfq` remain selectable |
| KDE input settings (flat acceleration, 3-finger gesture) | Not applicable, the machine is headless (no Plasma session) |

## Modprobe and module loading

### Watchdog: re-enable the AMD TCO watchdog

CachyOS (package `cachyos-settings`) blacklists the TCO watchdogs in `/usr/lib/modprobe.d/blacklist.conf`. A blacklisted
module is silently skipped even when listed in `modules-load.d` or in the initramfs, so
`RuntimeWatchdogSec=` in systemd was set but `/dev/watchdog0` did not exist: no protection against a frozen kernel.

Fix, as two files:

`/etc/modprobe.d/blacklist.conf` shadows the package file (a package update would overwrite an edit in `/usr/lib`):

```
blacklist iTCO_wdt
```

`/etc/modules-load.d/watchdog-materiel.conf`:

```
sp5100_tco
```

Result: `/dev/watchdog` and `/dev/watchdog0` exist, and `/etc/systemd/system.conf.d/` sets
`RuntimeWatchdogSec=60s`, `RebootWatchdogSec=5min`, `DefaultTimeoutStopSec=15s`. `iTCO_wdt` (Intel) stays blacklisted.

Check:

```bash
ls /dev/watchdog*
journalctl -b | grep -i "deny-listed"   # should not mention sp5100_tco
```

### Out-of-tree module (optional)

An Edge TPU PCIe accelerator needs the `gasket` and `apex` modules (listed in `modules-load.d`). They only build on the
LTS kernel (6.18); on 7.2 the build fails on `zap_vma_ptes`. This is an optional add-on, not part of the base setup.

## Udev

Two rules are present, both for USB peripherals passed through to a virtual machine, not hardware quirks of the laptop:

- a rule giving a group access to the Edge TPU device node (`SUBSYSTEM=="apex"`, `MODE="0660"`);
- rules that re-attach a hot-replugged USB dongle to the VM (libvirt does not do it on its own), keyed on vendor and
  product IDs, run through `systemd-run --no-block` so udev never waits on a long task.

The I/O scheduler rules of earlier versions are gone (see above).

## Sysctl

Numbered 90 and 91 so that they apply after `/usr/lib/sysctl.d/70-cachyos-settings.conf`.

| Key | Value | Why |
|-----|-------|-----|
| `vm.dirty_writeback_centisecs` | 6000 | Fewer, larger writes to spare the DRAM-less SSDs (battery covers power loss) |
| `vm.dirty_expire_centisecs` | 6000 | Same |
| `vm.dirty_background_ratio` / `vm.dirty_ratio` | 10 / 30 | Same |
| `vm.vfs_cache_pressure` | 50 | Keep dentries and inodes cached longer |
| `kernel.panic` | 10 | Reboot 10 s after a panic instead of freezing a headless machine |
| `kernel.panic_on_oops` | 0 | Avoid reboot loops on survivable oops |
| `kernel.hung_task_timeout_secs` | 120 | Report tasks blocked in I/O (diagnostic only) |
| `net.ipv{4,6}.conf.{all,default}.ignore_routes_with_linkdown` | 1 | A default route on an interface without link is ignored |

`vm.swappiness` is deliberately not set: `cachyos-settings` provides zram swap (priority 100) which is preferred over
the disk swap (priority -1), and its default swappiness of 150 suits zram. The invariant to keep is
zram priority > disk swap priority.

## Power and sleep

The machine never sleeps. Settings are in drop-ins, nothing else is changed:

`/etc/systemd/logind.conf.d/00-serveur-jamais-de-veille.conf`:

```
[Login]
HandleLidSwitch=ignore
HandleLidSwitchExternalPower=ignore
HandleLidSwitchDocked=ignore
LidSwitchIgnoreInhibited=yes
HandleSuspendKey=ignore
HandleSuspendKeyLongPress=ignore
HandleHibernateKey=ignore
HandleHibernateKeyLongPress=ignore
HandlePowerKey=poweroff
HandlePowerKeyLongPress=poweroff
HandleRebootKey=reboot
IdleAction=ignore
IdleActionSec=0
```

`/etc/systemd/sleep.conf.d/00-serveur-jamais-de-veille.conf`:

```
[Sleep]
AllowSuspend=no
AllowHibernation=no
AllowSuspendThenHibernate=no
AllowHybridSleep=no
```

`mem_sleep` reports `s2idle` only (no S3 deep sleep exposed by this firmware).

### Efficiency tuning at boot

A oneshot unit runs a small script at boot (values observed live on 2026-12-02):

| Setting | Value | Note |
|---------|-------|------|
| CPU driver | `amd-pstate-epp`, status `active`, governor `powersave` | normal mode for EPP, not a throttle |
| Energy performance preference | `power` | measured about equal to `balance_power` at idle |
| `platform_profile` | `balanced` | `low-power` would clip bursts |
| CPU boost | disabled (`cpufreq/boost = 0`) | lowers peak temperature under continuous load |
| PCI runtime PM | `auto` on all devices except the Ethernet controller and the PCIe accelerator | keeps those responsive |
| USB autosuspend | untouched | Zigbee/SDR dongles are too sensitive |
| HDA codec `power_save` | 1 | |

power-profiles-daemon reports `balanced`. TLP and auto-cpufreq are not installed (they would fight power-profiles-daemon
and the script above).

### Wake-on-LAN

A oneshot unit runs `ethtool -s <iface> wol g` for the wired interface (magic packet). The YT6801 driver in the kernel
supports it.

## Firmware

- `fwupd` is not installed: BIOS updates are not delivered through LVFS for this unit. BIOS N.1.10A12 dates from 2026-07-30.
- `linux-firmware` 20261019 from the CachyOS repositories.

## Known issues and open points

- Idle power: the E24 notes (BIOS blocking some PC6/C6 states, PCIe devices not reaching ASPM L1.2) were never
  re-measured on the E25 for this repo. No fresh figure is claimed here. Use `sudo powertop` and
  `cat /sys/kernel/debug/pmc_core/package_cstate_show` (the latter is not available on every AMD platform).
- Several Intel boot parameters remain on the command line for no reason (see above).
- No Wi-Fi/Bluetooth hardware was found on this E25 unit. If yours has one, check `lspci -k` and `rfkill list`.

## Enabled services that relate to the hardware

Only those tied to the laptop hardware are listed; application services are out of scope.

`power-profiles-daemon`, `smartd` (SMART monitoring of the NVMe drives), the efficiency oneshot, the Wake-on-LAN
oneshot, `cachyos-iw-set-regdomain.path` (CachyOS default), `ananicy-cpp` (CachyOS default), `libvirtd` (VM passthrough),
`NetworkManager`, `systemd-resolved`, `systemd-timesyncd`.

## Install script

`xmgoncachy.sh` (fish) now applies the settings that are actually in use and prompts before each step. It no longer
touches GRUB or KDE and no longer writes the invalid `tuxedo_fix` option. It does not edit the bootloader: change the
command line by hand in `/etc/default/limine`, then run `limine-update`.

## Changelog

| Date | Change |
|------|--------|
| 2026-12-02 | Rewritten for the E25 and the current state: Limine, kernel 7.3.1, watchdog fix, sysctl, headless power/sleep policy; former E24 workarounds listed as removed; UUID and offset removed from the document |
| 2025-01-30 | Blacklisted `ucsi_acpi` (kernel + modprobe), since removed |
| 2025-01-29 | Created `tuned.conf` (empty) |
| 2025-01-28 | Added `amdgpu-tuxedo-fix.conf`, since removed |

## References

- [Laptop/Schenker on ArchWiki](https://wiki.archlinux.org/title/Laptop/Schenker) (community wiki)
- [AMD GPU module parameters](https://docs.kernel.org/gpu/amdgpu/module-parameters.html) (kernel documentation)
- [AMD P-State driver](https://docs.kernel.org/admin-guide/pm/amd-pstate.html) (kernel documentation)
- [Limine entry tool on the CachyOS wiki](https://wiki.cachyos.org/) (distribution documentation)
- [watchdog on ArchWiki](https://wiki.archlinux.org/title/Improving_performance#Watchdogs) (community wiki)
