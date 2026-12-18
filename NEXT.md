# Next steps after the modernization (branch `modernize`)

The code is done and all local checks pass: `terraform fmt`, `validate`, `tflint`, `terraform test` and `pre-commit`. The steps below need AWS credentials or a decision from the owner.

## 1. Review and merge the PR
Two things in the PR need a reviewer's attention:
- The tests can't check the distribution's aliases, its TLS setting (`TLSv1.2_2021`) or the bucket's public access block. Those resources sit inside the registry modules, and test assertions can only read module outputs.
- `modules/website` is skipped by the pre-commit `terraform_validate` hook, because it declares `configuration_aliases` and Terraform can't validate it as a root module. The root `terraform validate` still covers it.

## 2. Run a real `terraform plan`
1. On an existing site, run `terraform init -reconfigure` first. The backend now locks with an S3 lock file (`use_lockfile`) instead of DynamoDB.
2. Check the plan doesn't replace the hosted zone (`aws_route53_zone`), so the name servers stay the same. The `moved` blocks in `moved.tf` should keep it in place.

## 3. Upgrade each existing site
- Set `dkim_cnames` with the keys `key1._domainkey`, `key2._domainkey` and `key3._domainkey`. Otherwise the plan deletes the Migadu DKIM records.
- Move the old `mx_txt` value and any Google verification token into `spf` and `txt_records`.
- Migrate the website by hand, as the README's "Upgrading an existing site" section describes:
  1. Free the apex and `www` names from the old distributions. Either accept a short outage (`terraform state rm`, then disable and delete the old distributions, which had `retain_on_delete = true`) or move the aliases with CloudFront's `associate-alias` process.
  2. Copy the content into the new `<domain>-site` bucket before switching DNS.
  3. Once the new site works, delete the old `<domain>` and `www.<domain>` buckets and the old certificate.

## 4. After deploying
Test a `www` redirect with an encoded query string, e.g.:
```
curl -sI 'https://www.example.com/path?q=a%20b&x=1' | grep -i location
```
AWS's docs don't say whether CloudFront Functions receive query values URL-encoded. The function passes them through unchanged, so the `location` should keep `a%20b`.

## 5. Later, by hand
Delete the DynamoDB lock table (`distinctplatform-terraform-locks`) once no site uses it.
