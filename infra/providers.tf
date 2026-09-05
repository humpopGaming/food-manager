# Terraform + AWS provider setup for the FoodManager AWS migration (spec 013).
#
# Remote state: S3 bucket + DynamoDB lock table, matching the "idempotent, safe to
# re-run" property this repo's existing deploy-api.ps1/main.bicep already document for
# the Azure side (design doc §9). The backend bucket/table themselves are bootstrapped
# once, out of band (chicken-and-egg: Terraform can't manage the state store it reads
# its own state from on the very first run) — see infra/README.md.

terraform {
  required_version = ">= 1.9.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  backend "s3" {
    bucket         = "s3-foodmgr-tfstate-prod" # bootstrapped once, see infra/README.md
    key            = "foodmgr/terraform.tfstate"
    region         = "eu-west-1"
    dynamodb_table = "ddb-foodmgr-tflock-prod"
    encrypt        = true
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

variable "aws_region" {
  description = "AWS region for all resources (design doc: eu-west-1, matching the existing Alexa proxy Lambda)."
  type        = string
  default     = "eu-west-1"
}

variable "env" {
  description = "Environment label, following NAMING.md."
  type        = string
  default     = "prod"
}
