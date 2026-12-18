output "bucket_name" {
  description = "Name of the S3 bucket holding the site content."
  value       = module.bucket.s3_bucket_id
}

output "bucket_arn" {
  description = "ARN of the S3 bucket holding the site content."
  value       = module.bucket.s3_bucket_arn
}

output "distribution_id" {
  description = "CloudFront distribution ID."
  value       = module.cdn.cloudfront_distribution_id
}

output "distribution_arn" {
  description = "CloudFront distribution ARN."
  value       = module.cdn.cloudfront_distribution_arn
}

output "distribution_domain_name" {
  description = "CloudFront distribution domain name."
  value       = module.cdn.cloudfront_distribution_domain_name
}

output "dns_names" {
  description = "Names that have A and AAAA alias records pointing at the distribution."
  value       = toset([for r in aws_route53_record.alias : r.name])
}
