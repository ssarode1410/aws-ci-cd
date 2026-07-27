output "s3_bucket_name" {
  value = aws_s3_bucket.site.id
}

output "cloudfront_distribution_id" {
  value = aws_cloudfront_distribution.site.id
}

output "cloudfront_domain_name" {
  value       = aws_cloudfront_distribution.site.domain_name
  description = "Visit this URL (https://<value>) to view the live site"
}

output "codepipeline_name" {
  value = aws_codepipeline.site.name
}

output "codebuild_project_name" {
  value = aws_codebuild_project.site.name
}
