//! Check the full encoded deposit list against the same vectors as op-node.
use alloy_primitives::{Bytes, keccak256};
use kona_hardforks::{Hardfork, Hardforks};
use serde_json::Value;

#[test]
fn rootstock_activation_deposits_match_op_node() {
    let vectors: Value = serde_json::from_str(include_str!(
        "../../../../../../op-core/nuts/bundles/rootstock/activation-hashes.json"
    ))
    .unwrap();
    for (chain_id, network) in
        [(1, "stock"), (30, "rootstock"), (31, "rootstock"), (33, "rootstock")]
    {
        let karst = Hardforks::KARST.txs_for_l1(chain_id);
        let lagoon: Vec<_> = Hardforks::LAGOON.txs_for_l1(chain_id, false).collect();
        let wrapped: Vec<_> = Hardforks::LAGOON.txs_for_l1(chain_id, true).collect();
        assert_eq!(&wrapped[1..wrapped.len() - 1], lagoon.as_slice());
        let stock_wrapped: Vec<_> = Hardforks::LAGOON.txs().collect();
        assert_eq!(wrapped.first(), stock_wrapped.first());
        assert_eq!(wrapped.last(), stock_wrapped.last());
        for (fork, txs) in [("karst", karst), ("lagoon", lagoon)] {
            let encoded: Vec<_> = txs.iter().flat_map(Bytes::as_ref).copied().collect();
            assert_eq!(keccak256(encoded).to_string(), vectors[fork][network].as_str().unwrap());
        }
    }
}
