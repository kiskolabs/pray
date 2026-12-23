# RFC 0123: Git upstreams for path forks

- Type: Standards Track
- Status: Experimental
- Created: 2026-12-16
- Author: Andrei Makarov
- Requires: RFC 0114
- Relates: RFC 0020, RFC 0050, RFC 0060

## Summary

A path-owned package can declare a directory in a Git repository as its upstream. Pray records the imported commit and tree hash, then uses that snapshot as the base for subsequent fork updates.

## Motivation

Maintainers fork skills and other input from Git repositories that have no prayspec. A manual copy leaves Pray without the previous upstream bytes needed to retain local edits during an update.

## Guide-level explanation

```ruby
spec.upstream git: "https://pray-git.f1a7c92e/shared/skills.git",
  branch: "main", path: "skills/review", into: "skills/review"
```

Use `tag:` to follow a named tag or `commit:` to use an immutable revision. `rev:` is an alternative spelling for `commit:`. On the first install, Pray imports the directory and records its base in `Prayfile.lock`. Run `pray update` to bring in a later upstream tree while retaining independent edits. Run `pray outdated --remote` to inspect whether the mapped tree differs from its locked base.

To adopt a copy that already has local edits, such as a vendored skill with installer frontmatter, pin `commit:` to the revision the copy came from and run `pray install --adopt`. Pray keeps every differing file as a local edit and every missing file as a local deletion, removes the missing files from `spec.files`, and records the pinned revision as the base. `pray update` then line-merges the edits into later upstream trees. Switch to `branch:` or `tag:` after the import. Without `--adopt`, the first import refuses differing files, because Pray cannot tell a local edit from older upstream text. The flag states that the pin is the copy's source. A pin older than the copy's source conflicts at a later update. A pin newer than the source keeps the older text as a local edit, and every later update preserves it without an error.

If the locked base is missing, run `pray upstream recover PACKAGE` to fetch the exact commit from the declared repository. If the origin no longer has it, run `pray upstream recover PACKAGE --from PATH` with a local Git repository or bundle that contains the commit and mapped files. Retry the original command after recovery. If every copy is lost, import the current upstream into a new fork and reapply the saved local changes by hand.

## Reference-level explanation

### Declaration and mapping

`spec.upstream` accepts either the package form from RFC 0114 or the Git form. The Git form MUST accept `git:`, `path:`, `into:`, and exactly one of `branch:`, `tag:`, `commit:`, and `rev:`. A commit pin MUST be a full Git object ID. Branch and tag pins MUST resolve in `refs/heads/` and `refs/tags/`, respectively. A tag MUST peel to a commit. The repository MUST use a transport accepted for Git sources under RFC 0020. Prayfile catalog source declarations and Git upstream declarations have separate identities.

The Git upstream URL becomes public provenance when the fork is published. A network URL MUST omit credentials, query, and fragment. SSH URLs MAY include a login name. Use Git's credential configuration or SSH keys for authentication.

`path:` and `into:` MUST be relative directory paths. The implementation MUST validate every imported path and reject traversal, symlinks, submodules, and mapped prayspec files. The first import MUST preserve unrelated local paths and reject preexisting mapped files whose contents differ from the imported bytes. That rejection SHOULD name `pray install --adopt`.

`pray install --adopt` changes only a first import that finds preexisting mapped files. For such an import, the implementation MUST require a `commit:` or `rev:` pin and fail without writing when the pin is `branch:` or `tag:`. It MUST use the pinned tree as the merge base for the local mapped files under RFC 0114: a mapped file that differs from the pinned bytes is a local edit and keeps its local bytes, and a mapped file that is absent locally is a local deletion and stays absent. The file list MUST then omit the deleted mapped files. A first import without preexisting mapped files and an install with a locked base MUST behave as without the flag. The local prayspec defines package identity and exports. After a successful import or merge, the file list MUST include the resulting mapped files.

### Lock and updates

`package.git_upstream` MUST record `url`, `path`, `into`, `commit`, and `tree_hash`. It is mutually exclusive with `package.upstream`. `tree_hash` uses the prayspec tree hash over relative paths and file bytes inside the imported subtree. Git commit identity and the imported tree hash MUST both be checked when reading a locked base. Regular and executable Git blobs are imported as file bytes. File mode is outside the subtree hash, and Git mode changes alone MUST NOT advance the lock. A changed repository or mapping requires an explicit new first import.

