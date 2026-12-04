mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "111111111111"
      arn        = "arn:aws:sts::111111111111:assumed-role/state-bootstrap/reviewed-bootstrap"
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

variables {
  account_id         = "111111111111"
  region             = "us-east-1"
  bucket_name        = "example-state-111111111111-us-east-1-an"
  bootstrap_role_arn = "arn:aws:iam::111111111111:role/state-bootstrap"
  roots = {
    foundation = {
      key              = "platform/foundation.tfstate"
      writer_role_name = "foundation-state-writer"
      writer_trust = {
        principal_arn = "arn:aws:iam::222222222222:role/platform-owner"
        session_user  = "operator"
      }
    }
    runtime = {
      key              = "platform/runtime.tfstate"
      writer_role_name = "runtime-state-writer"
      writer_trust = {
        principal_arn = "arn:aws:iam::222222222222:role/platform-owner"
        session_user  = "operator"
      }
    }
  }
  recovery = {
    role_name = "platform-state-recovery"
    trust = {
      principal_arn = "arn:aws:iam::333333333333:role/recovery-owner"
    }
  }
}

run "creates_private_bucket_and_native_lock_bindings" {
  command = plan

  assert {
    condition = (
      aws_s3_bucket.state.bucket_namespace == "account-regional" &&
      !aws_s3_bucket.state.force_destroy &&
      aws_s3_bucket_ownership_controls.state.rule[0].object_ownership == "BucketOwnerEnforced" &&
      aws_s3_bucket_public_access_block.state.block_public_acls &&
      aws_s3_bucket_public_access_block.state.ignore_public_acls &&
      aws_s3_bucket_public_access_block.state.block_public_policy &&
      aws_s3_bucket_public_access_block.state.restrict_public_buckets &&
      aws_s3_bucket_versioning.state.versioning_configuration[0].status == "Enabled" &&
      one(aws_s3_bucket_server_side_encryption_configuration.state.rule).apply_server_side_encryption_by_default[0].sse_algorithm == "AES256"
    )
    error_message = "The state bucket must be private, encrypted and protected by versioning."
  }

  assert {
    condition = (
      output.roots.foundation.lock_key == "platform/foundation.tfstate.tflock" &&
      output.roots.runtime.lock_key == "platform/runtime.tfstate.tflock" &&
      output.roots.foundation.writer_role_arn == "arn:aws:iam::111111111111:role/foundation-state-writer" &&
      output.recovery_role_arn == "arn:aws:iam::111111111111:role/platform-state-recovery"
    )
    error_message = "Each exact state key must have an adjacent native lock and a dedicated writer."
  }

  assert {
    condition = (
      jsondecode(aws_iam_role.access["writer/foundation"].assume_role_policy).Statement[0].Principal.AWS ==
      var.roots.foundation.writer_trust.principal_arn &&
      jsondecode(aws_iam_role.access["writer/foundation"].assume_role_policy).Statement[0].Condition.StringLike["aws:userid"] ==
      "*:operator" &&
      jsondecode(aws_iam_role.access["recovery"].assume_role_policy).Statement[0].Principal.AWS ==
      var.recovery.trust.principal_arn
    )
    error_message = "Trust must retain the exact writer and independent recovery identities."
  }
}

