#
# Automatically generated for OnePlus Turbo 6X (pys110)
# Prebuilt kernel modules from vendor_boot, vendor_dlkm, odm_dlkm, system_dlkm
#

VENDOR_KM_PATH := vendor/oneplus/pys110/proprietary/kernel_modules

BOARD_VENDOR_RAMDISK_KERNEL_MODULES += $(wildcard $(VENDOR_KM_PATH)/vendor_ramdisk/*.ko)
BOARD_VENDOR_RAMDISK_KERNEL_MODULES_LOAD := $(strip $(shell cat $(VENDOR_KM_PATH)/vendor_ramdisk/modules.load))

BOARD_VENDOR_KERNEL_MODULES += $(wildcard $(VENDOR_KM_PATH)/vendor_dlkm/*.ko)
BOARD_VENDOR_KERNEL_MODULES_LOAD := $(strip $(shell cat $(VENDOR_KM_PATH)/vendor_dlkm/modules.load))


BOARD_SYSTEM_KERNEL_MODULES += $(wildcard $(VENDOR_KM_PATH)/system_dlkm/*.ko)
BOARD_SYSTEM_KERNEL_MODULES_LOAD := $(strip $(shell cat $(VENDOR_KM_PATH)/system_dlkm/modules.load))
