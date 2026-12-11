locals {
  metadata_actions = [
    "s3:GetBucketLocation", "s3:GetBucketOwnershipControls", "s3:GetBucketPolicy",
    "s3:GetBucketPolicyStatus", "s3:GetBucketPublicAccessBlock", "s3:GetBucketVersioning",
    "s3:GetEncryptionConfiguration", "s3:GetLifecycleConfiguration",
    "s3:GetReplicationConfiguration",
  ]
  read_objects = ["s3:GetObject", "s3:GetObjectVersion"]
  read_lists   = ["s3:ListBucket", "s3:ListBucketVersions"]
  roles = merge(
    {
      for name, root in var.roots : "writer/${name}" => {
        name         = root.writer_role_name
        trust        = root.writer_trust
        list_actions = ["s3:ListBucket"]
        prefixes     = concat([local.discovery_prefix], local.root_keys[name])
        statements = [
          {
            Effect   = "Allow"
            Action   = ["s3:GetObject", "s3:PutObject"]
            Resource = [for key in local.root_keys[name] : "${local.bucket_arn}/${key}"]
          },
          {
            Effect   = "Allow"
            Action   = ["s3:DeleteObject"]
            Resource = ["${local.bucket_arn}/${local.roots[name].lock_key}"]
          },
        ]
      }
    },
    {
      recovery = {
        name         = var.recovery.role_name
        trust        = var.recovery.trust
        list_actions = local.read_lists
        prefixes     = local.all_keys
        statements = [{
          Effect   = "Allow"
          Action   = local.read_objects
          Resource = local.all_arns
        }]
      }
    }
  )
}

resource "aws_iam_role" "access" {
  for_each             = local.roles
  name                 = each.value.name
  path                 = "/"
  max_session_duration = 3600
  tags                 = var.tags

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [merge(
      {
        Effect    = "Allow"
        Action    = "sts:AssumeRole"
        Principal = { AWS = each.value.trust.principal_arn }
      },
      each.value.trust.session_user == null ? {} : {
        Condition = { StringLike = { "aws:userid" = "*:${each.value.trust.session_user}" } }
      }
    )]
  })

  depends_on = [aws_s3_bucket.state]

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_iam_role_policy" "access" {
  for_each = local.roles
  name     = "backend-state-access"
  role     = aws_iam_role.access[each.key].name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat(
      [
        {
          Effect   = "Allow"
          Action   = local.metadata_actions
          Resource = local.bucket_arn
        },
        {
          Effect    = "Allow"
          Action    = each.value.list_actions
          Resource  = local.bucket_arn
          Condition = { StringEquals = { "s3:prefix" = each.value.prefixes } }
        },
      ],
      each.value.statements
    )
  })

  # Grant state access only after the privacy, versioning and bucket-policy resources are active.
  depends_on = [aws_s3_bucket_policy.state]

  lifecycle {
    prevent_destroy = true
  }
}
