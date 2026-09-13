# env-secret-guard

A pre-commit guard that blocks staged values which look like secrets. It reads
detection patterns from `lib/patterns.toml` and scans only the lines a commit
would add, so unrelated history never slows a commit down.

Install it into the current repository and commit as usual:

    ./install.sh && git commit -m "add shell profile"

Rules with severity `block` stop the commit; rules with severity `warn` are
printed but never block. Append `guard:allow` to a line to exempt fixtures.

Exit codes: 0 clean, 1 findings, 3 not a git work tree, 4 unreadable rules.

Run the test suite with `bash tests/run_tests.sh`.
