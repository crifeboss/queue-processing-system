module "eks-lab" {
  source = "../infra-module"

  cluster_name          = "eks-lab"
  eks_version           = "1.34"
  project_name          = "trial-1"
  availability_zones   = ["us-east-2a","us-east-2b","us-east-2c"]
  region                = "us-east-2"
  vpc_cidr                = "192.168.1.0/24"
  public_subnet_cidr    = ["192.168.1.0/27"]
  private_subnet_cidrs = [
    "192.168.1.32/27",
    "192.168.1.64/27",
    "192.168.1.96/27"
  ]
}

output "cluster_autoscaler_irsa" {
  value = module.eks-lab.cluster_autoscaler_rolearn
}

output "queue_url" {
  value = module.eks-lab.queue_url
}

output "bucket_name" {
  value = module.eks-lab.bucket_name
}

output "dynamodb_table" {
  value = module.eks-lab.dynamodb_table
}
