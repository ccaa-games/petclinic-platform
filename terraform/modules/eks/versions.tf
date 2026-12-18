terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source = "hashicorp/aws"
      # >= 5.81: aws_iam_openid_connect_provider no longer requires thumbprint_list
      version = ">= 5.81.0, < 6.0.0"
    }
  }
}
