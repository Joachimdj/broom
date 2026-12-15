#include "CDirScan.h"

#include <errno.h>
#include <fcntl.h>
#include <string.h>
#include <sys/attr.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <sys/vnode.h>
#include <unistd.h>

#ifndef SF_DATALESS
#define SF_DATALESS 0x40000000
#endif

// The kernel packs attributes on 4-byte boundaries, so wider fields must be
// copied out instead of dereferenced.
#define TAKE(destination, cursor)                        \
    do {                                                 \
        memcpy(&(destination), (cursor), sizeof(destination)); \
        (cursor) += sizeof(destination);                 \
    } while (0)

int cds_read_directory(const char *path, void *buffer, size_t buffer_size,
                       cds_callback callback, void *context) {
    int fd = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (fd < 0) return errno;

    struct attrlist request;
    memset(&request, 0, sizeof(request));
    request.bitmapcount = ATTR_BIT_MAP_COUNT;
    request.commonattr = ATTR_CMN_RETURNED_ATTRS | ATTR_CMN_ERROR | ATTR_CMN_NAME |
                         ATTR_CMN_OBJTYPE | ATTR_CMN_MODTIME | ATTR_CMN_FLAGS |
                         ATTR_CMN_FILEID;
    request.dirattr = ATTR_DIR_MOUNTSTATUS;
    request.fileattr = ATTR_FILE_LINKCOUNT | ATTR_FILE_ALLOCSIZE;

    int result = 0;
    for (;;) {
        int count = getattrlistbulk(fd, &request, buffer, buffer_size, 0);
        if (count == 0) break;
        if (count < 0) {
            if (errno == EINTR) continue;
            result = errno;
            break;
        }

        char *record = buffer;
        for (int i = 0; i < count; i++) {
            char *cursor = record;
            uint32_t length;
            TAKE(length, cursor);
            attribute_set_t returned;
            TAKE(returned, cursor);

            uint32_t entry_error = 0;
            if (returned.commonattr & ATTR_CMN_ERROR) TAKE(entry_error, cursor);

            cds_entry entry;
            memset(&entry, 0, sizeof(entry));
            entry.link_count = 1;

            // Attributes follow in the order of their bit values.
            if (returned.commonattr & ATTR_CMN_NAME) {
                attrreference_t reference;
                char *base = cursor;
                TAKE(reference, cursor);
                entry.name = base + reference.attr_dataoffset;
            }
            if (returned.commonattr & ATTR_CMN_OBJTYPE) {
                fsobj_type_t type;
                TAKE(type, cursor);
                entry.type = type == VREG ? CDS_FILE
                           : type == VDIR ? CDS_DIRECTORY
                           : type == VLNK ? CDS_SYMLINK
                                          : CDS_OTHER;
            }
            if (returned.commonattr & ATTR_CMN_MODTIME) {
                struct timespec modified;
                TAKE(modified, cursor);
                entry.modified = modified.tv_sec;
            }
            if (returned.commonattr & ATTR_CMN_FLAGS) {
                uint32_t flags;
                TAKE(flags, cursor);
                entry.is_dataless = (flags & SF_DATALESS) != 0;
            }
            if (returned.commonattr & ATTR_CMN_FILEID) TAKE(entry.inode, cursor);
            if (returned.dirattr & ATTR_DIR_MOUNTSTATUS) {
                uint32_t status;
                TAKE(status, cursor);
                entry.is_mount_point =
                    (status & (DIR_MNTSTATUS_MNTPOINT | DIR_MNTSTATUS_TRIGGER)) != 0;
            }
            if (returned.fileattr & ATTR_FILE_LINKCOUNT) TAKE(entry.link_count, cursor);
            if (returned.fileattr & ATTR_FILE_ALLOCSIZE) TAKE(entry.allocated, cursor);

            if (entry_error == 0 && entry.name != NULL) callback(&entry, context);
            record += length;
        }
    }
    close(fd);
    return result;
}

int cds_disable_materialization(void) {
    return setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_PROCESS,
                          IOPOL_MATERIALIZE_DATALESS_FILES_OFF);
}
