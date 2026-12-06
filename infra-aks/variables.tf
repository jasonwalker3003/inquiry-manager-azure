variable "prefix" {
  description = "Project 4's prefix: this project builds into the same resource group and reuses its services"
  type        = string
}

variable "p3_prefix" {
  description = "Project 3's prefix, whose dev spoke network the cluster joins"
  type        = string
  default     = "jwnet"
}

variable "location" {
  type    = string
  default = "uksouth"
}

variable "admin_object_id" {
  description = "Your own Entra ID object ID: made a cluster admin so kubectl works for you"
  type        = string
}

variable "node_vm_size" {
  description = "Node size: at least 2 vCPUs and 4 GB for a system node pool"
  type        = string
  default     = "Standard_D2as_v5"
}

variable "node_min_count" {
  type    = number
  default = 1
}

variable "node_max_count" {
  description = "Cluster autoscaler cap, to bound the cost"
  type        = number
  default     = 3
}

variable "aks_subnet_cidr" {
  description = "A new subnet in Project 3's dev spoke for the AKS nodes"
  type        = string
  default     = "10.20.16.0/22"
}
