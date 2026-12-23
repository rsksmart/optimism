# contracts-rootstock — RSK-side Solidity carry-on

Out-of-tree Solidity carry-on for deploying OP Stack chains to Rootstock
(RSK). Lives outside `packages/contracts-bedrock/` so the upstream
contracts package stays close to its release-tag content and our changes
remain a thin, traceable add-on.

This package exists for one reason: **deploying an OP Chain under RSKj's
RSKIP144 6.8 M per-tx sublist gas cap.** Upstream's monolithic
`OPCMv2.deploy(config)` call requires ~10 M gas in a single transaction
and therefore can never land on RSK regardless of how the L1 block gas
limit is configured.

## What's here

```
contracts-rootstock/
├── README.md                           # this file
├── PLAN.md                             # design rationale, gas budget, EIP-170 tradeoffs
├── DEPLOY.md                           # how to deploy a fresh OP Chain to RSK using only Forge
├── foundry.toml                        # remappings into contracts-bedrock
├── contracts/
│   └── RSKOPCMSplitter.sol             # 8-stage splitter (the on-chain helper)
└── script/
    └── RSKDeployOPChain.s.sol          # Forge driver: runSplit(input)
```

The splitter inherits `OPContractsManagerUtilsCaller` so it picks up
*all* of upstream's per-step primitives (`_loadOrDeployProxy`, `_upgrade`,
`_makeGameArgs`, the StorageSetter dance, the L1StandardBridge ChugSplash
quirk, downgrade-protection checks) at near-zero bytecode cost. The only
upstream code we duplicate is the orchestration body of
`_loadChainContracts` and `_apply`, sliced into 7 stages that each fit
under 6.8 M gas.

## Quick start

To deploy a chain to a running RSK L1, see **[`DEPLOY.md`](./DEPLOY.md)**
for the Forge-only runbook.

If you have the parent rollup repository, you can use
`cmd/deploy-rollup` to automate everything end-to-end (including the
runtime configs `genesis.json` and `rollup.json` that this package
alone can't produce).

## Bedrock gas tests

Keep Forge 1.2.3 for RSK deployment and the tests in this package. Bedrock v9
uses `vm.lastFrameGas()` to check transaction and state gas. Run those checks
with upstream Forge 1.8.3 in a separate shell, from `packages/contracts-bedrock`:

```sh
just build-go-ffi
FOUNDRY_HARDFORK=amsterdam forge test \
  --match-path 'test/{L1/opcm/OPContractsManagerV2,universal/BenchmarkTest}.t.sol' \
  --match-test 'test_(setL1BlockValuesEcotone_benchmark|deploy_succeeds|deploy_superCannonKonaGameEnabled_succeeds|migrate_succeeds|batchUpgrade_multipleChains_succeeds)\('
```

The single-chain upgrade check needs a mainnet or Sepolia fork. With
`ETH_RPC_URL` set, run `just test-upgrade --match-contract OPContractsManagerV2_Upgrade_Test --match-test test_upgrade_succeeds`.

## Compatibility note

CREATE2 addresses for the deployed proxies will **differ** from what
`OPCMv2.deploy()` would have produced on Ethereum L1, because
`Blueprint.deployFrom` uses `address(this)` as the CREATE2 deployer and
our splitter's address is not OPCMv2's. This is purely cosmetic — the
addresses are still consistent across all RSK deployments because the
splitter is the deployer in all cases.
