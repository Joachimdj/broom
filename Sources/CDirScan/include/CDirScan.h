#ifndef CDIRSCAN_H
#define CDIRSCAN_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef enum {
    CDS_OTHER = 0,
    CDS_FILE = 1,
    CDS_DIRECTORY = 2,
    CDS_SYMLINK = 3,
} cds_type;

typedef struct {
    const char *name;      // only valid during the callback
    uint32_t type;         // cds_type
    uint64_t inode;
    uint32_t link_count;
    int64_t allocated;     // bytes on disk, resource fork included
    int64_t modified;      // seconds since 1970
    bool is_dataless;      // in the cloud only, not on this disk
    bool is_mount_point;
} cds_entry;

typedef void (*cds_callback)(const cds_entry *entry, void *context);

/// Lists one directory with getattrlistbulk, which returns names and sizes
/// together and so avoids one lstat per file. Returns 0 or an errno value.
int cds_read_directory(const char *path, void *buffer, size_t buffer_size,
                       cds_callback callback, void *context);

/// Stops this process from downloading cloud-only files when it looks at them.
int cds_disable_materialization(void);

#endif
