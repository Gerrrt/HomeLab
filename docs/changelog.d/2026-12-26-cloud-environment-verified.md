- **Cloud environment checked at rev 8: 10 PASS, 2 FAIL, 0 NOT RUN.** The
  scheduled run came from a fresh setup run provisioned
  `2026-12-26T21:23:44Z`. Row 0 passed: `setup-sha256` equals
  `cloud-setup.sh --setup-sum origin/main`. All 7 lint images were present at
  their pinned digests before any pull, there was no sops or age material, and
  59G was free. The rev is the one the runbook records; `get_environment` was
  not available to the session.
  - Row 5 failed on `ansible-lint` alone: `galaxy.ansible.com` answered 503,
    so the collections in `ansible/requirements.yml` could not be installed
    and nothing was linted. Every other linter passed. A retry minutes later
    got the same 503. The snapshot's `~/.ansible/collections` is empty too, so
    setup did not warm that cache. The proposed fix is to run the check again
    once Galaxy answers.
  - Row 7 failed on one skip: `ssh` was found, `check_docs.py` was clean and
    all 135 suites passed their fixtures, but `collect-cert-expiry.sh` skips
    its unwritable-directory case when it runs as root, as a cloud session
    does, and `--require-all` counts a skip as a failure. The case arrived
    with #2402 on 2026-12-22, after the last verification. A snapshot rebuild
    will not clear it. The proposed fix is to stage the case with a path root
    cannot write either, such as one beneath a regular file.
