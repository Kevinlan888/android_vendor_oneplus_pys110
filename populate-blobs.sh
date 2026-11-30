#!/bin/bash
#
# Populate vendor/oneplus/pys110/proprietary/ directly from a connected phone (adb)
# or from an unpacked firmware dump directory.
#
# Usage:
#   ./populate-blobs.sh                         # Pull from connected phone via adb (default)
#   ./populate-blobs.sh adb                     # Same as above
#   ./populate-blobs.sh <dump_fs_dir> [vr_dir]  # Copy from local unpacked dump
#

set -e

MY_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROP_DIR="${MY_DIR}/proprietary"
PF_FILE="${MY_DIR}/../../../device/oneplus/pys110/proprietary-files.txt"
MODE="${1:-adb}"
VR_DIR="${2:-}"

if [ ! -f "${PF_FILE}" ]; then
    echo "Error: proprietary-files.txt not found at ${PF_FILE}"
    exit 1
fi

read_pf_list() {
    while IFS= read -r line; do
        line="${line%%#*}"
        line="$(echo "${line}" | xargs)"
        [ -z "${line}" ] && continue
        echo "${line}"
    done < "${PF_FILE}"
}

populate_from_adb() {
    if ! command -v adb >/dev/null 2>&1; then
        echo "Error: adb not found in PATH"
        exit 1
    fi

    echo "==> Waiting for adb device..."
    adb wait-for-device

    # Prefer adb root; fall back to su if available; otherwise non-root adb
    SU_PREFIX=""
    if [ "$(adb shell id -u 2>/dev/null | tr -d '\r')" = "0" ]; then
        echo "==> Running with adb root"
    elif adb root >/dev/null 2>&1 && sleep 1 && [ "$(adb shell id -u 2>/dev/null | tr -d '\r')" = "0" ]; then
        echo "==> Enabled adb root"
    elif adb shell "su -c id -u" 2>/dev/null | tr -d '\r' | grep -qx "0"; then
        SU_PREFIX="su -c"
        echo "==> Using su root on device"
    else
        echo "==> Warning: No root on device; unreadable vendor/odm files may be skipped"
    fi

    mkdir -p "${PROP_DIR}"

    # Build temporary list of paths to pull in batches via tar (much faster than 7500+ adb pull calls)
    local tmp_list
    tmp_list="$(mktemp)"
    trap 'rm -f "${tmp_list}"' EXIT
    read_pf_list > "${tmp_list}"
    local total
    total="$(wc -l < "${tmp_list}")"
    echo "==> Pulling ${total} proprietary blobs from phone via adb tar stream..."

    # Stream vendor/ and odm/ files listed in proprietary-files.txt in chunks of 400
    local batch_size=400
    local idx=0
    local chunk_files=()
    while IFS= read -r rel; do
        chunk_files+=("${rel}")
        idx=$((idx + 1))
        if [ "${#chunk_files[@]}" -ge "${batch_size}" ]; then
            echo "  -> Pulling batch (${idx}/${total})..."
            if [ -n "${SU_PREFIX}" ]; then
                adb exec-out "su -c 'tar -chf - -C / ${chunk_files[*]} 2>/dev/null'" | tar -xf - -C "${PROP_DIR}" || true
            else
                adb exec-out "tar -chf - -C / ${chunk_files[*]} 2>/dev/null" | tar -xf - -C "${PROP_DIR}" || true
            fi
            chunk_files=()
        fi
    done < "${tmp_list}"

    if [ "${#chunk_files[@]}" -gt 0 ]; then
        echo "  -> Pulling final batch (${idx}/${total})..."
        if [ -n "${SU_PREFIX}" ]; then
            adb exec-out "su -c 'tar -chf - -C / ${chunk_files[*]} 2>/dev/null'" | tar -xf - -C "${PROP_DIR}" || true
        else
            adb exec-out "tar -chf - -C / ${chunk_files[*]} 2>/dev/null" | tar -xf - -C "${PROP_DIR}" || true
        fi
    fi

    # Fallback check: retry any missing files individually via adb pull
    local missing=0
    local retried=0
    while IFS= read -r rel; do
        if [ ! -f "${PROP_DIR}/${rel}" ]; then
            mkdir -p "$(dirname "${PROP_DIR}/${rel}")"
            if adb pull "/${rel}" "${PROP_DIR}/${rel}" >/dev/null 2>&1; then
                retried=$((retried + 1))
            else
                echo "  [missing] /${rel}"
                missing=$((missing + 1))
            fi
        fi
    done < "${tmp_list}"
    echo "==> Blobs pulled: $((total - missing))/${total} (retried: ${retried}, missing: ${missing})"

    # Pull DLKM kernel modules from device
    pull_km_adb() {
        local name="$1"
        local dev_dir="$2"
        local dst_dir="${PROP_DIR}/kernel_modules/${name}"
        mkdir -p "${dst_dir}"
        echo "==> Pulling kernel modules [${name}] from ${dev_dir}..."
        local cmd="if [ -d ${dev_dir} ]; then cd ${dev_dir} && tar -chf - \$(find . -type f \( -name '*.ko' -o -name 'modules.load' \)) 2>/dev/null; fi"
        if [ -n "${SU_PREFIX}" ]; then
            adb exec-out "su -c '${cmd}'" | tar -xf - -C "${dst_dir}" 2>/dev/null || true
        else
            adb exec-out "${cmd}" | tar -xf - -C "${dst_dir}" 2>/dev/null || true
        fi
        # Flatten any subdirectories inside dst_dir
        find "${dst_dir}" -mindepth 2 -type f \( -name '*.ko' -o -name 'modules.load' \) -exec mv -f {} "${dst_dir}/" \; 2>/dev/null || true
        echo "    -> $(find "${dst_dir}" -maxdepth 1 -name '*.ko' | wc -l) .ko files"
    }

    pull_km_adb "vendor_dlkm" "/vendor_dlkm/lib/modules"
    pull_km_adb "odm_dlkm" "/odm_dlkm/lib/modules"
    pull_km_adb "system_dlkm" "/system_dlkm/lib/modules"

    # Note on vendor_ramdisk modules (not mounted on live system; lives inside vendor_boot partition)
    local vr_dst="${PROP_DIR}/kernel_modules/vendor_ramdisk"
    if [ -n "${VR_DIR}" ] && [ -d "${VR_DIR}/lib/modules" ]; then
        mkdir -p "${vr_dst}"
        find "${VR_DIR}/lib/modules" -type f \( -name '*.ko' -o -name 'modules.load' \) -exec cp -a {} "${vr_dst}/" \;
        echo "==> Copied vendor_ramdisk modules from ${VR_DIR}"
    elif [ "$(find "${vr_dst}" -maxdepth 1 -name '*.ko' 2>/dev/null | wc -l)" -eq 0 ]; then
        echo ""
        echo "Note: vendor_ramdisk kernel modules live inside vendor_boot.img (not mounted on live Android)."
        echo "      If needed, unpack vendor_boot.img from the phone (/dev/block/by-name/vendor_boot_a|b) or OTA"
        echo "      and copy its lib/modules/*.ko + modules.load into:"
        echo "        ${vr_dst}/"
    fi
}

