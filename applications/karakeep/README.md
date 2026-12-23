# Karakeep

[Karakeep](https://keep.okwilkins.dev) saves bookmarks and webpage snapshots. It sends bookmark content to Gemini for tags and summaries. Meilisearch handles full-text search locally.

## First deployment

1. Add `TF_VAR_karakeep_gemini_api_key` to the private `h8s-secrets/secrets.yaml` with SOPS. Use a [Google AI Studio key](https://aistudio.google.com/apikey).
2. Run `nix develop .#infra` from the repository root. Set `H8S_SECRETS_DIR` first if the private repo does not sit alongside this checkout.
3. Keep `kubectl -n vault port-forward pod/vault-0 18200:8200` running in another Nix shell. Run `task --dir "$INFRA_ROOT" vault:secrets:install` before ArgoCD syncs Authelia.
4. Once ArgoCD syncs the application and gateways, run `task --dir "$INFRA_ROOT" platform:configure` to publish the Cloudflare route.
5. Sign in as `okwilkins` through Authelia. Check administrator access, then set `DISABLE_SIGNUPS` to `"true"` in [values.yaml](environments/prod/values.yaml) and push the change.

## Firefox

Create a dedicated API key in Karakeep settings. Install the [Firefox extension](https://addons.mozilla.org/en-US/firefox/addon/karakeep/), enter `https://keep.okwilkins.dev` and select **Use an API key instead**.

Turn on **Client-side crawling** in the extension options and grant Firefox permission to read pages you save. Firefox captures the page as you see it. For links you save elsewhere, the server fetches the page without running JavaScript or taking screenshots.
