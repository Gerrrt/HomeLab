# erebor/media has aclmode=restricted: ZFS refuses chmod on a file that
# carries an inherited NFSv4 ACL, and whipper's shutil.copy of the .toc
# calls copymode(), which chmods. The inherited ACL already sets the
# permissions, so a refused copymode loses nothing: ignore EPERM only.
import errno
import shutil

_copymode = shutil.copymode


def copymode(src, dst, *, follow_symlinks=True):
    try:
        _copymode(src, dst, follow_symlinks=follow_symlinks)
    except PermissionError as e:
        if e.errno != errno.EPERM:
            raise


shutil.copymode = copymode
