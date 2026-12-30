variable "karakeep_gemini_api_key" {
  description = "Google AI Studio key from TF_VAR_karakeep_gemini_api_key in h8s-secrets."
  type        = string
  sensitive   = true
  nullable    = false

  validation {
    condition     = length(trimspace(var.karakeep_gemini_api_key)) > 0
    error_message = "Supply a Gemini API key for Karakeep."
  }
}

resource "random_password" "karakeep" {
  for_each = toset(["oidc-client", "session", "meilisearch"])
  length   = 64
  special  = false
}
