# Standalone backend example

This root creates a state bucket and separate writer roles for a foundation and a runtime root. It also creates a read-only recovery role with independent trust. Run it using an authorized bootstrap role, with an encrypted local state and an independent encrypted backup.

Supply your own values for `account_id`, `region`, `bootstrap_role_arn`, `writer_source_role_arn`, and `recovery_source_role_arn` in a private variables file. The example derives the complete account-regional bucket name from the account and Region. Review the physical name and role bindings before planning. Run the following verification commands from this directory.

```sh
tofu init -backend=false -input=false -lockfile=readonly
tofu validate
tofu test
```

The mock plan exercises the caller's module configuration and output bindings without AWS credentials. For a reviewed live apply, use a protected working directory with the required AWS identities and encrypted bootstrap state. Use the resulting `backend` output to configure each later root with its own native S3 lock and writer. [Backend and recovery instructions](../../README.md#outputs-and-backend-binding)
