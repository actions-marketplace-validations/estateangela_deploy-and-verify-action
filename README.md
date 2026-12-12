# Deploy and Verify

[![Test](https://github.com/estateangela/deploy-and-verify-action/actions/workflows/test.yml/badge.svg)](https://github.com/estateangela/deploy-and-verify-action/actions/workflows/test.yml)

Trigger a deploy hook — optionally pinning the exact image CI built — and **wait until the
service itself reports the new version**. The step fails if that doesn't happen in time.

## Why

Deploy hooks return as soon as the deploy is *queued*. A smoke test that runs right after
will often hit the **old** version (or a sleeping free-tier instance), pass, and prove nothing.
This action closes that gap by polling your service's version endpoint until it matches the
commit you just shipped.

- Works with any platform that has a deploy hook (Render, Railway, Netlify, Vercel, …) or none at all (verify only).
- Pins the image: passes it as a query parameter (`imgURL` for Render), so the image you tested is the one that goes live.
- Reads the version from a JSON field (nested fields allowed) or a plain-text body.
- Optional `consecutive` matches to ride out rolling deploys where old and new versions both serve traffic.
- Tolerates cold starts and transient errors until `timeout`.
- The hook URL is masked in logs and never echoed, even on errors.

## Usage

```yaml
- uses: estateangela/deploy-and-verify-action@v1
  with:
    url: https://my-app.onrender.com
    deploy-hook: ${{ secrets.RENDER_DEPLOY_HOOK }}
    image: ghcr.io/me/my-app:${{ steps.meta.outputs.sha }}
    expected-version: ${{ steps.meta.outputs.sha }}
```

Verify only (deployment happens elsewhere):

```yaml
- uses: estateangela/deploy-and-verify-action@v1
  with:
    url: https://api.example.com
    version-path: /healthz
    version-field: build.commit
    expected-version: ${{ github.sha }}
```

Your service needs an endpoint that returns the running version, e.g. `GET /version` →
`{"version":"abc1234"}`. Bake it in at build time (Go: `-ldflags "-X main.version=$SHA"`).

## Inputs

| Input | Default | Description |
|---|---|---|
| `url` | *required* | Base URL of the service |
| `expected-version` | *required* | Version the service must report |
| `deploy-hook` | `""` | Hook URL to POST first; empty = verify only. Use a secret |
| `image` | `""` | Image to deploy, appended to the hook as `image-param` |
| `image-param` | `imgURL` | Query parameter name for the image |
| `version-path` | `/version` | Path that returns the version |
| `version-field` | `version` | JSON field (dots for nesting); empty = plain-text body |
| `timeout` | `600` | Seconds to wait, including cold starts |
| `interval` | `10` | Seconds between checks |
| `consecutive` | `1` | Matching responses required in a row |

## Outputs

| Output | Description |
|---|---|
| `version` | Version reported when the step succeeded |
| `elapsed-seconds` | Seconds until the new version was confirmed |

## Security

Inputs reach the script through environment variables only — never interpolated into shell —
so values can't inject commands. The deploy hook is registered with `::add-mask::` and curl's
error output (which would contain the URL) is suppressed.

## Used by

[geo-velocity-guard](https://github.com/estateangela/geo-velocity-guard) gates its staging and
production deploys on this action.

## License

MIT
