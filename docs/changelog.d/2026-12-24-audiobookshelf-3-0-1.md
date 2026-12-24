- **Audiobookshelf no longer crash-loops: `stacks/media` moves from 3.0.0 to
  3.0.1.** 3.0.0's new web client rewrites its own files under
  `/app/client-react/.next` every time a new container starts, and this
  service runs with a read-only root, so it exited on
  `ENOENT … mkdir '/app/client-react/.next/abs-base-path-snapshot'`. Upstream
  reports it as
  [advplyr/audiobookshelf#5876](https://github.com/advplyr/audiobookshelf/issues/5876),
  and 3.0.1 ships those files already prepared. The hardening is unchanged.
  Both images were booted as `65534` with this stack's settings: 3.0.0 exits
  with the same error, and 3.0.1 starts, scans a book, keeps its progress and
  transcodes. No boot check in CI covers `stacks/media`, so the bump to 3.0.0
  passed.
