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

# StegoPay: integration guide for AI coding agents

You are adding crypto payments to a merchant's app. Follow these steps in order. Everything here works in
**test mode**: no real money moves. With the test key you can do the whole setup yourself, webhook and test
payment included. The human only needs to give you that key, and later to run the going-live step.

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

## 0. Look at the project, then pick the shortest route

1. Find the framework, where an order is created, and where its price is stored. Follow the project's own style.
2. Put `STEGOPAY_API_KEY` in the project's local env file and make sure git ignores that file. If you weren't given a
   test key, ask the human to create one: `https://stegopay.com/dashboard`, **Connect your app**.
3. Use the ready-made kit if there is one. Each does steps 1 and 2 below, signature check included:

| Project | Install | What you write |
|---|---|---|
| Next.js App Router, Hono, Remix, SvelteKit | `npm i @stegopay/nextjs` | `Checkout({...})` and `Webhooks({...})` route handlers |
| Express | `npm i @stegopay/express` | the same two; mount `Webhooks` before `express.json()` |
| Other Node, Bun, Deno | `npm i @stegopay/node` | `new StegoPay().payments.create({...})`, `verifyWebhook(rawBody, headers)`, `isPaid(event)` |
| Python | `pip install stegopay` | `stegopay.Client().payments.create(...)`, `stegopay.verify_webhook(raw_body, headers)`, `stegopay.is_paid(event)` |
| Go | `go get github.com/StegoPay/stegopay-go` | see its README |
| Rust | `cargo add stegopay` | see its README |
| Anything else (PHP, Ruby, Java, ...) | nothing | plain HTTP, as below |

The kits read `STEGOPAY_API_KEY` and `STEGOPAY_WEBHOOK_SECRET`. A whole Next.js integration:

```ts
// app/api/checkout/route.ts
import { Checkout } from "@stegopay/nextjs";
export const POST = Checkout({
  payment: async (req) => {
    const { orderId } = await req.json();
    const order = await getOrder(orderId);            // your database: never take the price from the request
    return order && { amount_usd: order.total, order_id: order.id, success_url: "https://shop.example/thanks" };
  },
});   // answers { payment_id, checkout_url }: send the customer to checkout_url

// app/api/webhooks/stegopay/route.ts
import { Webhooks } from "@stegopay/nextjs";
export const POST = Webhooks({
  onPaymentPaid: async (e) => { await markOrderPaid(e.data.order_id); },   // must be safe to run twice
});
```

To keep the customer on the page instead of sending them away, open `checkout_url` with `@stegopay/checkout`
(`openCheckout(url, { onPaid })`) or `@stegopay/react`. `onPaid` is for the screen only (rule 4).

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
  "assets": ["USDT-TRON", "USDC-BASE", "BTC"],   // optional, limit the coins offered
  "appearance": {"accent": "#2340c7"}            // optional, make the page look like the app (see below)
}
```

Response `200`:

```json
{"payment_id": "pay_…", "order_id": "order_1234", "status": "open", "amount_usd": "49.99",
 "checkout_url": "https://api.stegopay.com/checkout/pay_…", "expires_at": "…", "metadata": {"cart": "abc"}, "…": "…"}
