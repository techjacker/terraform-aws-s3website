output "name_servers" {
  description = "The hosted zone's name servers, to set at the domain registrar."
  value       = aws_route53_zone.main.name_servers
}

output "zone_id" {
  description = "The hosted zone ID."
  value       = aws_route53_zone.main.zone_id
}
