# AGENTS — RSK fork overrides

**This repository is the RSK fork of `ethereum-optimism/optimism`.** The rules
here are RSK-specific and **take precedence over `AGENTS.md` / `CLAUDE.md`
wherever they conflict.** Read this before acting on anything in those files.

## It's a fork

- Upstream: `ethereum-optimism/optimism`. This repo: `rsksmart/optimism`.
- `develop` and `main` are **pristine upstream mirrors** — never commit RSK work
  to them. They only move when we sync upstream (via GitHub "Sync fork").
- All RSK work lives on **`rsk/**` branches** (`rsk/develop`, `rsk/<topic>`) —
  a branch namespace, not a code layout. RSK *code* is mostly inline patches in
  upstream files (see *Where RSK code lives*).

## Default / base branch

- The RSK trunk is **`rsk/develop`** (not `develop`).
- Branch your work off `rsk/develop`, named `rsk/<ISSUE-KEY>-<short-description>` (e.g. `rsk/PAYROLLUP-87-fix-txmgr-prepare`). A type folder after `rsk/` is fine (e.g. `rsk/fix/PAYROLLUP-87-fix-txmgr-prepare`). Every PR branch carries exactly one issue key, the key of its ticket. Dependabot's branches and upstream syncs (`rsk/sync-<tag>`) are the exceptions. GitHub cannot rename the branch of an open PR, so name it before you push.

## Opening pull requests  ⚠️ read this

- **Before you push, sanity-check remote and branch** (cheap insurance, esp. for agents):
  - `git remote -v` — `origin` must be `rsksmart/optimism` (not `ethereum-optimism/optimism` or a personal fork).
  - `git branch --show-current` — must be `rsk/<topic>`, never `develop`/`main`.
- **Base repository must be `rsksmart/optimism`.** GitHub defaults a fork PR's
  base to the upstream parent (`ethereum-optimism/optimism`) — you **must change
  the "base repository" dropdown** back to `rsksmart/optimism`.
- **Destination (base) branch must be `rsk/develop`.** Never target `develop`,
  `main`, or the upstream repo.
- Reliable ways to avoid the upstream default:
  - `gh pr create --repo rsksmart/optimism --base rsk/develop --head <your-branch>`
  - or open the compare URL inside the fork:
    `https://github.com/rsksmart/optimism/compare/rsk/develop...<your-branch>`
- The PR **title** must follow Conventional Commits (`type(scope): summary`):
  feature PRs are squash-merged, so the title becomes the commit on
  `rsk/develop` (enforced by the PR-title check).
- Because that title becomes the permanent commit, it must describe what the
  **final diff actually does**, not the branch's original intent. Before
  opening a PR, and again before marking it ready, re-read the diff and confirm
  the title still fits. If the scope changed along the way (commits dropped,
  work rebased out, or the goal narrowed), retitle it to match what actually
  lands. A title that describes work no longer in the diff ships a misleading
  commit onto `rsk/develop` and pollutes the changelog.
- **Issue keys go in the branch name.** The GitHub for Jira app lists on a ticket every PR that names its key in the branch, title, description or commits. The ticket's own PRs are the ones whose branch carries the key, and the others only mention it. Never write an issue key in the PR title or in a commit message. The `ticket-key` job in [`.github/workflows/rsk-pr-format.yml`](.github/workflows/rsk-pr-format.yml) checks the branch, the title and the commit messages of the PR, subject and body, leaving out merge commits, up to the first 250 commits (the limit of GitHub's API for a PR's commits).
- **Write the PR body to the structure in [`.github/PULL_REQUEST_TEMPLATE.md`](.github/PULL_REQUEST_TEMPLATE.md).**
  `gh pr create --body` replaces the whole body, so GitHub's own template
  auto-fill (web UI, `gh pr create` without `--body`) never kicks in — match
  its sections yourself.
- **Never tick a checklist box in that template**, even one you actually ran
  (the team review process, peer tested, etc.).
  Those are the human's own attestation, not a record that the step exists.
  Leave every box `[ ]`; they tick them. See [the checklist gate](docs/rsk-pr-checklist.md)
  for pending status, exemptions and activation.

## Merge model

- **Feature PRs → squash merge** (one clean commit on `rsk/develop`).
- **Upstream syncs → merge commit** (never squash — squashing an upstream merge
  destroys the merge base and makes the next sync a conflict slog). Done as a
  `rsk/sync-<tag>` → `rsk/develop` PR using the *merge* method, typically by a
  maintainer.

## Where RSK code lives

- In this fork: **inline `IsRSKChain`-gated patches** (the `Apply*RSK` hooks)
  within upstream files. Keep them minimal and gated.
- **Not** in this fork: the `gorsk/` primitives and `rsk/trie` adapter live in
  the **rootstack** repo; op-geth is consumed **unmodified**.
