# DNS

Zones managed with [octoDNS](https://github.com/octodns/octodns): the YAML files
under `zones/` are the source of truth, Cloudflare is the target.

- Pull request touching `dns/`: the workflow `.forgejo/workflows/dns.yaml`
  validates the zones and prints the plan (`octodns-sync` without `--doit`).
- Push to `main`: the same workflow applies the plan to Cloudflare.

Records named `_acme-challenge` are ignored (filtered on both sides): cert-manager
manages them for the DNS-01 challenges.

The records of Cloudflare Email Routing are ignored the same way: Cloudflare
refuses any API change to them. These are the apex MX (`route*.mx.cloudflare.net`),
the apex TXT (SPF, along with `google-site-verification`) and
`cf2024-1._domainkey`. They stay in `zones/superkooka.com.yaml` for reference
only; change them in the dashboard.

Proxied records carry `octodns.cloudflare.proxied: true`.

## Locally

```sh
cd dns
nix-shell -p python3 --run 'python3 -m venv .venv'
.venv/bin/pip install -r requirements.txt

export CLOUDFLARE_API_TOKEN=...
.venv/bin/octodns-validate --config-file octodns.yaml
.venv/bin/octodns-sync --config-file octodns.yaml           # plan only
```

Dump the live zone again (overwrites `zones/superkooka.com.yaml`):

```sh
.venv/bin/octodns-dump --config-file octodns.yaml --output-dir zones \
  --output-provider config superkooka.com. cloudflare
```

## Cloudflare token

The Forgejo secret `TOKEN_CLOUDFLARE_DNS` holds an API token with, on the zone
`superkooka.com` only:

- Zone > Zone > Read
- Zone > DNS > Edit

It only applies the changes. `TOKEN_CLOUDFLARE_DNS_READ`, for the plan of the pull requests, has
Zone > DNS > Read instead of Edit.
