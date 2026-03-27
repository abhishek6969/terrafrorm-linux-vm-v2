#------------------------------------------------------------
# Terraform and Provider Version Constraints
#------------------------------------------------------------
terraform {
  required_version = ">= 1.10"


  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
  }
}

# provider "azurerm" {
#   features {}
# }
