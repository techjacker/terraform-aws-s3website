provider "aws" {
  region = var.region

  default_tags {
    tags = var.tags
  }
}

# CloudFront requires its ACM certificate in us-east-1, and Route 53 health
# check metrics are only published there.
provider "aws" {
  alias  = "us_east_1"
  region = "us-east-1"

  default_tags {
    tags = var.tags
  }
}
