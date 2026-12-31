- **What filled `oracle`'s swap was a Neovim parser build.** Corrects the
  2026-12-30 entry on `oracle`'s no-swap drop-in, which said the cause was not
  found. It was not a container.
  - On 2026-12-08 and again on 2026-12-29 the `dotfiles-maint` job ended with
    nine tree-sitter parsers unfinished; it did not wait for their compilers. A
    login session peaked at 2.3 GB of memory and 3 GB of swap the first time,
    2.5 GB and 3.4 GB the second.
  - The parser is `gitcommit`. `tree-sitter build` compiles it with `-Wall`, and
    gcc then takes memory without limit. That was reproduced on `prometheus`; on
    `oracle` it is inferred from the job's log and the session's peaks, since
    nobody saw the compiler while it ran. Which warning does it was not found.
  - After one install by hand on `oracle` without `-Wall`, all nine parsers are
    in place and no compiler was left running.
  - The lasting fixes are in the dotfiles:
    [dotfiles-core 1372](https://github.com/dotgibson/dotfiles-core/pull/1372)
    for the maintenance job and
    [dotfiles-nvim 35](https://github.com/dotgibson/dotfiles-nvim/pull/35) for
    builds started from Neovim. Both are merged. Neither reaches `oracle` until
    the dotfiles are released and synced there.
