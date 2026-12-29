locals {
  cloudflare_http_origin     = "http://20.0.0.0:80"
  cloudflare_tunnel_hostname = "${cloudflare_zero_trust_tunnel_cloudflared.h8s_prod.id}.cfargotunnel.com"

  cloudflare_routes_dir = "${path.module}/../../networking/gateways/base/http-routes"
  cloudflare_http_hosts = {
    # "forgejo/0"          = one(yamldecode(file("${local.cloudflare_routes_dir}/forgejo.yaml")).spec.hostnames)
    "argo-events/0"      = one(yamldecode(file("${local.cloudflare_routes_dir}/argo-events.yaml")).spec.hostnames)
    "authelia/0"         = one(yamldecode(file("${local.cloudflare_routes_dir}/authelia.yaml")).spec.hostnames)
    "bookorbit/0"        = one(yamldecode(file("${local.cloudflare_routes_dir}/bookorbit.yaml")).spec.hostnames)
    "chhoto-url/0"       = one(yamldecode(file("${local.cloudflare_routes_dir}/chhoto-url.yaml")).spec.hostnames)
    "excalidraw/0"       = one(yamldecode(file("${local.cloudflare_routes_dir}/excalidraw.yaml")).spec.hostnames)
    "grafana/0"          = one(yamldecode(file("${local.cloudflare_routes_dir}/grafana.yaml")).spec.hostnames)
    "harbor/0"           = one(yamldecode(file("${local.cloudflare_routes_dir}/harbor.yaml")).spec.hostnames)
    "karakeep/0"         = one(yamldecode(file("${local.cloudflare_routes_dir}/karakeep.yaml")).spec.hostnames)
    "mazanoke/0"         = one(yamldecode(file("${local.cloudflare_routes_dir}/mazanoke.yaml")).spec.hostnames)
    "personal-website/0" = yamldecode(file("${local.cloudflare_routes_dir}/personal-website.yaml")).spec.hostnames[0]
    "personal-website/1" = yamldecode(file("${local.cloudflare_routes_dir}/personal-website.yaml")).spec.hostnames[1]
    "searxng/0"          = one(yamldecode(file("${local.cloudflare_routes_dir}/searxng.yaml")).spec.hostnames)
    "wizard-duels/0"     = one(yamldecode(file("${local.cloudflare_routes_dir}/wizard-duels.yaml")).spec.hostnames)
  }
}

# ============================================================
# CrowdSec tokens
# ============================================================

# https://docs.crowdsec.net/u/bouncers/cloudflare/#cloudflare-api-token
resource "cloudflare_api_token" "crowdsec_bouncer" {
  provider = cloudflare.token_manager
  name     = "h8s-crowdsec-bouncer"
  policies = [
    {
      effect = "allow"
      permission_groups = [
        { id = "28f4b596e7d643029c524985477ae49a" }, # Workers Routes Write
        { id = "c8fed203ed3043cba015a93ad1616f1f" }, # Zone Read
        { id = "82e64a83756745bbbb1c9c2701bf816b" }, # DNS Read
      ]
      resources = jsonencode({ "com.cloudflare.api.account.zone.${local.cloudflare_zone_id}" = "*" })
    },
    {
      effect = "allow"
      permission_groups = [
        { id = "c1fde68c7bcc44588cbb6ddbc16d6480" }, # Account Settings Read
        { id = "755c05aa014b4f9ab263aa80b8167bd8" }, # Turnstile Sites Write
        { id = "f7f0eda5697f475c90846e879bab8666" }, # Workers KV Storage Write
        { id = "e086da7e2179491d91ee5f35b3ca210a" }, # Workers Scripts Write
        { id = "b89a480218d04ceb98b4fe57ca29dc1f" }, # Account Analytics Read
      ]
      resources = jsonencode({ "com.cloudflare.api.account.${local.cloudflare_account_id}" = "*" })
    },
    {
      effect            = "allow"
      permission_groups = [{ id = "8acbe5bb0d54464ab867149d7f7cf8ac" }] # User Details Read
      resources         = jsonencode({ "com.cloudflare.api.user.${local.cloudflare_user_id}" = "*" })
    },
  ]
}

resource "cloudflare_api_token" "crowdsec_summary" {
  provider = cloudflare.token_manager
  name     = "h8s-crowdsec-summary"
  policies = [{
    effect            = "allow"
    permission_groups = [{ id = "b89a480218d04ceb98b4fe57ca29dc1f" }] # Account Analytics Read
    resources         = jsonencode({ "com.cloudflare.api.account.${local.cloudflare_account_id}" = "*" })
  }]
}

# ============================================================
# Tunnel
# ============================================================

resource "cloudflare_api_token" "tunnel_cloudflared" {
  provider = cloudflare.token_manager
  name     = "h8s-tunnel-cloudflared"
  policies = [{
    effect            = "allow"
    permission_groups = [{ id = "c07321b023e944ff818fec44d8203567" }] # Cloudflare Tunnel Write
    resources         = jsonencode({ "com.cloudflare.api.account.${local.cloudflare_account_id}" = "*" })
  }]
}