populate_from_dump() {
    local fs_dir="$1"
    echo "==> Copying proprietary blobs from local dump: ${fs_dir}"
    local count=0
    local missing=0
    while IFS= read -r rel; do
        local src="${fs_dir}/${rel}"
        local dst="${PROP_DIR}/${rel}"
        if [ -f "${src}" ]; then
            mkdir -p "$(dirname "${dst}")"
            cp -a "${src}" "${dst}"
            count=$((count + 1))
        else
            echo "  [missing] ${src}"
            missing=$((missing + 1))
        fi
    done < <(read_pf_list)
    echo "==> Blobs copied: ${count}, missing: ${missing}"

    copy_km_local() {
        local name="$1"
        local src_dir="$2"
        local dst_dir="${PROP_DIR}/kernel_modules/${name}"
        if [ -d "${src_dir}" ]; then
            mkdir -p "${dst_dir}"
            find "${src_dir}" -type f \( -name '*.ko' -o -name 'modules.load' \) -exec cp -a {} "${dst_dir}/" \;
            echo "==> Kernel modules [${name}]: $(find "${dst_dir}" -maxdepth 1 -name '*.ko' | wc -l) .ko"
        else
            echo "  [skip] kernel modules dir not found: ${src_dir}"
        fi
    }

    copy_km_local "vendor_dlkm" "${fs_dir}/vendor_dlkm/lib/modules"
    copy_km_local "odm_dlkm" "${fs_dir}/odm_dlkm/lib/modules"
    copy_km_local "system_dlkm" "${fs_dir}/system_dlkm/lib/modules"
    if [ -n "${VR_DIR}" ]; then
        copy_km_local "vendor_ramdisk" "${VR_DIR}/lib/modules"
    fi
}

if [ "${MODE}" = "adb" ]; then
    populate_from_adb
else
    populate_from_dump "${MODE}"
fi

echo "==> Done populating ${PROP_DIR}"
