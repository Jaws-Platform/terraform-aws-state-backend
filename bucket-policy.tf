locals {
  backend_access_roles = concat([local.recovery_arn], [for root in local.roots : root.writer_role_arn])
  control_plane_fences = [
    {
      Sid       = "RequireTLS"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:*"
      Resource  = [local.bucket_arn, "${local.bucket_arn}/*"]
      Condition = { Bool = { "aws:SecureTransport" = "false" } }
    },
    {
      Sid       = "RestrictBucketAdministration"
      Effect    = "Deny"
      Principal = "*"
      NotAction = concat(local.metadata_actions, local.read_lists)
      Resource  = local.bucket_arn
      Condition = { ArnNotEquals = { "aws:PrincipalArn" = var.bootstrap_role_arn } }
    },
    {
      Sid       = "RetainVersionHistory"
      Effect    = "Deny"
      Principal = "*"
      Action = [
        "s3:DeleteBucket", "s3:DeleteBucketPolicy", "s3:PutBucketVersioning",
        "s3:PutLifecycleConfiguration", "s3:PutReplicationConfiguration",
      ]
      Resource = local.bucket_arn
    },
    {
      Sid       = "LimitBucketInventory"
      Effect    = "Deny"
      Principal = "*"
      Action    = local.read_lists
      Resource  = local.bucket_arn
      Condition = { ArnNotEquals = { "aws:PrincipalArn" = concat(local.backend_access_roles, [var.bootstrap_role_arn]) } }
    },
    {
      Sid       = "VersionInventoryOnlyForRecovery"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:ListBucketVersions"
      Resource  = local.bucket_arn
      Condition = { ArnNotEquals = { "aws:PrincipalArn" = local.recovery_arn } }
    },
  ]
  object_fences = [
    {
      Sid         = "OnlyBoundObjectPaths"
      Effect      = "Deny"
      Principal   = "*"
      Action      = "s3:*"
      NotResource = concat([local.bucket_arn], local.all_arns)
    },
    {
      Sid       = "OnlyBackendObjectOperations"
      Effect    = "Deny"
      Principal = "*"
      NotAction = concat(local.read_objects, ["s3:PutObject", "s3:DeleteObject"])
      Resource  = "${local.bucket_arn}/*"
    },
    {
      Sid       = "NoStateDeleteMarkers"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:DeleteObject"
      Resource  = local.state_arns
    },
    {
      Sid       = "ExplicitVersionReadsOnlyForRecovery"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:GetObjectVersion"
      Resource  = "${local.bucket_arn}/*"
      Condition = { ArnNotEquals = { "aws:PrincipalArn" = local.recovery_arn } }
    },
    {
      Sid       = "RecoveryReadsOnly"
      Effect    = "Deny"
      Principal = "*"
      NotAction = local.read_objects
      Resource  = "${local.bucket_arn}/*"
      Condition = { ArnEquals = { "aws:PrincipalArn" = local.recovery_arn } }
    },
    {
      Sid       = "RequireBucketEncryption"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:PutObject"
      Resource  = "${local.bucket_arn}/*"
      Condition = {
        Null            = { "s3:x-amz-server-side-encryption" = "false" }
        StringNotEquals = { "s3:x-amz-server-side-encryption" = "AES256" }
      }
    },
    {
      Sid       = "RefuseCustomerEncryptionKeys"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:PutObject"
      Resource  = "${local.bucket_arn}/*"
      Condition = { Null = { "s3:x-amz-server-side-encryption-customer-algorithm" = "false" } }
    },
  ]
  root_fences = [
    for index, name in keys(local.roots) : {
      Sid       = "RestrictRoot${index}Objects"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:*"
      Resource  = [for key in local.root_keys[name] : "${local.bucket_arn}/${key}"]
      Condition = { ArnNotEquals = { "aws:PrincipalArn" = [local.roots[name].writer_role_arn, local.recovery_arn] } }
    }
  ]
  list_fences = [
    for index, name in keys(local.roles) : {
      Sid       = "RestrictRole${index}ListPrefixes"
      Effect    = "Deny"
      Principal = "*"
      Action    = local.read_lists
      Resource  = local.bucket_arn
      Condition = {
        ArnEquals       = { "aws:PrincipalArn" = "${local.account_iam_prefix}${local.roles[name].name}" }
        StringNotEquals = { "s3:prefix" = local.roles[name].prefixes }
      }
    }
  ]
  bucket_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = concat(local.control_plane_fences, local.object_fences, local.root_fences, local.list_fences)
  })
}

resource "aws_s3_bucket_policy" "state" {
  bucket = aws_s3_bucket.state.id
  policy = local.bucket_policy

  depends_on = [
    aws_s3_bucket_ownership_controls.state,
    aws_s3_bucket_public_access_block.state,
    aws_s3_bucket_server_side_encryption_configuration.state,
    aws_s3_bucket_versioning.state,
    aws_iam_role.access,
  ]

  lifecycle {
    prevent_destroy = true

    precondition {
      condition     = length(local.bucket_policy) <= 20480
      error_message = "The exact paths exceed the 20 KiB S3 bucket policy limit. Allocate multiple backends."
    }
  }
}
