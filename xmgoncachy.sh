#!/usr/bin/fish

# Configuration script for XMG EVO 14 (E25), CachyOS.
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
if ask_confirm "Enable the AMD TCO watchdog (sp5100_tco)?"
    printf '%s\n' '# Shadows /usr/lib/modprobe.d/blacklist.conf: only the Intel module stays blacklisted' 'blacklist iTCO_wdt' | sudo tee /etc/modprobe.d/blacklist.conf > /dev/null
    echo "sp5100_tco" | sudo tee /etc/modules-load.d/watchdog.conf > /dev/null
    echo "Reboot required, then check: ls /dev/watchdog*"
end

# 2. Runtime power settings (not persistent: put them in a oneshot unit to keep them)
if ask_confirm "Apply EPP=power and platform_profile=balanced now?"
    for f in /sys/devices/system/cpu/cpu*/cpufreq/energy_performance_preference
        echo power | sudo tee $f > /dev/null
    end
    echo balanced | sudo tee /sys/firmware/acpi/platform_profile > /dev/null
end

echo "Done. Kernel command line: edit /etc/default/limine, then run limine-update."
