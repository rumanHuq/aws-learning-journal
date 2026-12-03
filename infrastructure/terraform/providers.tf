terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }

    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.7"
    }
  }
}

locals {
  endpoint = var.is_local ? "http://localhost:4566" : null
}


provider "aws" {
  region                      = var.region
  skip_credentials_validation = var.is_local
  skip_metadata_api_check     = var.is_local
  skip_requesting_account_id  = var.is_local
  s3_use_path_style           = var.is_local

  endpoints {
    s3             = local.endpoint
    dynamodb       = local.endpoint
    sqs            = local.endpoint
    sns            = local.endpoint
    lambda         = local.endpoint
    iam            = local.endpoint
    sts            = local.endpoint
    ssm            = local.endpoint
    secretsmanager = local.endpoint
    events         = local.endpoint
  }
}

