variable "aws_account_id" {
  description = "The account that owns the lab. Terraform stops when the credentials belong to another one."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.aws_account_id))
    error_message = "aws_account_id must be 12 digits."
  }
}

variable "operator_role_name" {
  description = "IAM role of the operations host. It may assume the role that reads and writes the network state."
  type        = string
}