- Prefer adding RSK logic to **rootstack** over patching upstream files here — it
  keeps the fork thin and upstream syncs clean.

## Images and releases

- This fork publishes no images and no release artifacts. rootstack builds the
  contracts and the `oprsk-*` images from the pinned submodule of this repo,
  and publishes the node, batcher, proposer and challenger images (no deployer
  image is released).
- No fork workflow builds `ops/docker/**` or `docker-bake.hcl`. A fork image
  could not run on RSK anyway, because the hook implementations are registered
  from rootstack.

## Patch style: stay close to upstream

- When you must patch an upstream file, prefer the change that stays **closest
  to upstream** over a bespoke local rewrite. Reuse upstream's own helpers, keep
  the diff minimal, and don't re-implement what upstream already does. A smaller,
  upstream-shaped patch conflicts far less on the next sync.
- If a simpler approach lines up with upstream, take it, even if a hand-rolled
  version feels marginally cleaner in isolation. Isolate the unavoidable
  RSK-specific bits so the upstream-mirrored logic stays recognizable.
- Example: `op-service/txmgr` `prepare()` had been re-hand-rolled as a manual
  retry loop, which drifted from upstream and dropped a pre-attempt `ctx` check
  (a data race). The fix put it back on upstream's `retry.Do` and confined the
  RSK-only backoff to a tiny adapter, a ~3-line diff from upstream instead of a
  full rewrite (PAYROLLUP-87).

## Kona support

Kona is not maintained or validated for Rootstock. Rootstack uses `oprsk-node` for derivation. Before using `kona-node` or `kona-client` on Rootstock, assess and implement the required RSK adaptations, including upgrade bundle selection and bridge caps, and test derivation against `oprsk-node`. See [PAYROLLUP-23](https://rsklabs.atlassian.net/browse/PAYROLLUP-23).

## Testing RSK changes

Upstream tests only guard untouched behavior; some RSK branches even make an
upstream test path fail. Every RSK divergence must get its own test, and those
tests must not collide with upstream on sync.

- **New test files are suffixed `_rsk_test.go`** (e.g. `estimator_rsk_test.go`).
  **Never add functions to an upstream `_test.go` file** — a fork-only file
  can't conflict on merge; an added function in a shared file frequently does.
- **Test functions are prefixed `TestRSK_`**; test-only helpers, mocks and
  fixtures are **prefixed `rsk`** (e.g. `rskEstimatorBackend`) so they never
  collide with upstream symbols in the shared package.
- **Prefer the external test package** `package <pkg>_test` when testing the
  exported API. Use the internal package **only** when the change is reachable
  solely through unexported symbols (e.g. `EthClient`'s unexported hook fields
  and `runHeaderVerify` / `runBlockVerify`, or the `txmgr` internal `craftTx`
  harness). Internal and external `_test` files coexist in one directory.
- **One `TestMain` per package** — don't add a second one in a `_rsk_test.go`.
- **Assert the default path too**: every nil-defaulted RSK hook must preserve
  standard Ethereum behavior, so cover both "nil ⇒ default" and "set ⇒ hook
  invoked / overrides default".
- **Keep tests hermetic** — no live RSK / forge / network. Reuse upstream test
  seams (`testutils` mocks, `batching/test` stubs, `StaticBinary`); add a small
  `rsk`-prefixed wrapper when a seam can't express what you need (e.g. injecting
  an error into a multi-output contract call).

Run a package's RSK tests with, e.g.:

    go test ./op-service/txmgr/... -run 'TestRSK_' -v

### RSK Go test coverage map

