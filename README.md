# AWS state backend for OpenTofu

Creates a versioned S3 bucket in the account-regional namespace, adjacent native lock keys, a dedicated writer role per calling root, and an independent recovery role. The AWS provider account, Region, and bootstrap role must match the supplied binding. Run the bootstrap root with its own encrypted local state and retain a separately recoverable encrypted backup. The [standalone example](examples/basic) runs with OpenTofu 1.13.11 and AWS provider 6.73.0.

## Inputs

| Input | Purpose |
| --- | --- |
| `account_id` and `region` | Backend account and Region. Supply the AWS provider from the calling root. |
| `bucket_name` | The full owned S3 name ending in `-<account>-<region>-an`. |
| `bootstrap_role_arn` | The exact role in the backend account authorized for this module’s control plane. |
| `roots` | A map of roots. Each entry takes an exact `key` ending in `.tfstate`, `writer_role_name`, and a `writer_trust` object. Choose keys with distinct S3 discovery prefixes. |
| `recovery` | `role_name` and a `trust` object bound to an independent source IAM role. |
| `tags` | Optional tags on the bucket and access roles. |

Each trust object takes `principal_arn` for one existing IAM role and an optional `session_user` that matches the source role session's user ID suffix. The source role needs its own permission to assume the corresponding backend role. The calling root owns the AWS credentials and each backend profile.

## Outputs and backend binding

Use the returned `bucket_name`, `bucket_arn`, `region` and `account_id`. The `roots` entries return the `key`, `lock_key` and `writer_role_arn`. The `recovery_role_arn` returns the independent reader.

For each later root, use the `default` workspace with the exact key and corresponding writer. Provide the bucket and Region from the bootstrap outputs, use `workspace_key_prefix = "env:"`, `encrypt = true`, `use_lockfile = true`, and set `allowed_account_ids` to the backend account. A named backend credential profile can assume the output writer role while a separate provider profile performs that root's infrastructure operations. Avoid recording session credentials in backend arguments or plans. [OpenTofu S3 backend](https://opentofu.org/docs/language/settings/backends/s3/)

The bucket enforces TLS, AES256 encryption, bucket-owner enforcement, and all four public access blocks. OpenTofu installs the bucket policy and versioning before adding the identity grants. A writer reads and writes its state and lock, and can delete only the current lock. The recovery role lists and fetches retained versions for the exact bound keys. The bucket policy blocks deletes of state keys and object versions, rejects access to unbound paths, and blocks changes to versioning, retention, and replication. Bootstrap retains control-plane permissions through the designated role. Wait for initial S3 versioning propagation, then qualify lock contention and independent version recovery before using the backend for a workload. [S3 versioning](https://docs.aws.amazon.com/AmazonS3/latest/userguide/Versioning.html)

## Local checks

Run `tofu init -backend=false`, `tofu fmt -check -recursive`, `tofu validate`, and `tofu test`. The tests use mock AWS provider data and inspect the generated IAM policies. A release qualification also needs a protected AWS rehearsal for account checks, locking, retry and version recovery.
