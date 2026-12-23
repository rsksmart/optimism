package txmgr

// RSK fork coverage for queryReceipt not counting a read that was cut short
// by the cancellation of its own context as an RPC error. sendTx starts one
// receipt poll loop per published hash, so after a fee bump two loops poll.
// When one of them confirms its tx, sendTx returns and cancels the context
// they share, and a read the other loop still had in flight fails with
// context.Canceled. Nothing went wrong with the RPC: nobody wants that answer
// any more.
//
// This file drives the unexported sendTx and queryReceipt, so it lives in the
// internal `txmgr` test package (see AGENTS_rsk.md).

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"math/big"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/ethereum/go-ethereum"
	"github.com/ethereum/go-ethereum/common"
	"github.com/ethereum/go-ethereum/core/types"
	"github.com/stretchr/testify/require"

	"github.com/ethereum-optimism/optimism/op-service/log"
	"github.com/ethereum-optimism/optimism/op-service/testlog"
	"github.com/ethereum-optimism/optimism/op-service/txmgr/metrics"
)

// rskRPCErrorCounter is a TxMetricer that counts RPCError calls.
type rskRPCErrorCounter struct {
	metrics.NoopTxMetrics
	rpcErrors atomic.Int64
}

func (m *rskRPCErrorCounter) RPCError() { m.rpcErrors.Add(1) }

// rskRead names one of the three reads queryReceipt makes, with the message
// and level it logs when the read fails.
type rskRead struct {
	name      string
	failMsg   string
	failLvl   slog.Level
	cancelMsg string
}

var rskReads = []rskRead{
	{name: "receipt", failMsg: "Receipt retrieval failed", failLvl: log.LevelInfo, cancelMsg: "Receipt retrieval canceled"},
	{name: "tip", failMsg: "Unable to fetch tip", failLvl: log.LevelError, cancelMsg: "Tip fetch canceled"},
	{name: "blob base fee", failMsg: "Unable to fetch blob base fee", failLvl: log.LevelWarn, cancelMsg: "Blob base fee fetch canceled"},
}

// rskFailReadBackend is a mockBackend that answers an unmined hash with
// ethereum.NotFound, as a node does, and fails one read of the queryReceipt
// calls for one hash with fail. It ties the tip and blob base fee reads to
// that hash through the context: queryReceipt passes the same one to all
// three reads.
type rskFailReadBackend struct {
	*mockBackend
	read string
	fail func(ctx context.Context) error

	mu      sync.Mutex
	target  common.Hash
	armed   bool
	readCtx context.Context
}

func (b *rskFailReadBackend) arm(txHash common.Hash) {
	b.mu.Lock()
	defer b.mu.Unlock()
	b.target, b.armed = txHash, true
}

// failing reports whether the given read on ctx is the one to fail.
func (b *rskFailReadBackend) failing(ctx context.Context, read string) bool {
	b.mu.Lock()
	defer b.mu.Unlock()
	return b.read == read && b.readCtx == ctx
}

func (b *rskFailReadBackend) TransactionReceipt(ctx context.Context, txHash common.Hash) (*types.Receipt, error) {
	b.mu.Lock()
	if b.armed && txHash == b.target {
		b.readCtx = ctx
	}
	b.mu.Unlock()
	if b.failing(ctx, "receipt") {
		return nil, b.fail(ctx)
	}
	receipt, err := b.mockBackend.TransactionReceipt(ctx, txHash)
	if receipt == nil && err == nil {
		return nil, ethereum.NotFound
	}
	return receipt, err
}

func (b *rskFailReadBackend) HeaderByNumber(ctx context.Context, number *big.Int) (*types.Header, error) {
	if b.failing(ctx, "tip") {
		return nil, b.fail(ctx)
	}
	return b.mockBackend.HeaderByNumber(ctx, number)
}

func (b *rskFailReadBackend) BlobBaseFee(ctx context.Context) (*big.Int, error) {
	if b.failing(ctx, "blob base fee") {
		return nil, b.fail(ctx)
	}
	return b.mockBackend.BlobBaseFee(ctx)
}

// rskRequireLoggedAt asserts that msg was logged, and only at lvl.
func rskRequireLoggedAt(t *testing.T, logs *testlog.CapturingHandler, msg string, lvl slog.Level) {
	t.Helper()
	records := logs.FindLogs(testlog.NewMessageFilter(msg))
	require.NotEmpty(t, records, "expected log %q", msg)
	for _, r := range records {
		require.Equal(t, lvl, r.Record.Level, "log %q", msg)
	}
}

