# Single-table DynamoDB store (spec 013 data-model.md). On-demand billing — true
# scale-to-zero for household-app traffic volume (design doc §4/§7).

resource "aws_dynamodb_table" "core" {
  name         = "ddb-foodmgr-core-${var.env}-${local.region_label}"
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
  # GSI2: Invite lookup by code alone (redemption doesn't know the household id).
  attribute {
    name = "GSI2PK"
    type = "S"
  }
  # GSI3: UserAccount lookup by Google subject.
  attribute {
    name = "GSI3PK"
    type = "S"
  }
  # GSI_AccessTokenHash / GSI_RefreshTokenHash: AlexaOAuthToken is looked up by token
  # hash, not by user — discovered while implementing the repository (not in the
  # original design doc §10, which assumed a by-user-only access pattern).
  attribute {
    name = "GSI_AccessTokenHashPK"
    type = "S"
  }
  attribute {
    name = "GSI_RefreshTokenHashPK"
    type = "S"
  }
  # GSI_TokenHash: AppSessionToken is resolved by raw bearer token on every
  # authenticated request — same reasoning as above.
  attribute {
    name = "GSI_TokenHashPK"
    type = "S"
  }

  global_secondary_index {
    name            = "GSI2"
    hash_key        = "GSI2PK"
    projection_type = "ALL"
  }
  global_secondary_index {
    name            = "GSI3"
    hash_key        = "GSI3PK"
    projection_type = "ALL"
  }
  global_secondary_index {
    name            = "GSI_AccessTokenHash"
    hash_key        = "GSI_AccessTokenHashPK"
    projection_type = "ALL"
  }
  global_secondary_index {
    name            = "GSI_RefreshTokenHash"
    hash_key        = "GSI_RefreshTokenHashPK"
    projection_type = "ALL"
  }
  global_secondary_index {
    name            = "GSI_TokenHash"
    hash_key        = "GSI_TokenHashPK"
    projection_type = "ALL"
  }

  # Native TTL (ExpiresAtEpoch, unix seconds) — table-wide, so it also covers Invite
  # items (spec 016, FR-010/US3) alongside AuthorizationCode (data-model.md
  # §AuthorizationCode, "[Layer 1]"). No cleanup job needed for either item type.
  ttl {
    attribute_name = "ExpiresAtEpoch"
    enabled        = true
  }

  point_in_time_recovery {
    enabled = var.enable_pitr
  }
}

output "dynamodb_table_name" {
  value = aws_dynamodb_table.core.name
}
