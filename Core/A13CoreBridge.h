#ifndef A13_CORE_BRIDGE_H
#define A13_CORE_BRIDGE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    uint64_t resident_bytes;
    uint64_t virtual_bytes;
    uint64_t phys_footprint_bytes;
} a13_task_memory_t;

typedef struct {
    uint32_t image_count;
    uint32_t main_cputype;
    uint32_t main_cpusubtype;
    uint32_t main_flags;
    intptr_t main_slide;
    uint64_t main_header_addr;
} a13_dyld_summary_t;

bool a13_read_sysctl_string(const char *name, char *buffer, size_t buffer_size);
bool a13_read_sysctl_u64(const char *name, uint64_t *out_value);
bool a13_read_task_memory(a13_task_memory_t *out_mem);
bool a13_read_dyld_summary(a13_dyld_summary_t *out_summary);
bool a13_copy_dyld_image_name(uint32_t index, char *buffer, size_t buffer_size);
int a13_probe_path_read(const char *path, int *out_errno);

#ifdef __cplusplus
}
#endif

#endif /* A13_CORE_BRIDGE_H */
