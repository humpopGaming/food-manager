# Email sign-in codes (spec 030) — Amazon SES v2.
#
# WRITTEN, NOT APPLIED. The maintainer chooses the sender address and applies this by hand,
# then completes SES verification (and, for production sending, requests production access to
# leave the SES sandbox). Until `var.email_from_address` is set nothing here is created and the
# API's email sign-in method simply answers "not available" (EmailCode:FromAddress is empty);
# the rest of the API is unaffected.
#
# The identity is the single from-address (verified by clicking the link SES emails to it, or by
# DNS if a domain identity is created instead). The configuration set is where bounce/complaint
# handling can be attached later without changing the app.

variable "email_from_address" {
  description = <<-EOT
    The address sign-in code emails are sent from, for example noreply@your-domain. Must be an SES
    identity the maintainer can verify. Empty (the default) disables email sign-in for this
    environment: no SES resources are created and the API reports the method as unavailable.
  EOT
  type        = string
  default     = ""
}

variable "email_identity" {
  description = <<-EOT
    The SES identity to create and verify: a domain such as foodmanager.online (verified by the
    DKIM CNAME records in the ses_dkim_cname_records output), which lets any address on it,
    like noreply@foodmanager.online, send. Empty (the default) verifies email_from_address itself
    as a single-address identity, which is what dev does. A domain is needed for real delivery:
    Gmail and Outlook reject or junk mail that claims to be from @gmail.com but is not sent by
    Google, and SES will not offer production access from the console without a verified domain.
    SES identities are per account and region, so only ONE environment's Terraform may own a
    given identity; dev and prod share an account.
  EOT
  type        = string
  default     = ""
}

locals {
  email_sign_in_enabled = var.email_from_address != ""
  email_identity_name   = var.email_identity != "" ? var.email_identity : var.email_from_address
}

resource "aws_sesv2_configuration_set" "sign_in" {
  count                  = local.email_sign_in_enabled ? 1 : 0
  configuration_set_name = "ses-foodmgr-sign-in-${var.env}"

  reputation_options {
    reputation_metrics_enabled = true
  }

  sending_options {
    sending_enabled = true
  }
}

resource "aws_sesv2_email_identity" "from_address" {
  count          = local.email_sign_in_enabled ? 1 : 0
  email_identity = local.email_identity_name

  configuration_set_name = aws_sesv2_configuration_set.sign_in[0].configuration_set_name
}

# The three DKIM CNAME records to add at the DNS provider to verify a domain identity (empty for
# a single-address identity). Each is a CNAME: name = "<token>._domainkey.<domain>",
# value = "<token>.dkim.amazonses.com".
output "ses_dkim_cname_records" {
  description = "DNS CNAME records that verify the SES domain identity (empty unless email_identity is a domain)."
  value = local.email_sign_in_enabled ? [
    for t in aws_sesv2_email_identity.from_address[0].dkim_signing_attributes[0].tokens : {
      name  = "${t}._domainkey.${local.email_identity_name}"
      value = "${t}.dkim.amazonses.com"
    }
  ] : []
}

output "ses_from_identity_arn" {
  description = "ARN of the SES identity the API sends sign-in codes from (null while email sign-in is disabled)."
  value       = local.email_sign_in_enabled ? aws_sesv2_email_identity.from_address[0].arn : null
}
