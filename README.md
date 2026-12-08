# Event Intelligence Platform

A DevOps lab running K3s on AWS EC2. Python scripts collect stock prices and news on a schedule and save them to PostgreSQL.
Terraform, Ansible, GitHub Actions, and Argo CD handle the infrastructure setup and deployments, with Grafana and Telegram set up for monitoring and alerts.

## Why I built this

Spinning up a Kubernetes cluster is the easy part. The main goal here was to keep a small stateful data pipeline reliable and reproducible.
I wanted to run scheduled jobs, keep database records safe, and track infrastructure and application definitions in Git.

Each tool handles one clear part of the job:
- **Terraform** : Sets up the AWS network, EC2 instance, IAM roles, and S3 buckets
- **Ansible** : Configures the EC2 server over AWS Systems Manager (SSM). Installs K3s and Argo CD, and creates database Secret
- **GitHub Actions** : Runs, checks, and rebuilds only the collector Docker images whose code actually changed
- **Argo CD** reconciles the workloads and add-ons declared in Git after the root Application is applied.
- **PostgreSQL, Prometheus, and Grafana** : Store the collected data, track cluster metrics, and show both on one dashboard

## Architecture

### Architecture Overview

<img width="1428" height="706" alt="Seob_EIP_Diagram_Simple" src="https://github.com/user-attachments/assets/89537f64-845f-4b8c-a0dd-8d00c90d3da6" />

<details>
<summary>Detailed System Architecture</summary>

<img width="1622" height="1848" alt="Seob_EIP_Diagram_Detailed" src="https://github.com/user-attachments/assets/80b93ec9-34a6-4b4e-aeef-fe3f7d8e8272" />

</details>

## Key design decisions

### No open SSH ports (OIDC + SSM)
- GitHub Actions uses OIDC to get temporary AWS credentials. No static access keys stored in secrets
- The EC2 security group blocks inbound traffic and allows outbound IPv4 traffic.
- Ansible connects to the instance through SSM instead of SSH
- Argo CD pulls manifests from GitHub over outbound HTTPS

### Lightweight K3s access
Ansible installs K3s with Traefik and ServiceLB disabled. Grafana uses a `ClusterIP` service and the Argo CD server uses a `NodePort` service. I accessed both on demand with `kubectl port-forward` from an SSM session.

### Kubernetes manages database storage
PostgreSQL requests a `2Gi` PersistentVolumeClaim (PVC) using the `ebs-gp3` StorageClass. The EBS CSI driver provisions an encrypted `gp3` volume and mounts it to the PostgreSQL pod.

### Split Terraform states
The two Terraform roots use separate state keys in a shared S3 bucket.

- [`terraform/backend`](terraform/backend/) bootstraps the S3 state bucket and stores its state as `backend.tfstate`.
- [`terraform/infra`](terraform/infra/) provisions the VPC, EC2, IAM roles, and the separate S3 bucket used by Ansible for file transfer. Its state is stored as `infra.tfstate`.

### Idempotent collectors
The stock collector runs every 5 minutes, and the news collector runs every 30 minutes as separated CronJobs.
In PostgreSQL, unique constraints and 'ON CONFLICT DO NOTHING' ensure that re-running a job safely skips duplicate records.


## Repository layout
- **src/** : Python collector scripts and Dockerfiles
- **kubernetes/** : Argo CD Applications, Helm values, CronJobs, and Kustomize files
- **terraform/backend** : S3 bucket setup for Terraform remote state
- **terraform/infra** : VPC, EC2, IAM roles, and outputs
- **ansible/** : Server setup playbook (K3s, database Secret, and Argo CD)
- **.github/workflows/** : CI/CD pipelines for image builds and Terraform/Ansible runs


## How deployments work

### First deployment

1. Configure the GitHub Actions OIDC provider and IAM role. In AWS Systems Manager Parameter Store in `eu-central-1`, create `/eip/prod/postgresql/admin-password` and `/eip/prod/postgresql/app-password` as `SecureString` parameters.
2. Run the [Terraform bootstrap workflow](.github/workflows/terraform_bootstrap_init.yaml) to create the S3 state bucket and migrate the bootstrap state to it.
3. The [CI workflow](.github/workflows/CI.yaml) runs infrastructure CD when it detects changes under `terraform/infra/` on `main` and validation passes. After Terraform applies the infrastructure, it calls Ansible to install K3s, create the PostgreSQL Secret from Parameter Store, and install Argo CD.
4. Apply the [root Argo CD Application](kubernetes/argocd/root-app.yaml) once. Argo CD then reconciles the child Applications from Git.

### Updates

- **Collectors**. Changes under `src/` on `main` trigger a build of the affected images. GitHub Actions publishes the images to GHCR and commits the new SHA tags to the Kustomize manifests. Argo CD then syncs the updated manifests, and subsequent CronJob runs use the new images.
- **Infrastructure and host configuration**. The workflow selects Terraform backend, Terraform infrastructure, and Ansible deployments based on changed paths. An infrastructure apply invokes Ansible. If a push changes `terraform/backend/` and `ansible/` without changing `terraform/infra/`, the current workflow skips Ansible.

### Restore Grafana and Telegram alerts

1. Verify the Prometheus and PostgreSQL data sources in Grafana. The PostgreSQL data source must use the application password from Parameter Store. Keep the actual credentials out of Git.
2. Import [Manage Resource](kubernetes/grafana/dashboard/Manage_Resource.json) and [Stock Information](kubernetes/grafana/dashboard/Stock_Information.json).
3. Configure the Telegram contact point and the Grafana alert rules, then send a test notification to verify delivery.

## Pictures
### Dashboard
[Manage Resource dashboard JSON](kubernetes/grafana/dashboard/Manage_Resource.json)
<img width="1647" height="880" alt="Seob_Manage_Resource" src="https://github.com/user-attachments/assets/c279da85-fd45-4a76-9472-cf09dedd52eb" />

[Stock Information dashboard JSON](kubernetes/grafana/dashboard/Stock_Information.json)
<img width="1622" height="904" alt="Seob_Stock_Information" src="https://github.com/user-attachments/assets/b61367c9-5c2a-4700-9673-0f6b162bb37a" />

### Database
<img width="1335" height="490" alt="Seob_Database" src="https://github.com/user-attachments/assets/077bb086-d220-4285-b290-781962ef8f50" />

### Kubernetes Pods & Statefulsets
<img width="1029" height="649" alt="image" src="https://github.com/user-attachments/assets/3cff41fc-e780-4c04-a313-a39349cca599" />

### Telegram Alert
<img width="1080" height="2081" alt="Seob_EIP_Alert" src="https://github.com/user-attachments/assets/e801274f-2f32-455c-b7e4-ca1dc39ba148" />

