variable "aws_region" {
  description = "AWS region to deploy into"
  type        = string
  default     = "us-east-1"
}

variable "bucket_name" {
  description = "Globally unique S3 bucket name for the static site"
  type        = string
  default     = "my-cicd-web-app-2026"
}

variable "github_owner" {
  description = "GitHub username or org that owns the repo"
  type        = string
}

variable "github_repo" {
  description = "GitHub repository name (without owner prefix)"
  type        = string
}

variable "github_branch" {
  description = "Branch CodePipeline should track"
  type        = string
  default     = "main"
}

variable "codestar_connection_arn" {
  description = <<-EOT
    ARN of an existing CodeStar Connection to GitHub.
    This connection must be created and authorized manually in the console first
    (Developer Tools -> Settings -> Connections -> Create connection -> GitHub),
    since the GitHub OAuth handshake cannot be automated through Terraform.
  EOT
  type        = string
}

variable "project_name" {
  description = "Short name used as a prefix for CodeBuild/CodePipeline resources"
  type        = string
  default     = "static-site"
}