// TestRSK_SendTx_CanceledReadOfReplacedTxIsNotAnRPCError reproduces the case
// end to end on sendTx: a fee bump leaves two receipt poll loops, the bumped
// tx confirms while the loop of the first tx is in the middle of a read, and
// sendTx cancels that read on its way out. The cancelled read must not count
// as an RPC error nor log above debug.
func TestRSK_SendTx_CanceledReadOfReplacedTxIsNotAnRPCError(t *testing.T) {
	for _, read := range rskReads {
		t.Run(read.name, func(t *testing.T) {
			cfg := configWithNumConfs(1)
			cfg.ReceiptQueryInterval = 10 * time.Millisecond
			cfg.RebroadcastInterval.Store(0)
			cfg.ResubmissionTimeout.Store(int64(30 * time.Millisecond))
			backend := &rskFailReadBackend{mockBackend: newMockBackend(newGasPricer(3)), read: read.name}
			cfg.Backend = backend

			var (
				mu    sync.Mutex
				first *types.Transaction
				// bumped holds every tx sent with another hash than first.
				bumped []*types.Transaction
			)
			// The read stays in flight until sendTx cancels it, and returns
			// what an RPC client returns then: the context's error. Once it
			// is in flight, the fee-bumped txs get mined.
			var stalls atomic.Int64
			backend.fail = func(ctx context.Context) error {
				if stalls.Add(1) == 1 {
					mu.Lock()
					for _, tx := range bumped {
						txHash := tx.Hash()
						backend.mine(&txHash, tx.GasFeeCap(), nil)
					}
					mu.Unlock()
				}
				<-ctx.Done()
				return ctx.Err()
			}
			backend.setTxSender(func(_ context.Context, tx *types.Transaction) error {
				mu.Lock()
				defer mu.Unlock()
				if first == nil {
					first = tx
					// The tip and blob base fee reads only fail once the
					// first tx has a receipt, so arm them before its loop
					// starts: armed later, a poll could miss the hook
					// and confirm the first tx with its new receipt.
					if read.name != "receipt" {
						backend.arm(tx.Hash())
					}
					return nil
				}
				// A failed fee bump re-publishes the same tx.
				if tx.Hash() == first.Hash() {
					return nil
				}
				bumped = append(bumped, tx)
				if len(bumped) == 1 {
					// The fee bump is out, so the first tx now has its
					// own loop beside the bumped one's. A receipt read
					// fails from now on; a tip or blob base fee read
					// gets there once the first tx has a receipt.
					firstHash := first.Hash()
					if read.name == "receipt" {
						backend.arm(firstHash)
					} else {
						backend.mine(&firstHash, first.GasFeeCap(), nil)
					}
				}
				return nil
			})

			metr := &rskRPCErrorCounter{}
			logger, logs := testlog.CaptureLogger(t, log.LevelDebug)
			mgr, err := NewSimpleTxManagerFromConfig("TEST", logger, metr, cfg)
			require.NoError(t, err)

			tx, err := mgr.craftTx(context.Background(), TxCandidate{
				To:       &common.Address{0x42},
				TxData:   []byte{0x00, 0x01, 0x02},
				GasLimit: 1337,
			})
			require.NoError(t, err)

			ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
			defer cancel()
			receipt, err := mgr.sendTx(ctx, tx)
			require.NoError(t, err)
			// waitMined can still poll once after the cancel, since its
			// select picks at random between a tick and ctx.Done; that read
			// fails at once on the cancelled context.
			require.GreaterOrEqual(t, stalls.Load(), int64(1), "the first tx's loop never reached the read")

			mu.Lock()
			require.NotEqual(t, first.Hash(), receipt.TxHash, "a fee-bumped tx must confirm, not the first one")
			mu.Unlock()
			// sendTx waits for its loops before it returns, so every read
			// has been counted by now.
			require.Zero(t, metr.rpcErrors.Load(), "a read cancelled by sendTx is not an RPC error")
			require.Nil(t, logs.FindLog(testlog.NewMessageFilter(read.failMsg)), "a cancelled read must not log %q", read.failMsg)
			rskRequireLoggedAt(t, logs, read.cancelMsg, log.LevelDebug)
		})
	}
}

