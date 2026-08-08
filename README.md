# env-secret-guard

A pre-commit guard that blocks staged values which look like secrets.

Patterns live in `lib/patterns.toml`; the hook only scans the lines a commit
would add.
