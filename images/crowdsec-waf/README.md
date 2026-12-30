# CrowdSec WAF

The [daily workflow](../../ci-cd/argo-workflows/environments/prod/workflows/crowdsec-waf-cron-workflow.yaml) checks CrowdSec Hub and both web feeds at 06:00 UTC.
It opens or updates one PR for [crowdsec-waf.json](../../infrastructure/platform-config/crowdsec-waf.json).
Review the diff before applying the change through OpenTofu.

For the first build, wait for Argo CD to sync the [image sensor](../../ci-cd/argo-events/environments/prod/sensors/crowdsec-waf-image-sensor.yaml).
Redeliver the GitHub push webhook that added the image.

To regenerate the OpenTofu input without GitHub credentials, run from the repository root:

```sh
nix develop path:./images/crowdsec-waf -c bash -eu -c '
  script=images/crowdsec-waf/update-waf.py
  output=infrastructure/platform-config/crowdsec-waf.json

  CROWDSEC_HUB_REVISION=$(python "$script" resolve)
  export CROWDSEC_HUB_REVISION

  python "$script" generate > "$output.tmp"
  mv "$output.tmp" "$output"
'
```