| Area | RSK divergence | RSK test |
| --- | --- | --- |
| `op-service/txmgr/estimator.go` | pre-EIP-1559 `eth_gasPrice` fallback; "neither available" error | `estimator_rsk_test.go` |
| `op-service/txmgr/{cli,txmgr}.go` | `UseLegacyTx` (type-0 tx), pluggable `GasPriceEstimatorFn` | `txmgr_rsk_test.go` |
| `op-service/txmgr/cli.go` | pluggable `SignerFactoryFn` (signer + address from the hook; exclusive with key, mnemonic, remote signer) | `signer_rsk_test.go` |
| `op-service/txmgr/txmgr.go` | `sendTx` starts at most one receipt poll loop per tx hash, so re-publishing a hash does not add polls | `receipt_poll_rsk_test.go` |
| `op-service/txmgr/txmgr.go` | `queryReceipt` does not count as an RPC error, and logs at debug, a read that failed because its own context was cancelled, as `sendTx` does to the other receipt polls once a tx confirms | `receipt_cancel_rsk_test.go` |
| `op-service/txmgr/metrics/tx_metrics.go` | nil-guarded fee gauges (nil base/blob fee) | `tx_metrics_rsk_test.go` |
| `op-node/rollup/derive/l1_traversal.go` | reorg-aware receipt-fetch `NotFound` handling | `l1_traversal_rsk_test.go` |
| `op-node/rollup/derive/attributes.go` | Karst and Lagoon select the Rootstock bundles through the embedding node’s network check. Without it, both roles use stock bundles | `upgrade_transaction_rsk_test.go` |
| `op-node/rollup/derive/l1_block_info.go` | nil L1 `BaseFee` ⇒ 0 (no panic) | `l1_block_info_rsk_test.go` |
| `op-service/sources/{eth_client,receipts_rpc,types}.go` | pluggable block / header / receipts / tx-hash hooks | `eth_client_rsk_test.go` |
| `op-service/sources/eth_client.go` | by-number / by-label accessors keep the RPC-reported hash (`HeaderBlockInfoTrusted`, RSKIP-92) | `eth_client_rsk_test.go` |
| `op-node/node/node.go` | polls the L1 unsafe head instead of subscribing to new heads, so the L1 hash is the one the RPC reports (RSKIP-92), not one recomputed from the header | none |
| `op-deployer/pkg/deployer/broadcaster` | `TxMgrConfigHook` on `KeyedBroadcasterOpts` | `keyed_rsk_test.go` |
| `op-deployer/pkg/deployer/forge` | `ExtraScriptOpts` on `Client` | `client_rsk_test.go` |
| `op-deployer/pkg/deployer/forge/version.json`, `mise.toml` | forge held at v1.2.3 while upstream moves on | `version_rsk_test.go` |
| `op-deployer/pkg/deployer/pipeline` | `UseRootstockContracts` selects L1 deployment and L2 genesis scripts | `script_selection_rsk_test.go` |
| `op-proposer/contracts/disputegamefactory.go` | `GameExists` factory-slot lookup (`games()`) | `disputegamefactory_rsk_test.go` |
| `op-proposer/proposer/driver.go` | skip proposing when the factory slot is taken | `driver_rsk_test.go` |
| `op-batcher/batcher/driver.go` | optional `DriverSetup.TxGasLimit` hook replaces upstream's Amsterdam-aware `maxFloorDataGas` (nil keeps it) | `driver_rsk_test.go` |

When you add a new RSK divergence, add a row here and an `_rsk_test.go` beside
the code.

### RSK contract test coverage map

Areas are under `packages/contracts-bedrock/`. Tests are in
`packages/contracts-rootstock/test/` unless the cell gives another path.

| Area | RSK divergence | RSK test |
| --- | --- | --- |
| `src/L1/OptimismPortal2.sol` | empty `_onPortalInitialized` and `_checkDeposit` hooks for `RSKOptimismPortal2`; semver `5.11.1` | `RSKDepositCeiling.t.sol` |
| `src/L1/RSKOptimismPortal2.sol`, `interfaces/L1/IRSKOptimismPortal2.sol` | temporary ceiling on native RBTC deposits | `RSKDepositCeiling.t.sol`, `RSKCapUpgrade.t.sol` |
| `src/L2/RSKL2ToL1MessagePasser.sol`, `interfaces/L2/IRSKL2ToL1MessagePasser.sol` | daily RBTC withdrawal budget; zero means the cap is removed for good | `RSKWithdrawalBudget.t.sol`, `RSKWithdrawalBudgetUpgrade.t.sol`, `RSKCapUpgrade.t.sol` |
| `scripts/L2Genesis.s.sol`, `scripts/RSKL2Genesis.s.sol` | `setNativeMessagePasser` hook; `RSKL2Genesis` installs the capped message passer at genesis | `RSKL2Genesis.t.sol` |
| `scripts/deploy/DeployImplementations.s.sol`, `scripts/deploy/RSKDeployImplementations.s.sol` | `portalImplementationName` hook; `RSKDeployImplementations` deploys `RSKOptimismPortal2` | `RSKDepositCeiling.t.sol` deploys through `RSKDeployImplementations` and calls the RSK-only ceiling, so a stock portal fails it, but no test asserts the portal name itself; `op-deployer/pkg/deployer/pipeline/script_selection_rsk_test.go` checks which script op-deployer selects |
| `scripts/deploy/VerifyOPCM.s.sol`, `scripts/deploy/RSKVerifyOPCM.s.sol` | `setUp` is virtual; `RSKVerifyOPCM` checks `RSKOptimismPortal2` as the portal implementation | `packages/contracts-bedrock/test/scripts/RSKVerifyOPCM.t.sol`, `RSKVerifyOPCMPortal.t.sol` |
| `foundry.toml` | lint `deny = "never"` in the default profile | none |

`packages/contracts-rootstock/` is RSK-only: the split deploy under RSK's
per-transaction gas cap. Its `README.md` explains it.

When you change a contract or a forge script under `packages/contracts-bedrock/`,
add a row here.

