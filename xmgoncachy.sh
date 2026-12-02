#!/usr/bin/fish

# Configuration script for XMG EVO 14 (E25), CachyOS, always-on headless use.
# Each step asks for confirmation. The bootloader is NOT edited here.

function ask_confirm
    set -l task $argv[1]
    echo -e "\n[?] $task"
    read -l -P "Apply? (y/n): " res
    if test "$res" = "y" -o "$res" = "Y"
        return 0
    end
    return 1
end

echo "--- XMG EVO 14 (E25) tuning ---"

# 1. Hardware watchdog (cachyos-settings blacklists the TCO watchdogs)
if ask_confirm "Re-enable the AMD TCO watchdog (sp5100_tco)?"
    printf '%s\n' '# Shadow of /usr/lib/modprobe.d/blacklist.conf: keep only the Intel one blacklisted' 'blacklist iTCO_wdt' | sudo tee /etc/modprobe.d/blacklist.conf > /dev/null
    echo "sp5100_tco" | sudo tee /etc/modules-load.d/watchdog-materiel.conf > /dev/null
    sudo mkdir -p /etc/systemd/system.conf.d
    printf '[Manager]\nRuntimeWatchdogSec=60s\nRebootWatchdogSec=5min\n' | sudo tee /etc/systemd/system.conf.d/10-watchdog.conf > /dev/null
    echo "Reboot required, then check: ls /dev/watchdog*"
end

# 2. Sysctl: auto-reboot after a panic, write-back batching, ignore dead routes
if ask_confirm "Install sysctl settings (panic=10, writeback, linkdown routes)?"
    printf '%s\n' 'vm.dirty_writeback_centisecs = 6000' 'vm.dirty_expire_centisecs = 6000' 'vm.dirty_background_ratio = 10' 'vm.dirty_ratio = 30' 'vm.vfs_cache_pressure = 50' | sudo tee /etc/sysctl.d/90-server-ssd-battery.conf > /dev/null
    printf '%s\n' 'kernel.panic = 10' 'kernel.panic_on_oops = 0' 'kernel.hung_task_timeout_secs = 120' | sudo tee /etc/sysctl.d/91-anti-freeze.conf > /dev/null
    printf '%s\n' 'net.ipv4.conf.all.ignore_routes_with_linkdown = 1' 'net.ipv4.conf.default.ignore_routes_with_linkdown = 1' 'net.ipv6.conf.all.ignore_routes_with_linkdown = 1' 'net.ipv6.conf.default.ignore_routes_with_linkdown = 1' | sudo tee /etc/sysctl.d/91-network-robust.conf > /dev/null
    sudo sysctl --system > /dev/null
end

# 3. Never sleep (server use only: the lid and idle do nothing)
if ask_confirm "Disable suspend/hibernate and lid handling (server use)?"
    sudo mkdir -p /etc/systemd/logind.conf.d /etc/systemd/sleep.conf.d
    printf '%s\n' '[Login]' 'HandleLidSwitch=ignore' 'HandleLidSwitchExternalPower=ignore' 'HandleLidSwitchDocked=ignore' 'LidSwitchIgnoreInhibited=yes' 'HandleSuspendKey=ignore' 'HandleHibernateKey=ignore' 'IdleAction=ignore' | sudo tee /etc/systemd/logind.conf.d/00-never-sleep.conf > /dev/null
    printf '%s\n' '[Sleep]' 'AllowSuspend=no' 'AllowHibernation=no' 'AllowSuspendThenHibernate=no' 'AllowHybridSleep=no' | sudo tee /etc/systemd/sleep.conf.d/00-never-sleep.conf > /dev/null
    echo "Active after the next boot (do not restart systemd-logind on a live session)."
end

# 4. Runtime efficiency (not persistent: put it in a oneshot unit to keep it)
if ask_confirm "Apply EPP=power and platform_profile=balanced now (not persistent)?"
    for f in /sys/devices/system/cpu/cpu*/cpufreq/energy_performance_preference
        echo power | sudo tee $f > /dev/null
    end
    echo balanced | sudo tee /sys/firmware/acpi/platform_profile > /dev/null
end

echo "Done. Kernel command line: edit /etc/default/limine yourself, then run limine-update."
