# Contributing

Thanks for improving the template. It carries workflows, structure, AI rules, skills and scripts only, so changes should be generic and must never include personal notes or personal details.

- **Keep it generic.** No names, emails, usernames, employers, remote URLs, country-specific content or real clips. Examples are neutral (`example-concept`, `topic-a`).
- **No notes.** `raw/` and `wiki/` stay empty apart from the starters (`raw/README.md`, `wiki/index.md`, `wiki/log.md`, `.gitkeep` files).
- **Run the check** before you open a pull request: `./scripts/check-vault.sh` and `./scripts/check-tools.sh`. CI runs the vault check on every push and pull request.
- **Scripts** are bash and python3 standard library only, run as `./scripts/<name>.sh`, and must refuse to be sourced.
- **Rules and skills** live in `.ai/`; `AGENTS.md` and `CLAUDE.md` stay short pointers. See [docs/customising.md](docs/customising.md).
- **Docs:** if behaviour changes, update the README and the matching file in `docs/`.

By contributing you agree your contribution is licensed under the MIT license in `LICENSE`.
