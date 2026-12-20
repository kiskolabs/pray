# pray CLI exit codes

The reference CLI (`pray`) uses stable numeric exit codes so scripts and CI can branch on failure class. Errors go to stderr; primary command output goes to stdout. Global `-q`/`--quiet` suppresses non-error status stdout; exit codes are unchanged.

| Code | Meaning |
|------|---------|
| 0 | Success |
| 1 | General error (I/O, missing or invalid manifest context) |
| 2 | Parse error or usage/CLI argument error |
| 3 | Resolution error |
| 4 | Integrity error |
| 5 | Render/check failed |
| 6 | Verify failed (also when `pray drift` finds drift) |
| 7 | Network/fetch error |
| 8 | Unsupported feature |

Project writes commit before the CLI prints the change report. If a reader
closes the pipe during an optional status report, a successful write still
returns 0. If the reader closes it during required output such as `manifest`
or `update --json`, the command returns 1. A report error after a commit
leaves the saved changes in place. Use `verify --strict` to check them.

An argument that cannot be decoded as Unicode returns 2. The diagnostic
identifies the argument by position and omits its contents.

Examples:

- Unknown command or bad flags → exit 2
- Missing `Prayfile` → exit 1
- Hash or signature mismatch → exit 4
- `pray verify --strict` with findings → exit 6
- Unreachable registry host → exit 7

Normative mapping: RFC 0040. Man page: `docs/man/pray.1` (EXIT STATUS). Concise `pray --help` does not list these codes; use this page or the man page.
