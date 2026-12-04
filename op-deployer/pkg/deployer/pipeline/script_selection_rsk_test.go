package pipeline_test

import (
	"bytes"
	"io/fs"
	"log/slog"
	"strings"
	"testing"
	"testing/fstest"

	"github.com/ethereum/go-ethereum/common"
	"github.com/stretchr/testify/require"

	"github.com/ethereum-optimism/optimism/op-chain-ops/addresses"
	"github.com/ethereum-optimism/optimism/op-deployer/pkg/deployer/artifacts"
	"github.com/ethereum-optimism/optimism/op-deployer/pkg/deployer/forge"
	"github.com/ethereum-optimism/optimism/op-deployer/pkg/deployer/pipeline"
	"github.com/ethereum-optimism/optimism/op-deployer/pkg/deployer/state"
	"github.com/ethereum-optimism/optimism/op-service/testlog"
)

func TestRSK_ScriptSelection(t *testing.T) {
	for _, tc := range []struct {
		name                  string
		useRootstock          bool
		implementationsTarget string
		genesisArtifact       string
	}{
		{"stock", false, "scripts/deploy/DeployImplementations.s.sol:DeployImplementations", "L2Genesis.s.sol/L2Genesis.json"},
		{"rootstock", true, "scripts/deploy/RSKDeployImplementations.s.sol:RSKDeployImplementations", "RSKL2Genesis.s.sol/RSKL2Genesis.json"},
	} {
		t.Run(tc.name+"/implementations", func(t *testing.T) {
			// Capture the arguments the deployer sends to Forge without broadcasting anything.
			var argv bytes.Buffer
			client := forge.NewClient(forge.StaticBinary("/bin/echo"))
			client.Stdout = &argv
			env := &pipeline.Env{
				Logger:                testlog.Logger(t, slog.LevelDebug),
				Context:               t.Context(),
				UseForge:              true,
				UseRootstockContracts: tc.useRootstock,
				ForgeClient:           client,
				L1RPCUrl:              "http://unused.invalid",
				PrivateKey:            "unused",
			}
			st := &state.State{
				SuperchainDeployment: &addresses.SuperchainContracts{},
				SuperchainRoles:      &addresses.SuperchainRoles{},
			}
			err := pipeline.DeployImplementations(env, &state.Intent{}, st)
			require.Error(t, err, "echo does not produce a Forge deployment result")
			require.Contains(t, strings.Fields(argv.String()), tc.implementationsTarget)
		})

		t.Run(tc.name+"/genesis", func(t *testing.T) {
			env := &pipeline.Env{
				Logger:                testlog.Logger(t, slog.LevelDebug),
				UseRootstockContracts: tc.useRootstock,
			}
			chainID := common.Hash{1}
			intent := &state.Intent{Chains: []*state.ChainIntent{{ID: chainID}}}
			st := &state.State{Chains: []*state.ChainState{{ID: chainID}}}

			// An empty artifact directory exposes the exact file requested by the script host.
			err := pipeline.GenerateL2Genesis(env, intent, artifacts.Bundle{L2: fstest.MapFS{}}, st, chainID)
			var missing *fs.PathError
			require.ErrorAs(t, err, &missing)
			require.ErrorIs(t, err, fs.ErrNotExist)
			require.Equal(t, tc.genesisArtifact, missing.Path)
		})
	}
}
