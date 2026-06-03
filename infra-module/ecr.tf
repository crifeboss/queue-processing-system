resource "aws_ecr_repository" "worker" {
  name = "${var.project_name}-worker"
  force_delete = true
  image_scanning_configuration {
    scan_on_push = true
  }
}

resource "aws_ecr_repository" "fastapi-api" {
  name = "${var.project_name}-fastapi-api"
  force_delete = true
  image_scanning_configuration {
    scan_on_push = true
  }
}