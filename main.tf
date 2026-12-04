data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}
data "aws_region" "current" {}

locals {
  account_iam_prefix = "arn:${data.aws_partition.current.partition}:iam::${var.account_id}:role/"
  partition_iam      = "arn:${data.aws_partition.current.partition}:iam::"
  bootstrap_session  = "arn:${data.aws_partition.current.partition}:sts::${var.account_id}:assumed-role/${basename(var.bootstrap_role_arn)}/"
  bucket_arn         = "arn:${data.aws_partition.current.partition}:s3:::${var.bucket_name}"
  recovery_arn       = "${local.account_iam_prefix}${var.recovery.role_name}"
  discovery_prefix   = "env:/"
  roots = {
    for name, root in var.roots : name => {
      key             = root.key
      lock_key        = "${root.key}.tflock"
      writer_role_arn = "${local.account_iam_prefix}${root.writer_role_name}"
    }
  }
  root_keys = {
    for name, root in local.roots : name => [root.key, root.lock_key]
  }
  state_arns = [for root in local.roots : "${local.bucket_arn}/${root.key}"]
  lock_arns  = [for root in local.roots : "${local.bucket_arn}/${root.lock_key}"]
  all_keys   = flatten(values(local.root_keys))
  all_arns   = concat(local.state_arns, local.lock_arns)
}

resource "aws_s3_bucket" "state" {
  bucket           = var.bucket_name
  bucket_namespace = "account-regional"
  force_destroy    = false
  tags             = var.tags

  lifecycle {
    prevent_destroy = true

    precondition {
      condition     = data.aws_caller_identity.current.account_id == var.account_id && data.aws_region.current.region == var.region
      error_message = "The AWS provider account and Region must match the reviewed backend binding."
    }
    precondition {
      condition = (
        startswith(var.bootstrap_role_arn, local.account_iam_prefix) &&
        (data.aws_caller_identity.current.arn == var.bootstrap_role_arn || startswith(data.aws_caller_identity.current.arn, local.bootstrap_session))
      )
      error_message = "Use the exact designated bootstrap role for management of this backend."
    }
    precondition {
      condition = alltrue([
        for principal in concat(
          [for root in var.roots : root.writer_trust.principal_arn],
          [var.recovery.trust.principal_arn]
        ) : startswith(principal, local.partition_iam)
      ])
      error_message = "Backend access role trust principals must belong to the provider's AWS partition."
    }
  }
}

resource "aws_s3_bucket_ownership_controls" "state" {
  bucket = aws_s3_bucket.state.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_public_access_block" "state" {
  bucket                  = aws_s3_bucket.state.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id

  versioning_configuration {
    status = "Enabled"
  }

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  bucket = aws_s3_bucket.state.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }

  lifecycle {
    prevent_destroy = true
  }
}
