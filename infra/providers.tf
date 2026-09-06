# Terraform + AWS provider setup for the FoodManager AWS migration (spec 013).
#
# Remote state: S3 bucket + DynamoDB lock table, bootstrapped once, out of band
# (chicken-and-egg: Terraform can't manage the state store it reads its own state from on
# the very first run) — see infra/scripts/bootstrap-state.sh and infra/README.md.
#
# The backend block is PARTIAL (no bucket/key/region here) so one config can serve both
# environments — `terraform init -backend-config=backend-<env>.hcl` supplies the per-env
# state key. dev and prod keep entirely separate state files in the same bucket.

terraform {
  required_version = ">= 1.9.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  backend "s3" {
    encrypt = true
    # bucket / key / region / dynamodb_table come from backend-<env>.hcl
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project   = "foodmgr"
      ManagedBy = "terraform"
      Env       = var.env
    }
  }
}
