resource "aws_dynamodb_table" "jobs" {
  name         = "${var.project_name}-metadata"
  billing_mode = "PAY_PER_REQUEST"

  hash_key = "job_id"

  attribute {
    name = "job_id"
    type = "S"
  }

  tags = {
    Name = "${var.project_name}-metadata"
  }
}