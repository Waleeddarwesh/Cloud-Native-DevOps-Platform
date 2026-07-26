# IAM policy documents

Policies kept as standalone JSON where they are long enough that an inline
`jsonencode()` block in HCL becomes hard to review. The Terraform IAM module
reads them with `file()`.

| File | Attached to | Grants |
|------|-------------|--------|
| `jenkins-ecr-push.json` | the CI/CD instance role | push and pull on platform repositories only, with an explicit deny on deletes |

## Conventions

- **Every statement has a `Sid`.** An unnamed statement in a 200-line policy is
  impossible to discuss in a review.
- **Resource-scoped wherever the action supports it.** Where AWS requires `*`
  — `ecr:GetAuthorizationToken` is the common case — say so in the document.
- **Explicit `Deny` for destructive actions.** A deny cannot be overridden by a
  later allow, which makes it the right tool for "never, under any
  circumstances".
- **Account IDs are placeholders here** and templated by Terraform. Committing a
  real account ID is not a vulnerability, but it is unnecessary exposure.
