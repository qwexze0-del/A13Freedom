#include "A13CoreBridge.h"

#include <errno.h>
#include <mach-o/dyld.h>
#include <mach-o/loader.h>
#include <mach/mach.h>
#include <mach/task_info.h>
#include <string.h>
#include <sys/sysctl.h>
#include <unistd.h>

bool a13_read_sysctl_string(const char *name, char *buffer, size_t buffer_size) {
    if (!name || !buffer || buffer_size == 0) {
        return false;
    }
    size_t len = buffer_size;
    if (sysctlbyname(name, buffer, &len, NULL, 0) != 0) {
        buffer[0] = '\0';
        return false;
    }
    buffer[buffer_size - 1] = '\0';
    return true;
}

bool a13_read_sysctl_u64(const char *name, uint64_t *out_value) {
    if (!name || !out_value) {
        return false;
    }
    uint64_t val64 = 0;
    size_t len = sizeof(val64);
    if (sysctlbyname(name, &val64, &len, NULL, 0) == 0) {
        if (len == sizeof(uint32_t)) {
            uint32_t val32 = 0;
            memcpy(&val32, &val64, sizeof(val32));
            *out_value = (uint64_t)val32;
        } else {
            *out_value = val64;
        }
        return true;
    }
    return false;
}

bool a13_read_task_memory(a13_task_memory_t *out_mem) {
    if (!out_mem) {
        return false;
    }
    memset(out_mem, 0, sizeof(*out_mem));

    task_vm_info_data_t vm_info;
    mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
    kern_return_t kr = task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&vm_info, &count);
    if (kr != KERN_SUCCESS) {
        return false;
    }

    out_mem->resident_bytes = (uint64_t)vm_info.resident_size;
    out_mem->virtual_bytes = (uint64_t)vm_info.virtual_size;
    out_mem->phys_footprint_bytes = (uint64_t)vm_info.phys_footprint;
    return true;
}

bool a13_read_dyld_summary(a13_dyld_summary_t *out_summary) {
    if (!out_summary) {
        return false;
    }
    memset(out_summary, 0, sizeof(*out_summary));

    uint32_t count = _dyld_image_count();
    out_summary->image_count = count;
    if (count == 0) {
        return true;
    }

    const struct mach_header *hdr = _dyld_get_image_header(0);
    if (hdr && hdr->magic == MH_MAGIC_64) {
        const struct mach_header_64 *hdr64 = (const struct mach_header_64 *)hdr;
        out_summary->main_cputype = (uint32_t)hdr64->cputype;
        out_summary->main_cpusubtype = (uint32_t)hdr64->cpusubtype;
        out_summary->main_flags = hdr64->flags;
        out_summary->main_header_addr = (uint64_t)(uintptr_t)hdr64;
    }
    out_summary->main_slide = _dyld_get_image_vmaddr_slide(0);
    return true;
}

bool a13_copy_dyld_image_name(uint32_t index, char *buffer, size_t buffer_size) {
    if (!buffer || buffer_size == 0) {
        return false;
    }
    const char *name = _dyld_get_image_name(index);
    if (!name) {
        buffer[0] = '\0';
        return false;
    }
    strlcpy(buffer, name, buffer_size);
    return true;
}

int a13_probe_path_read(const char *path, int *out_errno) {
    if (!path) {
        if (out_errno) {
            *out_errno = EINVAL;
        }
        return -1;
    }
    errno = 0;
    int rc = access(path, R_OK);
    if (out_errno) {
        *out_errno = errno;
    }
    return rc;
}
