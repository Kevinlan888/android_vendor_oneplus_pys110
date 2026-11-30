#!/bin/bash
#
# Populate vendor/oneplus/pys110/proprietary/ from an unpacked firmware dump directory
# or via device/oneplus/pys110/extract-files.sh.
#
# Usage:
#   ./populate-blobs.sh <unpacked_fs_dir> [vendor_boot_ramdisk_dir]
# Example:
#   ./populate-blobs.sh /path/to/PYS110_16.0.5.1307_extract/fs /path/to/PYS110_16.0.5.1307_extract/vendor_boot/vendor_ramdisk.0.root
#

set -e

MY_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROP_DIR="${MY_DIR}/proprietary"
PF_FILE="${MY_DIR}/../../../device/oneplus/pys110/proprietary-files.txt"

if [ $# -lt 1 ]; then
    echo "Usage: $0 <unpacked_fs_dir> [vendor_boot_ramdisk_dir]"
    echo "  <unpacked_fs_dir> should contain vendor/, odm/, vendor_dlkm/, system_dlkm/"
    exit 1
fi

FS_DIR="$1"
VR_DIR="${2:-}"

if [ ! -f "${PF_FILE}" ]; then
    echo "Error: proprietary-files.txt not found at ${PF_FILE}"
    exit 1
fi

echo "==> Copying proprietary blobs listed in proprietary-files.txt..."
count=0
missing=0
while IFS= read -r line; do
    line="${line%%#*}"
    line="$(echo "${line}" | xargs)"
    [ -z "${line}" ] && continue
    src="${FS_DIR}/${line}"
    dst="${PROP_DIR}/${line}"
    if [ -f "${src}" ]; then
        mkdir -p "$(dirname "${dst}")"
        cp -a "${src}" "${dst}"
        count=$((count + 1))
    else
        echo "  [missing] ${src}"
        missing=$((missing + 1))
    fi
done < "${PF_FILE}"
echo "==> Blobs copied: ${count}, missing: ${missing}"

copy_km() {
    local name="$1"
    local src_dir="$2"
    local dst_dir="${PROP_DIR}/kernel_modules/${name}"
    if [ -d "${src_dir}" ]; then
        mkdir -p "${dst_dir}"
        find "${src_dir}" -type f \( -name '*.ko' -o -name 'modules.load' \) -exec cp -a {} "${dst_dir}/" \;
        echo "==> Kernel modules [${name}]: $(find "${dst_dir}" -name '*.ko' | wc -l) .ko"
    else
        echo "  [skip] kernel modules dir not found: ${src_dir}"
    fi
}

copy_km "vendor_dlkm" "${FS_DIR}/vendor_dlkm/lib/modules"
copy_km "odm_dlkm" "${FS_DIR}/odm_dlkm/lib/modules"
copy_km "system_dlkm" "${FS_DIR}/system_dlkm/lib/modules"
if [ -n "${VR_DIR}" ]; then
    copy_km "vendor_ramdisk" "${VR_DIR}/lib/modules"
fi

echo "==> Done populating ${PROP_DIR}"
