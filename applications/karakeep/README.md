# Karakeep

[Karakeep](https://keep.okwilkins.dev) saves bookmarks and webpage snapshots. It sends bookmark content to Gemini for tags and summaries. Meilisearch handles full-text search locally.

## First deployment

1. Add `TF_VAR_karakeep_gemini_api_key` to the private `h8s-secrets/secrets.yaml` with SOPS. Use a [Google AI Studio key](https://aistudio.google.com/apikey).
2. Run `nix develop .#infra` from the repository root. Set `H8S_SECRETS_DIR` first if the private repo does not sit alongside this checkout.
3. Keep `kubectl -n vault port-forward pod/vault-0 18200:8200` running in another Nix shell. Run `task --dir "$INFRA_ROOT" vault:secrets:install` before ArgoCD syncs Authelia.
4. Once ArgoCD syncs the application and gateways, run `task --dir "$INFRA_ROOT" platform:configure` to publish the Cloudflare route.
5. Sign in as `okwilkins` through Authelia. Check administrator access, then set `DISABLE_SIGNUPS` to `"true"` in [values.yaml](environments/prod/values.yaml) and push the change.

## Firefox and Zen

1. Open [Karakeep → Settings → API Keys](https://keep.okwilkins.dev/settings/api-keys) and create a key named `Zen Browser` or `Firefox`.
2. Copy the key now. Karakeep only shows it once.
3. Open the [Karakeep extension](https://addons.mozilla.org/en-US/firefox/addon/karakeep/) and enter `https://keep.okwilkins.dev` as the server.
4. Select **Use an API key instead** and paste the Karakeep key, not the Gemini key.
5. Turn on **Client-side crawling** in the extension options and grant the browser permission to read pages you save.

The extension captures the page as you see it. For links you save elsewhere, the server fetches the page without running JavaScript or taking screenshots.
