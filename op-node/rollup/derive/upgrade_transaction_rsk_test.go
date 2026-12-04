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
	for _, fork := range []forks.Name{forks.Karst, forks.Lagoon} {
		for _, chainID := range []int64{30, 31, 33, 1, 31337} {
			cfg := &rollup.Config{BlockTime: 2, L1ChainID: big.NewInt(chainID), L2ChainID: big.NewInt(584)}
			var selector func(*big.Int) bool
			if chainID == 31337 {
				// Use a test-only ID to distinguish the hook from the built-in selector.
				selector = func(id *big.Int) bool { return id.Cmp(big.NewInt(31337)) == 0 }
			}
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
			builder := NewFetchingAttributesBuilder(cfg, params.MergedTestChainConfig, deps, l1, l2, WithUpgradeBundleSelector(selector))
			attrs, err := builder.PreparePayloadAttributes(t.Context(), parent, info.ID())
			require.NoError(t, err)
			txs, gas, err := upgradeTransactions(fork, chainID != 1)
			require.NoError(t, err)
			require.Equal(t, txs, attrs.Transactions[1:])
			wantGas, err := UpgradeGas(fork)
			require.NoError(t, err)
			require.Equal(t, wantGas, gas)
			var encoded bytes.Buffer
			for _, tx := range txs {
				encoded.Write(tx)
			}
			want := vectors[fork].Stock
			if chainID != 1 {
				want = vectors[fork].Rootstock
			}
			require.Equal(t, want, crypto.Keccak256Hash(encoded.Bytes()).Hex(), "L1 %d, %s", chainID, fork)
		}
	}
	oversized := new(big.Int).Lsh(big.NewInt(1), 64)
	require.False(t, isRootstockL1(oversized.Add(oversized, big.NewInt(31))))
}
