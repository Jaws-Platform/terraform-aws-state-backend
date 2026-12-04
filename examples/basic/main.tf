terraform {
  required_version = "= 1.13.11"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "= 6.73.0"
    }
  }
}

provider "aws" {
  allowed_account_ids = [var.account_id]
  region              = var.region
}

module "backend" {
  source = "../.."

  account_id         = var.account_id
  region             = var.region
  bucket_name        = "example-operations-state-${var.account_id}-${var.region}-an"
  bootstrap_role_arn = var.bootstrap_role_arn

  roots = {
    foundation = {
      key              = "operations/foundation.tfstate"
      writer_role_name = "operations-foundation-state-writer"
      writer_trust     = { principal_arn = var.writer_source_role_arn }
    }
    runtime = {
      key              = "operations/runtime.tfstate"
      writer_role_name = "operations-runtime-state-writer"
      writer_trust     = { principal_arn = var.writer_source_role_arn }
    }
  }

  recovery = {
    role_name = "operations-state-recovery"
    trust     = { principal_arn = var.recovery_source_role_arn }
  }
}

output "backend" {
  value = {
    bucket            = module.backend.bucket_name
    region            = module.backend.region
    account_id        = module.backend.account_id
    roots             = module.backend.roots
    recovery_role_arn = module.backend.recovery_role_arn
  }
}
