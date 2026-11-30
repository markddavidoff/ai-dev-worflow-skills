# Choosing a LICENSE

`oss-surface-polish` does not generate a LICENSE file. The license is a
legal choice for the project owner, not something to default silently.

## Pick one

- **MIT** — permissive, minimal conditions. A reasonable default for most
  projects that want maximum reuse.
- **Apache-2.0** — permissive, with an explicit patent grant. A reasonable
  default for projects concerned about patent claims, or shipped under a
  corporate entity.
- **GPL-3.0** / **AGPL-3.0** — copyleft: derivative works must also be
  open-sourced under the same terms. Pick one of these to keep downstream
  changes open.
- **Unlicense** / **CC0** — public-domain-equivalent, no conditions at
  all.

When unsure, <https://choosealicense.com> walks through the trade-offs.

## Applying it

1. Fetch the full license text (GitHub's "Add file" → "LICENSE" flow, or
   the text from the license's own site) and save it as `LICENSE` at the
   repo root.
2. Fill in `<YEAR>` and `<COPYRIGHT HOLDER>` wherever the license text
   asks for them.
3. If the project bundles third-party components under their own
   licenses, list those in `NOTICE`, not in `LICENSE`.
