# Reliable Queue-Based Image Processing Worker

## Overview

This project implements a reliable image processing pipeline on AWS and Kubernetes.

The solution provides:

* SQS-based job queue
* Kubernetes worker pods
* Automatic retry handling
* Dead Letter Queue (DLQ)
* Duplicate processing protection
* Long-running job support through visibility timeout heartbeat
* Image storage in Amazon S3
* Metadata tracking in DynamoDB
* Autoscaling using KEDA and HPA
---

## Architecture

### Components

| Component       | Purpose                                 |
| --------------- | --------------------------------------- |
| HTML UI         | Submit image generation requests        |
| FastAPI         | Creates jobs and pushes messages to SQS |
| SQS             | Job queue                               |
| DLQ             | Failed message handling                 |
| EKS Worker Pods | Process jobs                            |
| DynamoDB        | Idempotency lock and metadata           |
| S3              | Store generated images                  |
| CloudWatch      | Monitoring and metrics                  |
| KEDA            | Scale workers based on queue depth      |

---

## Workflow

1. User opens the web page.
2. User clicks **Generate Image**.
3. FastAPI creates a unique Job ID.
4. FastAPI sends message to SQS.
5. Worker pod receives message.
6. Worker acquires DynamoDB lock.
7. Worker generates image.
8. Worker uploads image to S3.
9. Worker updates DynamoDB metadata.
10. Worker deletes SQS message.

---

## Failure Handling

If processing fails:

* Worker does not delete the SQS message.
* Message becomes visible again after visibility timeout.
* SQS retries automatically.
* After maximum retry count, message moves to DLQ.

---

## Duplicate Processing Protection

The worker uses DynamoDB conditional writes:

```text
ConditionExpression="attribute_not_exists(job_id)"
```

Only one worker can acquire the lock.

This prevents duplicate processing when multiple pods consume the same queue.

---

## Long Running Job Protection

The worker periodically extends the visibility timeout:

```text
ChangeMessageVisibility
```

Configuration:

```text
Visibility Timeout: 120 seconds
Heartbeat Interval: 60 seconds
```

This prevents another worker from receiving the same message while it is still being processed.

---

## Autoscaling

KEDA monitors SQS queue depth.

Example:

```text
Queue Length = 5
```

When the queue backlog increases:

```text
KEDA
  ↓
HPA
  ↓
Scale Worker Pods
```

Scaling range:

```text
Minimum Pods: 1
Maximum Pods: 10
```

---

## CloudWatch Metrics

Native AWS Metrics:

| Metric                                | Source |
| ------------------------------------- | ------ |
| ApproximateNumberOfMessagesVisible    | SQS    |
| ApproximateNumberOfMessagesNotVisible | SQS    |
| ApproximateAgeOfOldestMessage         | SQS    |

---

## Kubernetes Resources

```text
Namespace
├── FastAPI Deployment
├── Worker Deployment
├── Service Account (IRSA)
├── KEDA ScaledObject
├── HPA
```

---

## IAM Permissions

### FastAPI

* sqs:SendMessage

### Worker

* sqs:ReceiveMessage
* sqs:DeleteMessage
* sqs:ChangeMessageVisibility
* sqs:GetQueueAttributes
* s3:PutObject
* dynamodb:PutItem
* dynamodb:UpdateItem
---

## Deployment Flow

```text
Terraform
    ↓
AWS Infrastructure
    ↓
EKS Cluster
    ↓
Docker Images → ECR
    ↓
Kubernetes Deployments
    ↓
KEDA Autoscaling
```

---

## Project Structure

```text
.
├── terraform/
│   ├── bastion_host.tf
│   ├── dynamodb.tf
│   ├── ecr.tf
│   ├── eks.tf
│   ├── iam_service_account_role.tf
│   ├── network.tf
│   ├── output.tf
│   ├── s3.tf
│   ├── sqs.tf
│   ├── variables.tf
│   ├── versions.tf
│   └── worker_iam.tf
├── worker/
│   ├── app.py
│   ├── requirements.txt
│   └── Dockerfile
├── frontend/
│   ├── app.py
│   ├── index.html
├── k8s/
│   ├── worker-deployment.yaml
│   ├── serviceaccount.yaml
│   └── namespace.yaml
│   ├── keda/
│       ├── scaledobject.yaml
│       ├── triggerauthentication.yaml
├── project01/
│   ├── main.tf
│   ├── providers.tf
├── arch_layout.md
├── project-1.png
└── README.md
```

- terraform folder creates resources like EKS, EC2, SQS, DynamoDB, S3, ECR, VPC and Subnets.
- project01 folder contains main.tf that refer infra module and passes values to create above aws resources.
- Once resources are created, access EC2 bastion host and make sure index.html (/usr/share/nginx/html/index.html) and fastapi (/root/app.py) code is deployed in paths.
- Go to nginx config /etc/nginx/nginx.conf and make below changes.
```yaml
server {

    listen 80;

    location / {
        root /usr/share/nginx/html;
        index index.html;
    }

    location /create-job {
        proxy_pass http://127.0.0.1:8000/create-job;
    }
}
```

- systemctl restart nginx
- make sure QUEUE_URL variable is present in ENV because the same variable is referenced inside app.py
- replace QUEUE_URL, BUCKET_NAME, TABLE_NAME in worker_deployment.yaml with reference from output of terraform
- create dockerfile and upload to ecr
- create namespace, service account and worker deployment
- try loading the bastion host url in browser and click the image generation button
- check the logs in the pod and s3 bucket
- For Keda, use helm chart to deploy it
```bash
helm repo add kedacore https://kedacore.github.io/charts
helm repo update
helm install keda kedacore/keda --namespace keda --create-namespace
```

- Create scaled object and trigger authentication under namespace where worker deployment present