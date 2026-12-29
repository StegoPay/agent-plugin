---
name: stegopay
description: Add StegoPay crypto payments to an app - hosted checkout, per-customer deposit addresses, payouts and signed webhooks, in test mode first. Use when the user wants to accept crypto, stablecoins (USDT, USDC), BTC/ETH/SOL payments or crypto deposits and withdrawals, or mentions StegoPay.
---

# StegoPay

StegoPay is non-custodial crypto payments: StegoPay watches the blockchains and runs checkout, and the
merchant's own **signer** (a Docker container on their own server) holds the keys. StegoPay never holds funds.

## Tools (StegoPay MCP server)

If the `stegopay` MCP tools are available, use them:
- `read_guide`, `search_docs`, `list_assets`: the docs and the exact asset ids. Work without a key.
- `create_test_payment`, `simulate_payment`, `get_payment`, `simulate_deposit`, `set_test_webhook`,
  `send_test_webhook`, `list_webhook_deliveries`: try the integration in **test mode**. They need `STEGOPAY_API_KEY` set to a
  `stego_test_` key (from the StegoPay dashboard, Developers page) before the agent starts, and they refuse live keys.

Without the tools, everything below still works through the HTTP API.

## Integration guide

The rest of this file is the guide served at https://api.stegopay.com/agent.md. Follow it in order.
