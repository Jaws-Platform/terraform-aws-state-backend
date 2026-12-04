variable "account_id" {
  description = "AWS account that owns the bucket and backend IAM roles."
  type        = string
  nullable    = false
  validation {
    condition     = can(regex("^[0-9]{12}$", var.account_id))
    error_message = "account_id must be a twelve-digit AWS account ID."
  }
}

variable "region" {
  description = "AWS Region for the bucket. The caller's provider must use this Region."
  type        = string
  nullable    = false
  validation {
    condition     = can(regex("^[a-z0-9]+(-[a-z0-9]+)+-[0-9]+$", var.region))
    error_message = "region must be an AWS Region name."
  }
}

variable "bucket_name" {
  description = "Complete S3 account-regional bucket name, including the account and Region suffix."
  type        = string
  nullable    = false
  validation {
    condition = (
      length(var.bucket_name) <= 63 &&
      can(regex("^[a-z0-9][a-z0-9-]*[a-z0-9]-${var.account_id}-${var.region}-an$", var.bucket_name))
    )
    error_message = "Use a lowercase account-regional bucket name ending in -<account>-<region>-an."
  }
}

variable "bootstrap_role_arn" {
  description = "Exact IAM role ARN allowed to manage the backend controls. The caller uses this role during bootstrap."
  type        = string
  nullable    = false
  validation {
    condition     = can(regex("^arn:[a-z0-9-]+:iam::${var.account_id}:role/[A-Za-z0-9_+=,.@/-]+$", var.bootstrap_role_arn))
    error_message = "bootstrap_role_arn must identify one IAM role in account_id."
  }
}

variable "roots" {
  description = "Exact default-workspace state keys and the dedicated writer trust for each root. Each lock key is the state key with .tflock appended."
  type = map(object({
    key              = string
    writer_role_name = string
    writer_trust = object({
      principal_arn = string
      session_user  = optional(string)
    })
  }))
  nullable = false
  validation {
    condition = length(var.roots) > 0 && alltrue([
      for name, root in var.roots : try(
        can(regex("^[A-Za-z0-9_-]+$", name)) &&
        can(regex("^[A-Za-z0-9_=-][A-Za-z0-9_./=-]*[.]tfstate$", root.key)) &&
        length(root.key) <= 1017 &&
        alltrue([for segment in split("/", root.key) : !contains(["", ".", ".."], segment)]) &&
        can(regex("^[A-Za-z0-9_+=,.@-]{1,64}$", root.writer_role_name)) &&
        can(regex("^arn:[a-z0-9-]+:iam::[0-9]{12}:role/[A-Za-z0-9_+=,.@/-]+$", root.writer_trust.principal_arn)) &&
        (root.writer_trust.session_user == null || can(regex("^[A-Za-z0-9_+=,.@-]{2,64}$", root.writer_trust.session_user))),
        false
      )
    ])
    error_message = "Provide at least one root with an exact .tfstate key, a writer role name, and exact IAM role trust. Wildcards and unsafe key segments are forbidden."
  }
  validation {
    condition     = length(distinct([for root in var.roots : try(root.key, null)])) == length(var.roots)
    error_message = "Each root requires a distinct state key."
  }
  validation {
    condition = alltrue(flatten([
      for name, root in var.roots : [
        for other_name, other in var.roots : try(!startswith(other.key, root.key), false)
        if other_name != name
      ]
    ]))
    error_message = "A root state key must not prefix another root's state key because S3 inventory is prefix-based."
  }
}

variable "recovery" {
  description = "Independent recovery IAM role and exact trusted source. Use a different source role from every writer."
  type = object({
    role_name = string
    trust = object({
      principal_arn = string
      session_user  = optional(string)
    })
  })
  nullable = false
  validation {
    condition = try(
      can(regex("^[A-Za-z0-9_+=,.@-]{1,64}$", var.recovery.role_name)) &&
      can(regex("^arn:[a-z0-9-]+:iam::[0-9]{12}:role/[A-Za-z0-9_+=,.@/-]+$", var.recovery.trust.principal_arn)) &&
      (var.recovery.trust.session_user == null || can(regex("^[A-Za-z0-9_+=,.@-]{2,64}$", var.recovery.trust.session_user))),
      false
    )
    error_message = "recovery requires a role name and one exact trusted IAM role, with an optional source session user."
  }
  validation {
    condition = try(
      alltrue([
        for principal in concat(
          [for root in var.roots : root.writer_trust.principal_arn],
          [var.bootstrap_role_arn]
        ) : lower(principal) != lower(var.recovery.trust.principal_arn)
      ]),
      false
    )
    error_message = "The recovery source principal must differ from the bootstrap principal and every writer source principal."
  }
  validation {
    condition = try(
      length(distinct(concat(
        [for root in var.roots : lower(root.writer_role_name)],
        [lower(var.recovery.role_name), lower(basename(var.bootstrap_role_arn))]
      ))) == length(var.roots) + 2,
      false
    )
    error_message = "Writer, recovery, and bootstrap IAM role names must all differ."
  }
}

variable "tags" {
  description = "Tags for the bucket and backend IAM roles."
  type        = map(string)
  nullable    = false
  default     = {}
}
