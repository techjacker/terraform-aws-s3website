# Modernization plan: terraform-aws-s3website

Status: **ready to implement** · Branch: `modernize` · Written 2026-12-18

This repo is a **root configuration used as a per-site template**. Each site copies it, sets `terraform.tfvars` and `backend.tf`, and applies it from GitHub Actions. It is not a reusable registry module. Keep that model.

It creates: a Route 53 hosted zone, a static website (S3 + CloudFront + ACM, served on the apex and `www`), and mail DNS records (MX/SPF/DKIM/DMARC, currently for Migadu).

---

## 1. Why: current problems

Fix all of these. File references are to the current `master`.

| # | Problem | Where |
|---|---|---|
| 1 | `experiments = [module_variable_optional_attrs]` makes Terraform 1.3+ refuse to run, so the repo is stuck on 1.2 | `versions.tf` |
| 2 | `tags {` is block syntax; it must be `tags = {`. Validation fails | `dnszone/main.tf` |
| 3 | `var.region` and `var.tags` are used but never declared | `providers.tf`, `variables.tf` |
| 4 | `route53_zone_id` is a required variable that nothing uses | `variables.tf` |
| 5 | A child module with its own `provider` block can't be used with `count`, so `module "s3website" { count = ... }` is invalid | `s3website/providers.tf`, `main.tf` |
| 6 | Public bucket plus `Principal: "*"` policy. Block Public Access has been on by default for new buckets since April 2023, so this fails on fresh deploys | `s3website/main.tf` |
| 7 | Inline `website {}` / `policy` on `aws_s3_bucket` are deprecated (since AWS provider v4) | `s3website/main.tf` |
| 8 | TLS 1.0 allowed for viewers; CloudFront-to-origin traffic is plain HTTP | `s3website/main.tf` |
| 9 | Two distributions and two buckets just to redirect `www` | `s3website/main.tf` |
| 10 | `forwarded_values` is the legacy cache config; use cache policies | `s3website/main.tf` |
| 11 | The TXT record always includes `google-site-verification=` even when the value is empty. The variable isn't exposed at root | `mx/` |
| 12 | Migadu DKIM CNAMEs are hard-coded | `mx/main.tf` |
| 13 | Workflows trigger on `main`, but the default branch is `master`. Action versions are old. `env.github_repo_name` is never set | `.github/workflows/*` |
| 14 | No `.terraform.lock.hcl` committed. `bin/lockfiles` locks child modules (not needed) and leaves out `darwin_arm64` | `bin/lockfiles` |
| 15 | Old deprecated syntax: `name_servers.0`, `element(...*.x, i)`, untyped variables, `type = string` on bool variables | various |
| 16 | The DynamoDB lock table is no longer needed; the S3 backend has native locking (`use_lockfile`) | `backend.tf` |

---

## 2. Target design

