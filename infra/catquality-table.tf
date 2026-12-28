# Categorisation quality data (spec 033). Its own table, apart from the core and error tables: its own
# retention, and nothing in it is read by the app or alarmed on.
#
# One partition per UTC day and kind, so the report queries and never scans
# (specs/033-categorisation-quality-data-richer/data-model.md):
#   outcome:      PK=OUTCOME#<day>  SK=<receivedAt>#<id>
#   shared name:  PK=NAME#<day>     SK=<day>#<id>   (no time of day is stored)
#   daily salt:   PK=SALT#<day>     SK=SALT
#   sender count: PK=CAP#<day>      SK=<senderHash>

resource "aws_dynamodb_table" "catquality" {
  name         = "ddb-foodmgr-catquality-${var.env}-${local.region_label}"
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

  # Records: 90 days (set by the API). Salts and counters: the end of the following day.
  ttl {
    attribute_name = "ExpiresAtEpoch"
    enabled        = true
  }

  point_in_time_recovery {
    # Never: a restore would bring back names and salts after their promised expiry.
    enabled = false
  }
}

output "dynamodb_catquality_table_name" {
  value = aws_dynamodb_table.catquality.name
}
