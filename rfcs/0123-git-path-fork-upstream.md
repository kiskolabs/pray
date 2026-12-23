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

If you copied the directory before declaring its upstream, set `commit:` to the exact commit you copied. Run `pray install --adopt` once. Pray keeps local edits and treats missing mapped files as local deletions. Review the prayspec and lock before updating. A newer pin can hide upstream changes by treating them as local edits or deletions. If the original commit is unknown, import into a separate directory and reconcile the copies manually.

If the locked base is missing, run `pray upstream recover PACKAGE` to fetch the exact commit from the declared repository. If the origin no longer has it, run `pray upstream recover PACKAGE --from PATH` with a local Git repository or bundle that contains the commit and mapped files. Retry the original command after recovery. If every copy is lost, import the current upstream into a new fork and reapply the saved local changes by hand.

## Reference-level explanation

### Declaration and mapping

`spec.upstream` accepts either the package form from RFC 0114 or the Git form. The Git form MUST accept `git:`, `path:`, `into:`, and exactly one of `branch:`, `tag:`, `commit:`, and `rev:`. A commit pin MUST be a full Git object ID. Branch and tag pins MUST resolve in `refs/heads/` and `refs/tags/`, respectively. A tag MUST peel to a commit. The repository MUST use a transport accepted for Git sources under RFC 0020. Prayfile catalog source declarations and Git upstream declarations have separate identities.

The Git upstream URL becomes public provenance when the fork is published. A network URL MUST omit credentials, query, and fragment. SSH URLs MAY include a login name. Use Git's credential configuration or SSH keys for authentication.

`path:` and `into:` MUST be relative directory paths. The implementation MUST validate every imported path and reject traversal, symlinks, submodules, and mapped prayspec files. An ordinary first import MUST preserve unrelated local paths and reject preexisting mapped files whose contents differ from the imported bytes. The local prayspec defines package identity and exports. After a successful import or merge, the file list MUST include the resulting mapped files.

### Adopting existing copies

`pray install --adopt` asserts that each path-owned Git fork without a locked Git base was copied from its declared commit. It MUST require at least one such fork and a full `commit:` or equivalent `rev:` pin on every such fork. A branch or tag on any new fork MUST fail the whole install. The option MUST be rejected with `--locked` or `--frozen`. Offline use requires the exact verified objects.

Use the verified pinned subtree as both base and incoming tree in the RFC 0114 merge. The local side MUST preserve present mapped bytes, including independent edits. Missing mapped paths MUST stay absent and be removed from `spec.files`. Keep unrelated files and their existing inclusion status. The resulting package and exports MUST validate. Record the pinned commit and upstream tree hash separately from the local package hash. Existing locked Git forks follow normal install rules. A failed operation MUST leave the fork, prayspec, destinations and lock unchanged.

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
- CLI option `pray install --adopt`
- CLI command `pray upstream recover PACKAGE [--from PATH]`

## Drawbacks

Retained bases consume object storage until the operator explicitly clears the origin cache. Clearing that cache can prevent updates if the upstream rewrote its history and the maintainer has no independent copy of the old objects.

## Rationale and alternatives

The prayspec defines the fork mapping. The lock binds the selected commit to the imported bytes. A Prayfile Git catalog resolves prayspec packages, whereas this mapping reads the selected directory directly.

## Prior art

Git records commits and trees independently. RFC 0114 uses a locked base to apply local and upstream changes to a package fork.

## Unresolved questions

None.