### 2.1 Versions
- **Terraform:** set `required_version = ">= 1.10"` (needed for S3 native locking). Set `.terraform-version` to the latest stable 1.x release (check https://releases.hashicorp.com/terraform/).
- **AWS provider:** `~> 6.0` (latest is 6.75.0 at the time of writing).
- **Registry modules.** Pin each to an exact version and confirm it is still the latest when you implement:
  - `terraform-aws-modules/s3-bucket/aws` 5.18.0
  - `terraform-aws-modules/cloudfront/aws` 6.8.0
  - `terraform-aws-modules/acm/aws` 6.3.1
- **Read each module's README and `examples/` at the pinned version** before writing the calls. Input names changed between major versions, especially around CloudFront origin access control. Don't write input names from memory.

### 2.2 Layout

```
.
├── backend.tf          # S3 backend, use_lockfile = true, no dynamodb_table
├── versions.tf         # required_version + required_providers (aws ~> 6.0)
├── providers.tf        # provider "aws" (var.region) + provider "aws" { alias = "us_east_1" }, both with default_tags = var.tags
├── variables.tf        # all root inputs, typed, described, validated
├── main.tf             # wires modules: dns_zone, website (count), mail (count)
├── outputs.tf
├── terraform.tfvars
├── .terraform.lock.hcl # committed, multi-platform
├── modules/
│   ├── dns_zone/       # aws_route53_zone; outputs zone_id, name_servers
│   ├── website/        # s3-bucket + acm + cloudfront registry modules, CF function, R53 records, health check
│   │   └── functions/viewer_request.js
│   └── mail/           # MX, TXT (SPF/verification), DKIM CNAMEs, DMARC
└── tests/
    └── plan.tftest.hcl # terraform test using mock providers
```

Move `dnszone/`, `s3website/` and `mx/` under `modules/` with the new names. **No `provider` blocks in child modules.** `modules/website` declares
`required_providers { aws = { source = "hashicorp/aws", configuration_aliases = [aws.us_east_1] } }`, and root passes `providers = { aws = aws, aws.us_east_1 = aws.us_east_1 }`.

Use `moved {}` blocks only where an address really carries over (`module.dnszone.aws_route53_zone.main` → `module.dns_zone.aws_route53_zone.main`, and the mail records). That way existing sites don't destroy and recreate their hosted zone, which would change the name servers. Website resources are replaced by design (see §4), so they need no `moved` blocks.

### 2.3 Root variables (`variables.tf`)

Every variable gets `type` and `description`. Add `validation` where shown.

| Variable | Type | Default | Notes |
|---|---|---|---|
| `domain` | string | none | The apex domain. Validate: no `www.` prefix, no trailing dot |
| `region` | string | `"eu-west-2"` | |
| `tags` | map(string) | `{ managed_by = "terraform" }` | applied via `default_tags` |
| `enable_website` | bool | `false` | Keep the two-phase flow: the certificate can't validate until the name servers are delegated |
| `price_class` | string | `"PriceClass_200"` | Validate against the three allowed values |
| `cache_policy` | string | `"Managed-CachingOptimized"` | Name of an AWS managed cache policy, looked up with `data "aws_cloudfront_cache_policy"` |
| `enable_health_check` | bool | `false` | |
| `health_check_alarm_sns_topics` | list(string) | `[]` | |
| `enable_mail` | bool | `true` | Gates `modules/mail` |
| `mx_records` | list(string) | `[]` | e.g. `["10 aspmx1.migadu.com", "20 aspmx2.migadu.com"]` |
| `spf` | string | `null` | full value, e.g. `"v=spf1 include:spf.migadu.com -all"` |
| `txt_records` | list(string) | `[]` | extra apex TXT values (provider verification, `google-site-verification=...`). Replaces `mx_txt` and `google_site_verification` |
| `dkim_cnames` | map(string) | `{}` | name → target, e.g. `{ "key1._domainkey" = "key1.example.com._domainkey.migadu.com." }` |
| `dmarc` | string | `null` | DMARC record value |

Drop `cdn_min_ttl`, `cdn_default_ttl`, `cdn_max_ttl` and `enable_gzip`; the managed cache policy covers them (CachingOptimized enables gzip and brotli). Drop `route53_zone_id`.

### 2.4 `modules/website`

**S3 (`terraform-aws-modules/s3-bucket/aws`)**
- Bucket name: `"${var.domain}-site"`. It no longer has to match the domain, and a new name avoids clashing with the old bucket during migration.
- Private. All four Block Public Access settings on. `object_ownership = "BucketOwnerEnforced"`. SSE-S3 encryption. Versioning optional (default off).
- No website configuration.
- Bucket policy as a **separate `aws_s3_bucket_policy` resource** in this module, not passed through the module's `policy` input. This avoids a bucket ↔ distribution dependency cycle. It allows `s3:GetObject` on `arn:aws:s3:::<bucket>/*` for principal `cloudfront.amazonaws.com`, with condition `AWS:SourceArn = <distribution arn>`. Optionally add `s3:ListBucket` on the bucket ARN so missing objects return 404 instead of 403.

**ACM (`terraform-aws-modules/acm/aws`)**, with `providers = { aws = aws.us_east_1 }`
- `domain_name = var.domain`, `subject_alternative_names = ["www.${var.domain}"]`, `validation_method = "DNS"`, `zone_id = var.zone_id`, `wait_for_validation = true`.

**CloudFront (`terraform-aws-modules/cloudfront/aws`)**: one distribution
- `aliases = [domain, "www.${domain}"]`. IPv6 on. `http_version = "http2and3"`. `default_root_object = "index.html"`. `price_class = var.price_class`. `retain_on_delete = false`.
- Origin: the bucket's **regional** domain name, using an **Origin Access Control** (signing `always`, protocol `sigv4`, type `s3`), created by the module if it supports that at the pinned version, otherwise as an `aws_cloudfront_origin_access_control` resource.
- Default cache behavior: GET/HEAD (plus OPTIONS) allowed and cached, `viewer_protocol_policy = "redirect-to-https"`, `compress = true`, `cache_policy_id` from the managed-policy data source. Optionally attach the managed `SecurityHeadersPolicy` response headers policy.
- Function association: `viewer-request` → the CloudFront Function below.
- Viewer certificate: the ACM certificate ARN (use the validated ARN output so it waits for validation), `ssl_support_method = "sni-only"`, `minimum_protocol_version = "TLSv1.2_2021"`.
- Custom error responses: map 403 → 404 and 404 → 404, both with `response_page_path = "/404.html"`. Use a short `error_caching_min_ttl`, e.g. 10.

**CloudFront Function** (`aws_cloudfront_function`, `runtime = "cloudfront-js-2.0"`, `publish = true`). Load the code with `templatefile("${path.module}/functions/viewer_request.js", { domain = var.domain })`. Don't use JS template literals, because `${...}` clashes with `templatefile`. What it does:
1. If the Host header is `www.<domain>`, return a 301 to `https://<domain><uri>`, keeping the query string. Rebuild it from `event.request.querystring`, handling `multiValue`. Check against the CloudFront Functions docs whether the values arrive encoded.
2. Otherwise rewrite directory-style URIs: a path ending in `/` gets `index.html` appended; a last path segment with no `.` gets `/index.html` appended. With OAC you lose S3 website-endpoint index handling, so this replaces it.

**Route 53**
- `A` and `AAAA` alias records for both the apex and `www` → the distribution (`evaluate_target_health = false`). Use `for_each` over a set, not `count`/`element`.
- Certificate validation records are handled by the ACM module.

**Health check** (when `enable_health_check`)
- `aws_route53_health_check`: `type = "HTTPS"`, `port = 443`, `fqdn = var.domain`, `resource_path = "/"`, `enable_sni = true`.
- CloudWatch alarm in **us-east-1** (Route 53 health check metrics only exist there), same settings as today.

**Outputs:** `bucket_name`, `bucket_arn`, `distribution_id`, `distribution_arn`, `distribution_domain_name`. Expose them at root so a site's deploy job can run `aws s3 sync` and `aws cloudfront create-invalidation`.

### 2.5 `modules/dns_zone`
- `aws_route53_zone.main` with `name = var.domain`. No inline tags needed (default_tags covers them). Optionally add `Name`.
- Outputs: `zone_id`, `name_servers` (just `aws_route53_zone.main.name_servers`; no indexing).

### 2.6 `modules/mail`
- MX record only if `length(var.mx_records) > 0`.
- Apex TXT: `compact(concat([var.spf], var.txt_records))`, only created when non-empty. This fixes the empty `google-site-verification=` bug.
- DKIM: `aws_route53_record` with `for_each = var.dkim_cnames`, type CNAME, TTL 300.
- DMARC: `_dmarc.<domain>` TXT, only if `var.dmarc != null`.
- Add `moved` blocks from the old addresses. The old DKIM records were `count`-indexed (`mx_dkim_arc[0..2]`) and must map to the new `for_each` keys `key1._domainkey`..`key3._domainkey`. Put these `moved` blocks at root, addressing into the module, with a comment explaining them.

### 2.7 Backend
```hcl
terraform {
  backend "s3" {
    bucket       = "distinctplatform-tf-state"
    key          = "terraform-aws-s3website/terraform.tfstate"
    region       = "eu-west-2"
    encrypt      = true
    use_lockfile = true
  }
}
```
Add a README note: existing sites need `terraform init -reconfigure` after this change. Delete the DynamoDB table only when no site uses it any more (a manual step, outside this repo).

### 2.8 Tooling and CI
- **Lock file:** rewrite `bin/lockfiles` to lock only the root, for `linux_amd64`, `darwin_amd64` and `darwin_arm64`. Generate and commit `.terraform.lock.hcl`.
- **`.tflint.hcl`:** bump `tflint-ruleset-aws` to the latest. Add `plugin "terraform" { enabled = true, preset = "recommended" }`.
- **`.pre-commit-config.yaml`:** run `pre-commit autoupdate`. Remove the duplicate `detect-private-key` and the Python-only hooks (`check-ast`, `name-tests-test`). Point terraform-docs at README using `--output-mode inject` so the hand-written README sections survive. Add `<!-- BEGIN_TF_DOCS -->`/`<!-- END_TF_DOCS -->` markers to the README.
- **`.github/workflows/lint.yaml`:** trigger on `master`. Use current major versions of `actions/checkout`, `hashicorp/setup-terraform` (with `terraform_version` read from `.terraform-version`), `terraform-linters/setup-tflint`, `actions/setup-python` and `pre-commit/action`. Drop `setup-go`. Add a `terraform test` step.
- **`.github/workflows/terraform.yml`:** trigger on `master`. Current major versions of the same actions plus `aws-actions/configure-aws-credentials`. Replace `env.github_repo_name` with `${{ github.event.repository.name }}`. Fix the path filter typo (`terraform.yaml` → `terraform.yml`). Keep the PR/main role split and the plan/apply logic. Add `concurrency` so only one apply runs at a time.
- Delete `terraform-aws-s3website.sublime-project`, or add it to `.gitignore`.

### 2.9 Tests (`tests/plan.tftest.hcl`)
Use `mock_provider "aws" {}` and `mock_provider "aws" { alias = "us_east_1" }` with `command = plan` runs:
1. `enable_website = false`: only the zone and mail records are planned.
2. `enable_website = true`: one distribution with both aliases, `minimum_protocol_version = "TLSv1.2_2021"`, and the bucket's public access block fully on.
3. Empty `txt_records`/`spf`: no apex TXT record.
4. Validation rejects `domain = "www.example.com"`.

Mocked plans can't evaluate everything inside registry modules. If an assertion can't be made reliably under mocks, drop it rather than weaken it, and note that in the PR.

### 2.10 README
- Update the usage steps for the new variables (show a Migadu example `terraform.tfvars`).
- Add a "Deploying content" section: `aws s3 sync ./public s3://$(terraform output -raw bucket_name) --delete` plus an invalidation.
- Update the curl "Test" section. `http://www` should now give 301 to `https://www`, and `https://www` should give 301 to `https://<apex>/` with `Server: CloudFront`, not `AmazonS3`.
- Add the migration notes from §4.

---

## 3. Definition of done
- [ ] `terraform fmt -check -recursive` passes
- [ ] `terraform init -backend=false && terraform validate` passes
- [ ] `tflint --init && tflint --recursive` passes
- [ ] `terraform test` passes
- [ ] `pre-commit run --all-files` passes
- [ ] `.terraform.lock.hcl` committed
- [ ] No `provider` blocks in `modules/`; no deprecated S3 inline arguments; no `forwarded_values`
- [ ] README updated; this `PLAN.md` deleted in the final commit (or moved to `docs/`)
- [ ] Commits are on branch `modernize`; nothing pushed or merged without the owner's approval

The implementer has no AWS credentials, so `terraform plan` against real AWS is out of scope. The owner will run it.

---

## 4. Migration notes for existing sites (document only; don't automate)

Already-deployed sites will see the website resources replaced. Doing it without an outage takes manual steps:

1. The hosted zone and mail records keep their addresses (via `moved`), so the **name servers don't change**. Check that the plan shows no replacement of `aws_route53_zone`.
2. **CNAME conflict:** CloudFront won't attach `example.com` to a new distribution while the old one still holds it. Choose one:
   - **Short outage (simplest):** apply in two steps. First remove the old distributions (`terraform state rm` plus manually disable and delete them, because the old config had `retain_on_delete = true`), then apply the new config.
   - **No outage:** create the new distribution without aliases, then move the aliases using CloudFront's "move alternate domain name" (`associate-alias`) process, then import or reapply.
3. Sync site content into the new `<domain>-site` bucket before switching DNS.
4. Once it's working, delete the old `<domain>` and `www.<domain>` buckets and the old certificate.
