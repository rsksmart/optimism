# NUT Bundles

Network Upgrade Transaction (NUT) bundles define the L2 deposit transactions that activate a hardfork. Each bundle is a JSON file containing ordered transactions (implementation deployments, proxy upgrades, etc.) that the rollup node embeds and executes at the fork activation block.

## Files

| File | Purpose |
|------|---------|
| `fork_lock.toml` | Lock file mapping fork names to bundle paths, sha256 hashes, and source commits |
| `bundles/<fork>_nut_bundle.json` | Embedded bundle consumed by op-node and kona-node at fork activation |

## Workflow

Updating a fork's bundle is a **two-PR flow**:

### PR 1 — Contracts change

Change the Solidity source, then regenerate the in-repo snapshots:

```bash
cd packages/contracts-bedrock
just generate-nut-bundle
```

This updates:
- `packages/contracts-bedrock/snapshots/semver-lock.json` (if any predeploy bytecode changed)
- `packages/contracts-bedrock/snapshots/upgrades/current-upgrade-bundle.json` (the candidate bundle)

Commit these alongside your contracts change. **Merge this PR to `develop` before proceeding.**

### PR 2 — Snapshot the bundle for a fork

From a branch based on the updated `develop`:

```bash
just nut-snapshot-for <fork>
```

This copies `current-upgrade-bundle.json` to `op-core/nuts/bundles/<fork>_nut_bundle.json` and updates `fork_lock.toml` with the sha256 hash and the merge-base commit with `origin/develop`.

**Why merge-base, not HEAD?** The recorded commit is the [merge-base](https://git-scm.com/docs/git-merge-base) with `develop`. By ensuring that the recorded commit is a recent ancestor of `develop`, we can ensure that the reference will survives a squash-merge and persist in the history of the `develop` branch. This is why PR 1 must be merged first.

Then generate this fork's **pre-fork state** and commit it alongside the lock, so the *next* fork's activation test has it to boot from:

```bash
just nut-prefork-state-for <fork>
```

This writes `op-core/nuts/state/<fork>_state.json` (= the previous fork's state with this fork's bundle applied), which `check-nut-locks` requires. See [`op-core/nuts/state/README.md`](state/README.md) for details.

### Verifying a bundle

```bash
just nut-provenance-verify <fork>
```

Checks that:
1. The bundle file exists and its sha256 matches the lock
2. Creates a temporary worktree at the recorded commit, regenerates the bundle, and compares byte-for-byte

Requires `forge` for the provenance check (step 2).

### CI checks

- **`check-nut-locks`** — Verifies all bundle hashes match their lock entries, all entries have a commit, every `*_nut_bundle.json` file has a corresponding lock entry, and each locked fork has a committed pre-fork state (`op-core/nuts/state/<fork>_state.json`). Runs in CI on every PR.
- **`check-nut-prefork-states`** — Regenerates every committed non-seed `op-core/nuts/state/<fork>_state.json` file and fails if any committed state snapshot drifts.

## Rootstock withdrawal caps

At Karst and Lagoon, ROOTstack’s `oprsk-node` selects `bundles/rootstock/` through its L1 network check. Standalone `op-node` uses stock bundles on every L1 unless its caller supplies a selector. Each uses the upstream transactions and gas limits except for the calldata that deploys the upgrade manager and calls it. Both locked forks target the stock 1.2.0 message passer. The Rootstock manager keeps the installed native RBTC passer when it exposes the daily budget getter, including when its owner permanently disabled that budget. Other predeploys follow the upstream upgrade instructions.

To reproduce the two bundles, run `python3 ops/scripts/rsk-cap-upgrades/generate.py` from the repository root with Python 3.12 or later, Foundry, the contracts submodules and both source commits from `fork_lock.toml` available locally. The generator verifies each original manager build against the locked bytecode before applying the Rootstock patch. The op-node tests compare the encoded deposits against the vectors in `bundles/rootstock/activation-hashes.json`.

Run `python3 ops/scripts/rsk-cap-upgrades/generate.py --verify` to regenerate both bundles and compare them byte for byte without changing the committed files. The Rootstock contracts CI job runs this check.

When either upstream bundle changes, review the new message passer for changes that the Rootstock contract must adopt. Regenerate the bundles and rerun the activation tests before updating the vectors.

## fork_lock.toml schema

```toml
[<fork-name>]
bundle = "op-core/nuts/bundles/<fork>_nut_bundle.json"  # repo-relative path
hash = "sha256:<hex>"                                      # sha256 of bundle contents
commit = "<full-sha>"                                      # commit that produced the bundle
```