resource "cloudflare_zero_trust_tunnel_cloudflared" "h8s_prod" {
  account_id = local.cloudflare_account_id
  config_src = "cloudflare"
  name       = "h8s_prod"
}

data "cloudflare_zero_trust_tunnel_cloudflared_token" "h8s_prod" {
  provider   = cloudflare.tunnel_connector
  account_id = local.cloudflare_account_id
  tunnel_id  = cloudflare_zero_trust_tunnel_cloudflared.h8s_prod.id

  # On a fresh install, wait for the management token before requesting the connector token.
  depends_on = [cloudflare_api_token.tunnel_cloudflared]
}

resource "cloudflare_zero_trust_tunnel_cloudflared_config" "h8s_prod" {
  account_id = local.cloudflare_account_id
  tunnel_id  = cloudflare_zero_trust_tunnel_cloudflared.h8s_prod.id
  source     = "cloudflare"
  config = {
    ingress = concat([
      for hostname in values(local.cloudflare_http_hosts) : {
        hostname = hostname
        service  = local.cloudflare_http_origin
      }
      ], [
      # {
      #   hostname = "git-ssh.okwilkins.dev"
      #   service  = "ssh://forgejo-ssh.forgejo.svc.cluster.local:22"
      # },
      {
        service = "http_status:404"
      },
    ])
  }
}

# ============================================================
# Vault
# ============================================================

locals {
  cloudflare_vault_tokens = {
    "cloudflare/cloudflared-token"        = data.cloudflare_zero_trust_tunnel_cloudflared_token.h8s_prod.token
    "crowdsec/cloudflare-token"           = cloudflare_api_token.crowdsec_bouncer.value
    "crowdsec/cloudflare-analytics-token" = cloudflare_api_token.crowdsec_summary.value
  }
}

resource "terraform_data" "vault_cloudflare_token" {
  for_each         = toset([for path, _ in local.cloudflare_vault_tokens : path])
  triggers_replace = [sha256(local.cloudflare_vault_tokens[each.key])]

  provisioner "local-exec" {
    interpreter = ["bash", "-c"]
    environment = {
      INFRA_ROOT        = var.infra_root
      VAULT_SECRET_PATH = "kubernetes-homelab/${each.key}"
      TOKEN_VALUE       = sensitive(local.cloudflare_vault_tokens[each.key])
    }
    command = <<-EOT
      source "${var.infra_root}/scripts/common.sh"
      : "$${TOKEN_VALUE:?missing Cloudflare token for $VAULT_SECRET_PATH}"
      load_tf_kube_env
      VAULT_TOKEN="$(tofu -chdir="$INFRA_ROOT/06-vault-init" output -json vault_credentials | jq -er '.root_token')"
      printf '%s\n%s' "$VAULT_TOKEN" "$TOKEN_VALUE" | kubectl_wrapper exec -i -n vault vault-0 -- sh -ec '
        IFS= read -r VAULT_TOKEN
        export VAULT_TOKEN
        vault kv put "$1" token=- >/dev/null
      ' sh "$VAULT_SECRET_PATH"
    EOT
  }
}

# ============================================================
# DNS Records
# ============================================================

resource "cloudflare_dns_record" "http" {
  for_each = local.cloudflare_http_hosts

  zone_id = local.cloudflare_zone_id
  name    = each.value
  type    = "CNAME"
  content = local.cloudflare_tunnel_hostname
  proxied = true
  ttl     = 1
}

# resource "cloudflare_dns_record" "git_ssh" {
#   zone_id = local.cloudflare_zone_id
#   name    = "git-ssh.okwilkins.dev"
#   type    = "CNAME"
#   content = local.cloudflare_tunnel_hostname
#   proxied = true
#   ttl     = 1
# }

resource "cloudflare_dns_record" "mx_eforward1" {
  zone_id  = local.cloudflare_zone_id
  name     = "okwilkins.dev"
  type     = "MX"
  content  = "eforward1.registrar-servers.com"
  priority = 10
  proxied  = false
  ttl      = 1
}

resource "cloudflare_dns_record" "mx_eforward2" {
  zone_id  = local.cloudflare_zone_id
  name     = "okwilkins.dev"
  type     = "MX"
  content  = "eforward2.registrar-servers.com"
  priority = 10
  proxied  = false
  ttl      = 1
}

resource "cloudflare_dns_record" "mx_eforward3" {
  zone_id  = local.cloudflare_zone_id
  name     = "okwilkins.dev"
  type     = "MX"
  content  = "eforward3.registrar-servers.com"
  priority = 10
  proxied  = false
  ttl      = 1
}

resource "cloudflare_dns_record" "mx_eforward4" {
  zone_id  = local.cloudflare_zone_id
  name     = "okwilkins.dev"
  type     = "MX"
  content  = "eforward4.registrar-servers.com"
  priority = 15
  proxied  = false
  ttl      = 1
}

resource "cloudflare_dns_record" "mx_eforward5" {
  zone_id  = local.cloudflare_zone_id
  name     = "okwilkins.dev"
  type     = "MX"
  content  = "eforward5.registrar-servers.com"
  priority = 20
  proxied  = false
  ttl      = 1
}

