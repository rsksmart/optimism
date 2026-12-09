package derive

import (
	"bytes"
	"encoding/json"
	"math/big"
	"math/rand"
	"os"
	"testing"

	"github.com/ethereum-optimism/optimism/op-core/forks"
	"github.com/ethereum-optimism/optimism/op-core/interop/depset"
	"github.com/ethereum-optimism/optimism/op-node/rollup"
	"github.com/ethereum-optimism/optimism/op-service/eth"
	"github.com/ethereum-optimism/optimism/op-service/log"
	"github.com/ethereum-optimism/optimism/op-service/testutils"
	"github.com/ethereum/go-ethereum/crypto"
	"github.com/ethereum/go-ethereum/params"
	"github.com/stretchr/testify/require"
)

func TestRSK_CapUpgradeBundles(t *testing.T) {
	for _, fork := range []forks.Name{forks.Karst, forks.Lagoon} {
		stock, err := nutBundleForFork(fork, false)
		require.NoError(t, err)
		rsk, err := nutBundleForFork(fork, true)
		require.NoError(t, err)
		require.Len(t, rsk.Transactions, len(stock.Transactions))
		var changes []string
		for i, original := range stock.Transactions {
			actual := rsk.Transactions[i]
			if !bytes.Equal(original.Data, actual.Data) {
				changes = append(changes, original.Intent)
				actual.Data = original.Data
			}
			require.Equal(t, original, actual)
		}
		require.Equal(t, []string{"Deploy L2ContractsManager Implementation", "L2ProxyAdmin Upgrade Predeploys"}, changes)
	}
}

func TestRSK_CapUpgradeActivation(t *testing.T) {
	data, err := os.ReadFile("../../../op-core/nuts/bundles/rootstock/activation-hashes.json")
	require.NoError(t, err)
	var vectors map[forks.Name]struct {
		Stock     string
		Rootstock string
	}
	require.NoError(t, json.Unmarshal(data, &vectors))
	selectCustom := WithUpgradeBundleSelector(func(id *big.Int) bool { return id.Cmp(big.NewInt(31337)) == 0 })
	for _, fork := range []forks.Name{forks.Karst, forks.Lagoon} {
		for _, tc := range []struct {
			name      string
			chainID   int64
			opts      []AttributesBuilderOption
			rootstock bool
		}{
			{"stock-default", 30, nil, false},
			{"nil-selector", 30, []AttributesBuilderOption{WithUpgradeBundleSelector(nil)}, false},
			{"selected", 31337, []AttributesBuilderOption{selectCustom}, true},
			{"unselected", 30, []AttributesBuilderOption{selectCustom}, false},
		} {
			for _, role := range []string{"sequencer", "verifier"} {
				t.Run(string(fork)+"/"+tc.name+"/"+role, func(t *testing.T) {
					payload := rskActivationPayload(t, fork, tc.chainID, role, tc.opts...)
					txs, gas, err := upgradeTransactions(fork, tc.rootstock)
					require.NoError(t, err)
					require.Equal(t, txs, payload.Transactions[1:])
					wantGas, err := UpgradeGas(fork)
					require.NoError(t, err)
					require.Equal(t, wantGas, gas)
					var encoded bytes.Buffer
					for _, tx := range payload.Transactions[1:] {
						encoded.Write(tx)
					}
					want := vectors[fork].Stock
					if tc.rootstock {
						want = vectors[fork].Rootstock
					}
					require.Equal(t, want, crypto.Keccak256Hash(encoded.Bytes()).Hex())
				})
			}
		}
	}
}

func rskActivationPayload(t *testing.T, fork forks.Name, chainID int64, role string, opts ...AttributesBuilderOption) *eth.PayloadAttributes {
	t.Helper()
	cfg := &rollup.Config{BlockTime: 2, L1ChainID: big.NewInt(chainID), L2ChainID: big.NewInt(584)}
	activation := uint64(1000)
	cfg.ActivateAtGenesis(forks.Prev(fork))
	if fork == forks.Karst {
		cfg.KarstTime = &activation
	} else {
		cfg.LagoonTime = &activation
	}
	deps, err := depset.NewStaticConfigDependencySet(map[eth.ChainID]*depset.StaticConfigDependency{
		eth.ChainIDFromUInt64(584): {},
	})
	require.NoError(t, err)
	rng := rand.New(rand.NewSource(42))
	parent := testutils.RandomL2BlockRef(rng)
	parent.Time = activation - cfg.BlockTime
	info := testutils.RandomBlockInfo(rng)
	info.InfoParentHash, info.InfoNum, info.InfoTime = parent.L1Origin.Hash, parent.L1Origin.Number+1, parent.Time
	l1 := &testutils.MockL1Source{}
	l1.ExpectFetchReceipts(info.Hash(), info, nil, nil)
	l2 := &testutils.MockL2Client{}
	l2.ExpectSystemConfigByL2Hash(parent.Hash, eth.SystemConfig{}, nil)
	var builder AttributesBuilder
	if role == "verifier" {
		pipeline := NewDerivationPipeline(log.New(), cfg, deps, l1, nil, nil, l2, nil, params.MergedTestChainConfig, opts...)
		builder = pipeline.attrib.builder
	} else {
		builder = NewFetchingAttributesBuilder(cfg, params.MergedTestChainConfig, deps, l1, l2, opts...)
	}
	attrs, err := builder.PreparePayloadAttributes(t.Context(), parent, info.ID())
	require.NoError(t, err)
	return attrs
}
