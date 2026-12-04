package derive

import (
	"math/big"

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

// WithUpgradeBundleSelector installs the embedding node's L1 check on this builder.
func WithUpgradeBundleSelector(selectBundle func(*big.Int) bool) AttributesBuilderOption {
	return func(b *FetchingAttributesBuilder) {
		if selectBundle != nil {
			b.useRootstockBundle = selectBundle(b.rollupCfg.L1ChainID)
		}
	}
}
