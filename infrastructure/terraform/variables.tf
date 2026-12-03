variable "is_local" {
  description = "Ministack is used in local environment"
  type        = bool
  default     = false
}

variable "region" {
  description = "Ministack uses `us-east-1` prod uses `us-north-1`"
  type        = string
}
