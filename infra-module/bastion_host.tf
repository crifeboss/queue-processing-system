resource "aws_security_group" "bastion" {
  name        = "bastion-sg"
  description = "Bastion Security Group"
  vpc_id      = module.vpc.vpc_id

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["111.92.83.234/32"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_iam_role" "bastion" {
  name = "bastion-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Principal = {
        Service = "ec2.amazonaws.com"
      }
      Action = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.bastion.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_policy" "eks_access" {
  name = "eks-access"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "eks:DescribeCluster",
          "eks:ListClusters"
        ]
        Resource = "*"
      },
      {
        Sid = "ECRLogin"
        Effect = "Allow"
        Action = [
          "ecr:GetAuthorizationToken"
        ]
        Resource = "*"
      },
      {
        Sid = "ECRPushPull"
        Effect = "Allow"
        Action = [
          "ecr:BatchCheckLayerAvailability",
          "ecr:CompleteLayerUpload",
          "ecr:GetDownloadUrlForLayer",
          "ecr:InitiateLayerUpload",
          "ecr:PutImage",
          "ecr:UploadLayerPart",
          "ecr:BatchGetImage"
        ]
        Resource = [aws_ecr_repository.worker.arn, aws_ecr_repository.fastapi-api.arn]
      },
      {
        Sid = "SqS"
        Effect = "Allow"
        Action = [
          "sqs:sendmessage",
          "sqs:getqueueattributes"
        ]
        Resource = aws_sqs_queue.jobs.arn
      },
      {
        Sid = "Dynamodb"
        Effect = "Allow"
        Action = [
          "dynamodb:Scan"
        ]
        Resource = "*"
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "eks_access" {
  role       = aws_iam_role.bastion.name
  policy_arn = aws_iam_policy.eks_access.arn
}

resource "aws_iam_instance_profile" "bastion" {
  name = "bastion-profile"
  role = aws_iam_role.bastion.name
}

data "aws_ami" "amazon_linux" {
  most_recent = true

  owners = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-*-x86_64"]
  }
}

resource "aws_instance" "bastion" {
  ami                    = data.aws_ami.amazon_linux.id
  instance_type          = "t3.small"
  subnet_id              = module.vpc.public_subnets[0]
  vpc_security_group_ids = [aws_security_group.bastion.id]

  iam_instance_profile = aws_iam_instance_profile.bastion.name

  associate_public_ip_address = true

  user_data = <<-EOF
#!/bin/bash

dnf update -y

curl "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o "/tmp/awscliv2.zip"
dnf install unzip -y
unzip /tmp/awscliv2.zip -d /tmp
/tmp/aws/install

curl -LO "https://dl.k8s.io/release/$(curl -L -s https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"

chmod +x kubectl
mv kubectl /usr/local/bin/

curl -LO https://releases.hashicorp.com/terraform/1.13.1/terraform_1.13.1_linux_amd64.zip
unzip terraform_1.13.1_linux_amd64.zip
mv terraform /usr/local/bin/

curl https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash
helm version

yum install nginx pip -y
pip install fastapi uvicorn boto3

echo "QUEUE_URL=${aws_sqs_queue.jobs.url}" >> /etc/environment
source /etc/environment

cat > /usr/share/nginx/html/index.html <<'HTML'
<!DOCTYPE html>
<html>
<head>
    <title>Image Processing Demo</title>
</head>
<body>

<h2>Image Processing Demo</h2>

<button onclick="sendJob()">
    Submit Job
</button>

<p id="status"></p>

<script>

async function sendJob() {

    document.getElementById("status").innerText =
        "Submitting...";

    const response = await fetch(
        "/create-job",
        {
            method: "POST",
            headers: {
                "Content-Type": "application/json"
            }
        }
    );

    const data = await response.json();

    document.getElementById("status").innerText =
        "Job ID: " + data.job_id;
}

</script>

</body>
</html>
HTML

cat > /root/app.py <<'PYTHON'
from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

import boto3
import uuid
import os

app = FastAPI()

QUEUE_URL = os.environ["QUEUE_URL"]

sqs = boto3.client("sqs",region_name="us-east-2")

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"]
)

@app.get("/")
def health():
    return {"status": "ok"}

@app.post("/create-job")
def create_job():

    job_id = str(uuid.uuid4())

    sqs.send_message(
        QueueUrl=QUEUE_URL,
        MessageBody=f'{{"job_id":"{job_id}"}}'
    )

    return {
        "job_id": job_id
    }
PYTHON

cd /root
uvicorn app:app --host 0.0.0.0 --port 8000 &

EOF

  tags = {
    Name = "eks-bastion"
  }
}