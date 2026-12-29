# StegoPay for coding agents

Add non-custodial crypto payments to your app by describing what you want to your coding agent.
This plugin gives the agent:

- **The `stegopay` skill**: the tested integration guide (hosted checkout, deposit addresses, payouts, signed
  webhooks, going live).
- **The StegoPay MCP server** at `https://api.stegopay.com/mcp`: docs search, the exact asset list, and
  test-mode actions (create a payment, simulate paying it, simulate a deposit, set and send a test webhook, see what was
  delivered). Test mode moves no real money.

StegoPay never holds your funds. Going live means running the StegoPay signer, a Docker container on your own
server that holds your keys. Your agent prepares that step with you, but **you** run the installer: it shows
your recovery phrase, which no agent should ever see.

## 1. Get a test key

Sign up at [stegopay.com](https://stegopay.com/dashboard?signup), open **Developers** and create a test key
(`stego_test_...`). Put it in your environment before starting your agent:

```sh
export STEGOPAY_API_KEY=stego_test_...
```

Without a key, the docs tools still work; the test-mode actions ask for one.

## 2. Install

**Claude Code**

```
/plugin install stegopay --marketplace StegoPay/agent-plugin
```

or, from a terminal:

```sh
claude plugins marketplace add StegoPay/agent-plugin
claude plugins install stegopay@stegopay
```

**Skill only** (Claude Code, Cursor, Codex, Windsurf and other agents that read skills)

```sh
npx skills add StegoPay/agent-plugin
```

**MCP server only** (any MCP client: Cursor, VS Code, Windsurf, Codex, Claude Desktop...)

```json
{
  "mcpServers": {
    "stegopay": {
      "type": "http",
      "url": "https://api.stegopay.com/mcp",
      "headers": { "Authorization": "Bearer stego_test_..." }
    }
  }
}
```

For a client that only runs local commands: `npx -y mcp-remote@latest https://api.stegopay.com/mcp --header "Authorization:Bearer stego_test_..."`.

**No plugin at all**: point your agent at [api.stegopay.com/agent.md](https://api.stegopay.com/agent.md).

## 3. Ask

> Add StegoPay crypto checkout to this app in test mode, then help me get ready to go live.

## Updating the skill

`scripts/sync-skill.sh` rebuilds `skills/stegopay/SKILL.md` from the live guide.

## License

MIT
