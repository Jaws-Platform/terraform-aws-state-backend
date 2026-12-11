output "account_id" {
  description = "Verified AWS account for the state backend."
  value       = var.account_id
}

output "region" {
  description = "Verified AWS Region for the state backend."
  value       = var.region
}

output "bucket_name" {
  description = "Versioned S3 state bucket name."
  value       = aws_s3_bucket.state.bucket
  depends_on  = [aws_iam_role_policy.access]
}

output "bucket_arn" {
  description = "Versioned S3 state bucket ARN."
  value       = local.bucket_arn
  depends_on  = [aws_iam_role_policy.access]
}

output "roots" {
  description = "Default-workspace state key, lock key, and dedicated writer role ARN for each root."
  value       = local.roots
  depends_on  = [aws_iam_role_policy.access]
}

output "recovery_role_arn" {
  description = "The independent read-only state recovery role ARN."
  value       = local.recovery_arn
  depends_on  = [aws_iam_role_policy.access]
}