# ============================================================
# Rulesets
# ============================================================

resource "cloudflare_ruleset" "http_request_dynamic_redirect" {
  zone_id = local.cloudflare_zone_id
  kind    = "zone"
  name    = "default"
  phase   = "http_request_dynamic_redirect"
  rules = [
    {
      action      = "redirect"
      description = "Require HTTPS for Wizard Duels"
      enabled     = true
      expression  = "(http.host eq \"${local.cloudflare_http_hosts["wizard-duels/0"]}\" and not ssl)"
      ref         = "wizard_duels_https"
      action_parameters = {
        from_value = {
          status_code = 308
          target_url = {
            expression = "concat(\"https://${local.cloudflare_http_hosts["wizard-duels/0"]}\", http.request.uri.path)"
          }
          preserve_query_string = true
        }
      }
    },
  ]
}

resource "cloudflare_ruleset" "http_ratelimit" {
  zone_id = local.cloudflare_zone_id
  kind    = "zone"
  name    = "default"
  phase   = "http_ratelimit"
  rules = [
    {
      action      = "block"
      description = "Limit excessive requests"
      enabled     = true
      expression  = "(http.request.uri.path wildcard r\"/*\")"
      ratelimit = {
        characteristics     = ["ip.src", "cf.colo.id"]
        mitigation_timeout  = 10
        period              = 10
        requests_per_period = 100
        requests_to_origin  = false
      }
      ref = "limit_excessive_requests"
    },
  ]
}

locals {
  crowdsec_waf = jsondecode(file("${path.module}/crowdsec-waf.json"))

  website_hosts = format("http.host in {%q %q}",
    local.cloudflare_http_hosts["personal-website/0"],
    local.cloudflare_http_hosts["personal-website/1"],
  )

  sensitive_paths = join(" ", formatlist("%q", local.crowdsec_waf.sensitive_paths))
  sensitive_suffixes = setintersection(local.crowdsec_waf.sensitive_paths, [
    "/.git/config", "/.git/head", "/.svn/entries",
  ])

  admin_paths = join(" or ", [
    for path in local.crowdsec_waf.admin_paths : "lower(http.request.uri.path) contains ${jsonencode(path)}"
  ])

  firewall_rules = [
    {
      action      = "block"
      description = "Block CrowdSec sensitive root paths and nested repository files"
      enabled     = true
      expression = join(" or ", concat(
        ["lower(http.request.uri.path) in {${local.sensitive_paths}}"],
        formatlist("ends_with(lower(http.request.uri.path), %q)", local.sensitive_suffixes),
      ))
      ref = "block_crowdsec_sensitive_paths"
    },

    {
      action      = "block"
      description = "Block CrowdSec virtual patch matches"
      enabled     = true
      expression  = join(" or ", values(local.crowdsec_waf.virtual_patches))
      ref         = "block_crowdsec_virtual_patches"
    },

    {
      action      = "block"
      description = "Block scanner paths on the personal website"
      enabled     = true
      expression = trimspace(<<-EOT
        ${local.website_hosts} and (
          http.request.uri.path wildcard "*.php*" or
          http.request.uri.path wildcard "*/wp-*" or
          http.request.uri.path wildcard "*/wp/*" or
          http.request.uri.path wildcard "*/wordpress*" or
          http.request.uri.path wildcard "/metrics/*" or
          http.request.uri.path wildcard "*.env.*" or
          http.request.uri.path wildcard "*/config.json" or
          http.request.uri.path wildcard "*/web.config" or
          http.request.uri.path wildcard "*/composer.json" or
          http.request.uri.path wildcard "*/composer.lock" or
          http.request.uri.path wildcard "*/database.yml" or
          http.request.uri.path wildcard "*credentials.json" or
          http.request.uri.path wildcard "/admin/*" or
          http.request.uri.path wildcard "/phpmyadmin/*" or
          lower(http.request.uri.path) in {"/wp" "/metrics" "/admin" "/phpmyadmin"} or
          (
            http.request.uri.path contains "/." and
            not (lower(http.request.uri.path) eq "/.well-known" or http.request.uri.path wildcard "/.well-known/*")
          ) or
          http.request.uri.path wildcard "/*/.*"
        )
      EOT
      )
      ref = "block_personal_website_scanners"
    },

    {
      action      = "managed_challenge"
      description = "Challenge remaining .env probes and personal website admin paths"
      enabled     = true
      expression = trimspace(<<-EOT
        (http.request.uri wildcard r"/.env*") or
        (http.request.uri wildcard r"*/.env") or
        (${local.website_hosts} and (${local.admin_paths}))
      EOT
      )
      ref = "challenge_env_scanners"
    },
  ]
}

resource "cloudflare_ruleset" "http_request_firewall_custom" {
  zone_id = local.cloudflare_zone_id
  kind    = "zone"
  name    = "default"
  phase   = "http_request_firewall_custom"
  rules   = local.firewall_rules

  lifecycle {
    precondition {
      condition     = alltrue([for rule in local.firewall_rules : length(rule.expression) <= 4096])
      error_message = "Cloudflare limits each custom rule expression to 4096 characters."
    }
  }
}
