package derive

import "math/big"

// These are the L1 chain IDs recognized by the Rootstock genesis contracts.
func isRootstockL1(id *big.Int) bool {
	if id == nil || !id.IsUint64() {
		return false
	}
	switch id.Uint64() {
	case 30, 31, 33:
		return true
	default:
		return false
	}
}
