variable "repository_name" {
  description = "Name of the ECR repository"
  type        = string
}

variable "image_tag_mutability" {
  description = "Tag mutability setting (IMMUTABLE or MUTABLE)"
  type        = string
  default     = "IMMUTABLE"
  validation {
    condition = contains(["IMMUTABLE", "MUTABLE"], var.image_tag_mutability)
    error_message = "image_tag_mutability must be either 'IMMUTABLE' or 'MUTABLE'."
  }
}

variable "lifecycle_policy_json" {
  description = "JSON string for lifecycle policy"
  type        = string
  default = <<EOF
{
  "rules": [
    {
      "rulePriority": 1,
      "description": "Expire untagged images older than 30 days",
      "selection": {
        "tagStatus": "untagged",
        "countType": "sinceImagePushed",
        "countUnit": "days",
        "countNumber": 30
      },
      "action": {
        "type": "expire"
      }
    }
  ]
}
EOF
}

variable "environment" {
  description = "Environment name (dev or prod)"
  type        = string
}