run "policies_fence_object_paths_and_access" {
  command = plan

  assert {
    condition = (
      toset(jsondecode(aws_iam_role_policy.access["writer/foundation"].policy).Statement[1].Condition.StringEquals["s3:prefix"]) ==
      toset(["env:/", "platform/foundation.tfstate", "platform/foundation.tfstate.tflock"]) &&
      toset(jsondecode(aws_iam_role_policy.access["writer/foundation"].policy).Statement[2].Resource) ==
      toset(["arn:aws:s3:::example-state-111111111111-us-east-1-an/platform/foundation.tfstate", "arn:aws:s3:::example-state-111111111111-us-east-1-an/platform/foundation.tfstate.tflock"]) &&
      toset(jsondecode(aws_iam_role_policy.access["writer/foundation"].policy).Statement[3].Resource) ==
      toset(["arn:aws:s3:::example-state-111111111111-us-east-1-an/platform/foundation.tfstate.tflock"]) &&
      toset(jsondecode(aws_iam_role_policy.access["writer/foundation"].policy).Statement[3].Action) ==
      toset(["s3:DeleteObject"])
    )
    error_message = "The writer may list and operate on only its own state and native lock."
  }

  assert {
    condition = (
      toset(jsondecode(aws_iam_role_policy.access["recovery"].policy).Statement[1].Action) ==
      toset(["s3:ListBucket", "s3:ListBucketVersions"]) &&
      toset(jsondecode(aws_iam_role_policy.access["recovery"].policy).Statement[2].Action) ==
      toset(["s3:GetObject", "s3:GetObjectVersion"]) &&
      length(jsondecode(aws_iam_role_policy.access["recovery"].policy).Statement) == 3
    )
    error_message = "The recovery role must have read-only access to the current state and exact versions."
  }

  assert {
    condition = contains([
      for statement in jsondecode(aws_s3_bucket_policy.state.policy).Statement :
      contains(statement.NotAction, "s3:GetObjectVersion") && !contains(statement.NotAction, "s3:DeleteObjectVersion")
      if statement.Sid == "OnlyBackendObjectOperations" && statement.Effect == "Deny"
      ], true) && contains([
      for statement in jsondecode(aws_s3_bucket_policy.state.policy).Statement :
      statement.Action == "s3:DeleteObject" && length(statement.Resource) == 2
      if statement.Sid == "NoStateDeleteMarkers" && statement.Effect == "Deny"
      ], true) && contains([
      for statement in jsondecode(aws_s3_bucket_policy.state.policy).Statement :
      statement.Condition.ArnNotEquals["aws:PrincipalArn"] == output.recovery_role_arn
      if statement.Sid == "ExplicitVersionReadsOnlyForRecovery" && statement.Effect == "Deny"
    ], true)
    error_message = "The bucket must deny permanent object version changes, state deletes, and version reads by non-recovery identities."
  }
}

run "rejects_wrong_account" {
  command = plan

  override_data {
    target = data.aws_caller_identity.current
    values = {
      account_id = "444444444444"
    }
  }

  expect_failures = [aws_s3_bucket.state]
}

run "rejects_wrong_region" {
  command = plan

  override_data {
    target = data.aws_region.current
    values = {
      region = "us-west-2"
    }
  }

  expect_failures = [aws_s3_bucket.state]
}

run "rejects_unapproved_bootstrap_session" {
  command = plan

  override_data {
    target = data.aws_caller_identity.current
    values = {
      arn = "arn:aws:sts::111111111111:assumed-role/other-bootstrap/reviewed-bootstrap"
    }
  }

  expect_failures = [aws_s3_bucket.state]
}

run "rejects_shared_recovery_trust" {
  command = plan

  variables {
    recovery = {
      role_name = "platform-state-recovery"
      trust = {
        principal_arn = "arn:aws:iam::222222222222:role/platform-owner"
      }
    }
  }

  expect_failures = [var.recovery]
}

run "rejects_bootstrap_as_recovery_trust" {
  command = plan

  variables {
    recovery = {
      role_name = "platform-state-recovery"
      trust = {
        principal_arn = "arn:aws:iam::111111111111:role/state-bootstrap"
      }
    }
  }

  expect_failures = [var.recovery]
}

run "rejects_overlapping_inventory_prefixes" {
  command = plan

  variables {
    roots = {
      foundation = {
        key              = "platform/foundation.tfstate"
        writer_role_name = "foundation-state-writer"
        writer_trust = {
          principal_arn = "arn:aws:iam::222222222222:role/platform-owner"
        }
      }
      runtime = {
        key              = "platform/foundation.tfstate/runtime.tfstate"
        writer_role_name = "runtime-state-writer"
        writer_trust = {
          principal_arn = "arn:aws:iam::222222222222:role/platform-owner"
        }
      }
    }
  }

  expect_failures = [var.roots]
}
