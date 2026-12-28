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
- `create_test_payment`, `simulate_payment`, `get_payment`, `simulate_deposit`, `send_test_webhook`,
  `list_webhook_deliveries`: try the integration in **test mode**. They need `STEGOPAY_API_KEY` set to a
  `stego_test_` key (from the StegoPay dashboard, Developers page) before the agent starts, and they refuse live keys.

Without the tools, everything below still works through the HTTP API.

## Integration guide

The rest of this file is the guide served at https://api.stegopay.com/agent.md. Follow it in order.

# StegoPay: integration guide for AI coding agents

You are adding crypto checkout to a merchant's app. Follow these steps in order. Everything here works in
**test mode**: no real money moves, and a "Simulate payment" button on the checkout page stands in for a
customer paying.

API base URL: `https://api.stegopay.com`

## Rules (read first)

1. **Never ask for, read, store or print a recovery phrase, seed, private key or `policy.yaml`.** Those live
   only on the merchant's own server, inside the signer. If you see one, stop and tell the human.
2. **Never run the signer installer (`install.sh`) or `signer setup` yourself.** Going live is a step the
   human does in their own terminal; it shows them a recovery phrase that no agent may see.
3. **Keys come from the environment.** The API key is in `STEGOPAY_API_KEY` (test keys start `stego_test_`, live keys
   `stego_live_`), the webhook signing secret in `STEGOPAY_WEBHOOK_SECRET`. Never hard-code or commit them, never
   send them to the browser.
4. **Only the webhook marks an order paid.** The redirect to `success_url` is a courtesy for the customer and
   can be faked; never fulfil an order from it.

## 1. Create a payment when the customer checks out (server side)

```
POST https://api.stegopay.com/v1/payments
Authorization: Bearer $STEGOPAY_API_KEY
Content-Type: application/json

{
  "amount_usd": "49.99",                         // required, string, 2 decimals max, 0.50 to 1000000
  "order_id": "order_1234",                      // recommended: your own id, 1-128 chars (see below)
  "description": "2x T-shirt",                   // optional, shown to the customer, max 200 chars
  "success_url": "https://shop.example/thanks",  // optional, where the customer goes after paying
  "cancel_url": "https://shop.example/cart",     // optional, the "back to shop" link
  "metadata": {"cart": "abc"},                   // optional, any JSON object, returned in webhooks
  "assets": ["USDT-TRON", "USDC-BASE", "BTC"]    // optional, limit the coins offered
}
```

Response `200`:

```json
{"payment_id": "pay_…", "order_id": "order_1234", "status": "open", "amount_usd": "49.99",
 "checkout_url": "https://api.stegopay.com/checkout/pay_…", "expires_at": "…", "metadata": {"cart": "abc"}, "…": "…"}
```

Redirect the customer to `checkout_url`. Save `payment_id` against the order.

**Optional kits.** Plain HTTP as above works in any language. In Node, `npm i @stegopay/node` does the same with
less code: `new StegoPay().payments.create({...})`, then `verifyWebhook(rawBody, headers)` and `isPaid(event)`. In
Python, `pip install stegopay`: `stegopay.Client().payments.create(...)`, then `stegopay.verify_webhook(raw_body, headers)`
and `stegopay.is_paid(event)`. They read `STEGOPAY_API_KEY` and `STEGOPAY_WEBHOOK_SECRET`. Use 0.1.2 or newer of either:
older versions also need `STEGOPAY_API_URL=https://api.stegopay.com`. Code: https://github.com/StegoPay/sdk (Node) and
https://github.com/StegoPay/stegopay-python

- **`order_id` makes retries safe:** sending the same `order_id` and amount again returns the same payment
  instead of a second one. The same `order_id` with a different amount is refused with `409`.
- `400` = a field is wrong (the `detail` says which). `401` = bad key. `402` = the merchant's prepaid credit
  ran out (live mode only): show "payments are unavailable, try later" and tell the human to top up.
- The link is valid for 24 hours. Once the customer picks a coin, the crypto price is locked for 30 minutes.

`GET https://api.stegopay.com/v1/payments/{payment_id}` returns the same object (use it to double-check, or for a
"refresh status" button). `GET https://api.stegopay.com/v1/payments?status=paid&limit=50` lists payments.

## 2. Receive webhooks

The merchant pastes your endpoint URL into the dashboard (Developers → Webhook) and copies the signing secret
into `STEGOPAY_WEBHOOK_SECRET`. The URL must be public `https`. Each event is a `POST` with a JSON body:

```json
{"event_id": "8c1f…", "type": "payment.paid", "created_at": "2026-12-28T06:01:00Z",
 "data": {"payment_id": "pay_…", "order_id": "order_1234", "status": "paid", "amount_usd": "49.99",
          "asset": "USDT-TRON", "amount": "49990000", "received": "49990000", "overpaid": "0",
          "metadata": {"cart": "abc"}}}
```

`amount` (owed), `received` and `overpaid` are whole **base units** of `asset` (USDT-TRON has 6 decimals, so
`49990000` = 49.99 USDT). Use `amount_usd` for your own books.

Headers: `X-Stego-Timestamp` (unix seconds) and `X-Stego-Signature` (hex HMAC-SHA256).

**Verify every request before trusting it:**

1. Read the **raw** request body bytes (before any JSON parsing; a re-serialised body won't match).
2. `expected = hex(HMAC_SHA256(key = STEGOPAY_WEBHOOK_SECRET, message = timestamp + "." + raw_body))`
3. Compare with `X-Stego-Signature` in **constant time**. Reject if different.
4. Reject if the timestamp is more than 300 seconds from now (blocks replays).

Then:

- **Answer `2xx` quickly** (under 10 s). Anything else, or a timeout, is retried 8 times with backoff (1 min, 5 min, 30 min, 2 h, 6 h, then
  daily ×3): about 3½ days in all, then the event is marked dead (visible in the dashboard).
- **Deduplicate by `event_id`:** the same event can arrive more than once. Store handled ids, skip repeats.
- **Make "mark paid" safe to run twice:** two copies can arrive at the same moment, before either id is stored. Change
  the order in one step, such as `UPDATE orders SET status='paid' WHERE id=? AND status<>'paid'`, and ship only if
  that changed a row.
- Look the order up by `data.order_id` (or `data.payment_id`), never by anything the browser sent.

| `type` | What to do |
|---|---|
| `payment.confirming` | Seen on-chain, waiting for confirmations. Optional: show "payment received, confirming". |
| `payment.paid` | **Paid in full. Fulfil the order.** |
| `payment.paid_late` | Paid in full after the payment expired. Treat as paid, or refund by hand if the item is gone. |
| `payment.underpaid` | Customer sent too little and the time ran out. Don't fulfil; the human contacts the customer. |
| `payment.expired` | Nothing was paid in time. Cancel or release the order. |
| `ping` | A test from the dashboard's "Send test event" button. Just return `200`. |

Other event types (`deposit.*`, `withdrawal.*`) belong to the balance-account API (a deposit address per customer, and
payouts). This guide covers checkout only; for those, read `https://api.stegopay.com/docs`. Ignore any type you don't handle and
still return `200`.

### Node (Express)

```js
import crypto from "node:crypto";
import express from "express";
const app = express();

app.post("/webhooks/stegopay", express.raw({ type: "application/json" }), async (req, res) => {
  const ts = req.get("X-Stego-Timestamp") || "";
  const sig = req.get("X-Stego-Signature") || "";
  const expected = crypto.createHmac("sha256", process.env.STEGOPAY_WEBHOOK_SECRET)
    .update(ts + "." + req.body.toString("utf8")).digest("hex");
  const ok = sig.length === expected.length &&
    crypto.timingSafeEqual(Buffer.from(sig), Buffer.from(expected)) &&
    Math.abs(Date.now() / 1000 - Number(ts)) <= 300;
  if (!ok) return res.status(400).send("bad signature");

  const event = JSON.parse(req.body.toString("utf8"));
  if (await alreadyHandled(event.event_id)) return res.sendStatus(200);   // your storage
  if (event.type === "payment.paid" || event.type === "payment.paid_late") {
    await markOrderPaid(event.data.order_id, event.data);                 // your code
  } else if (event.type === "payment.expired" || event.type === "payment.underpaid") {
    await markOrderUnpaid(event.data.order_id, event.type);
  }
  await rememberHandled(event.event_id);
  res.sendStatus(200);
});

// creating the payment
const r = await fetch("https://api.stegopay.com/v1/payments", {
  method: "POST",
  headers: { Authorization: `Bearer ${process.env.STEGOPAY_API_KEY}`, "Content-Type": "application/json" },
  body: JSON.stringify({ amount_usd: "49.99", order_id: order.id, success_url: "https://shop.example/thanks" }),
});
if (!r.ok) throw new Error(`StegoPay ${r.status}: ${await r.text()}`);
const { checkout_url } = await r.json();   // redirect the customer here
```

### Python (FastAPI; Flask is the same with `request.get_data()`)

```python
import hashlib, hmac, json, os, time
import httpx
from fastapi import FastAPI, Request, Response

app = FastAPI()

@app.post("/webhooks/stegopay")
async def stegopay_webhook(request: Request):
    raw = await request.body()
    ts = request.headers.get("X-Stego-Timestamp", "")
    sig = request.headers.get("X-Stego-Signature", "")
    expected = hmac.new(os.environ["STEGOPAY_WEBHOOK_SECRET"].encode(), ts.encode() + b"." + raw,
                        hashlib.sha256).hexdigest()
    if not hmac.compare_digest(sig, expected) or not ts.isdigit() or abs(time.time() - int(ts)) > 300:
        return Response("bad signature", status_code=400)
    event = json.loads(raw)
    if already_handled(event["event_id"]):              # your storage
        return Response(status_code=200)
    if event["type"] in ("payment.paid", "payment.paid_late"):
        mark_order_paid(event["data"]["order_id"], event["data"])
    elif event["type"] in ("payment.expired", "payment.underpaid"):
        mark_order_unpaid(event["data"]["order_id"], event["type"])
    remember_handled(event["event_id"])
    return Response(status_code=200)

def create_payment(order_id: str, amount_usd: str) -> str:
    r = httpx.post("https://api.stegopay.com/v1/payments", timeout=15,
                   headers={"Authorization": f"Bearer {os.environ['STEGOPAY_API_KEY']}"},
                   json={"amount_usd": amount_usd, "order_id": order_id,
                         "success_url": "https://shop.example/thanks"})
    r.raise_for_status()
    return r.json()["checkout_url"]   # redirect the customer here
```

## 3. Test it

1. Start the app with `STEGOPAY_API_KEY` set to the **test** key.
2. Expose the webhook endpoint publicly (deploy a preview, or a tunnel such as `cloudflared tunnel --url
   http://localhost:3000`) and give the human the full URL to paste into the dashboard. Ask them to copy the
   signing secret into `STEGOPAY_WEBHOOK_SECRET`.
3. Ask the human to press **Send test event** in the dashboard: your endpoint should get a `ping` and
   answer `200`. The dashboard's event list shows the status code you returned.
4. Check out an order, open `checkout_url`, pick a coin, press **Simulate payment**. Within a few seconds you
   get `payment.confirming` then `payment.paid`, and the order should be marked paid.
5. Also test: a bad signature is rejected with `400`; the same event twice is handled once.

## 4. Going live: prepare it, the human runs the installer

Live mode needs the **signer**: a small Docker container on a server the merchant controls. It holds the
merchant's keys and signs their sweeps and withdrawals, so StegoPay never holds funds. It only makes outbound
HTTPS calls to `https://api.stegopay.com`; it needs no open ports, no domain and no database.

What you do:
1. Explain the signer to the human in two sentences (above).
2. Recommend where it runs. It needs a machine that stays on with Docker: any Linux VPS with 1 GB RAM works,
   including the server the app already runs on. Serverless hosts (Vercel, Netlify, Cloudflare Workers,
   Lambda) can't run it; if the app lives there, suggest a small separate VPS.
3. If you have shell access to that server, you may check that `docker --version` works and install Docker if
   the human agrees. Don't install anything else for the signer.
4. Give the human this checklist:
   - In the dashboard, **Get started → step 5** gives a one-line install command. Run it **yourself**, in an
     interactive terminal on that server.
   - It shows a 24-word recovery phrase once. Write it on paper; it's the only backup of the funds.
   - Limits (largest withdrawal, daily cap) are in `~/stegopay-signer/data/policy.yaml`; restart the signer after editing.
   - StegoPay reviews the account, then they create a **live** key and live webhook URL.
5. Your code only needs `STEGOPAY_API_KEY` and `STEGOPAY_WEBHOOK_SECRET` swapped for the live values.
   Nothing else changes.

**Never run `install.sh` or `signer setup` yourself, and never read `~/stegopay-signer/data`.** The installer
refuses to run without a real terminal for this reason.

## Reference

- Full API (OpenAPI): `https://api.stegopay.com/docs`
- Dashboard: `https://api.stegopay.com/dashboard`
- Coins (use these exact `asset` ids): USDT-ETH, USDC-ETH, USDT-BSC, USDC-BSC, USDT-POLYGON, USDC-BASE,
  USDT-TRON, USDC-SOL, BTC, LTC, DOGE, ETH, ETH-BASE, ETH-ARB, BNB, TRX, SOL, XRP. `GET /v1/assets` returns the
  live list. Each payment offers the coins the merchant enabled, stablecoins first.