## CI / workflows

- Every `rsk/**` PR is gated by `rsk-test.yml`: **`go-checks`** — `go build
  ./...`, `go vet ./...` and `golangci-lint run ./...` (which also enforces
  formatting) over the whole module — and **`go-tests`**, the scoped suite
  above. To reproduce `go-checks` or `go-tests` locally, run
  `just build-superchain-go` first: `op-core/superchain/chain.go` embeds a
  gitignored `superchain-configs.zip`, built from the `superchain-registry`
  submodule, so on a fresh checkout every package that imports it (op-node
  included) fails to load — build, vet, lint and test alike. Not
  `just sync-superchain`: that one rewrites the committed `.sha256` and
  rebuilds the Rust artifacts with cargo. Then run `go build ./...`, `go vet ./...` and
  `just lint-go`, plus `./linter/bin/op-golangci-lint fmt` to apply
  formatting. `just lint-go` also runs `go mod tidy -diff`, which CI does not:
  it is stricter than the gate, not a substitute for it. Both lint commands
  need the custom linter binary `just lint-go` builds: `.golangci.yaml`
  enables the `bigint` plugin, and a stock `golangci-lint` refuses the config
  outright.
- A change to a Bedrock contract must commit regenerated snapshots and bump
  the changed contracts' versions (the **`contracts-bedrock`** job in
  `rsk-contracts-test.yml`): run `just snapshots` in
  `packages/contracts-bedrock` with the Foundry from `mise.toml`, and commit.
  That includes an upstream sync: `RSKOptimismPortal2` and
  `RSKL2ToL1MessagePasser` inherit `OptimismPortal2` and
  `L2ToL1MessagePasser`, so a sync that changes a parent changes the RSK
  contract's bytecode and needs its version bumped too.
- **Optional local pre-push hook** catches unformatted Go code before it even
  reaches that gate: `git config core.hooksPath .githooks` enables
  `.githooks/pre-push`, which runs `just fmt-check` (`golangci-lint fmt
  --diff`, non-mutating, same custom binary as above) over only the `.go` files
  the push touches. It reads those files from the working tree, not from the
  commits being pushed, so an uncommitted edit is what gets checked; when the
  two differ it says so, but it stays a convenience rather than a guarantee —
  `go-checks` is the real gate. Not on by
  default — `core.hooksPath` is a per-clone setting, not something a repo can
  force on a contributor.
- RSK-added GitHub Actions workflows live in `.github/workflows/` alongside
  upstream's, **prefixed `rsk-`** — the filename (`rsk-<thing>.yml`) and the
  `name:` field. This flags them as RSK-owned and avoids filename collisions on
  upstream sync (a workflow upstream would call `foo.yml` we add as `rsk-foo.yml`).
- Scope triggers to the RSK branches, e.g. `branches: [rsk/**]`, so upstream's
  `develop`/`main` mirrors aren't affected. No fork workflow runs on tags: the
  fork has no release flow (see *Images and releases*).
- **Pin every third-party action to a full commit SHA**, with the version as a
  trailing comment (`uses: actions/checkout@<sha> # v4`) — never a mutable tag
  (`@v4`, `@main`). A tag can be repointed at malicious code; a commit SHA can't.
  This is supply-chain hygiene and keeps OpenSSF Scorecard's `Pinned-Dependencies`
  check green. Pinning doesn't mean going stale: the Dependabot `github-actions`
  config bumps the SHAs (and their version comments). Resolve a tag to its SHA with
  `gh api repos/<owner>/<repo>/commits/<tag> --jq .sha`.

## Syncing upstream (maintainers)

- `git fetch upstream --tags && git merge <release-tag>` into `rsk/develop`
  (merge commit), resolve `IsRSKChain`-vs-upstream conflicts, then PR into
  `rsk/develop` with the *merge* method.
- Keep `develop` / `main` as mirrors via GitHub "Sync fork" — do not put RSK
  commits on them.

## Commits & signing

- **All commits MUST be GPG-signed.** Unsigned commits show as "Unverified"
  (the org uses vigilant mode). Never create an unsigned commit, and never pass
  `--no-gpg-sign` or `-c commit.gpgsign=false` — do not skip signing.
- Porcelain `git commit` signs automatically here (`commit.gpgsign=true`).
  **Plumbing and APIs do NOT sign**: `git commit-tree`, and the GitHub Contents /
  Git Data APIs, produce *unsigned* commits. If you must use them, sign
  explicitly (`git commit-tree -S …`) or re-sign before pushing. Prefer
  `git commit`.
- When unsure, verify before/after pushing:
  `git log --show-signature -1`, or
  `gh api repos/<owner>/<repo>/commits/<sha> --jq .commit.verification`
  (look for `verified: true`; `reason: unsigned` means signing was skipped).
