# Terraform S3 Website & Mail DNS

A per-site template. Copy this repo for each site, set `terraform.tfvars` and `backend.tf`, and apply it with Terraform.

It creates:
- a Route 53 hosted zone for the domain
- a static website: a private S3 bucket served by one CloudFront distribution (Origin Access Control, ACM certificate, HTTP/2 and HTTP/3, IPv6) on the apex. `www` redirects to the apex with a 301
- mail DNS records: MX, apex TXT (SPF and verification tokens), DKIM CNAMEs and DMARC

## Usage Guide

### 1. Set `terraform.tfvars`
```HCL
domain = "example.com"

enable_website = false

# Mail (Migadu example)
mx_records  = ["10 aspmx1.migadu.com", "20 aspmx2.migadu.com"]
spf         = "v=spf1 include:spf.migadu.com -all"
txt_records = ["hosted-email-verify=xxxxxxxx", "google-site-verification=xxxxxxxx"]
dkim_cnames = {
  "key1._domainkey" = "key1.example.com._domainkey.migadu.com."
  "key2._domainkey" = "key2.example.com._domainkey.migadu.com."
  "key3._domainkey" = "key3.example.com._domainkey.migadu.com."
}
dmarc = "v=DMARC1; p=quarantine;"
```
Leave the mail variables unset (or set `enable_mail = false`) to skip mail records.

### 2. Update `backend.tf`
Change the key to `<repo-name>/terraform.tfstate`, e.g.:
```HCL
  key = "terraform-aws-s3website/terraform.tfstate"
```
State locking uses an S3 lock file (`use_lockfile = true`), so no DynamoDB table is needed.

### 3. Run `terraform apply`
With AWS credentials for the target account:
```
$ terraform init
$ terraform plan
$ terraform apply
```
CI only lints and tests (`.github/workflows/lint.yaml`) and needs no AWS credentials.

### 4. Set the name servers at your domain registrar
Copy them from the output into Namecheap or similar:
```
$ terraform output name_servers
```

### 5. Enable the website in `terraform.tfvars`
```HCL
enable_website = true
```
Do this only after the name servers are delegated. Otherwise the ACM certificate can't validate and the apply waits until it times out.

### 6. Push to `master` again to apply

## Deploying content

Upload the site to the bucket, then invalidate the CloudFront cache:
```Shell
$ aws s3 sync ./public "s3://$(terraform output -raw bucket_name)" --delete
$ aws cloudfront create-invalidation \
    --distribution-id "$(terraform output -raw distribution_id)" \
    --paths '/*'
```
Paths ending in `/`, and paths whose last segment has no `.`, are served from `index.html` in that folder: `/blog/` and `/blog` both serve `/blog/index.html`. Missing pages serve `/404.html` with a 404 status.

