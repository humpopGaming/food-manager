# Dedicated error-events table (spec 018). Separate from `aws_dynamodb_table.core`
# (dynamodb.tf) deliberately — write-heavy, TTL-churned, queried only by signature hash,
# never by household/user. A bad error-volume spike here must never contend with the
# core table's capacity (spec 018 §Clarifications 2026-09-22).
#
# Single table, two item shapes sharing a partition (contracts/error-table.md,
# 018-analytics-error-visibility/data-model.md):
#   ErrorSignature: PK=SIG#<signatureHash>  SK=META
#   ErrorEvent(raw): PK=SIG#<signatureHash>  SK=EVT#<occurredAt>#<id>
# No GSIs — every access pattern (write, increment, list a signature's raw events) is
# satisfiable within one partition by PK alone.

resource "aws_dynamodb_table" "errors" {
  name         = "ddb-foodmgr-errors-${var.env}-${local.region_label}"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "PK"
  range_key    = "SK"

  attribute {
    name = "PK"
    type = "S"
  }
  attribute {
    name = "SK"
    type = "S"
  }

  # Native TTL. Raw ErrorEvent rows: 14 days. ErrorSignature rows: 90 days (spec 018
  # §Clarifications 2026-09-22 — raw rows stay inside the privacy policy's disclosed
  # ~30-day "error reports" retention; signature rows carry no personal data per FR-010
  # so aren't covered by that disclosure). Same attribute name as the core table for
  # consistency; the differing per-item TTL values are set by application code, not here.
  ttl {
    attribute_name = "ExpiresAtEpoch"
    enabled        = true
  }

  point_in_time_recovery {
    enabled = var.enable_pitr
  }
}

output "dynamodb_errors_table_name" {
  value = aws_dynamodb_table.errors.name
}
