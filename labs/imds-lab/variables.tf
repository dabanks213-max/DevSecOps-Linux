variable "region" {
  description = "AWS region to deploy the lab into"
  type        = string
  default     = "us-east-1"
}

variable "instance_type" {
  description = "EC2 instance type"
  type        = string
  default     = "t3.micro"
}

variable "imds_tokens" {
  description = "\"optional\" allows IMDSv1 (vulnerable). \"required\" enforces IMDSv2."
  type        = string
  default     = "optional" # start vulnerable on purpose; flip in Part C

  validation {
    condition     = contains(["optional", "required"], var.imds_tokens)
    error_message = "imds_tokens must be \"optional\" or \"required\"."
  }
}

variable "imds_hop_limit" {
  description = "How many network hops an IMDSv2 token response can travel. 1 = this instance only."
  type        = number
  default     = 1
}

variable "least_privilege" {
  description = "false = role can read every bucket in the account. true = lab bucket only."
  type        = bool
  default     = false # start over-permissioned on purpose; flip in Part C
}

variable "key_name" {
  description = "Optional existing EC2 key pair name for SSH. Leave null to use Session Manager only."
  type        = string
  default     = null
}

variable "my_ip" {
  description = "Optional public IP (no /32) to allow SSH from. Leave null for no inbound ports."
  type        = string
  default     = null
}
