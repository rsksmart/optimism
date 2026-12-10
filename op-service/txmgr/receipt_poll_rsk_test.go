package txmgr

// RSK fork coverage for sendTx starting at most one receipt poll loop per tx
// hash (PAYROLLUP-543). Every re-publish of a hash that is already being
// polled (a rebroadcast, a re-publish after a failed fee bump, an "already
// known" reply) used to start one more waitForTx loop. On an L1 that does not
// mine for a while the TransactionReceipt load then grew with every
// re-publish, and behind a shared RPC rate limit it starved the resend that
// would unstick the tx.
//
// This file drives the unexported sendTx and craftTx, so it lives in the
// internal `txmgr` test package (see AGENTS_rsk.md).

import (
	"context"
	"errors"
	"math/big"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/ethereum/go-ethereum/common"
	"github.com/ethereum/go-ethereum/core/txpool"
	"github.com/ethereum/go-ethereum/core/types"
	"github.com/stretchr/testify/require"

	"github.com/ethereum-optimism/optimism/op-service/log"
	"github.com/ethereum-optimism/optimism/op-service/testlog"
	"github.com/ethereum-optimism/optimism/op-service/txmgr/metrics"
)

// rskNeverMinedBackend is a mockBackend that never mines and counts
// TransactionReceipt calls and the hashes it was sent.
type rskNeverMinedBackend struct {
	*mockBackend
	receiptCalls atomic.Int64

	mu     sync.Mutex
	sends  int
	hashes map[common.Hash]struct{}
}

func (b *rskNeverMinedBackend) TransactionReceipt(ctx context.Context, txHash common.Hash) (*types.Receipt, error) {
	b.receiptCalls.Add(1)
	return b.mockBackend.TransactionReceipt(ctx, txHash)
}

func (b *rskNeverMinedBackend) recordSend(tx *types.Transaction) int {
	b.mu.Lock()
	defer b.mu.Unlock()
	b.sends++
	b.hashes[tx.Hash()] = struct{}{}
	return b.sends
}

func (b *rskNeverMinedBackend) publishStats() (sends, hashes int) {
	b.mu.Lock()
	defer b.mu.Unlock()
	return b.sends, len(b.hashes)
}

// TestRSK_SendTx_OneReceiptPollLoopPerHash re-publishes one tx that never
// mines and asserts the TransactionReceipt rate stays at one call per
// ReceiptQueryInterval for each distinct hash, however many times that hash
// was re-published. The bound comes from the measured length of the sample
// window, not the requested one, so a busy runner that oversleeps cannot fail
// a correct single loop.
func TestRSK_SendTx_OneReceiptPollLoopPerHash(t *testing.T) {
	const (
		receiptInterval = 10 * time.Millisecond
		warmup          = 400 * time.Millisecond
		window          = 300 * time.Millisecond
	)

	tests := []struct {
		name string
		// configure sets the re-publish trigger on cfg and returns the
		// SendTransaction reply for the given (1-based) send.
		configure func(cfg *Config) func(send int) error
	}{
		{
			name: "rebroadcast",
			configure: func(cfg *Config) func(int) error {
				cfg.RebroadcastInterval.Store(int64(30 * time.Millisecond))
				cfg.ResubmissionTimeout.Store(int64(time.Hour))
				return func(int) error { return nil }
			},
		},
		{
			name: "rebroadcast answered already known",
			configure: func(cfg *Config) func(int) error {
				cfg.RebroadcastInterval.Store(int64(30 * time.Millisecond))
				cfg.ResubmissionTimeout.Store(int64(time.Hour))
				return func(send int) error {
					if send > 1 {
						return txpool.ErrAlreadyKnown
					}
					return nil
				}
			},
		},
		{
			name: "re-publish after failed fee bump",
			configure: func(cfg *Config) func(int) error {
				cfg.RebroadcastInterval.Store(0)
				cfg.ResubmissionTimeout.Store(int64(30 * time.Millisecond))
				// craftTx prices the tx with the first estimate; every bump
				// after it fails, so publishTx re-publishes the same tx.
				var estimates atomic.Int64
				cfg.GasPriceEstimatorFn = func(ctx context.Context, backend ETHBackend) (*big.Int, *big.Int, *big.Int, error) {
					if estimates.Add(1) > 1 {
						return nil, nil, nil, errors.New("rsk: fee estimate unavailable")
					}
					return DefaultGasPriceEstimatorFn(ctx, backend)
				}
				return func(int) error { return nil }
			},
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			cfg := configWithNumConfs(1)
			cfg.ReceiptQueryInterval = receiptInterval
			reply := tt.configure(cfg)

			backend := &rskNeverMinedBackend{
				mockBackend: newMockBackend(newGasPricer(3)),
				hashes:      make(map[common.Hash]struct{}),
			}
			backend.setTxSender(func(_ context.Context, tx *types.Transaction) error {
				return reply(backend.recordSend(tx))
			})
			cfg.Backend = backend
			mgr, err := NewSimpleTxManagerFromConfig("TEST", testlog.Logger(t, log.LevelCrit), &metrics.NoopTxMetrics{}, cfg)
			require.NoError(t, err)

			tx, err := mgr.craftTx(context.Background(), TxCandidate{
				To:       &common.Address{0x42},
				TxData:   []byte{0x00, 0x01, 0x02},
				GasLimit: 1337,
			})
			require.NoError(t, err)

			ctx, cancel := context.WithCancel(context.Background())
			done := make(chan error, 1)
			go func() {
				_, err := mgr.sendTx(ctx, tx)
				done <- err
			}()

			time.Sleep(warmup)
			start := time.Now()
			before := backend.receiptCalls.Load()
			time.Sleep(window)
			calls := backend.receiptCalls.Load() - before
			elapsed := time.Since(start)
			cancel()
			require.ErrorIs(t, <-done, context.Canceled)

			sends, hashes := backend.publishStats()
			// The window spans at most this many ticks of one loop's ticker.
			intervals := int64(elapsed/receiptInterval) + 1
			t.Logf("publishes=%d distinct hashes=%d receipt calls=%d over %v (%d intervals, %.1f per interval)",
				sends, hashes, calls, elapsed, intervals, float64(calls)/float64(intervals))

			require.GreaterOrEqual(t, sends, 3, "the scenario must re-publish the tx")
			require.Equal(t, 1, hashes, "every re-publish must reuse the hash")
			// waitMined polls only on a tick and a ticker holds at most one
			// undelivered tick, so one loop polls at most once per tick in the
			// window, plus two for ticks from before it: one already received
			// whose poll had not started, and one still pending.
			require.LessOrEqual(t, calls, int64(hashes)*(intervals+2),
				"receipt polls must not grow with re-publishes of the same hash")
		})
	}
}
