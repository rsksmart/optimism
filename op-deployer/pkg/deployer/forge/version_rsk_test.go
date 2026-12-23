package forge_test

// RSK fork coverage for the forge version op-deployer downloads (version.json).
//
// The fork holds forge at v1.2.3 while upstream moves on (v1.8.3 at
// op-contracts/v9.0.0). An upstream sync merges version.json and mise.toml
// without a conflict, so this test is what catches a sync that silently takes
// upstream's forge. See AGENTS_rsk.md for the _rsk_test.go / TestRSK_ convention.

import (
	"strings"
	"testing"

	"github.com/BurntSushi/toml"
	"github.com/stretchr/testify/require"

	"github.com/ethereum-optimism/optimism/op-deployer/pkg/deployer/forge"
)

const rskPinnedForgeVersion = "v1.2.3"

func TestRSK_ForgeVersionPinned(t *testing.T) {
	require.Equal(t, rskPinnedForgeVersion, forge.StandardVersion)

	// mise.toml pins the forge, cast and anvil that CI and local builds use;
	// they must match the forge op-deployer downloads.
	var mise struct {
		Tools map[string]any `toml:"tools"`
	}
	_, err := toml.DecodeFile("../../../../mise.toml", &mise)
	require.NoError(t, err)
	for _, tool := range []string{"forge", "cast", "anvil"} {
		require.Equal(t, strings.TrimPrefix(rskPinnedForgeVersion, "v"), mise.Tools[tool], "mise.toml %s pin", tool)
	}
}
