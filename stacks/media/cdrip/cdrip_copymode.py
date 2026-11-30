# erebor/media has aclmode=restricted: ZFS refuses chmod on a file that
# carries an inherited NFSv4 ACL. whipper chmods there twice through shutil:
# copymode() when it copies its .toc, and copystat() when shutil.move carries
# the cover art from /tmp into the album folder. The inherited ACL already sets
# the permissions, so a refused chmod loses nothing: ignore EPERM only.
import errno
import shutil

_copymode = shutil.copymode
_copystat = shutil.copystat


def _ignore_eperm(call, src, dst, follow_symlinks):
    try:
        call(src, dst, follow_symlinks=follow_symlinks)
    except PermissionError as e:
        if e.errno != errno.EPERM:
            raise


def copymode(src, dst, *, follow_symlinks=True):
    _ignore_eperm(_copymode, src, dst, follow_symlinks)


def copystat(src, dst, *, follow_symlinks=True):
    _ignore_eperm(_copystat, src, dst, follow_symlinks)


shutil.copymode = copymode
shutil.copystat = copystat