// TestRSK_QueryReceipt_FailedReadIsAnRPCError checks every read of
// queryReceipt against each way it can fail: only a read whose own context
// was cancelled, and that returned that cancellation, is left uncounted. A
// timeout is a slow node, and an error that only says "context canceled" came
// from somewhere else.
func TestRSK_QueryReceipt_FailedReadIsAnRPCError(t *testing.T) {
	const networkTimeout = 50 * time.Millisecond

	tests := []struct {
		name string
		// parent returns the context queryReceipt gets, and a function the
		// read calls when it starts.
		parent  func(t *testing.T) (context.Context, func())
		fail    func(ctx context.Context) error
		counted bool
	}{
		{
			name: "our context is cancelled during the read",
			parent: func(t *testing.T) (context.Context, func()) {
				ctx, cancel := context.WithCancel(context.Background())
				t.Cleanup(cancel)
				return ctx, cancel
			},
			fail: func(ctx context.Context) error {
				<-ctx.Done()
				return ctx.Err()
			},
			counted: false,
		},
		{
			name: "our context is cancelled during the read, wrapped by the client",
			parent: func(t *testing.T) (context.Context, func()) {
				ctx, cancel := context.WithCancel(context.Background())
				t.Cleanup(cancel)
				return ctx, cancel
			},
			fail: func(ctx context.Context) error {
				<-ctx.Done()
				return fmt.Errorf("Post \"http://l1\": %w", ctx.Err())
			},
			counted: false,
		},
		{
			name: "network timeout",
			parent: func(t *testing.T) (context.Context, func()) {
				return context.Background(), func() {}
			},
			fail: func(ctx context.Context) error {
				<-ctx.Done()
				return ctx.Err()
			},
			counted: true,
		},
		{
			name: "deadline of our context",
			parent: func(t *testing.T) (context.Context, func()) {
				ctx, cancel := context.WithTimeout(context.Background(), networkTimeout/2)
				t.Cleanup(cancel)
				return ctx, func() {}
			},
			fail: func(ctx context.Context) error {
				<-ctx.Done()
				return ctx.Err()
			},
			counted: true,
		},
		{
			name: "server error that says context canceled",
			parent: func(t *testing.T) (context.Context, func()) {
				return context.Background(), func() {}
			},
			fail: func(context.Context) error {
				return errors.New("context canceled")
			},
			counted: true,
		},
		{
			name: "server error with matching text after local cancellation",
			parent: func(t *testing.T) (context.Context, func()) {
				ctx, cancel := context.WithCancel(context.Background())
				t.Cleanup(cancel)
				return ctx, cancel
			},
			fail: func(ctx context.Context) error {
				<-ctx.Done()
				return errors.New("context canceled")
			},
			counted: true,
		},
		{
			name: "cancellation error while our context is live",
			parent: func(t *testing.T) (context.Context, func()) {
				return context.Background(), func() {}
			},
			fail: func(context.Context) error {
				return fmt.Errorf("rsk: %w", context.Canceled)
			},
			counted: true,
		},
	}

	for _, read := range rskReads {
		for _, tt := range tests {
			t.Run(read.name+"/"+tt.name, func(t *testing.T) {
				cfg := configWithNumConfs(1)
				cfg.NetworkTimeout = networkTimeout
				backend := &rskFailReadBackend{mockBackend: newMockBackend(newGasPricer(3)), read: read.name}
				cfg.Backend = backend
				metr := &rskRPCErrorCounter{}
				logger, logs := testlog.CaptureLogger(t, log.LevelDebug)
				mgr, err := NewSimpleTxManagerFromConfig("TEST", logger, metr, cfg)
				require.NoError(t, err)

				txHash := common.Hash{0x61, 0x4}
				backend.mine(&txHash, big.NewInt(1), nil)
				backend.arm(txHash)
				ctx, startRead := tt.parent(t)
				backend.fail = func(ctx context.Context) error {
					startRead()
					return tt.fail(ctx)
				}

				mgr.queryReceipt(ctx, txHash, testSendState())

				if tt.counted {
					require.EqualValues(t, 1, metr.rpcErrors.Load())
					rskRequireLoggedAt(t, logs, read.failMsg, read.failLvl)
					require.Nil(t, logs.FindLog(testlog.NewMessageFilter(read.cancelMsg)))
				} else {
					require.Zero(t, metr.rpcErrors.Load())
					rskRequireLoggedAt(t, logs, read.cancelMsg, log.LevelDebug)
					require.Nil(t, logs.FindLog(testlog.NewMessageFilter(read.failMsg)))
				}
			})
		}
	}
}
