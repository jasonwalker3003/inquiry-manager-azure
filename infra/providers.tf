terraform {
  required_version = ">= 1.9"
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
    # azapi talks to the Azure Resource Manager API directly. It's used for two settings azurerm
    # doesn't cover: the free Azure SQL offer, and a fully private storage account (see storage.tf).
    azapi = {
      source  = "azure/azapi"
      version = "~> 2.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
  backend "azurerm" {}
}

provider "azurerm" {
  features {
    key_vault {
      purge_soft_delete_on_destroy    = false
      recover_soft_deleted_key_vaults = true
    }
    cognitive_account {
      # Azure OpenAI accounts are soft-deleted for 48 hours; purge so the name can be reused
      purge_soft_delete_on_destroy = true
    }
  }
  resource_provider_registrations = "none"
  storage_use_azuread             = true
}

provider "azapi" {}