Install with an existing lock MUST use the locked commit. Locked and frozen installs MUST preserve the fork and lock. An update MUST resolve the declared pin, compare the selected tree against the locked tree, and apply RFC 0114 using the locked snapshot as base. An identical subtree MUST retain the locked commit. If the base cannot be verified or the merge conflicts, the operation MUST fail without writing the fork or lock. A branch or tag update MUST demonstrate that its selected commit descends from the locked commit before advancing the base.

`outdated --remote` MUST resolve the selected commit and consider changes under the mapped path. Changes outside it MUST produce no update. A subtree restored to its locked bytes MUST produce no update. A commit pin advances only when the declaration changes.

### Consumer and cache behavior

Only a path-owned declaration can initiate a Git upstream fetch. Consumers of the packaged fork MUST use its packaged bytes without contacting the upstream repository. The packaged prayspec MUST preserve the Git upstream declaration, including the repository URL, pin, path, and destination. Catalog metadata MUST omit the declaration and lock fields. The `package.git_upstream` lock table is path-maintainer state. A packaged consumer MUST NOT create that table or fetch the upstream solely because the archived prayspec declares it.

Git checkout and object storage MUST use the Git source cache from RFC 0020. The trust policy from RFC 0050 for the declared URL MUST allow the operation before fetch. Apply commit signature and signer rules to the required commits, including when cache or a local recovery source supplies the objects.

Before committing a new lock, the cache MUST retain the exact commit and all tree and blob objects needed for offline reconstruction of its mapped subtree. Install, update and recovery MUST verify those objects without a lazy fetch before exposing the new lock or reporting recovery success. Retain the commit in the shared origin cache under an immutable ref such as `refs/pray/fork-bases/<commit>`. Serialize object admission and ref publication per origin. A retry of the same admission MUST be idempotent.

Retained bases have no expiry and MUST survive normal fetch, Git garbage collection, and Pray cleanup. Retain older bases because other worktrees and historical lockfiles may still use them. Cache-wide removal is an explicit operator action. Objects are deduplicated by Git within the origin cache. Apply the package file count and byte limits to the mapped subtree. Shallow fetches MAY be used when they still allow verification of ancestry and offline reconstruction of the retained subtree. If retention cannot complete, fail before committing the project lock. An interruption after ref publication may leave an extra retained ref, which follows the ordinary retention rule.

### Recovering a locked base

`pray upstream recover PACKAGE [--from PATH]` MUST require a path-owned Git fork with a matching `package.git_upstream` record. It restores only the retained cache state for that record. It MUST verify the exact locked commit ID, declared URL and mapping, current trust policy for that URL, and mapped subtree hash. With no `--from`, the declared origin supplies missing objects. `--from` accepts a local Git repository or bundle and MUST avoid network access, including lazy Git fetches. The alternate path MUST NOT be recorded in the lock or registered as a remote.

Install and update MAY fetch missing base objects from the declared origin when online. They MUST stop if the exact base remains unavailable or unverifiable, and name the fork, locked commit, and recovery command. Recovery MUST leave the fork, prayspec, lockfile, and rendered destinations byte-for-byte unchanged on success and failure. If no source can provide the exact verified base, it MUST fail. The maintainer can preserve the old fork and initialize another package from the new upstream, then reapply reviewed edits.

## Registrar

- prayspec Git form of `spec.upstream`
- lockfile table `package.git_upstream`
- CLI command `pray upstream recover PACKAGE [--from PATH]`

## Drawbacks

Retained bases consume object storage until the operator explicitly clears the origin cache. Clearing that cache can prevent updates if the upstream rewrote its history and the maintainer has no independent copy of the old objects.

## Rationale and alternatives

The prayspec defines the fork mapping. The lock binds the selected commit to the imported bytes. A Prayfile Git catalog resolves prayspec packages, whereas this mapping reads the selected directory directly.

Adoption needs an explicit flag rather than following from any `commit:` pin. Bytes alone cannot show that the pin is the copy's source, and a pin newer than the source fails silently. An agent evaluation showed the manual alternative is also unsafe. That alternative is to import the pin into an empty directory, restore the copy, prune `spec.files`, and install again. Its midpoint passes `pray verify` with the edits gone, and an agent that stopped there lost them. An implementation could instead search the upstream history for the commit whose mapped tree is closest to the copy. That costs a history walk per import, and it can still pick the wrong commit when the copy changed many lines.

## Prior art

Git records commits and trees independently. RFC 0114 uses a locked base to apply local and upstream changes to a package fork.

## Unresolved questions

None.
