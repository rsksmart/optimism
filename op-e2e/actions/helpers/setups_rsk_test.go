package helpers_test

import (
	"math/big"
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/ethereum-optimism/optimism/op-e2e/actions/helpers"
	"github.com/ethereum-optimism/optimism/op-e2e/e2eutils"
	"github.com/ethereum-optimism/optimism/op-node/rollup/derive"
	"github.com/ethereum-optimism/optimism/op-service/log"
	"github.com/ethereum-optimism/optimism/op-service/testlog"
)

func TestRSK_SetupSequencerTestForwardsBundleSelector(gt *testing.T) {
	t := helpers.NewDefaultTesting(gt)
	dp := e2eutils.MakeDeployParams(t, helpers.DefaultRollupTestParams())
	sd := e2eutils.Setup(t, dp, helpers.DefaultAlloc)
	calls := 0
	selector := derive.WithUpgradeBundleSelector(func(id *big.Int) bool {
		require.Equal(gt, sd.RollupCfg.L1ChainID, id)
		calls++
		return true
	})

	helpers.SetupSequencerTest(t, sd, testlog.Logger(t, log.LevelDebug),
		helpers.WithVerifierOpts(helpers.WithAttributesBuilderOptions(selector)))
	require.Equal(gt, 2, calls)
}
