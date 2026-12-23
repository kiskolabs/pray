# Formal description validation at f885926

**Hold the coordinated release.** On an unchanged registry fixture, all three clients put the tree digest in the archive field of the lock and update preview. Both strict verification and frozen replay succeed. Two other shared errors affect prerelease selection and the identity of legacy manifests. The finite search checks reproduced the published bounds.

## Participants

Andrei Makarov

## Decisions

Review the 1.32.0 checkout against the [RFCs](../../rfcs/README.md), public guides, data types, generated cases and actual commands. Keep the product, expected data, budgets and prior records unchanged. The findings below are audit recommendations. Read each numbered requirement with the status in the RFC index. The hold recommendation rests on Stable contracts and existing delivery checks. Proposed and Experimental results inform those separate drafts. A counterexample defeats a universal statement on its domain. A successful finite check covers only the specified set.

## Effects

### Release and publication findings

Findings 1–5 concern implementation contracts. Finding 6 separates package limits from timing estimates. Command letters refer to the [execution record](#execution-record). Exit tuples use Rust, Ruby, TypeScript order. W is the executable witness at the end of this note.

1. **Archive identity is lost after successful verification. Unsupported.** [RFC 0020 §§33–35](../../rfcs/0020-resolve-and-lock.md#33-lockfile-churn-rules), [RFC 0060 §29.4](../../rfcs/0060-distribution.md#294-zero-trust-verification-and-engine-agnostic-annotations) and the README distinguish SHA-256 of each selected archive A from the normalized tree digest T. W independently hashed the bytes at the path in `fixtures/resolver/registry-distribution/distribution/v1/packages/sample/base.json`. A matches metadata and differs from T. All three locks have `artifact_hash = tree_hash = T`. Both plan pins repeat T without the tag. Fresh install, strict verify and frozen replay all exit 0. This concerns retained evidence. The cold download comparison in `registry_cache.rs::validate_and_unpack_registry_package` checks A.
   - The decision is in [resolve_one.rs](../../crates/pray-core/src/resolve_one.rs#L126), [resolve_package.rb](../../rubygems/pray-cli/lib/pray/resolve_package.rb#L54) and [resolve/project.ts](../../npmjs/pray-core/src/resolve/project.ts#L268). Follow `lockfile_build.rs`, `resolve_preview.rs::pin` and `resolve_upstream_lock.rs` for downstream uses. R's `conformance_resolve_distribution::assert_lock_slice` compares name, version, tree and exports. M compares client outputs. Neither compares this field to A. Carry the verified archive digest through resolution and cache reuse, distinguish inputs with no archive, and test cold, warm, upstream and older lock migration against the actual artifact.
2. **Fresh installs admit prereleases by default. Unsupported.** [RFC 0010 §16](../../rfcs/0010-core-formats.md#16-version-constraints) requires explicit opt-in. W creates a local catalog containing 1.0.0 and 2.0.0-beta.1 with the Rust publisher. With no pin, all three clients lock the beta. The exact beta pin works. The RFC's `~> 2.0.beta` with `prerelease: true` exits (3,3,3) on the path package. The three constraint readers accept the wildcard ahead of prerelease filtering and their pessimistic conversions require numeric components. See `registry_select.rs`, `registry_selection.rb`, `registry/selection.ts` and each core's `constraint` module. Test explicit opt-in and default exclusion separately, including latest and previous pins. The ordinary-release generators in P and M exclude this case.
3. **Canonicalization drops meaningful order. Unsupported for legacy targets.** [RFC 0020 §34](../../rfcs/0020-resolve-and-lock.md#34-manifest-hash) requires preserving semantic order. On W's unbound legacy target, reversing a,b changes the rendered bodies to b,a with equal manifest hashes. Before reinstall, strict verify exits (0,0,0), drift (6,6,6), frozen (5,5,3). With scoped compose the hash changes and strict verify exits (6,6,6). [Manifest::into_canonicalized](../../crates/pray-core/src/manifest.rs#L193), `manifest.rb:100` and `manifest/types.ts:182` sort packages. `render_compose.rs::render_legacy_compose` consumes project order. Scoped entries keep their sequence. Preserve the effective order in the canonical model. Include both permutations in the hash and lock migration tests. Trivia invariance does not imply sensitivity to every semantic edit.
4. **Invalid registry times are accepted. Contested across ports.** [RFC 0060 §30](../../rfcs/0060-distribution.md#30-registry-metadata-fields) and Proposed [0061](../../rfcs/0061-publish-version-preservation.md) require whole UTC seconds 0…253402300799. Earlier ISO strings may be migrated by dropping fractional seconds. W accepts both endpoints and 2000-02-29 UTC everywhere. Maximum plus one and 1.5 exit (2,3,3). Invalid 2100-02-29 and 2020-02-30 exit (2,0,0). The raw JSON number `1.00000000000000001` exits (2,3,0). Rust checks calendar validity and uses checked integer conversion. Ruby `registry.rb:161` and TypeScript `registry/index.ts:247` delegate calendar normalization to Time and Date. The JavaScript number has already rounded to 1 before the safe-integer predicate. Check invalid dates and the numeric token before lossy conversion. Test raw JSON in addition to constructed values. No tolerance is specified.
5. **Strict verify does not establish a unique provenance record. Partially supported.** [RFC 0030 §§41,52](../../rfcs/0030-render-markers-ownership.md#41-pray-markers) specifies 8–16 lowercase ASCII letters or digits. [Lock schema](../../schema/lockfile.schema.json#L229) accepts eight lowercase hex digits. This is the writer subset. The implementation notes in 0030 explicitly acknowledge the missing reader length check. W's paired `x` and 17-letter IDs pass all strict readers when the corresponding lock ID changes too. The RFC example `p7f3k9m2` passes the readers but fails the schema pattern. Duplicating the span record with another owner, or changing only the path package's recorded artifact digest, passes strict verify and fails frozen replay (6,6,3). These are separate mutations. `lockfile.rs::parse_lockfile` checks line bounds. `verify/locked_dest.rs` checks uniqueness on disk. `verify/mod.rs` iterates lock rows, and `verify/integrity.rs` compares package version and tree. See also `verify.rb` and `verify/project.ts`. Uniqueness of a disk pair does not imply uniqueness of its lock owner. Align the grammar and check the (target,id) key independently. Draft 0126's attribution rule applies to the offline report. It does not by itself require a particular verify exit code.
6. **Delivery checks failed. Unsupported within the current budgets.** D reproduced both size overruns in the [release record](../changelogs/20261222214612_prepare-1-32-0-release.md). The gem is 148,480 bytes against 147,456 and npm lists 402 entries against 400. The size command stops at the gem. A separate npm dry run gave 155,896 packed and 473,991 unpacked bytes, within 163,840 and 700,000. The Rust executable is 9,157,696 bytes against 9,500,000. The five-sample performance gate reported 14 overruns on this run. The earlier 11 are a separate measurement.

### Material qualifications

These findings concern implementation contracts.

- **Enabling a distribution protocol changes first publication time. Unsupported under Proposed RFC 0061.** W publishes to a local root, assigns a valid historical second (123) and verifies ordinary republish keeps it. Enabling torrent distribution requires adding a missing descriptor. All three publishers create it and replace the timestamp, despite unchanged sources, a verified prior archive and identical tree. Rust even emits the same archive digest. The proposal permits rebuilding for a missing descriptor and separately requires preserving time for unchanged content. Separate those two conditions.

- **A six-place summary depends on accumulation order. Unsupported as a consistently rounded mean.** In experimental 0128, reversing a single document permutes its complete windows. W tests window size 3 on seven alternating words starting with a, followed by 123 copies of b. Seven windows have two types and 121 have one. Both orders give (7·2+121)/(128·3) = 45/128 = 0.3515625 exactly. All clients print 0.351563 forward and 0.351562 backward. The RFC leaves summary half ties unspecified. No consistent tie convention based on the exact value produces both. Sum integer distinct counts by window length before division and define the final rounding rule. This is separate from the frequency export's explicit ties-up rule.

- **Partial version comparators are contested.** For a local path package W gives (3,0,3) for 1.2.1 against `> 1.2`, and (0,3,0) against `<= 1.2`. Ruby compares to 1.2.0. On ordinary triples Rust and npm treat the former as at least 1.3.0 and the latter as below 1.3.0. RFC 0010 lists the operators without resolving the distinction. Also, 9007199254740991.2.0 against `~> 9007199254740991.1` gives (0,0,3). The npm conversion constructs an upper component beyond the safe integer range. Declare the cross-client domain and compare fixed prefixes at its upper edge.
- **Analysis refusal classes are contested.** Experimental [0128](../../rfcs/0128-text-analysis.md#reference-level-explanation) assigns exit 5 to exceeded budgets and 2 to invalid configuration. W accepts 32 cases and all clients reject 33 distinct cases with 2. `analysis/options.rs`, `analysis/settings.rb` and `analysis/options.ts` classify this limit as configuration. Specify which rule takes precedence. Exactly 250,000 words succeed. One more exits 5 with empty stdout everywhere.
- **Provenance terminology is inconsistent.** [0031 §80](../../rfcs/0031-ownership-and-generated-output.md#three-zones) says human-owned local files are not hashed in the lock. `resolve_local.rs` hashes normalized local content and `render_span.rs` writes that checksum for an emitted local span. The source remains human-owned. Distinguish source-file ownership from the recorded checksum of an embed. For a package, `source_checksum` is the package tree digest, even for one export.
- **Optional verification data remains unsupported in the reference lock model.** RFC 0020 §§31.1 and 32.2 describe optional verification records, provenance and render digests. The Rust `Lockfile` and `LockedTarget` have no such fields. Existing verify tests do not certify replay of arbitrary recorded attestations. No claim that every optional extension must be emitted.

### Claim register

Locations below use RFC number and section, or the named guide or code comment. File stems resolve under `crates/pray-core/src` unless qualified. CLI means `crates/pray-cli/src`. Tests use the corresponding crate's `tests` or in-module tests. B and N cover the Ruby and TypeScript counterparts under `rubygems/pray-cli/lib/pray` and `npmjs/pray-core/src`. M scripts live under `usr/scripts`. Arithmetic is exact integer, byte or set comparison unless otherwise noted. Counts use Rust usize on this 64-bit run, Ruby Integer and JS Number within safe range. No implied wraparound or tolerance. Each row states its domain, evidence and limit.

#### Selection and enumeration

| Kind and statement | Authority and executed evidence | Outcome and limit |
|---|---|---|
| Theorem, [selection model](../selection-model.md#what-counts-as-a-valid-selection). For finite roots R and required edges E, S = R ∪ E⁺(R) is the least required-closed set containing R. | Every reached vertex belongs by induction on path length. Extending a path proves closure. E⁺ must mean paths of positive length consisting entirely of required edges. The guide’s phrase “at least one required edge” is ambiguous for mixed paths. `selection-model.rb` computes reachability independently of `resolve_queue.rs`. | Supported. A mixed optional and required path is insufficient. Example A optionally refers to B which requires C. R={A} implies S={A}. |
| Implementation contract, 0020 §35, 0119 and 0120. Every selected name exists, roots satisfy pins, no selected required cycle, all required and optional edges with both endpoints selected satisfy constraints. Related references are advisory, trimmed, sorted and deduplicated. | `resolve_project → resolve_queue → resolve_deps`, `package_relation`, `dependency_graph`. R dependency_cycle, optional_dependency, parser. M `selection-check.rb`, `fixtures/resolver/selection/graphs.json` plus generated cases. 9+2+12+42=65 per CLI, 22 successes and 43 refusals each. Exit 3 leaves neither lock nor output. | Supported on this one-release catalog. M compares every selected name and version and the root owners in order. Its body comparison joins and strips lines. The lock dependency list also includes optional names, so membership there cannot imply selection. |
| Implementation contract, positive-length cycle iff some diagonal entry in transitive closure. | P `three_package_cycles_match_positive_length_reachability` compares DFS against Boolean closure for 2⁹=512 directed graphs on three labels including loops. Returned path must close, have ≥2 vertices and follow real edges. | Supported on the entire finite domain. Unknown edges are ignored by DFS. Missing packages are a separate resolver error. No shortest or unique cycle claim. |
| Implementation contract, 0010 §16. For ordinary nonnegative integer triples v, `~> M.m` ⇔ v≥(M,m,0) and major=M. `~> M.m.p` ⇔ v≥(M,m,p) and prefix=(M,m). Comma means intersection. Bare triples are exact. | `resolve_one → package_spec_version → constraint`. Rust semver u64, Ruby Gem::Version and Gem::Requirement, npm semver. P generates components 0…19, major increments 0…2 and checks two u64 maxima. B `spec/property_constraint_checks.rb` uses 0…12 and caret upper pivot at first positive or last supplied component. M includes zero-major caret examples. | Partially supported. Fixed prefix replaces the strict next-major or next-minor upper bound on this domain, even where that successor is unrepresentable. P's intersection is nested wide and narrow ranges. W covers excluded cases. |
| Theorem, [multiple releases](../selection-model.md#multiple-registry-releases). For acyclic finite catalogs, absence or one release per name, S(f)=R∪targets(E(f)) ⇔ exact reachability on required edges. | Forward direction follows selected predecessors back to a root because the finite graph has no cycles. Reverse follows closure and the last edge of each nonempty path. `registry-model.rb::solutions` enumerates 4,608 RELEASES and 7,776 SEARCH assignments per call, including absence. | Supported with acyclicity. An isolated selected self-loop also satisfies the equality and defeats the converse without that hypothesis. |
| Theorem, same guide. Widening one constraint at fixed catalog and roots preserves each old witness. Disjoint independent components have product solution sets. | Reuse f with unchanged outgoing edges. Restriction and disjoint union are inverse maps for independent names. M `registry-check.rb` H, D, C and `registry-branches.rb` double graph. | Supported. Inclusion need not be equality. Neither claim fixes the selected witness or guarantees a complete search. |
| Implementation contract, registry fixtures. Prefer compatible previous C, then lexicographic release tuples A,H,C in RELEASES. Reject withdrawn fresh choices. SEARCH positives have exactly one solution, negatives zero. | M `registry-model.rb::expected`, `registry-check.rb:97` checks cardinality **before** choosing, 22 positive and 3 negative scenarios per tool. Real local archives, cold install then frozen offline replay. Prior C lock and destination preserved on refusal. Branch cases include a two-solution preference. | Supported for registered scenarios. `fetch(0)` in fixture publication merely chooses a build input. No global optimum follows. |
| Implementation contract, [registry search](../registry-search.md#a-finite-oracle). Two releases per parent each pin one of four C,D bit pairs. F comprises assignments with all pairs equal, also D=0 if pinned. Reject iff F empty, otherwise return a member with matching children and root order. | `resolve_catalogs.rs::check_catalogs` enumerates all 2ⁿ parent assignments, compares `ResolveQueue::resolve_all` with the independent bit predicate and caps lookups. P and F reproduced the table below. | Supported for these domains. Failure checks nonempty errors, not the reason. Counts and maxima are printed. Assertions bound calls and require zero misses. They do not freeze exact maxima or feasible totals. |

| Parents and varying inputs | Cases | Feasible | Missed | Maximum calls |
|---|---:|---:|---:|---:|
| 2, both D policies, two orders, four preference masks | 4⁴ × 2 × 2 × 4 = 4,096 | 2,128 | 0 | 35 |
| 3, free D, fixed order, eight masks | 4⁶ × 8 = 32,768 | 10,592 | 0 | 85 |
| 4, each offers 00, fixed order and no preference | 7⁴ = 2,401 | 2,401 | 0 | 97 |
| 4, free D, fixed order, sixteen masks | 4⁸ × 16 = 1,048,576 | 152,128 | 0 | 112 |

**Independent count (theorem).** For q admissible pairs (2 pinned, 4 free), each parent offers a specified pair in 16−3²=7 ordered catalogs, two specified distinct pairs in 2 catalogs and three in none. Inclusion-exclusion gives q·7ⁿ−C(q,2)·2ⁿ feasible catalogs. Multiply by 2ⁿ preference masks and the number of tested orders. For n=2 this gives (94+172)·8. The restricted n=4 row fixes the common pair as available and permits others. F split masks into consecutive groups of four. Each returned 38,032 feasible of 262,144, maxima 104,108,107,112. These runs attain the ceilings. Each bit supplies either no prior or the older release. D is an explicit root in both two-parent orders, even when free. A preference mask need not be a realizable prior lock.

| Kind and statement | Authority and executed evidence | Outcome and limit |
|---|---|---|
| Implementation contract, registry search guide. Retry only empty version sets. At a fixed target, parent and current release allow one unnamed and at most two differently named peer attempts. | `resolve_queue → resolve_parent → resolve_alternative` scans strict lower or higher intervals, fixed pins survive. M `registry-branches.rb` exercises six orders per triple, undo, prior lock and withdrawn middle release. Ruby `choice_search_bench.rb` checks 3,000 seed-48 draws with omissions, maximum 88 calls. 125 interruptions at successive lookups on draws 256,270,882,1519 failed then reproduced the clean result and call count. | Partially supported. Finite shrinking intervals and bounded undo constrain retries. Draws may repeat and have a feasible assignment by construction. Repeated peer contexts can be indistinguishable. Completeness and minimum churn remain unresolved. |
| Model consequence, same guide. For two options per parent, simultaneous direct exact pins agree iff every conflicting pair x,y satisfies ¬x∨¬y. | A violated clause selects both unequal pins and any disagreement yields such a clause. `resolve_choices::Observed::combine` takes the first eligible observed pair or duplicates the current option. Opposite index is XOR 1. At most two trials per parent, n consistent choices expanded and m pin entries scanned per trial since each child triggers once. P,F check final results. | Supported for the projection. One attempt followed by full validation. For a solution using these options the clauses are necessary. Ranges, optional edges and indirect constraints can still invalidate a satisfying assignment. No direct counter of every internal scan. |
| Implementation contract, selection and registry guides. Counts include empty lookups. | P `resolve_unit.rs`, `resolve_branches.rs`, n∈{1,10,100}. Missing shared release n+1, late root at most roots+1, coordinated lowering 2n+2, interrupted n+2, permanent pinned conflict n+3, variable conflict ≤8n+21 (821 at 100). Independent groups ≤14g at g=1,2,10,20. G Ruby third-choice parents with and without prior pin 3n+2 = 5,32,302. Groups 1,10,20 took 14,140,280. | Supported on stated workloads. Each coordinated parent is loaded twice and the child twice. No asymptotic or transfer bound follows. |
| Implementation contract, 0020 and 0060. Warm replay, cache loss, withdrawal and transfer limits depend on source and mode. | M `registry-downloads.rb`, `registry-check.rb`, lock matrix. Five-package cold success uses 5…9 distinct archive paths without repeats, frozen online uses zero. Conflict uses ≤3, exit 3, no lock. Ordinary frozen warns on withdrawal, strict refuses. Local metadata and archives rebuild under locked mode. `registry_http_cache` is process-local. | Supported on loopback. A fresh offline HTTP process can lack metadata despite persisted archives. G Git unused input grew 256 KiB→1 MiB, cached bytes 706→706, delta 0 below 524,288. No wire-byte measurement. |
| Implementation contract, named updates, 0020 and 0125. Starting with requested names U, repeatedly add required children whose lock is absent or incompatible. | `resolve_project` and update selection, M `update-scope.rb` compares full retained records outside U across two Git sources. Optional edges alone never expand U. Each strict growth adds a name, hence at most the finite name count for fixed edges. | Supported on fixtures including missing and replaced pins, stale approval and empty-cache replay. With changing selections the fixed-edge argument alone gives no convergence proof. |

#### Inputs, identity and output

| Implementation contract and domain | Authority and executed evidence | Outcome and limit |
|---|---|---|
| 0010, 0011, 0102, 0108 and 0115–18. Project paths must stay relative. Singleton declarations and selected exports must resolve unambiguously. | `paths::ProjectRelativePath` privately holds a validated path. Normal and current components allowed, empty, absolute and parent rejected. Destinations also restrict tilde. `prayspec`, `resolve_exports` require a validated explicit export or unique role match, with a single-file fallback where allowed. R parser, path, conformance and export tests, B,N,M negative fixtures. | Partially supported. Lexical validation excludes those components. A type cannot establish filesystem containment across a symlink change. Raw strings and host-specific prefixes need separate checks. |
| 0127 inputs. Enforce required values, declared defaults, type and enum membership, signed 32-bit integers, string scalar lengths and bounded expansion. | Input validators and rendering use checked length accumulation up to 8 MiB per joined value. Export beats prayer, then project, then publisher default. R `input_properties` exercises those four winners with 48 cases at seed 127. `input_pattern.rs` whole-string DP for restricted ASCII patterns of 1…256 bytes uses u128 sets. For next atom j, new[j+1] = (skippable and new[j]) or (match and (old[j] or (repeatable and old[j+1]))). B,N and analysis case fixtures. | Supported for tested binds, overrides, omissions, empty strings, repeats and refusals. Empty-prefix initialization propagates skippable atoms. No equivalence to a general regex engine. |
| 0020 §§31–35. Canonicalization removes trivia and normalizes unordered records. Locked replay must respect semantic inputs. | P generated whitespace, comments and quoted hash. `Lockfile::equivalent_to` compares canonical records after sorting and ignoring differences between nonempty producer names. Empty names fail. A package cannot carry both package and Git upstream records. R schema and fixture checks, M interop. | Partially supported. Parsed equality, byte equality and matching approved plan IDs are distinct. W defeats the legacy semantic claim. |
| 0011 §27, 0050 and 0060. Hash regular files in UTF-8 byte order with unique normalized paths. Distinguish archive bytes from unpacked tree. | `package_spec_hash` orders by BTreeMap. Hash concatenated `file\0regular\0` + path + `\0sha256:` + lowercase file digest + LF. R package-tree tests and independent Ruby Digest reconstruction of `testdata/shared/package-tree/byte-order.json` agreed. `package_archive::visit_files` rejects duplicate paths, links and sparse files, caps regular files at 10,000, each at 32 MiB and totals at 64 MiB with saturating byte accounting. | Partially supported. R archive negatives include trailing frames. The byte-order vector distinguishes sorting policies. W shows loss of the archive value downstream. No injectivity claim. |
| 0030, 0031, 0106 and 0126. Unique recognized marker pair, positive inclusive line range, body checksum and owner per span. | `verify/position` detects either endpoint differing when the checksum matches. It reports a uniform shift iff all drifted openings have the same signed delta. `render_span`, `verify/locked_dest`, R verify and M markers, damaged and owner cases. Host adapters have a separate contract without those positions. | Partially supported. That summary need not describe the closing deltas. It takes separate checks to establish order, contents and ownership. W exposes grammar and duplicate-record gaps. Signed offsets assume addressable line counts. |
| 0030 §§41,52. Marker pairs form a flat sequence. Checksum uses normalized line endings, discarding trailing LF. | `hashing`, `render_span` generate eight hex digits from the seed. `verify/locked_dest::marker_positions` has idle and open(id) states. A fresh ID opens, only the matching ID closes and a duplicate, nesting or unfinished pair fails. Ignore directives do not contribute body lines. R,B,M marker checks. | Supported on exercised inputs. Different trailing newline counts can have the same semantic checksum. `valid_render` separately requires the exact sequence of doubled IDs and distinct span IDs. |
| Draft 0126. At most one attribution per selector and destination snapshot. | `usr/reports/locked-span.rb` checks distinct IDs, unique package and source when applicable. Locked line matches exactly one inclusive interval. Current line must lie within the file. M `span-model.rb::inspect_span` and R locked destination cases. | Partially supported. Clean unmarked current text is local. Ambiguity yields unknown. An edited but unique match may be attributed with findings. This reader explicitly omits source verification. |
| 0030, 0121 and selection guide. Reorder surviving blocks, preserve local bytes, adopt identical content only where allowed and replay idempotently. | R `render.rs` old nonempty permutations from a,b,c against every new permutation containing the old set, 3·(1+4+6)+6·(2+6)+6·6=117 pairs. M `span-model.rb` 3²·2=18 cases (8 compatible, 10 conflicts), local separators, CRLF, unknown, retired and reintroduced spans. G adjacent 10,100,1000 exact outputs. | Supported on these inputs. Some model IDs are shorter than the public grammar. Neither order nor aggregate checksum establishes one owner. |
| 0033, 0115 and 0122. For each provisioned destination, create if missing, retain equal bytes, replace recognized prior bytes, otherwise refuse. Prune only a matching managed leaf. | Provision planning and checked reads (32 MiB per file), R provision tests and M adoption, link, redirected and nested cases. M `update-outputs.rb` compares the actual set {p ∣ before(p) ≠ after(p)} with previews, treating absence separately from empty bytes. | Supported on these transitions including retaining edited dropped leaves. No coverage of every concurrent edit interleaving. |
| Offline destination report. Equality gives unchanged, absent before gives create, absent after gives delete, otherwise update. | `usr/reports/destination-plan.rb` uses Ruby reconciliation and compares retained edits to prior content hashes. M `review-checks.rb` compares expected SHA-256 with files from the Rust install, checks two creations, refusal and no preview writes. | Supported for registered transitions. The digest check covers exact output bytes. The two paths share fixture setup. |
| 0071 and transaction module. Restore interrupted writes in reverse order, k ↦ n−1−k. Absence is distinct from an empty file. On a repeated path, H(next before) must equal preceding after_hash where H(absence)=null. Before commit undo restores the initial state, a complete commit keeps the result. A partial trailing record cannot commit. | CLI install and transaction owner, journal, recovery paths. Discard displaced bytes only on equality with the expected prior bytes. Publish by exclusive link. Cancel a refused forward write only with its undo index. Failed undo stays pending. Limits 96 MiB journal, 64 MiB snapshots, 10,000 writes, 4,096-byte owner, bounded stale-owner recursion (16), PID checked before signed conversion. R recovery and M `check-write-recovery.rb`, interop pending journal and live edit refusals. | Partially supported. Five pending-state checks refuse with 5 and preserve project state. Reverse index is valid only for 0≤k<n. Stable parent directories and private recovery state are assumptions. PID reuse, identical concurrent writers, open descriptors and power loss remain open. |
| 0114, 0116 and 0123. Three-way fork merge requires exact old B, local L and upstream U. L=B yields U, U=B yields L, L=U coalesces. | `package_upstream_diff` and text merge trim common regions, use bounded Myers search (1024), compare half-open edit intervals, distinguish simultaneous different insertions. R `fixtures/fork-line-merge.json`, M upstream and update cases check package source/version/digests or Git commit/mapping/tree. | Partially supported. Bounds can force refusal. A valid edit script need not be unique. W limits what a package lock can establish about B. |
| 0125. A reviewed update binds exact input bytes and normalized plan data, including changed dependencies. | `resolve_preview`, `update_preview`, `update_diff` canonical field order and escaping, 24 hex digits, display bounded to 20 files and 64 KiB. R `tests/update_preview` compares canonical bytes and plans against `fixtures/update-preview/{actions,empty}`. M previews, stale plan and before/after checks. | Partially supported. A different matching release invalidates the tested approval. Display limits are separate from identity. Cross-client equality misses the shared artifact error. |
| 0127 inputs and file sets. Presence of either map contracts all exports. Export keys must equal the union of real placeholders after publisher filters. Intersect include sets and subtract the union of exclusions. | Package and publish validation, render and publisher analysis, M `input-contract`, `input-leaves`, `input-selection`, `input-removal`, `input-fork` and `testdata/shared/inputs`. Selected values distinguish missing, zero, false and empty. One scan preserves escaped literals and binary leaves. | Supported on exercised cases. A rendered subset alone cannot establish the package-wide equality. The 8 MiB join bound is separate from compose max_bytes measured after replacement. |

#### Publication and wire contracts

| Implementation contract and domain | Authority and executed evidence | Outcome and limit |
|---|---|---|
| 0040 exit classification. Success 0, I/O or manifest 1, parse or usage 2, resolution 3, integrity 4, render 5, verification or drift 6, network 7, unsupported 8. | `PrayError::exit_code`, CLI dispatch and conformance tests R,B,N,M. W captures process codes independently of output. | Partially supported. Closing stdout and content errors are separate paths. Identical refusal is weaker than identical error class. W shows differences for frozen and metadata failures. |
| Proposed 0061. Preserve current rows on ordinary local republish. Replacement retains yank state and preserves publication time for unchanged verified content. | CLI `publish.rs → publish_integrity.rs`, Ruby `publish.rb:163,207`, npm `publish/integrity.ts` and `publish/index.ts:239`. Path, tree, archived prayspec, digest and descriptor presence control reuse. Recorded signature controls skipping the rebuild. R `publish_idempotency`, B,N and W. | Partially supported. All three reuse the descriptor check for time preservation. W isolates the missing-descriptor exception. A changed tree or prayspec should receive a new time. |
| 0060 and Proposed 0061. Merging rows differing only in time keeps the receiving timestamp. | CLI `server_registry` and `sync_command` → `registry::RegistryPackageVersion::same_identity` compares version, artifact path, both hashes, yank state, targets, exports, signer fields and signature. It omits annotations and time. `merge_annotations_from` fills absence. R `tests/registry.rs` tests timestamp-only identity. | Partially supported. Identity is stricter than equal tree content. Sequential examples cannot certify concurrent publishers or invalid timestamp rejection in other clients. |
| 0050 and 0060. Verify the declared archive and tree, then verify the applicable signature representation. | `package_integrity::package_hash_signing_payload` concatenates tagged archive hash, NUL, tagged tree hash. ed25519-dalek handles 32-byte keys and 64-byte signatures. Legacy content digest covers archive bytes, NUL, tree hash, NUL and signing identity. R package integrity and registry acceptance and rejection vectors. | Supported for functional vectors only. Legacy digest equality and signed-payload verification are different predicates. The downstream stored values fail W. |
| 0051 enrolment, challenge and credential lifetimes. Expired iff saturating u64 (now−creation) > TTL in seconds. | `auth_store_secrets`, `auth_store_verify`, `auth_store_tokens`, R auth store and CLI auth tests. Challenge 300, code 900, session 2,592,000 and publish token 7,776,000 seconds. Five verification attempts. | Partially supported. At equality the item is still within TTL. Future creation yields age zero. No exhaustive wall-clock rollback or concurrent consumption proof. |
| 0062, 0104 and `resource_limits`. For s>0, 0≤L≤64 MiB require exactly ceil(L/s) pieces. Piece i covers [is,min(L−1,(i+1)s−1)]. | `registry_torrent::piece_ranges`, parallel transport torrent reader, R transport tests cover range and full response, missing manifest fallback and bad hashes. For L=0 no ranges. Otherwise (k−1)s<L≤ks fixes the count. Adjacent boundaries meet and the last stops at L−1. | Supported for valid manifests. One full-body response can serve multiple pieces. With s>L only i=0 occurs, otherwise products are bounded by L+s. Length sum saturates, hashes and final length checked separately. No equivalence to a general torrent client. |
| 0062, 0104 framing and fan-out. Length-prefixed messages must fit before conversion and allocation. | `ssh_rpc` uses u32 big-endian byte lengths, max 16 MiB. HTTP body 16 MiB, headers 64 KiB, responses 64 MiB, 32 concurrent connections, 30 s socket timeout and 64 federation peers. R RPC and local server fixtures. | Partially supported. A frame fits u32 under the bound. Constants do not establish end-to-end memory or latency. External daemon and every maximum-plus-one case were not exercised. |
| 0104 index. For readable packages let t be latest publication second or zero. Emit if since absent or t>since. Return max t over all readable rows, initial 0. | CLI `server_federation::federation_index_response_since`, checked i64 conversion. R server tests. | Partially supported. If A is observed at second t and B is subsequently published in the same second, since=t skips B. A time filter alone cannot guarantee lossless incremental replay. Unreadable records are skipped. |
| 0124 release selection. Format 1, descending SemVer index, one asset per platform, valid file component, size and digest. | `cli_upgrade/origin` selects first, then compares SemVer precedence with installed version. Manifest requires unique platforms, 1 byte through 64 MiB, 64 lowercase hex characters, signed version and commit (40 or 64 hex). R upgrade tests and release suite validate staged metadata and platform examples. | Partially supported. The index parser accepts optional time strings and assumes producer ordering. [1.1.0,1.2.0] selects 1.1.0 under the helper. Parser acceptance cannot certify largest version, immutable hosting or a running binary on every OS. |
| Operational rules in code. Git cache acquisition retries at 25 ms up to 2,400 iterations with 600 s stale threshold. Command suggestions use unit-cost Levenshtein distance. | `resolve_git_lock`, R Git tests. `cli_suggest` uses D(i,0)=i, D(0,j)=j and min(delete+1, insert+1, diagonal+unequal) on scalar prefixes. Accept ≤1 for length ≤3, otherwise ≤2. R CLI examples. | Partially supported. Nominal sleep budget 60 s excludes I/O and scheduling. A minimum can tie. Candidate order resolves that tie. No public promises for these numeric cutoffs found. |
| 0060 derived fields. Readable normalized files contribute scalar counts. Use the first 512 filtered alphanumeric tokens, lowercase, ≥4 UTF-8 bytes, excluding stopwords. | `derived_metadata` sorts topics by count then key, takes five, joins up to two case-insensitively distinct snippets subject to a 120-character limit. Each retained token increments one of 16 i32 bins selected by first digest byte mod 16. R derived metadata examples. | Supported by construction for the bin sum = retained count ≤512. No overflow within that bound. The topic and category heuristics have no measured relevance guarantee. |

#### Text analysis and empirical evidence

| Kind and statement | Authority and executed evidence | Outcome and limit |
|---|---|---|
| Implementation contract, Experimental 0128. Count each unique workspace destination once, or each export/path per case. Respect separate documents and skipped files. | `analysis/{corpus,publisher,options,tokens}` and ports. R,B,N,M and A. Config ≤65,536 bytes, ≤32 cases, ≤512 files and exports per spec, ≤512 documents and 8 MiB across reports, ≤250,000 tokens. UTF-8 byte totals include punctuation. Unicode Alphabetic/Number runs with U+0300…036F marks, optional numeric terms, scalar case conversion. LF and specified punctuation end sentences. | Partially supported. Two configured cases gave (bytes,words)=(44,6),(68,10). Over-budget and error-code seams above. Invalid UTF-8 skips in summary and fails export. Runtime Unicode tables can differ. The installed snapshot is measured without a freshness assertion. |
| Implementation contract, 0128 summaries. For N words, V types, S nonempty sentences, lengths sorted ascending, mean=N/S, p95 rank ceil(.95S), long iff length≥threshold. TTR=V/N, hapax counts singleton types. | `analysis/metrics` and ports. Entropy is −Σ p log₂ p / log₂ max(2,V) for p=count/N. MATTR is the equal-weight mean of distinct/length over complete windows per document, one short window if nonempty and shorter. Empty denominators give zero. R,B,N,M,A and W. | Partially supported. Window 1…10,000, default 100. Long threshold 1…10,000, default 30. Binary64 ratios rounded to six places. W disproves order invariance of the rounded MATTR. Rust HashMap entropy accumulation order can vary. No observed entropy mismatch or specified error bound. |
| Implementation contract, 0128 rankings. Document keyword weight = (count/N)·ln((1+D)/(1+df)), D documents. Exclude df=D and stop words. Repeated n-grams overlap within a sentence. | `analysis/metrics`, R,B,N,M,A compare totals and rankings. Rank by rounded weight or count descending, ties by UTF-8 bytes, top 1…100 default 20. Duplicate sentences keep first and last document and line. Redaction suppresses term-bearing lists. | Supported on samples. For D=1 every present word has weight zero. Tiny positive raw scores can round to zero. Binary64 logarithms have no cross-platform tolerance contract. |
| Implementation contract, 0128 frequency. For each case, unit and width 2…5 for phrases, total T precedes filters. Relative = c/T, nearest 10⁻⁶ ties up. Excess words = length·(c−1). | `analysis/frequency` and ports. Integer floor((10⁶c+floor(T/2))/T) in Rust u64 and Ruby, JS Math.round(10⁶c/T). For 1≤c≤T≤250,000 the scaled numerator ≤2.5·10¹¹ is exact and any non-tie lies ≥1/(2T) from half, larger than binary64 division error here. W confirms 1/128→0.007813. | Supported under those bounds. Zero hits emit no row. Distinct paths vs export/path rows, literal equality even with originals suppressed, zero-based indices and one-based LF line/scalar column checked in M. Parity also sums word and sentence locations back to the totals. |
| Simulation estimate, [context map](../context-map.md). Fixed base plus selected documents. Share gain = c′/N′−c/N, HTML ×1000. Rank nearest mean N/V by absolute distance, ties by first occurrence. Jaccard = intersection/union, containment = intersection/minimum size. | `context-map/{read,simulate,review,view}.mjs`, A Node tests. Nonempty inventories, 128 MiB input, ≤64 alternatives, ≤32 files per selection, ≤1.5 million preset words. A directed edge lies on a cycle iff its endpoint reaches its start. Exact watch substrings are per original segment. | Supported on simulated inputs. Documents with no words are unavailable. Heuristic reference detection is neither complete nor sound. The [historical combination](../changelogs/20261220215801_context-map.md) of 6,703 words and 49 excess words requires its original installed files. |
| Empirical estimate, [multilingual pilot](../reviews/20261220193718_multilingual-prayer-evaluation.md). Seven languages × six authored passages. Precision=TP/(TP+FP), recall=TP/(TP+FN), micro F1=2TP/(2TP+FP+FN). | A `evaluate.mjs`, `segmentation.mjs`, `similarity.mjs`, `testdata/shared/analysis/multilingual`. UTF-16 spans, 194 reference words, 25 internal starts. Reproduced default 95/80/99 TP/FP/FN, F1 .5149 and 7/42 exact. Protected ICU .9179 and 32/42. | Supported on these labels. CLI parity compares whole parsed outputs over 238 documents. Reconstructed offsets vs labels are a separate measurement. No independent speaker review or estimate of real usage. |
| Empirical estimate, same pilot. Compare four-word and three-code-point sets with Jaccard ≥.60 or containment ≥.90 as specified. Empty sets yield no match. Combined Jaccard also requires ordered literal cues. | A combined equivalent/changed/extended/unrelated hits 22/6/28/0 in 112 parallel pairs, 6/8/0/0 in 42 challenges. Equivalence F1 44/(56+28)=.5238 and 12/(14+14)=.4286. Overlap additionally credits extensions. | Supported on fixtures. Six changed parallel pairs and eight changed challenges matched. Overlap cannot imply meaning preservation. Thresholds and punctuation treatment were exploratory. |
| Model consequence, [influence](../context-map.md#compare-attention-with-the-effect-of-an-edit). Normalize the two next-token scores over A,B. P(B)=1−P(A). Change = edited minus original expected-letter probability. | I `influence.py`, `qwen_attention.py`, `context-map/influence.mjs`. One token replaced at constant length, ≤2,048 prompt tokens. Last-query softmax in float32, equal head/layer averaging, rule mass includes LF. Squared relative reconstruction tolerance .02². Producer sum check uses absolute tolerance 10⁻⁵, importer allows 1+10⁻⁶. | Supported under the two-option conditioning. Attention is a fraction of full-prompt mass. It does not measure adherence. |
| Empirical estimate, patch task in the same guide. | I regenerated `testdata/shared/analysis/influence/study.json` byte for byte from the recorded plan. | Supported for that checkpoint and prompt. Patch rule 5.48% attention and −95.01 percentage points for B, release edit +2.10. No cross-model inference. |
| Theorem, constrained vocabulary. Count distinct JSON choices emitted by `configuration_space.py`. | A enumerated 4·5 + 2·(1+2) + 3·(3·3+2·2) + 4·2·2 = 81 and 81 distinct sorted JSON serializations. Different key sets or values separate the rows. | Supported. JSON uniqueness alone cannot prove uniqueness of tokenizer paths or semantic effects. |
| Empirical estimate, [four-arm requests](../changelogs/20261220215801_context-map.md#measured-model-requests). Six tasks × three seeds × four arms. Compare pass changes within task and seed, ties include two failures. | A `request_study.py`, `context-map/trials.mjs::summarize`, retained local trials. In published order passes 2,1,3,3. Wins/losses/ties 0/0/18, 0/1/17, 1/0/17, 1/0/17. Disclosures 3,3,1,1. Pooled median ms (mean of middle two) 1358.4765,1408.914,1432.7295,1484.942. | Supported as a replay of 72 observations. Local raw rows are outside version control. No generation rerun or population inference. Visible test markers and failed privacy tasks are distinct outcomes. |
| Empirical estimate, [held-out study](../reviews/20261220204920_confidentiality-and-rule-evaluation.md#segmentation-and-data-versions). At least 12 words per side, width 4, Jaccard ≥.6 or containment ≥.9. Compare scalar prefix/suffix replacement separately. | A `heldout.mjs` with only the original `protected-rules.json` rows, `passages.mjs::literalDiff` then splice. Four eligible, four retrieved, all 14 changed and reconstructed. | Supported for the controls. External PAWS-X, XNLI, ContractNLI, UD and Git tables are unverifiable from the checkout. `protocol.json` and `heldout.sha256` contain selection rules and digests, not the observations. |
| Empirical estimate, [corpus benchmarks](../reviews/20261220194404_prayer-corpus-benchmarks.md) and paired repository tasks. Token sums, joined encodings and common prefixes use different sequence boundaries. Six spherical clusters use normalized means and farthest-point initialization. | `inventory.mjs`, `study.py`, `prose_clusters.py`, `request_study.py`. BM25 top five unique nonblank lines by sum over distinct query terms of ln((N+1)/(df+.5))·2.2tf/(tf+1.2(.25+.75L/meanL)). Binary floating point, positive corpus and mean length assumed. A tests the helpers. | Unverifiable as historical totals. Frozen source populations (144 exports, 105 installed documents), external encoders and runs are not all in the tree. The original three-arm 54 trials differ from the 72 above. No labeled topic correctness measure. |
| Documentary claim, [evidence review](../reviews/20261220190611_text-analysis-for-generative-software.md#evidence-from-coding-agents), 0010 and 0124. Papers report costs and success for specific cohorts. SemVer and RFC 3339 describe external formats. | No local reproduction of the cited studies. Rust semver, RubyGems and npm semver participate in decisions. Date parsers and native Unicode/ICU routines participate in W and A. | Unverifiable as independent external results here. The reported >20% inference cost and 28.64% lower median runtime concern different populations and quantities. A successful parse does not validate chronology or every standard requirement. |
| Empirical unknown, 0128 drawbacks and context guide. Effect of removing a passage on future accuracy, cost, privacy or exposure. | No paired population sample or validated conversion from normalized word counts to model tokens. | Unresolved. Task-specific observations cannot establish a general deletion rule. |

#### Resource contracts

| Kind and statement | Authority and executed evidence | Outcome and limit |
|---|---|---|
| Implementation contract, `scripts/check-package-sizes.rb`. Each shipped dimension ≤ its integer limit. | D checks release binary on disk, built gem bytes and npm pack dry-run metadata. | Unsupported for two dimensions listed above. The npm measurements come from the separate command. No complete release build or ship-time certification. |
| Model consequence, `pray-bench/tests/index_scaling.rs`. Estimate floor(64 MiB / mean bytes per name) assuming the same mean. | G compact index 10,000 names, 170,047 bytes <512 KiB. f64 quotient truncated to u64 gives 3,946,489 >1,500,000. | Supported as a projection at fixed density. Prefix overhead and name sizes can change. No transfer at the projected count. |
| Empirical estimate, `pray-bench::scaling_ratio`. (stress ns / baseline ns)/(stress size / baseline size). | G 10 ignored scaling guards passed. u128 and usize cast to f64. Either size or baseline time zero returns NaN. Index, resolve, verify, render, version, Git and update guards ≤2.5, related parse ≤3. Latest-shaped two resolves / one update 2.04 within [1.4,2.8]. | Supported on this host and these sizes. This does not establish a complexity class. Casts above 2⁵³ can lose integer precision. |
| Implementation contract, [cost guide](../selection-model.md#compare-costs) and `scripts/lib/pressure_bench.rb`. | D and M self-test. Compat harnesses take median and rank ceil(.95n) from sorted stage samples, print µs to two decimals. Gate uses median across runs, midpoint for even counts. The standalone Ruby parent benchmark uses the upper middle for p50. Delta = median(after)−median(before), rounded to six places after workload, digest, byte and sample checks. | Supported for self-test and observed medians. Proposal uses ceil(1.15·max) or ceil(1.15·median) for process-lifetime peak RSS, clipped to prior limit. Ruby Float, no specified exact decimal error bound. No proposal written or before/after comparison inferred. |
| Empirical estimate, [version 2 ceilings](../../scripts/pressure-ceilings.json). Five samples per tool and load, five warmup and 50 measured iterations. | D independent re-sort selected the third of five raw values for all series. All 14 above-limit tuples matched. G CLI pressure exercised 3 loads × 3 rotations × 3 tools, 27 cold/frozen pairs, all checked outputs and locks matched. | Unsupported for current timing limits. No RSS overruns. Only loads 1 and 10 have absolute ceilings. Neither a different iteration count nor the separate pressure matrix is a regression baseline. |

D measured medians and limits, each as measured / allowed. Wall and CPU cover the workload. Resolve is a median of per-run p95 values.

| Client | Packages | Wall ms | CPU ms | Resolve µs over limit |
|---|---:|---:|---:|---:|
| Rust | 1 | 6.32 / 3 | 6.30 / 3 | 175.83 / 114 |
| Rust | 10 | 40.72 / 13 | 40.47 / 13 | 893.38 / 807 |
| Ruby | 1 | 25.62 / 16 | 24.96 / 16 | — |
| Ruby | 10 | 150.04 / 84 | 146.41 / 84 | — |
| npm | 1 | 20.97 / 17 | 32.17 / 30 | — |
| npm | 10 | 93.87 / 42 | 148.71 / 71 | — |

### Limits of certification

1. **Derivations.** The two selection guides give domains and arguments for reachability, widening, search bounds and journal reversal. The count calculation above is independent of the test counters. Most wire limits and thresholds are stipulated constants.
2. **Proofs and types.** No proof assistant, solver certificate, trusted axiom manifest or Elixir project was found. There is no checker or Dialyzer pass to report. Private constructors enforce lexical invariants, enums constrain representable alternatives, and Rust Result distinguishes refusal. Ruby RBS validation checks signatures for consistency. None proves graph completeness, totality, a unique parse or port equivalence. The Unix owner check excludes zero when reading a record and avoids casting values above i32::MAX before the unsafe process existence probe. It assumes host PID semantics.
3. **Enumeration and freezes.** P,F and M regenerate the named finite domains. F is absent from the default gate. Preview canonical strings and expected JSON are compared in R. The tree vector was recomputed. I is a byte-for-byte regeneration. No independent producer for every hand-authored expected fixture, historical pressure table or external study was located. A digest alone cannot recreate missing data.
4. **Independence.** Boolean closure, bit assignments, registry product enumeration and W's Rational calculation use distinct decision procedures. The matrix shares fixtures, publication and some setup. Ports of the same search, ranking and hashing rules can preserve a common error.
5. **Neighboring engines.** Preview vs actual changed paths, verify vs drift, install vs offline replay, package tree vs registry and location totals vs token totals check different observables. W separates equality of the three results from equality with an independent reference.
6. **Witnesses.** W, exact maxima, withdrawal, interrupted writes and invalid inputs distinguish acceptance, byte preservation and identity. In M an active old body can be replaced, a fresh one retained and a third value refused. Check accepts only fresh. Only unmodified retired blocks may be removed. A matching orphan can be adopted. Recognition alone grants no permission to overwrite.
7. **Properties and boundaries.** P and B sample constrained domains, including trivia, paths, cycles, lock round trips, inputs and checksum changes. B enables shrinking. No new shrunk failure appeared. W preserves separate cases outside those generators. No continuous fuzz result or exhaustive 32-bit, non-Unix, clock or scheduler coverage claimed.
8. **External references.** A compares reconstructed labeled spans and ICU alternatives. I compares reconstructed values with actual layer output. Package parsers, digest and signature libraries used by a reader are part of its trusted implementation. No independent complete Pray resolver, external protocol certification or live registry conformance run was found here.
9. **Surfaces.** CLI and library assertions cover the cited verbs and fixtures. Raw lock bytes, parsed values, JSON summaries, diagnostics and exit status have separate witnesses. No product UI changed. The audit checks JSON and CLI results. Browser layout, narrow-screen interaction and visual states of the optional HTML map remain unassessed.

**Unpaired and duplicated rules.** The optional verification fields and prerelease form above lack working end-to-end coverage. No public quantitative description was found for suggestion-distance cutoffs, Git lock polling or topic buckets. The three constraints, timestamps, lock canonicalizers, span and analysis readers, both torrent range implementations and several percentile helpers duplicate decisions. Floating-point exactness risks include numeric token admission after JSON conversion, summary rounding, proposal ceilings and equality of rounded rankings. The frequency bound above limits one of those risks. No general tolerance can be inferred from cross-language agreement.

## Next

The [implementation and pressure record](20261223085935_resolution-regressions.md) tracks later fixes and remaining limits. This audit describes the original checkout.

1. Add W's failures as regression assertions against the external values before changing the writers. Agree on legacy lock compatibility and on which fields strict verification can actually recompute.
2. Specify prerelease, partial range, raw time, marker and summary tie semantics. Give each valid and invalid boundary a cross-client fixture. Test timestamp cursor ties separately from parsing.
3. Keep the existing size and timing limits. Recheck both package dimensions and profile the failing series with the same workload. Freeze the finite totals with an independent generator if they become publication gates.
4. Keep unrestricted search completeness, optimality, all crash schedules, model generalization and historical external estimates open. No solver timeout was treated as evidence against a claim.

## Source

The [README](../../README.md), [RFC index](../../rfcs/README.md), [coverage policy](../../spec/README.md), [Makefile](../../Makefile), [selection model](../selection-model.md), [registry search](../registry-search.md) and [analysis guide](../text-analysis.md) identify the public scope. This register groups equivalent statements by the decision that owns them. Historical release and study numbers remain tied to their original inputs. It does not certify every historical measurement.

### Execution record

Ran from the checkout root on macOS arm64 with Cargo 1.99.1, Ruby 4.0.7, Node 22.14.0 and ICU 76.1. D denotes a private temporary directory in shell commands, PY the local Python 3.11 MLX interpreter and QWEN the local checkpoint from the context guide. Initial sandboxed R,B,N attempts encountered loopback permission errors. Their complete approved reruns are reported below. No expected data, budgets, published packages or repository implementation files were changed.

- **R** `cargo test --workspace --locked` passed 801, failed 0, ignored 12, zero executed doctest examples. F and G exercised all 12 separately. `cargo fmt --check`, `cargo clippy` passed. `make test-release` passed 27 examples.
- **B** `make test-rb` passed RuboCop over 274 files, `bundle exec rbs -I sig validate`, five parallel RSpec workers over 86 paths (no aggregate example count emitted) and properties. Seed 1 executed 550 passing checks, one discard, eight invariant cases, 200 steps with 194 accepted and six expected refusals.
- **N** `make test-ts` passed 322 core and 109 CLI tests. `npm --prefix npmjs/pray-core run typecheck && npm --prefix npmjs/pray-cli run typecheck` passed.
- **M** `make model-check` passed the pressure self-test, CLI builds, selection properties, shared dependency tests, Ruby choice benchmark, write recovery, `ruby usr/scripts/selection-check.rb` (195 selections, four transition groups, zero failures) and `ruby usr/scripts/lock-matrix.rb` (46 named OK lines per client). `ruby usr/scripts/review-checks.rb` passed separately.
- **P** `PROPTEST_RNG_SEED=42 PROPTEST_CASES=2048 cargo test --locked -p pray-core --test selection_properties && cargo test --locked -p pray-core --lib shared_dependency_ -- --nocapture --test-threads=1` passed 4 and 10 tests respectively, one ignored in the second command.
- **F** `cargo test --release --locked -p pray-core --lib shared_dependency_four_parents -- --ignored --nocapture` passed one exhaustive test.
- **G** `cargo test -p pray-core --test git_source_fetch_bytes -- --ignored --nocapture`, `cargo test -p pray-bench --no-fail-fast -- --ignored --nocapture --test-threads=1`, `cargo test -p pray-bench --test index_scaling compact_index -- --nocapture` and `ruby usr/scripts/lock-matrix.rb pressure` passed. Also passed `ruby rubygems/pray-cli/benchmarks/parent_search_bench.rb`, `ruby rubygems/pray-cli/benchmarks/parent_search_bench.rb --prior-pin`, `ruby rubygems/pray-cli/benchmarks/disjoint_search_bench.rb` and `ruby rubygems/pray-cli/benchmarks/reconciliation_search_bench.rb --adjacent`.
- **D** `make size-check` exited 2. `cd npmjs/pray-core && npm run --silent build && NPM_CONFIG_CACHE="$D/npm-cache" npm pack --dry-run --json --ignore-scripts` succeeded separately. From root `PRAY_PRESSURE_SAMPLES=5 make -s pressure-bench PRESSURE_ARGS="--gate --json" > "$D/gate.json"` exited 2. The raw series remained readable.
- **A** `node --test usr/scripts/context-map/*.test.mjs usr/scripts/prayer-corpus/*.test.mjs` passed 23 tests. `python3 -B usr/scripts/prayer-corpus/influence_test.py` passed 3. `python3 -B usr/scripts/prayer-corpus/request_study_test.py` had one error under 3.9.19 (Counter.total unavailable). `python3.12 -B usr/scripts/prayer-corpus/request_study_test.py` passed 2 and `python3.12 -B -m unittest discover -s usr/scripts/prayer-corpus -p '*_test.py'` passed 5. Use Python ≥3.10 for Counter.total.
- **A** `cargo build --release --locked -p pray-cli && ruby usr/scripts/prayer-corpus/parity.rb` passed with a linker warning about delay-init on older systems. For 10,421 bytes, numbers off/on gave respectively 1,063/1,094 tokens, 312/313 sentences and 1,012/1,046 frequency rows. `node usr/scripts/prayer-corpus/evaluate.mjs > "$D/eval.json"` succeeded. `node usr/scripts/prayer-corpus/heldout.mjs "$D/controls.json"` ran only authored rules, with empty ud, git, paws and xnli objects. Empty objects supply no observations for those populations.
- **A** `target/debug/pray analyze --prayspec fixtures/render/inputs/packages/base/base.prayspec --config testdata/shared/analysis/cases.json --format counts` passed. `target/debug/pray analyze --format jsonl | node usr/scripts/context-map.mjs --add claims-audit --add change-review --add claims-audit,change-review` succeeded. The current base and three alternatives gave 5,951/6,147/6,252/6,448 words and 44/44/47/51 excess. The earlier checkout differs. The present snapshot cannot certify a past gate.
- **I** With `F=testdata/shared/analysis/influence`, `"$PY" -B usr/scripts/prayer-corpus/influence.py "$QWEN" "$F/plan.json" > "$D/regenerated.json" && cmp "$D/regenerated.json" "$F/study.json"` exited 0 with approved local device access after sandbox exit 134. `target/debug/pray analyze --prayspec "$F/rules.prayspec" --format jsonl | node usr/scripts/context-map.mjs --base rules.txt --influence "$F/study.json"` succeeded.
- **W** Run the Ruby block below after M. It creates private temporary projects and publishes only to a temporary directory. Setup checks raise on unexpected input. Remaining lines print observations, including expected refusals. Exit 0 means the probe completed. The final rows report the frequency tie, both case counts and the token limit including the number of bytes emitted on refusal.
- **Report checks** `make loc-check` returned 238 warnings and zero failures. `git diff --check` passed for tracked changes. A separate Ruby check covered the new report’s trailing whitespace, table columns, code fences and 36 distinct local links including headings and line references. The extracted Ruby block matched the executed script with `cmp`.

### Reproduce W

After creating a private temporary directory D, run the commands below from the repository root. The paired legacy flag is false for scoped compose and true for the old target. The two lock probes are duplicate ownership followed by a changed digest. Descriptor rows print exit status, time preserved, tree unchanged and archive unchanged. Rebuilt archive encodings can vary.

```sh
D=$(mktemp -d)
sed -n '/^```ruby$/,/^```$/p' docs/issues/20261223082850_formal-description-validation.md | sed '1d;$d' > "$D/witness.rb"
ruby "$D/witness.rb"
```

<details>
<summary>Ruby witness for the three clients</summary>

```ruby
require "tmpdir"
require "fileutils"
require "open3"
require "digest"
require "json"
require "./usr/scripts/selection-model"

def project(name = nil)
  Dir.mktmpdir do |root|
    FileUtils.cp_r("fixtures/resolver/#{name}/.", root) if name
    yield root
  end
end

def invoke(tool, root, *args)
  env = {"PRAY_NO_VERSION_CHECK" => "1", "PRAY_CACHE" => File.join(root, "cache")}
  out, _, status = Open3.capture3(env, *tool, "--path", root, *args)
  raise "terminated" unless status.exited?
  [status.exitstatus, out]
end

def success(*args)
  code, out = invoke(*args)
  raise "setup failed with #{code}" unless code.zero?
  out
end

def version(root, number, constraint)
  spec = "#{root}/packages/base/base.prayspec"
  manifest = "#{root}/Prayfile"
  File.write(spec, File.read(spec).sub(/spec.version = .+/, "spec.version = #{number.dump}"))
  flag = constraint.end_with?("beta") ? "prerelease: true, " : ""
  File.write(manifest, File.read(manifest).sub("~> 1.0", constraint).sub("path:", flag + "path:"))
end

tools = [%w[target/debug/pray], %w[ruby rubygems/pray-cli/bin/pray], %w[node npmjs/pray-cli/bin/pray.js]]
project("path-package") do |publisher|
  %w[1.0.0 2.0.0-beta.1].each do |v|
    version(publisher, v, "*")
    success(tools.first, publisher, "publish", "--root", "#{publisher}/distribution")
  end
  tools.each do |tool|
    puts tool.first
    project do |d|
      FileUtils.cp_r("#{publisher}/distribution", d)
      FileUtils.cp("fixtures/resolver/registry-distribution/Prayfile", d)
      success(tool, d, "install")
      p [:default, File.read("#{d}/Prayfile.lock")[/^version = .+$/]]
    end
    project("registry-distribution") do |d|
      v = JSON.parse(File.read("#{d}/distribution/v1/packages/sample/base.json"))["versions"].first
      archive = "sha256:" + Digest::SHA256.file("#{d}/distribution/" + v["artifact"]).hexdigest
      raise unless archive == v["artifact_hash"] && archive != v["tree_hash"]
      success(tool, d, "install")
      lock = File.read("#{d}/Prayfile.lock")
      plan = JSON.parse(success(tool, d, "update", "--dry-run", "--json")).fetch("plan")
      entry = plan.fetch("packages").first
      raise unless lock[/^artifact_hash = "([^"]+)"/, 1] == v["tree_hash"]
      raise unless %w[from to].all? { |k| entry[k]["artifact"] == v["tree_hash"].delete_prefix("sha256:") }
      p [:archive, lock[/^artifact_hash = "([^"]+)"/, 1] == archive,
         %w[from to].map { |k| entry[k]["artifact"] == archive.delete_prefix("sha256:") },
         invoke(tool, d, "verify", "--strict").first, invoke(tool, d, "install", "--frozen").first]
    end
    [false, true].each do |legacy|
      project do |d|
        SelectionModel.new("name"=>"order", "roots"=>%w[a b], "legacy"=>legacy).write(d)
        success(tool, d, "install")
        state = -> { [File.read("#{d}/Prayfile.lock")[/^manifest_hash = .+$/], File.read("#{d}/A.md").scan(/Text [ab]/)] }
        old = state.call
        lines = File.readlines("#{d}/Prayfile")
        entries = lines.grep(/sample\//)
        File.write("#{d}/Prayfile", lines.map { |l| l.include?("sample/") ? entries.pop : l }.join)
        codes = [%w[verify --strict], %w[drift], %w[install --frozen]].map { |a| invoke(tool,d,*a).first }
        success(tool, d, "install")
        p [:legacy, legacy, codes, old.first == state.call.first, old.last, state.call.last]
      end
    end
    [["1.2.1", "> 1.2"], ["1.2.1", "<= 1.2"], ["2.0.0-beta.1", "2.0.0-beta.1"],
     ["2.0.0-beta.1", "~> 2.0.beta"], ["9007199254740991.2.0", "~> 9007199254740991.1"]].each do |v,c|
      project("path-package") do |d|
        version(d,v,c)
        p [v,c,invoke(tool,d,"install").first,File.exist?("#{d}/Prayfile.lock")]
      end
    end
    %w[0 253402300799 253402300800 1.5 1.00000000000000001 "2000-02-29T00:00:00Z" "2100-02-29T00:00:00Z" "2020-02-30T00:00:00Z"].each do |raw|
      project("registry-distribution") do |d|
        path = "#{d}/distribution/v1/packages/sample/base.json"
        data = JSON.parse(File.read(path))
        data["versions"].first["published_at"] = "VALUE"
        File.write(path, JSON.generate(data).sub('"VALUE"', raw))
        p [raw,invoke(tool,d,"install").first]
      end
    end
    project("path-package") do |d|
      success(tool,d,"install")
      path = "#{d}/Prayfile.lock"
      dest = "#{d}/INSTRUCTIONS.md"
      lock, text = File.read(path), File.read(dest)
      id = lock[/^id = "(\w+)"/,1]
      ["x", "a"*17, "p7f3k9m2"].each do |name|
        File.write(path, lock.gsub(id,name))
        File.write(dest, text.gsub(id,name))
        p [name,invoke(tool,d,"verify","--strict").first]
      end
      File.write(dest,text)
      span = lock.split("[[managed_span]]").last.sub('package = "sample/base"','package = "sample/other"')
      raise unless span.include?("sample/other")
      [lock+"\n[[managed_span]]"+span, lock.sub(/^artifact_hash = ".+"$/, 'artifact_hash = "sha256:'+'0'*64+'"')].each do |changed|
        raise if changed == lock
        File.write(path,changed)
        p [:lock,invoke(tool,d,"verify","--strict").first,invoke(tool,d,"install","--frozen").first]
      end
    end
  end
end

tools.each do |tool|
  project("path-package") do |d|
    File.write("#{d}/config.json", '{"window":3}')
    tokens = %w[a b a b a b a] + ["b"] * 123
    [tokens, tokens.reverse].each do |words|
      exact = Rational(words.each_cons(3).sum { |w| w.uniq.length }, 3 * (words.size - 2))
      File.write("#{d}/packages/base/exports/note.md", words.join(" "))
      report = success(tool, d, "analyze", "--prayspec", "packages/base/base.prayspec", "--config", "config.json")
      p [tool.first, exact, JSON.parse(report).dig("reports", 0, "total", "diversity", "mattr")]
    end
  end
end

tools.each do |tool|
  project("path-package") do |d|
    dist = "#{d}/distribution"
    success(tool, d, "publish", "--root", dist)
    path = "#{dist}/v1/packages/sample/base.json"
    data = JSON.parse(File.read(path))
    old = data["versions"].first
    artifact = "#{dist}/#{old.fetch("artifact")}"
    raise unless "sha256:" + Digest::SHA256.file(artifact).hexdigest == old["artifact_hash"]
    raise if File.exist?("#{artifact}.praytorrent.json")
    old["published_at"] = 123
    File.write(path, JSON.generate(data))
    success(tool, d, "publish", "--root", dist)
    raise unless JSON.parse(File.read(path))["versions"].first["published_at"] == 123
    File.write("#{dist}/v1/distribution.json", '{"spec":"pray-distribution-config-1","protocols":["torrent"]}')
    code, = invoke(tool, d, "publish", "--root", dist)
    fresh = JSON.parse(File.read(path))["versions"].first
    raise unless File.file?("#{artifact}.praytorrent.json")
    p [tool.first, :descriptor, code, fresh["published_at"] == 123,
       fresh["tree_hash"] == old["tree_hash"], fresh["artifact_hash"] == old["artifact_hash"]]
  end
end

tools.each do |tool|
  project("path-package") do |d|
    args = [tool, d, "analyze", "--prayspec", "packages/base/base.prayspec"]
    note = "#{d}/packages/base/exports/note.md"
    File.write(note, "a " * 127 + "b")
    row = JSON.parse(success(*args, "--frequency")).find { |r| r["normalized"] == "b" }
    p [tool.first, :relative, row["relative"]]
    [32, 33].each do |n|
      File.write("#{d}/config.json", JSON.generate(cases: Array.new(n) { |i| {name: "t#{i}"} }))
      p [tool.first, :cases, n, invoke(*args, "--config", "config.json", "--format", "counts").first]
    end
    [250_000, 250_001].each do |n|
      File.write(note, "a " * n)
      code, out = invoke(*args, "--format", "counts")
      p [tool.first, :words, n, code, out.bytesize]
    end
  end
end
```

</details>
