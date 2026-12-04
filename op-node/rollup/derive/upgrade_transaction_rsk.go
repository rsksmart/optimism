package derive

import (
	"math/big"

	"github.com/ethereum-optimism/optimism/op-node/rollup"
	"github.com/ethereum-optimism/optimism/op-service/bigs"
)

// isRootstockL1 selects the Rootstock Karst and Lagoon upgrade bundles.
func isRootstockL1(id *big.Int) bool {
	if id == nil || !id.IsUint64() {
		return false
	}
	switch bigs.Uint64Strict(id) {
	case 30, 31, 33:
		return true
	default:
		return false
	}
}

func useRootstockUpgradeBundle(cfg *rollup.Config) bool {
	if cfg.UseRootstockUpgradeBundle != nil {
		return cfg.UseRootstockUpgradeBundle(cfg.L1ChainID)
	}
	return isRootstockL1(cfg.L1ChainID)
}
