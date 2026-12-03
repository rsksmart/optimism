package derive

import (
	"math/big"

	"github.com/ethereum-optimism/optimism/op-service/bigs"
)

// These are the L1 chain IDs recognized by the Rootstock genesis contracts.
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
