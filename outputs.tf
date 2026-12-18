output "name_servers" {
  description = "The hosted zone's name servers, to set at the domain registrar."
  value       = module.dns_zone.name_servers
}

output "zone_id" {
  description = "The Route 53 hosted zone ID."
  value       = module.dns_zone.zone_id
}

output "bucket_name" {
  description = "Name of the S3 bucket holding the site content. Null when the website is disabled."
  value       = try(module.website[0].bucket_name, null)
}

output "bucket_arn" {
  description = "ARN of the S3 bucket holding the site content. Null when the website is disabled."
  value       = try(module.website[0].bucket_arn, null)
}

output "distribution_id" {
  description = "CloudFront distribution ID, for cache invalidations. Null when the website is disabled."
  value       = try(module.website[0].distribution_id, null)
}

output "distribution_arn" {
  description = "CloudFront distribution ARN. Null when the website is disabled."
  value       = try(module.website[0].distribution_arn, null)
}

output "distribution_domain_name" {
  description = "CloudFront distribution domain name. Null when the website is disabled."
  value       = try(module.website[0].distribution_domain_name, null)
}
