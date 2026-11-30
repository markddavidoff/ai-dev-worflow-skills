# Surface Triage Checklist

The heuristics `scripts/triage.sh` applies to each PRESENT public-surface
file. Checks are deliberately simple — greps and line counts, not a prose-
quality judgment — so they stay stack-agnostic and predictable. A clean run
(every checked file passes every heuristic below) prints nothing and exits
0; each failed check prints one `TRIAGE<TAB>name<TAB>gap` line and the
script exits non-zero.

## README

- **Substance** — fewer than 5 non-blank lines reads as a stub, not a real
  README, even though `inventory.sh` correctly reports it PRESENT. Gap:
  "too thin".
- **Quickstart heading** — must have a markdown heading (any level,
  `#`–`######`) matching `Quickstart` or `Getting Started`
  (case-insensitive, with or without a space in "Quickstart"). A README
  that never tells a stranger how to run the project has failed its one
  job. Gap: "missing a Quickstart/Getting Started heading".

## CONTRIBUTING

- **Substance** — fewer than 5 non-blank lines reads as a stub. Gap: "too
  thin".

## SECURITY

- **Substance** — fewer than 5 non-blank lines reads as a stub. Gap: "too
  thin".
- **Disclosure contact** — must contain an email address, a `mailto:`
  link, or wording that names a reporting channel (e.g. "report a
  vulnerability", "security advisory"). Without one, someone who finds a
  real vulnerability has nowhere to send it. Gap: "missing a disclosure
  contact".

## Not yet checked

`LICENSE`, `NOTICE`, `CODE_OF_CONDUCT`, and `ONBOARDING` are detected by
`inventory.sh` but have no triage heuristics here. Their legitimate
content varies too much for a generic line-count or keyword check — a
short NOTICE or a boilerplate LICENSE is often correct, not thin. Add a
heuristic here (and to `triage.sh`) before relying on triage to catch gaps
in those files.
