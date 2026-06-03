output "cluster_autoscaler_rolearn" {
    value = module.cluster_autoscaler_irsa.arn
    description = "Cluster Autoscaler Role arn"
}

output "queue_url" {
  value = aws_sqs_queue.jobs.url
}

output "bucket_name" {
  value = aws_s3_bucket.images.bucket
}

output "dynamodb_table" {
  value = aws_dynamodb_table.jobs.name
}

output "worker_role_arn" {
  value = module.worker_irsa.arn
}

output "ecr_repository_url" {
  value = aws_ecr_repository.worker.repository_url
}
