package derive

import "math/big"

// WithUpgradeBundleSelector installs the embedding node's L1 check on this builder.
func WithUpgradeBundleSelector(selectBundle func(*big.Int) bool) AttributesBuilderOption {
	return func(b *FetchingAttributesBuilder) {
		if selectBundle != nil {
			b.useRootstockBundle = selectBundle(b.rollupCfg.L1ChainID)
		}
	}
}
