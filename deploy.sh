#!/bin/bash
#
# Deploy script for RPi 5-inch screen on LubanCat RK3566 boards (Linux 6.1 kernel)
#
# Usage:
#   sudo ./deploy.sh              # Deploy using prebuilt .ko for 6.1.99-rk356x
#   sudo ./deploy.sh --uninstall  # Remove all installed files
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
OVERLAY_NAME="rk3566-lubancat-dsi0-vp0-rpi-overlay"

# Kernel version the .ko modules were built against
BUILT_KERNEL_VER="6.1.99-rk356x"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

info()  { echo -e "${GREEN}[INFO]${NC}  $*"; }
warn()  { echo -e "${YELLOW}[WARN]${NC}  $*"; }
error() { echo -e "${RED}[ERROR]${NC} $*"; exit 1; }

check_root() {
    if [ "$(id -u)" -ne 0 ]; then
        error "This script must be run as root (sudo ./deploy.sh)"
    fi
}

get_running_kernel() {
    uname -r
}

uninstall() {
    info "Uninstalling RPi 5-inch screen drivers..."

    local kver
    kver=$(get_running_kernel)
    local mod_dir="/lib/modules/${kver}/extra"

    rm -f "${mod_dir}/rockpi_mcu.ko"
    rm -f "${mod_dir}/rockpi_ft5406.ko"
    rm -f "${mod_dir}/panel-toshiba-tc358762.ko"
    info "Removed kernel modules from ${mod_dir}/"

    rm -f /etc/modules-load.d/rpi-5inch-screen.conf
    info "Removed /etc/modules-load.d/rpi-5inch-screen.conf"

    rm -f "/boot/dtbo/overlay/${OVERLAY_NAME}.dtbo"
    info "Removed overlay from /boot/dtbo/"

    depmod -a "${kver}"
    info "Rebuilt module dependencies"

    warn "Remember to remove '${OVERLAY_NAME}' from dtoverlay= in /boot/uEnv/uEnv.txt"
    warn "Remember to set 'enable_gsdt_auto_load=false' in /boot/uEnv/uEnv.txt if needed"
    info "Reboot to apply changes"
}

install() {
    local kver
    kver=$(get_running_kernel)

    info "Deploying RPi 5-inch screen drivers"
    info "Running kernel: ${kver}"
    info "Modules built for: ${BUILT_KERNEL_VER}"

    if [ "${kver}" != "${BUILT_KERNEL_VER}" ]; then
        warn "Kernel version mismatch!"
        warn "The prebuilt .ko files were compiled for ${BUILT_KERNEL_VER}"
        warn "Your running kernel is ${kver}"
        warn "The modules may fail to load. See README for recompilation instructions."
        echo ""
        read -r -p "Continue anyway? [y/N] " response
        case "$response" in
            [yY][eE][sS]|[yY]) ;;
            *) echo "Aborted."; exit 0 ;;
        esac
    fi

    # --- 1. Install kernel modules ---
    local mod_dir="/lib/modules/${kver}/extra"
    mkdir -p "${mod_dir}"

    cp "${SCRIPT_DIR}/modules/rockpi_mcu.ko"             "${mod_dir}/"
    cp "${SCRIPT_DIR}/modules/rockpi_ft5406.ko"           "${mod_dir}/"
    cp "${SCRIPT_DIR}/modules/panel-toshiba-tc358762.ko"  "${mod_dir}/"
    info "Installed kernel modules to ${mod_dir}/"

    depmod -a "${kver}"
    info "Rebuilt module dependencies"

    # --- 2. Auto-load modules on boot ---
    cat > /etc/modules-load.d/rpi-5inch-screen.conf <<'EOF'
rockpi_mcu
rockpi_ft5406
panel-toshiba-tc358762
EOF
    info "Created /etc/modules-load.d/rpi-5inch-screen.conf"

    # --- 3. Install device tree overlay ---
    local dtbo_dir="/boot/dtbo"
    mkdir -p "${dtbo_dir}"
    cp "${SCRIPT_DIR}/overlay/${OVERLAY_NAME}.dtbo" "${dtbo_dir}/"
    info "Installed overlay to ${dtbo_dir}/${OVERLAY_NAME}.dtbo"

    # --- 4. Configure uEnv.txt ---
    local uenv="/boot/uEnv/uEnv.txt"
    if [ -f "${uenv}" ]; then
        info "Configuring ${uenv}..."

        # Disable generic DSI auto-load to avoid conflict
        if grep -q "^enable_gsdt_auto_load=true" "${uenv}"; then
            sed -i 's/^enable_gsdt_auto_load=true/enable_gsdt_auto_load=false/' "${uenv}"
            info "Set enable_gsdt_auto_load=false"
        elif ! grep -q "enable_gsdt_auto_load" "${uenv}"; then
            echo "enable_gsdt_auto_load=false" >> "${uenv}"
            info "Added enable_gsdt_auto_load=false"
        fi

        # Add overlay to dtoverlay line
        if grep -q "^dtoverlay=" "${uenv}"; then
            if grep -q "${OVERLAY_NAME}" "${uenv}"; then
                info "Overlay already listed in dtoverlay="
            else
                sed -i "s|^dtoverlay=|dtoverlay=${OVERLAY_NAME} |" "${uenv}"
                info "Added ${OVERLAY_NAME} to dtoverlay="
            fi
        else
            echo "dtoverlay=${OVERLAY_NAME}" >> "${uenv}"
            info "Created dtoverlay=${OVERLAY_NAME}"
        fi
    else
        warn "${uenv} not found — you must configure it manually (see README)"
    fi

    echo ""
    info "=== Deployment complete ==="
    info "Please reboot to activate the RPi 5-inch screen."
    info "After reboot, verify with:"
    info "  lsmod | grep -E 'rockpi|tc358762'"
    info "  cat /sys/class/drm/card0-DSI-1/status"
}

# --- Main ---
check_root

case "${1:-}" in
    --uninstall|-u)
        uninstall
        ;;
    --help|-h)
        echo "Usage: sudo $0 [--uninstall|--help]"
        echo ""
        echo "  (no args)     Install drivers and overlay"
        echo "  --uninstall   Remove installed drivers and overlay"
        echo "  --help        Show this help"
        ;;
    *)
        install
        ;;
esac
