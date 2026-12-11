mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "111111111111"
      arn        = "arn:aws:sts::111111111111:assumed-role/operations-bootstrap/review"
    }
  }

  mock_data "aws_partition" {
    defaults = {
      partition = "aws"
    }
  }

  mock_data "aws_region" {
    defaults = {
      region = "us-east-1"
    }
  }
}

run "standalone_backend_binding" {
  command = plan

  variables {
    account_id               = "111111111111"
    region                   = "us-east-1"
    bootstrap_role_arn       = "arn:aws:iam::111111111111:role/operations-bootstrap"
    writer_source_role_arn   = "arn:aws:iam::222222222222:role/platform-owner"
    recovery_source_role_arn = "arn:aws:iam::333333333333:role/recovery-owner"
  }

  assert {
    condition = (
      output.backend.bucket == "example-operations-state-111111111111-us-east-1-an" &&
      output.backend.region == "us-east-1" &&
      output.backend.account_id == "111111111111"
    )
    error_message = "The standalone root must return the exact protected account-regional backend."
  }

  assert {
    condition = (
      output.backend.roots.foundation.key == "operations/foundation.tfstate" &&
      output.backend.roots.foundation.lock_key == "operations/foundation.tfstate.tflock" &&
      output.backend.roots.runtime.key == "operations/runtime.tfstate" &&
      output.backend.roots.runtime.lock_key == "operations/runtime.tfstate.tflock" &&
      output.backend.roots.foundation.writer_role_arn ==
      "arn:aws:iam::111111111111:role/operations-foundation-state-writer" &&
      output.backend.roots.runtime.writer_role_arn ==
      "arn:aws:iam::111111111111:role/operations-runtime-state-writer" &&
      output.backend.recovery_role_arn == "arn:aws:iam::111111111111:role/operations-state-recovery"
    )
    error_message = "The standalone root must expose separate exact state and lock keys and their bound writer and recovery roles."
  }
}
