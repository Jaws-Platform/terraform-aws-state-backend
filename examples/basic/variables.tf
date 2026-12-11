variable "account_id" {
  description = "AWS account that will own the backend."
  type        = string
}

variable "region" {
  description = "AWS Region that will contain the state bucket."
  type        = string
  default     = "us-east-1"
}

variable "bootstrap_role_arn" {
  description = "IAM role in the backend account used to run this root."
  type        = string
}

variable "writer_source_role_arn" {
  description = "Existing IAM role allowed to assume writers."
  type        = string
}

variable "recovery_source_role_arn" {
  description = "Independent existing IAM role allowed to assume recovery."
  type        = string
}
