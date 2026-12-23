# Git path-fork conformance

The fixture describes a path-owned package called `sample/fork` and an origin with no prayspec in its mapped directory. The reference test constructs a disposable bare Git origin from `history.json`. It substitutes a local `file:` transport for the fixture's HTTPS URL and disables other protocols.

The initial commit contains `skills/review/SKILL.md` and `details.md`. A descendant changes only `README.md`. The next commit changes both mapped files. A separate root commit contains the replacement bytes. The tests move the branch and annotated tag separately, and test a full commit pin before and after the declaration changes.

The import fixture preserves `fork/local.md` and reports a collision if a mapped file already has different local bytes. The update fixture combines independent local and upstream edits. Its overlapping edit case requires failure in both dry-run and update, with unchanged lockfile, prayspec, fork files, and rendered output.

Additional cases reject symlinks, Git submodules, and upstream prayspec files. Trust cases accept a commit signed by a disposable fixture key and require rechecking cached commits with stricter policy. Recovery cases remove the cache and original origin, reject a bundle that lacks the locked commit, and restore the original base from a local repository or matching bundle.

Run `ruby usr/scripts/lock-matrix.rb adopt` after building all three CLIs. This checks first import with an edited copy, a missing declared file, a local-only file and a second fork. It verifies refusal, offline replay, a later merge and a delete/edit conflict. On macOS, `ruby usr/scripts/adopt-pressure.rb ruby` measures three cold local installations per load. Substitute `rust` after building the release executable or `npm` after building the Node CLI.

Run `cargo test -p pray-cli --test git_path_fork` for the Rust CLI conformance cases, including recovery from the original origin, retention through cleanup and garbage collection, first-install file export previews, and published fork consumption.
