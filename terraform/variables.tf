variable "subscription_id" {
  type = string
}

variable "resource_group_name" {
  type = string
}

variable "location" {
  type = string
}

variable "vnet_name" {
  type = string
}

variable "vnet_address_space" {
  type = list(string)
}

variable "subnet_name" {
  type = string
}

variable "subnet_address_prefixes" {
  type = list(string)
}

variable "nsg_name" {
  type = string
}

variable "vm_name" {
  type = string
}

variable "vm_size" {
  type = string
}

variable "admin_username" {
  type = string
}

variable "admin_ip_cidr" {
  type = string

  validation {
    condition     = can(cidrhost(var.admin_ip_cidr, 0))
    error_message = "Enter a valid IP CIDR."
  }
}

variable "ssh_public_key_path" {
  type = string
}

variable "runtime_identity_id" {
  type = string
}

variable "tags" {
  type = map(string)
}

############################################
# Storage Account Variables
############################################

variable "storage_account_name" {
  description = "Globally unique Azure Storage Account name"
  type        = string

  validation {
    condition = (
      length(var.storage_account_name) >= 3 &&
      length(var.storage_account_name) <= 24 &&
      can(regex("^[a-z0-9]+$", var.storage_account_name))
    )

    error_message = "Storage account name must contain 3-24 lowercase letters and numbers only."
  }
}

variable "storage_container_name" {
  description = "Private container for EcoSort releases"
  type        = string
  default     = "ecosort-releases"
}