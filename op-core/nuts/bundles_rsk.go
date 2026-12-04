package nuts

import _ "embed"

// RootstockKarstNUTBundleJSON preserves the installed native withdrawal budget at Karst.
//
//go:embed bundles/rootstock/karst_nut_bundle.json
var RootstockKarstNUTBundleJSON []byte

// RootstockLagoonNUTBundleJSON preserves the installed native withdrawal budget at Lagoon.
//
//go:embed bundles/rootstock/lagoon_nut_bundle.json
var RootstockLagoonNUTBundleJSON []byte
