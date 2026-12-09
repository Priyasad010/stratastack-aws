variable "aws_region" {
  description = "AWS region to deploy into"
  type        = string
  default     = "ap-south-1"
}

variable "project_name" {
  description = "Prefix for resource names (lowercase letters, digits, hyphens)"
  type        = string
  default     = "stratastack"
}

variable "instance_type" {
  description = "EC2 instance type (free-tier eligible: t2.micro or t3.micro)"
  type        = string
  default     = "t3.micro"
}

variable "db_name" {
  description = "Initial PostgreSQL database name"
  type        = string
  default     = "appdb"
}

variable "db_username" {
  description = "RDS master username"
  type        = string
  sensitive   = true
}

variable "db_password" {
  description = "RDS master password (min 8 chars; no '/', '@', '\"' or spaces)"
  type        = string
  sensitive   = true

  validation {
    condition     = length(var.db_password) >= 8 && can(regex("^[^/@\" ]+$", var.db_password))
    error_message = "db_password must be at least 8 characters and must not contain '/', '@', '\"' or spaces."
  }
}

variable "github_repo_url" {
  description = "HTTPS URL of the (public) GitHub repo the instances clone, e.g. https://github.com/you/repo.git"
  type        = string
}

variable "github_branch" {
  description = "Branch the instances clone"
  type        = string
  default     = "main"
}
