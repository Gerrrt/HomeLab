- **Lint no longer waits on Ansible Galaxy.** galaxy.ansible.com answered 503
  for hours on 2026-12-27, and since ansible-lint fetches the pinned
  collections from it, every pull request's Lint was red, three of them
  touching no Ansible at all. `scripts/lint.sh` now installs the collections
  itself before ansible-lint runs: from Galaxy when it answers, otherwise from
  each collection's GitHub repository at the tag for its pinned version, with
  no dependencies fetched. Each must report the version
  `ansible/requirements.yml` pins, or Lint fails, and a run that fell back says
  so in its output.