-------------------------------------------
## Local Dev Setup
### 1. Install Dependencies
Install [Terraform](https://developer.hashicorp.com/terraform/install) (version in `.terraform-version`), [pre-commit](https://pre-commit.com/), [tflint](https://github.com/terraform-linters/tflint) and [terraform-docs](https://terraform-docs.io/).
```
$ pip install pre-commit
$ brew install tflint terraform-docs
```
### 2. Initialise pre-commit hooks and tflint
```
$ tflint --init
$ pre-commit install
```
### 3. Update the lock file
Adds provider checksums for linux_amd64, darwin_amd64 and darwin_arm64 to `.terraform.lock.hcl` ([docs](https://developer.hashicorp.com/terraform/language/files/dependency-lock)):
```
$ make lockfiles
```
### 4. Run tests and lint
The tests are plan-only and use mocked providers, so they need no AWS credentials.
```
$ terraform init -backend=false
$ terraform test
$ pre-commit run --all-files
```

-------------------------------------------
## Test
```Shell
$ curl -sI http://example.com | grep -E '(301|Server|Location|X-Cache|HTTP)'
  HTTP/1.1 301 Moved Permanently
  Server: CloudFront
  Location: https://example.com/
  X-Cache: Redirect from cloudfront

$ curl -sI https://example.com | grep -E '(X-Cache|HTTP)'
  HTTP/2 200
  x-cache: Hit from cloudfront

$ curl -sI http://www.example.com | grep -E '(301|Server|Location|X-Cache|HTTP)'
  HTTP/1.1 301 Moved Permanently
  Server: CloudFront
  Location: https://www.example.com/
  X-Cache: Redirect from cloudfront

$ curl -sI https://www.example.com | grep -Ei '(301|Server|Location|HTTP)'
  HTTP/2 301
  server: CloudFront
  location: https://example.com/
```
`https://www` is now redirected by a CloudFront Function, so the `Server` header is `CloudFront`, not `AmazonS3`.

-------------------------------------------
## Upgrading an existing site

### Backend
`backend.tf` no longer uses the DynamoDB lock table. After pulling this change, run:
```
$ terraform init -reconfigure
```
Delete the DynamoDB table (`distinctplatform-terraform-locks`) by hand once no site uses it any more.

### Mail records
The old configuration always created three Migadu DKIM CNAMEs. To keep them, set `dkim_cnames` with the keys `key1._domainkey`, `key2._domainkey` and `key3._domainkey`, as in the example above. `moved` blocks in `moved.tf` then keep the records in place. Move the old `mx_txt` value and any Google verification token into `spf`/`txt_records`.

### Website (manual steps)
The website resources are replaced, not moved. Doing that without an outage takes manual steps:

1. The hosted zone and mail records keep their addresses through `moved` blocks, so **the name servers don't change**. Check that the plan doesn't replace `aws_route53_zone`.
2. **CNAME conflict:** CloudFront won't attach `example.com` to a new distribution while the old one still holds it. Choose one:
   - **Short outage (simplest):** apply in two steps. First remove the old distributions: run `terraform state rm`, then disable and delete them by hand, because the old config set `retain_on_delete = true`. Then apply the new config.
   - **No outage:** create the new distribution without aliases, move the aliases with CloudFront's "move alternate domain name" (`associate-alias`) process, then import or reapply.
3. Sync the site content into the new `<domain>-site` bucket before switching DNS.
4. Once the new site works, delete the old `<domain>` and `www.<domain>` buckets and the old certificate.

-------------------------------------------
<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.10 |
| <a name="requirement_aws"></a> [aws](#requirement\_aws) | ~> 6.0 |

## Providers

No providers.

## Modules

| Name | Source | Version |
| ---- | ------ | ------- |
| <a name="module_dns_zone"></a> [dns\_zone](#module\_dns\_zone) | ./modules/dns_zone | n/a |
| <a name="module_mail"></a> [mail](#module\_mail) | ./modules/mail | n/a |
| <a name="module_website"></a> [website](#module\_website) | ./modules/website | n/a |

## Resources

No resources.

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_cache_policy"></a> [cache\_policy](#input\_cache\_policy) | Name of the AWS managed CloudFront cache policy for the default cache behavior. | `string` | `"Managed-CachingOptimized"` | no |
| <a name="input_dkim_cnames"></a> [dkim\_cnames](#input\_dkim\_cnames) | DKIM CNAME records: record name (relative to the zone) to target. | `map(string)` | `{}` | no |
| <a name="input_dmarc"></a> [dmarc](#input\_dmarc) | Value of the `_dmarc` TXT record, e.g. `v=DMARC1; p=quarantine;`. Not created when null. | `string` | `null` | no |
| <a name="input_domain"></a> [domain](#input\_domain) | The apex domain to manage, e.g. `example.com`. Must not start with `www.` or end with a dot. | `string` | n/a | yes |
| <a name="input_enable_health_check"></a> [enable\_health\_check](#input\_enable\_health\_check) | Create a Route 53 HTTPS health check on the apex and a CloudWatch alarm for it. Health checks are billed monthly. | `bool` | `false` | no |
| <a name="input_enable_mail"></a> [enable\_mail](#input\_enable\_mail) | Create the mail DNS records (MX, SPF/TXT, DKIM, DMARC). | `bool` | `true` | no |
| <a name="input_enable_versioning"></a> [enable\_versioning](#input\_enable\_versioning) | Enable versioning on the website content bucket. | `bool` | `false` | no |
| <a name="input_enable_website"></a> [enable\_website](#input\_enable\_website) | Create the website (S3, CloudFront, ACM). Enable only after the hosted zone's name servers are delegated at the registrar, otherwise the certificate cannot validate. | `bool` | `false` | no |
| <a name="input_health_check_alarm_sns_topics"></a> [health\_check\_alarm\_sns\_topics](#input\_health\_check\_alarm\_sns\_topics) | SNS topic ARNs (in us-east-1) notified when the health check alarm changes state. | `list(string)` | `[]` | no |
| <a name="input_mx_records"></a> [mx\_records](#input\_mx\_records) | MX record values, e.g. `["10 aspmx1.migadu.com", "20 aspmx2.migadu.com"]`. No MX record is created when empty. | `list(string)` | `[]` | no |
| <a name="input_price_class"></a> [price\_class](#input\_price\_class) | CloudFront price class: `PriceClass_100`, `PriceClass_200` or `PriceClass_All`. | `string` | `"PriceClass_200"` | no |
| <a name="input_region"></a> [region](#input\_region) | AWS region for regional resources (the S3 bucket). | `string` | `"eu-west-2"` | no |
| <a name="input_spf"></a> [spf](#input\_spf) | Full SPF value for the apex TXT record, e.g. `v=spf1 include:spf.migadu.com -all`. | `string` | `null` | no |
| <a name="input_tags"></a> [tags](#input\_tags) | Tags applied to every resource through the provider's default\_tags. | `map(string)` | <pre>{<br/>  "managed_by": "terraform"<br/>}</pre> | no |
| <a name="input_txt_records"></a> [txt\_records](#input\_txt\_records) | Extra apex TXT values, such as mail provider or `google-site-verification=...` tokens. | `list(string)` | `[]` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_bucket_arn"></a> [bucket\_arn](#output\_bucket\_arn) | ARN of the S3 bucket holding the site content. Null when the website is disabled. |
| <a name="output_bucket_name"></a> [bucket\_name](#output\_bucket\_name) | Name of the S3 bucket holding the site content. Null when the website is disabled. |
| <a name="output_distribution_arn"></a> [distribution\_arn](#output\_distribution\_arn) | CloudFront distribution ARN. Null when the website is disabled. |
| <a name="output_distribution_domain_name"></a> [distribution\_domain\_name](#output\_distribution\_domain\_name) | CloudFront distribution domain name. Null when the website is disabled. |
| <a name="output_distribution_id"></a> [distribution\_id](#output\_distribution\_id) | CloudFront distribution ID, for cache invalidations. Null when the website is disabled. |
| <a name="output_name_servers"></a> [name\_servers](#output\_name\_servers) | The hosted zone's name servers, to set at the domain registrar. |
| <a name="output_zone_id"></a> [zone\_id](#output\_zone\_id) | The Route 53 hosted zone ID. |
<!-- END_TF_DOCS -->
