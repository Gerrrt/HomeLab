- **Every credential is in one inventory.**
  [`controls/credentials.yaml`](../../controls/credentials.yaml) lists 46
  credentials: where each is kept, what it grants and its policy (rotate on
  exposure, expires, bootstrap-only, or never with the reason). Keys that
  grant nothing are listed with the reason.
  `scripts/check_credentials.py` fails CI when a key in a
  `secrets/*.example.yaml` or a committed `*.sops.yaml`, or an Actions secret
  a workflow reads, has no row,
  and warns when the quarterly access review is overdue
  ([ADR-0172](../adr/0172-keep-an-inventory-of-every-credential.md),
  [`review-the-credentials.md`](../runbooks/review-the-credentials.md)). The
  first review is dated today. New control ACC-01.
  ([#2051](https://github.com/Gerrrt/HomeLab/issues/2051))
