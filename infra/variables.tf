variable "prefix" {
  description = "Short name used in every resource name"
  type        = string
  validation {
    condition     = can(regex("^[a-z][a-z0-9]{2,7}$", var.prefix))
    error_message = "3-8 lowercase letters or digits, starting with a letter."
  }
}

variable "location" {
  type    = string
  default = "uksouth"
}

variable "p3_prefix" {
  description = "The prefix used in Project 3, whose network this app is deployed into"
  type        = string
  default     = "jwnet"
}

variable "image" {
  description = "Container image the VMs run, e.g. ghcr.io/<owner>/inquiry-manager-azure:live"
  type        = string
}

variable "staff_email" {
  description = "Where urgent alerts and daily summaries go. Set with TF_VAR_staff_email, never in a file."
  type        = string
  sensitive   = true
}

variable "admin_object_id" {
  description = "Your own Entra ID object ID, given data access to Search, OpenAI and Key Vault"
  type        = string
}

variable "enable_compute" {
  description = "Lab switch: load balancer, scale set, private endpoints and the NSG rule (billed by the hour)"
  type        = bool
  default     = false
}

variable "enable_private_endpoints" {
  description = "Lab switch: the SQL, Blob and Queue private endpoints without the scale set (Project 5's AKS uses them)"
  type        = bool
  default     = false
}

variable "vm_size" {
  type    = string
  default = "Standard_B2ats_v2"
}

variable "chat_model" {
  type = object({ name = string, version = string, sku = string, capacity = number })
  default = {
    name     = "gpt-5.4-mini"
    version  = "2026-03-17"
    sku      = "GlobalStandard"
    capacity = 20 # thousands of tokens per minute
  }
}

variable "embedding_model" {
  type = object({ name = string, version = string, sku = string, capacity = number })
  default = {
    name     = "text-embedding-3-small"
    version  = "1"
    sku      = "GlobalStandard"
    capacity = 20
  }
}
