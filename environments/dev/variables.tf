variable "subscription_id" {
  description = "Azure Subscription ID"
  type        = string
}

variable "tenant_id" {
  type = string
}

variable "admin_ssh_public_key" {
  description = "SSH public key for the Linux agent VM (defaults to ~/.ssh/id_rsa.pub when present)."
  type        = string
  default     = null
}


