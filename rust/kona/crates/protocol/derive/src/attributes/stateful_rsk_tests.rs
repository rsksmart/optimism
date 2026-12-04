#[tokio::test]
async fn test_rsk_payload_uses_configured_l1_for_upgrade_transactions() {
    let vectors: serde_json::Value = serde_json::from_str(include_str!(
        "../../../../../../../op-core/nuts/bundles/rootstock/activation-hashes.json"
    ))
    .unwrap();

    for (chain_id, network) in [(30, "rootstock"), (1, "stock")] {
        for fork in ["karst", "lagoon"] {
            let mut hardforks = hardforks_lagoon_at_102();
            if fork == "karst" {
                hardforks.karst_time = Some(102);
                hardforks.lagoon_time = None;
            }
            let cfg = Arc::new(RollupConfig {
                l1_chain_id: chain_id,
                block_time: 2,
                hardforks,
                ..Default::default()
            });
            let mut fetcher = TestSystemConfigL2Fetcher::default();
            fetcher.insert(B256::ZERO, SystemConfig::default());
            let mut provider = TestChainProvider::default();
            let header = Header { timestamp: 100, ..Default::default() };
            let hash = header.hash_slow();
            provider.insert_header(hash, header);
            let mut builder = StatefulAttributesBuilder::new(
                cfg,
                Arc::new(L1Config::sepolia().into()),
                fetcher,
                provider,
                Some(build_interop_dep_set(1)),
            );
            let epoch = BlockNumHash { hash, number: 1 };
            let parent = L2BlockInfo {
                block_info: BlockInfo {
                    hash: B256::ZERO,
                    number: 1,
                    timestamp: 100,
                    parent_hash: hash,
                },
                l1_origin: epoch,
                seq_num: 0,
            };
            let payload = builder.prepare_payload_attributes(parent, epoch).await.unwrap();
            let transactions = payload.transactions.unwrap();
            let encoded: Vec<_> =
                transactions[1..].iter().flat_map(Bytes::as_ref).copied().collect();
            assert_eq!(
                alloy_primitives::keccak256(encoded).to_string(),
                vectors[fork][network].as_str().unwrap(),
                "{fork} activation for L1 chain {chain_id}"
            );
        }
    }
}