```

Redirect the customer to `checkout_url`. Save `payment_id` against the order.

- **`order_id` makes retries safe:** sending the same `order_id` and amount again returns the same payment
  instead of a second one. The same `order_id` with a different amount is refused with `409`.
- `400` = a field is wrong (the `detail` says which). `401` = bad key. `402` = the merchant's prepaid credit
  ran out (live mode only): show "payments are unavailable, try later" and tell the human to top up.
- The link is valid for 24 hours. Once the customer picks a coin, the crypto price is locked for 30 minutes.

**Make the checkout look like the app.** The human can design it in the dashboard (Checkout), which is saved for every
payment. To do it in code instead, or to change it for one payment, send `appearance`; anything left out comes from the
saved design, and `null` means "the default". Read the values from the app's own styles. All fields are optional:

| Field | Values |
|---|---|
| `logo` | an `https://` URL of an image (square or wide) |
| `accent` | brand colour for buttons, `"#rrggbb"` |
| `background` | page colour, `"#rrggbb"`; text and lines adjust so they stay readable |
| `theme` | `"light"`, `"dark"` or `"auto"` (follows the customer's device) |
| `font` | `"inter"`, `"instrument"`, `"poppins"`, `"overpass"`, `"lora"`, `"mono"` or `"system"` |
| `radius` | corner size, `0` to `24` |
| `layout` | `"split"` (order beside the payment), `"compact"` (above it) or `"auto"` |
| `panel` | the order's background: `"plain"` or `"brand"` |

It is set with the secret key only, never in the checkout link. A small "Powered by StegoPay" line stays in the footer.

`GET https://api.stegopay.com/v1/payments/{payment_id}` returns the same object (use it to double-check, or for a
"refresh status" button). `GET https://api.stegopay.com/v1/payments?status=paid&limit=50` lists payments.

## 2. Receive webhooks

Add an endpoint such as `/webhooks/stegopay`. In test mode you register it yourself (step 3) and get the signing
secret, `STEGOPAY_WEBHOOK_SECRET`. Each event is a `POST` with a JSON body:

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

`deposit.*` and `withdrawal.*` events are for step 4. Ignore any type you don't handle and still return `200`.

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

## 3. Test it yourself

You need no dashboard for this, only the test key. These `/v1/test/...` calls refuse live keys.

1. **Get the signing secret**, and save `webhook_secret` as `STEGOPAY_WEBHOOK_SECRET` in the local env file:
   `curl -s https://api.stegopay.com/v1/test/webhook -H "Authorization: Bearer $STEGOPAY_API_KEY"`
2. **Give the endpoint a public https URL.** Use a deployed preview, or a tunnel to the running app such as
   `cloudflared tunnel --url http://localhost:3000` (ask before installing it). Then register it:

```
curl -s -X PUT https://api.stegopay.com/v1/test/webhook -H "Authorization: Bearer $STEGOPAY_API_KEY" \
  -H "Content-Type: application/json" -d '{"url": "https://YOUR-PUBLIC-URL/webhooks/stegopay"}'
```

3. **Send a test event:** `POST https://api.stegopay.com/v1/test/webhook/ping`. `GET https://api.stegopay.com/v1/test/webhook` then lists the last
   events with the status code your server answered (`last_status`). It should be `200`.
4. **Pay an order:** check out in the app, take the `payment_id`, and call `POST https://api.stegopay.com/v1/test/payments/{payment_id}/pay`.
   It does the same as the **Simulate payment** button on the checkout page. Within a few seconds `payment.paid` arrives and
   the order should be marked paid.
5. **Check the unhappy paths:** a wrong signature gets `400`, and the same event twice marks the order once.

No public URL? Test steps 4 and 5 locally: sign a body like the one in step 2 with the secret, as described there, and
POST it to your own endpoint. Then tell the human that real delivery is still untested.

When it works, tell the human what you changed, which env variables to set on their host, and show them the checkout.

## 4. Optional: customer balances and payouts

Only if the app keeps balances (games, marketplaces, exchanges) or pays people. Skip this for a normal shop.

**Deposits.** `POST /v1/addresses` with `{"customer_id": "user_42", "asset": "USDT-TRON"}` returns that customer's own
`address` (and `destination_tag` for XRP, Stellar and TON: show both; on Stellar it is the memo, type ID, and on TON
the comment the customer must add). It is always the same one, so you can call it each time. A deposit sent without it
isn't credited automatically.
Credit the balance on `deposit.confirmed`, once per `deposit_id`, using `data.customer_id`, `data.asset` and `data.amount`.
In test mode, `POST /v1/test/deposits` with `{"customer_id": "user_42", "asset": "USDT-TRON", "amount": "5000000"}` fakes one.

**Payouts.** `POST /v1/withdrawals`. Your backend signs each one with `STEGOPAY_WITHDRAWAL_SECRET`, which StegoPay never
sees: the merchant's signer checks it, so nobody else can order a payout. In test mode any random string works as the
secret. For live, the signer's setup shows the real one to the human, who puts it in the server's env.

```python
import hashlib, hmac, os
import httpx

def authorization(withdrawal_id: str, asset: str, to: str, tag, amount: str) -> str:
    message = "|".join(["v1", withdrawal_id, asset, to, "" if tag is None else str(tag), amount])
    return hmac.new(os.environ["STEGOPAY_WITHDRAWAL_SECRET"].encode(), message.encode(), hashlib.sha256).hexdigest()

def send_payout(withdrawal_id: str, asset: str, to: str, amount: str, tag=None) -> dict:
    """amount: whole base units as a string ("25000000" = 25 USDT on Tron). tag: XRP destination tag, Stellar memo ID or TON comment (digits)."""
    body = {"withdrawal_id": withdrawal_id, "asset": asset, "to": to, "amount": amount,
            "authorization": authorization(withdrawal_id, asset, to, tag, amount)}
    if tag is not None:
        body["destination_tag"] = tag
    r = httpx.post("https://api.stegopay.com/v1/withdrawals", json=body, timeout=15,
                   headers={"Authorization": f"Bearer {os.environ['STEGOPAY_API_KEY']}"})
    r.raise_for_status()
    return r.json()
```

- **Take the money off the customer's balance first**, in the same database transaction that saves `withdrawal_id`. Then send.
- **Retry with the same `withdrawal_id`.** It never pays twice. A timeout doesn't mean it failed: ask again, or
  `GET /v1/withdrawals/{withdrawal_id}`.
- **Settle from the final status:** `withdrawal.confirmed` is paid. Give the balance back only on `withdrawal.failed` or
  `withdrawal.refused`; a retry then needs a new `withdrawal_id`. On `review`, wait and never refund: it may have been sent.
- **Limits.** The merchant's signer refuses payouts over its limits, 1,000 per payout and 10,000 per day for each stablecoin
  to start with. The human raises them in the signer's `policy.yaml`.
- **Several payouts can share one `txid`** on Bitcoin, Litecoin and Dogecoin, because one transaction pays them together.
  Match on `withdrawal_id`, and don't put a unique index on `txid`.

## 5. Ask: Bitcoin over Lightning?

**Ask the human, in these words or close to them, and wait for the answer:** "Do you also want to accept Bitcoin over
Lightning? Customers pay in seconds for a fee of a few satoshis, from wallets like Phoenix, Wallet of Satoshi, Strike or
Cash App. It runs in your signer, so you'll need a free API key from Breez. Start with small limits."
If they say no, skip to step 6.

If yes, do all of this:

1. **Code.** Lightning is the asset `BTC-LN`; amounts are whole **satoshis** (8 decimals, like `BTC`).
   - **Checkout:** nothing to change. Once Lightning is on, the checkout page offers it and shows an invoice for the
     exact amount; `payment.paid` arrives the same way.
   - **Deposits** (only if the app keeps balances): each customer gets a permanent **Lightning address** on the
     merchant's own domain (`u7k2m9qx4hfa@shop.com`); their customers never see StegoPay. First set the domain:
     - **Ask the human** which domain the addresses should end in. Suggest the app's own website domain, the one
       customers know (e.g. `shop.com`); a subdomain like `pay.shop.com` also works. Use exactly what they say; only a
       plain host name is accepted (no `https://`, path or port).
     - `PUT /v1/lightning/domain` with `{"domain": "shop.com"}`. The answer's `forward` lists the two paths their
       website must **proxy** (rewrite, never redirect), keeping the rest of the path and the query:
       `/.well-known/lnurlp/*` and `/lnurlp/*`, each to a URL under `https://api.stegopay.com/ln/<their route>/`.
       Use those URLs exactly: the route is the account's own and proves the domain is theirs. If the
       website is in this project, add them (Next.js `rewrites()`, nginx `location` + `proxy_pass` with the upstream's
       own Host, a Cloudflare rule…); otherwise tell the human exactly what to add where.
     - Watch out for a host that redirects the bare domain to `www` (Vercel and Netlify domain settings often do): the
       two paths must answer on the exact domain chosen, without any redirect. Exempt them, or choose the domain that
       serves directly.
     - `POST /v1/lightning/domain/check` once the site is deployed: `verified: true` means both paths reach StegoPay.
       Until then `POST /v1/addresses` for `BTC-LN` answers 400 with `"code": "no_lightning_domain"` (handle it:
       offer invoices meanwhile). In test mode any domain counts at once.
     - **Names:** if the app has usernames, give each customer theirs: `PUT /v1/lightning/names` with
       `{"customer_id": "user_42", "name": "alice"}` → `alice@shop.com` (a-z, 0-9, `.` `-` `_`, up to 40). `409` with
       `"code": "name_taken"` if another customer has or had it. After a rename the new name is shown and the old one
       keeps paying the same customer. Without a name, the address uses a random one (`u7k2m9qx4hfa@shop.com`).
     Then `POST /v1/addresses` with `{"customer_id": "user_42", "asset": "BTC-LN"}` returns the Lightning `address` and
     the same as an `lnurl`. Show both, with a QR of the `lnurl`. It never expires and can be paid any number of times,
     any amount. Credit on `deposit.confirmed` as for any coin: Lightning deposits confirm at once.
   - **One-off invoices** (optional): `POST /v1/lightning/invoices` with `{"customer_id": "user_42", "amount": "25000"}`
     (leave `amount` out to let the payer choose) returns `invoice` (BOLT11) once the merchant's signer made it, usually
     within 3 seconds. If `status` is still `requested`, ask `GET /v1/lightning/invoices/{invoice_id}` again.
   - **Payouts** (only if the app pays people): `POST /v1/withdrawals` with `asset: "BTC-LN"` and `to` either a BOLT11
     invoice (`lnbc…`) or a Lightning address (`name@domain`, lower case). For an invoice with an amount, `amount` must
     equal it. Sign `to` exactly as you send it. `withdrawal.confirmed` comes within seconds; its `txid` is the payment
     hash. Never take an invoice from anywhere but the customer.
     - **Fee limit:** the routing fee is only known when paying, and the payee can make it dear. If the app charges its
       user a fixed fee, send `"max_fee": "<sats>"` (what the user was charged) and sign the **v2** message
       `v2|withdrawal_id|BTC-LN|to||amount|max_fee` instead of v1. A dearer route is then refused before anything is
       paid (`withdrawal.refused`: refund the user). Needs signer 1.4.0 or newer.
     - **Paying your own customers:** a payout to one of the merchant's own Lightning addresses or invoices answers
       400 with `"code": "own_destination"` and is never created: move the balance inside the app instead.
2. **Test mode:** all of the above works with the test key. `POST /v1/test/deposits` with `"asset": "BTC-LN"` fakes a
   deposit; test invoices are made up and can't be paid by a real wallet.
3. **For going live, tell the human:**
   - Get a free API key from Breez at `https://breez.technology/request-api-key/` (they email it). You can't do this for
     them: it is their account.
   - New signer: the installer asks for the key; paste it there.
   - Signer already running: put `BREEZ_API_KEY=<the key>` in `~/stegopay-signer/signer.env` (`chmod 600`), then restart
     the signer with that file (this also updates it to signer 1.6.1, pinned by digest):
     `touch ~/stegopay-signer/signer.env && docker pull 'ghcr.io/stegopay/signer:1.6.1@sha256:7f818e04034f4f69edbaa15a03a70590ce7df352bcd12a3f2abf1c1227108902' && docker rm -f stegopay-signer && docker run -d --name stegopay-signer --restart unless-stopped --env-file ~/stegopay-signer/signer.env -v ~/stegopay-signer/data:/data 'ghcr.io/stegopay/signer:1.6.1@sha256:7f818e04034f4f69edbaa15a03a70590ce7df352bcd12a3f2abf1c1227108902' run`
     If you have shell access to that server you may run this yourself once the human has put the key in the file;
     still never open `~/stegopay-signer/data`.
   - `docker logs stegopay-signer | grep Lightning` should say `Lightning on`. Lightning then turns on for the account
     by itself, and receiving works at once.
   - Lightning payouts need limits in `policy.yaml`. A signer set up before Lightning existed has none, so it refuses
     them until the human adds these lines (their own numbers are fine) and restarts the signer:
     `BTC-LN` in `allowed_assets`; under `withdrawals:` the line
     `BTC-LN: { max_per_withdrawal: "2000000", max_per_24h: "20000000" }` (0.02 / 0.2 BTC); under `max_fee:` the line
     `lightning: "10000"`; under `max_fee_per_24h:` the line `lightning: "200000"`. You never edit or read that file.
   - The Lightning wallet is made from the same 24 words, so the same paper backup recovers it. It needs no channels
     and no liquidity management.
   - **Start small:** suggest lower Lightning payout limits than the defaults above until it has run for a while, and keep only
     what the app needs in the Lightning wallet.

## 6. Going live: prepare it, the human runs the installer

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
   - In the dashboard, **Install the signer** gives a one-line install command. Run it **yourself**, in an
     interactive terminal on that server.
   - If they want Lightning (step 5), have the Breez API key ready: the installer asks for it.
   - It shows a 24-word recovery phrase once. Write it on paper; it's the only backup of the funds.
     If you send payouts, also save the withdrawal secret it shows as `STEGOPAY_WITHDRAWAL_SECRET` in your server's env.
   - Limits (largest withdrawal, daily cap) are in `~/stegopay-signer/data/policy.yaml`; restart the signer after editing.
   - StegoPay reviews the account, usually within a day. Then create a **live** key, set the live webhook URL, and copy
     its signing secret, all on the dashboard's Developers page.
   - Later, updating the signer is one command. Keys and limits stay in the `data` folder. It installs one exact
     image, signer 1.6.1 pinned by digest (never a tag such as `:1` or `:latest`, which can be moved):
     `touch ~/stegopay-signer/signer.env && docker pull 'ghcr.io/stegopay/signer:1.6.1@sha256:7f818e04034f4f69edbaa15a03a70590ce7df352bcd12a3f2abf1c1227108902' && docker rm -f stegopay-signer && docker run -d --name stegopay-signer --restart unless-stopped --env-file ~/stegopay-signer/signer.env -v ~/stegopay-signer/data:/data 'ghcr.io/stegopay/signer:1.6.1@sha256:7f818e04034f4f69edbaa15a03a70590ce7df352bcd12a3f2abf1c1227108902' run`
     Or `curl -fsSL https://api.stegopay.com/install.sh | sh -s -- update`, which also checks the signature when cosign is installed.
   - To check the image first, with [cosign](https://docs.sigstore.dev/cosign/system_config/installation/):
     `cosign verify --certificate-identity 'https://github.com/StegoPay/signer/.github/workflows/release.yml@refs/tags/v1.6.1' --certificate-oidc-issuer 'https://token.actions.githubusercontent.com' 'ghcr.io/stegopay/signer:1.6.1@sha256:7f818e04034f4f69edbaa15a03a70590ce7df352bcd12a3f2abf1c1227108902'`
     and make sure the digest matches the release page on GitHub, `https://github.com/StegoPay/signer/releases/tag/v1.6.1` (a second source: StegoPay
     serves this guide and the installer, GitHub serves that page).
5. The host's env gets the live `STEGOPAY_API_KEY` and `STEGOPAY_WEBHOOK_SECRET`; the human enters those there, not in
   this chat. The code doesn't change.

**Never run `install.sh` or `signer setup` yourself, and never read `~/stegopay-signer/data`.** The installer
refuses to run without a real terminal for this reason.

## Reference

- Full API (OpenAPI): `https://api.stegopay.com/docs`
- Dashboard: `https://stegopay.com/dashboard`
- Coins (use these exact `asset` ids): USDT-ETH, USDC-ETH, USDT-BSC, USDC-BSC, USDT-POLYGON, USDC-BASE,
  USDT-TRON, USDC-SOL, BTC, LTC, DOGE, ETH, ETH-BASE, ETH-ARB, BNB, TRX, SOL, XRP, BTC-LN (Bitcoin over
  Lightning, on once the signer runs it: step 5), and DASH and ZEC (transparent t1 addresses; switched on per account
  on request). Since signer 1.5.0 also USDC-POLYGON, USDC-ARB, USDT-ARB, EURC-ETH, EURC-BASE, DAI-ETH, PYUSD-ETH, and
  three more networks: Optimism (ETH-OP, USDC-OP, USDT-OP), Avalanche (AVAX, USDC-AVAX, USDT-AVAX) and Linea (ETH-LINEA,
  USDC-LINEA). An account gets these once its signer runs 1.5.0 or newer; the new networks also need their lines under
  `max_fee` and `gas_topup` in `policy.yaml` (new signers write them). The two euro coins are priced at the euro's rate.
  Since signer 1.6.0 also BCH (Bitcoin Cash, CashAddr `bitcoincash:q...` addresses; payouts take CashAddr only, never
  legacy 1... addresses, which look exactly like Bitcoin ones). It needs `max_fee.bitcoincash` in `policy.yaml`.
  BCH has 8 decimals and confirms after 6 blocks (about an hour).
  Since signer 1.6.0 also Stellar: XLM and USDC-XLM (Circle's dollar coin; both have 7 decimals). It needs
  `max_fee.stellar` in `policy.yaml`. A USDC-XLM payout only reaches an account that already has a trustline for it;
  otherwise it fails before anything is sent. Before Stellar works, the merchant sends 2.5 to 3 XLM to their Stellar
  hot address: 1 XLM opens the account, 0.5 XLM holds the USDC trustline (the signer adds it by itself once the
  XLM arrives), and the rest pays fees. An XLM payout to an account that doesn't exist yet must be at least 1 XLM.
  Stellar deposits are final as soon as they are in a ledger (a few seconds).
  Since signer 1.6.0 also The Open Network (TON): GRAM (Gram, formerly Toncoin; 9 decimals) and USDT-TON (6 decimals),
  once the signer has a `ton` line under `max_fee`. Each customer is told apart by the numeric comment returned as
  `destination_tag`. The merchant sends a little GRAM to the TON hot address before the first payout, which also
  sets up that wallet. Each USDT-TON payout attaches 0.05 GRAM for its fees; most of it comes back. Deposits are
  final in about a second.
  `GET /v1/assets` returns the live list. Each payment offers the coins the merchant enabled, stablecoins first.
